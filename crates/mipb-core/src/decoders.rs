//! 响应解码器：与 TypeScript 版逐字段对齐，错误文案保持一致以便交叉验证。

use crate::battery_code::{parse_battery_code, ParsedBatteryCode};
use crate::constants::{WPB1007ZX_HISTORY_MIN_TIMESTAMP, WPB1007ZX_MODEL};
use crate::data::find_model;
use crate::error::{Error, Result};
use crate::faults::{
    activate_description, describe_history_error, hello_charge_status_description, history_charge_state_description,
    pack_charge_state_description, status_description,
};
use crate::frame::{read_c_string, unix_to_iso8601};
use crate::types::{
    BatteryInfo, CellIdInfo, CellStatus, CellStatusEntry, CellTempModel, ChargeStatus, HelloInfo, HistoryRecord,
    HistoryResult, PackChargeState, StatusCode,
};

fn u16_at(d: &[u8], i: usize) -> u16 {
    u16::from_le_bytes([d[i], d[i + 1]])
}

fn i16_at(d: &[u8], i: usize) -> i16 {
    u16_at(d, i) as i16
}

fn i8_of(v: u8) -> i8 {
    v as i8
}

fn u32_at(d: &[u8], i: usize) -> u32 {
    u32::from_le_bytes([d[i], d[i + 1], d[i + 2], d[i + 3]])
}

fn require_length(payload: &[u8], min: usize, what: &str) -> Result<()> {
    if payload.len() < min {
        return Err(Error::other(format!("{what}数据长度不足：需要 {min} 字节，实际 {}", payload.len())));
    }
    Ok(())
}

fn ok(code: u8) -> StatusCode {
    StatusCode { code, description: status_description(code).to_string() }
}

/// 0x10 设备状态响应（Hello 应答）
pub fn decode_hello(payload: &[u8]) -> Result<HelloInfo> {
    require_length(payload, 23, "Hello 响应")?;
    let model_id = u16_at(payload, 0);
    let model = find_model(model_id).cloned();
    let sn = read_c_string(&payload[2..22]);
    let status_code = payload[22];
    Ok(HelloInfo {
        model_id,
        device_model: model.as_ref().map(|m| m.model.clone()).unwrap_or_else(|| "--".to_string()),
        device_name: model.as_ref().map(|m| m.name.clone()).unwrap_or_else(|| "--".to_string()),
        device_name_en: model.as_ref().map(|m| m.name_en.clone()).unwrap_or_else(|| "--".to_string()),
        model,
        sn,
        charging_status: ChargeStatus {
            code: status_code,
            description: hello_charge_status_description(status_code).to_string(),
        },
        extra: payload[23..].to_vec(),
        raw: payload.to_vec(),
    })
}

/// 0x11 电池组信息（18 字节）
pub fn decode_battery_info(payload: &[u8]) -> Result<BatteryInfo> {
    require_length(payload, 18, "电池组信息")?;
    let activate = payload[1];
    let state_byte = payload[6];
    let chg_state = (state_byte >> 6) & 0x03;
    let fault_type = state_byte & 0x3f;
    let sp = payload[11];
    let series = (sp >> 4) & 0x0f;
    let parallel = sp & 0x0f;
    let cell_count = (if series == 0 && sp != 0 { 1 } else { series }) * (if parallel == 0 && sp != 0 { 1 } else { parallel });

    Ok(BatteryInfo {
        status: ok(payload[0]),
        activate_status: StatusCode { code: activate, description: activate_description(activate).to_string() },
        cycle_count: u16_at(payload, 2),
        battery_health: u16_at(payload, 4),
        charge_state: PackChargeState {
            code: state_byte,
            chg_state,
            fault_type,
            description: format!(
                "状态:{}, 故障码:{}",
                pack_charge_state_description(chg_state),
                fault_type
            ),
        },
        error_value: u16_at(payload, 7),
        history_error_count: u16_at(payload, 9),
        battery_series_parallel: sp,
        cell_count: cell_count as u16,
        battery_level: payload[12],
        battery_temperature: i8_of(payload[13]),
        battery_voltage: u16_at(payload, 14),
        battery_current: u16_at(payload, 16),
        battery_current_signed: i16_at(payload, 16),
        raw: payload.to_vec(),
    })
}

