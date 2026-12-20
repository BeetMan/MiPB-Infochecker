//! 数据结构：字段名与 TypeScript 版保持一致（camelCase），便于两边 JSON 互相比对。

use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

/// 充电状态：0 空闲 / 1 充电 / 2 放电
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChargeStatus {
    pub code: u8,
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StatusCode {
    pub code: u8,
    pub description: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PowerBankModel {
    /// 设备 Hello 响应中的型号 ID（小端 2 字节）
    pub id: u16,
    pub name: String,
    pub name_en: String,
    /// 机身型号，如 WPB0525S
    pub model: String,
    /// 官方要求的「指定 USB-C 口」
    pub connection: String,
    /// 是否在官网支持型号列表中展示
    pub is_show: bool,
    pub temp_range: String,
    #[serde(rename = "supportsQI2", default, skip_serializing_if = "Option::is_none")]
    pub supports_qi2: Option<bool>,
}

/// 0x10 Hello 响应：型号、SN、充电状态
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HelloInfo {
    pub model_id: u16,
    pub model: Option<PowerBankModel>,
    /// 机身型号，如 WPB0525S
    pub device_model: String,
    /// 产品名称
    pub device_name: String,
    pub device_name_en: String,
    pub sn: String,
    pub charging_status: ChargeStatus,
    /// 官方未解释的尾部字节（部分固件有值）
    pub extra: Vec<u8>,
    #[serde(skip)]
    pub raw: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PackChargeState {
    pub code: u8,
    /// 高 2 位：0 放电 / 1 充电 / 2 空闲
    pub chg_state: u8,
    /// 低 6 位故障码
    pub fault_type: u8,
    pub description: String,
}

/// 0x11 电池组信息
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BatteryInfo {
    pub status: StatusCode,
    /// 激活状态：0 未激活 / 1 激活
    pub activate_status: StatusCode,
    /// 循环次数
    pub cycle_count: u16,
    /// 电池健康度（百分比）
    pub battery_health: u16,
    /// 当前充放电状态与故障码（原始字节 e[6]）
    pub charge_state: PackChargeState,
    pub error_value: u16,
    /// 历史异常条数
    pub history_error_count: u16,
    /// 串并联原始字节
    pub battery_series_parallel: u8,
    /// 电芯数量（串 × 并）
    pub cell_count: u16,
    /// 剩余电量（%）
    pub battery_level: u8,
    /// 电池温度（°C）
    pub battery_temperature: i8,
    /// 电池串总电压（mV）
    pub battery_voltage: u16,
    /// 电池电流（mA，原始无符号值，与官方一致）
    pub battery_current: u16,
    /// 电池电流（mA，按有符号解析）
    pub battery_current_signed: i16,
    #[serde(skip)]
    pub raw: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CellStatusEntry {
    pub index: u16,
    /// 温度（°C）
    pub temperature: i8,
    /// 电压（mV）
    pub voltage: u16,
    /// 电流（mA，有符号）
    pub current: i16,
}

/// 0x12 分电芯状态
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CellStatus {
    pub status: StatusCode,
    pub cells: Vec<CellStatusEntry>,
    #[serde(skip)]
    pub raw: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryErrorType {
    pub code: u8,
    pub description: String,
    pub name_key: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryRecord {
    /// 发生时间（秒级时间戳）
    pub timestamp: u32,
    /// ISO 时间字符串
    pub iso_time: String,
    pub cell_id: u8,
    pub charge_state: ChargeStatus,
    pub error_type: HistoryErrorType,
    /// 异常数值（温度类异常为有符号）
    pub value: i32,
    /// 过压/欠压类异常的可读描述
    pub status_description: Option<String>,
}

/// 0x13 历史异常记录
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HistoryResult {
    pub status: StatusCode,
    pub records: Vec<HistoryRecord>,
    /// 因时间戳早于阈值而被过滤的记录（仅 WPB1007ZX）
    pub filtered: Vec<HistoryRecord>,
    /// 过压/欠压类异常描述列表
    pub alerts: Vec<String>,
    /// 是否完整读完全部分页（设备返回非零状态、超时或解析失败时为 false）
    pub complete: bool,
    /// 读取不完整时的失败原因；完整读取为 None
    pub error: Option<String>,
    #[serde(skip)]
    pub raw: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BatteryCodeFixed {
    pub raw: String,
    pub enterprise_code: String,
    pub assembly_factory: String,
    pub assembly_factory_en: String,
    pub product_type_code: String,
    pub product_type: String,
    pub battery_type_code: String,
    pub battery_type: String,
    pub date_code: String,
    /// 生产日期 YYYY-MM-DD
    pub production_date: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MiCodeInfo {
    pub project: String,
    pub supplier: String,
    pub cell_model: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BatteryCodeInfo {
    pub raw: String,
    pub fixed: BatteryCodeFixed,
    /// 梯次利用标记：'-R' 或 '无'
    pub ladder_code: String,
    pub separator: String,
    pub checksum: String,
    pub composite_key: String,
    pub mi_code: String,
    pub mi_code_info: MiCodeInfo,
    pub variable: BatteryCodeVariable,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BatteryCodeVariable {
    pub raw: String,
}

/// 0x14 电芯编码
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CellIdInfo {
    pub status: StatusCode,
    pub cell_index: u8,
    pub battery_id: String,
    pub parsed: Option<BatteryCodeInfo>,
    #[serde(skip)]
    pub raw: Vec<u8>,
}

/// 0x18 电芯温度阈值与型号
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CellTempModel {
    pub success: bool,
    pub status: u8,
    pub high_temp_threshold: i16,
    pub low_temp_threshold: i16,
    pub temp_range: String,
    pub battery_model: String,
    #[serde(skip)]
    pub raw: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct TransportInfo {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub product_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub vendor_id: Option<u16>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub product_id: Option<u16>,
}

/// 一次完整读取的快照
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeviceSnapshot {
    pub captured_at: String,
    pub transport: TransportInfo,
    pub hello: HelloInfo,
    pub battery: BatteryInfo,
    pub cells: CellStatus,
    pub cell_ids: Vec<CellIdInfo>,
    pub history: Option<HistoryResult>,
    pub temp_model: Option<CellTempModel>,
    /// 响应命令（十六进制）→ 原始帧（十六进制）
    pub raw: BTreeMap<String, String>,
}