/// 0x12 分电芯状态：状态字节后每 5 字节一条（温度 int8 / 电压 u16 / 电流 i16）
///
/// 响应本身不含起始电芯编号；独立解码默认从第 1 颗开始。
pub fn decode_cell_status(payload: &[u8]) -> Result<CellStatus> {
    decode_cell_status_from(payload, 1)
}

/// 带起始编号的 0x12 解码：`start` 为请求里的起始电芯编号（从 1 开始），
/// 响应中第 i 个位置的电芯编号为 `start + i`。
pub fn decode_cell_status_from(payload: &[u8], start: u16) -> Result<CellStatus> {
    require_length(payload, 1, "电芯状态")?;
    let status = ok(payload[0]);
    let mut cells = Vec::new();
    if status.code == 0 {
        let count = (payload.len() - 1) / 5;
        for i in 0..count {
            let at = 1 + i * 5;
            cells.push(CellStatusEntry {
                index: start.saturating_add(i as u16),
                temperature: i8_of(payload[at]),
                voltage: u16_at(payload, at + 1),
                current: i16_at(payload, at + 3),
            });
        }
    }
    Ok(CellStatus { status, cells, raw: payload.to_vec() })
}

/// 0x13 历史异常记录：状态字节后每 8 字节一条
pub fn decode_history(payload: &[u8], device_model: &str) -> Result<HistoryResult> {
    require_length(payload, 1, "历史信息")?;
    let status = ok(payload[0]);
    let mut records = Vec::new();
    let mut filtered = Vec::new();
    let mut alerts = Vec::new();
    let count = (payload.len() - 1) / 8;

    for i in 0..count {
        let at = 1 + i * 8;
        let timestamp = u32_at(payload, at);
        let cell_id = payload[at + 4];
        let state_byte = payload[at + 5];
        let charge_state_code = state_byte & 0xc0;
        let error_type = state_byte & 0x3f;
        let raw_value = u16_at(payload, at + 6);
        let value = if error_type == 3 || error_type == 4 { raw_value as i16 as i32 } else { raw_value as i32 };
        let desc = describe_history_error(error_type, cell_id, charge_state_code);

        let record = HistoryRecord {
            timestamp,
            iso_time: if timestamp > 0 { unix_to_iso8601(timestamp as u64) } else { String::new() },
            cell_id,
            charge_state: ChargeStatus {
                code: charge_state_code,
                description: history_charge_state_description(charge_state_code).to_string(),
            },
            error_type: crate::types::HistoryErrorType {
                code: error_type,
                description: desc.description,
                name_key: desc.name_key.map(|k| k.to_string()),
            },
            value,
            status_description: desc.status_description,
        };

        if device_model == WPB1007ZX_MODEL && timestamp < WPB1007ZX_HISTORY_MIN_TIMESTAMP {
            filtered.push(record);
        } else {
            if let Some(alert) = record.status_description.clone() {
                alerts.push(alert);
            }
            records.push(record);
        }
    }

    Ok(HistoryResult { status, records, filtered, alerts, complete: true, error: None, raw: payload.to_vec() })
}

/// 0x14 电芯编码：状态 + 电芯序号 + ASCII 编码
pub fn decode_battery_id(payload: &[u8]) -> Result<CellIdInfo> {
    require_length(payload, 2, "电芯编码")?;
    let battery_id = if payload.len() > 2 { read_c_string(&payload[2..payload.len().min(31)]) } else { String::new() };
    let parsed = if battery_id.is_empty() {
        None
    } else {
        match parse_battery_code(&battery_id) {
            ParsedBatteryCode::Info(info) => Some(info),
            ParsedBatteryCode::Invalid { .. } => None,
        }
    };
    Ok(CellIdInfo {
        status: ok(payload[0]),
        cell_index: payload[1],
        battery_id,
        parsed,
        raw: payload.to_vec(),
    })
}

/// 0x18 电芯温度阈值与型号
pub fn decode_cell_temp_model(payload: &[u8]) -> Result<CellTempModel> {
    require_length(payload, 5, "电芯温度阈值与型号")?;
    let status = payload[0];
    let high = i16_at(payload, 1);
    let low = i16_at(payload, 3);
    let battery_model: String = payload[5..].iter().filter(|&&b| b != 0).map(|&b| b as char).collect();
    Ok(CellTempModel {
        success: status == 0,
        status,
        high_temp_threshold: high,
        low_temp_threshold: low,
        temp_range: format!("{low}℃~{high}℃"),
        battery_model,
        raw: payload.to_vec(),
    })
}
