//! 故障码与状态码字典。
//!
//! 注意：官方前端存在两套不一致的故障表（历史记录显示用 faultCodeMap，
//! 国际化 nameKey 用 FAULTS，5/6/7 含义互相冲突）。这里以历史记录显示用的
//! faultCodeMap 为准，并补齐官方缺失的 nameKey。

/// 历史记录 / 电池组信息中的故障码（低 6 位）
pub fn fault_name(code: u8) -> &'static str {
    match code {
        0 => "正常",
        1 => "电池过压",
        2 => "电池欠压",
        3 => "过温",
        4 => "低温",
        5 => "过流",
        6 => "短路",
        7 => "电芯压差异常",
        _ => "--",
    }
}

/// 故障码 → 国际化 key（用于多语言界面）
pub fn fault_name_key(code: u8) -> Option<&'static str> {
    Some(match code {
        0 => "normal",
        1 => "exception_cell_over_voltage",
        2 => "exception_cell_under_voltage",
        3 => "exception_discharge_high_temp",
        4 => "exception_discharge_low_temp",
        5 => "exception_over_current",
        6 => "exception_short_circuit",
        7 => "exception_cell_voltage_diff",
        8 => "exception_mos",
        9 => "exception_afe",
        _ => return None,
    })
}

/// 电池组信息 e[6] 高 2 位：0 放电 / 1 充电 / 2 空闲
pub fn pack_charge_state_description(chg_state: u8) -> &'static str {
    match chg_state {
        0 => "放电",
        1 => "充电",
        2 => "空闲",
        _ => "--",
    }
}

/// 历史记录状态字节高 2 位（0xC0 掩码）：0 放电 / 64 充电 / 128 空闲
pub fn history_charge_state_description(code: u8) -> &'static str {
    match code & 0xc0 {
        0x00 => "放电",
        0x40 => "充电",
        0x80 => "空闲",
        _ => "--",
    }
}

/// Hello 响应中的充电状态：0 空闲 / 1 充电 / 2 放电
pub fn hello_charge_status_description(code: u8) -> &'static str {
    match code {
        0 => "空闲",
        1 => "充电",
        2 => "放电",
        _ => "--",
    }
}

pub fn status_description(code: u8) -> &'static str {
    if code == 0 {
        "成功"
    } else {
        "失败"
    }
}

pub fn activate_description(code: u8) -> &'static str {
    match code {
        0 => "未激活",
        1 => "激活",
        _ => "保留",
    }
}

pub struct HistoryErrorDescription {
    pub description: String,
    pub name_key: Option<&'static str>,
    pub status_description: Option<String>,
}

/// 历史记录异常类型的可读描述与 nameKey。
/// 1/2 为电芯过压/欠压（带电芯号），3/4 为高低温（带充放电状态）。
pub fn describe_history_error(error_type: u8, cell_id: u8, charge_state_code: u8) -> HistoryErrorDescription {
    let state_desc = history_charge_state_description(charge_state_code);
    match error_type {
        1 => {
            let description = format!("电池{cell_id}过压");
            HistoryErrorDescription {
                status_description: Some(description.clone()),
                description,
                name_key: Some("exception_cell_over_voltage"),
            }
        }
        2 => {
            let description = format!("电池{cell_id}欠压");
            HistoryErrorDescription {
                status_description: Some(description.clone()),
                description,
                name_key: Some("exception_cell_under_voltage"),
            }
        }
        3 => HistoryErrorDescription {
            description: format!("{state_desc}高温"),
            name_key: Some(match charge_state_code {
                0x80 => "exception_idle_high_temp",
                0x40 => "exception_charge_high_temp",
                _ => "exception_discharge_high_temp",
            }),
            status_description: None,
        },
        4 => HistoryErrorDescription {
            description: format!("{state_desc}低温"),
            name_key: Some(if charge_state_code == 0x40 {
                "exception_charge_low_temp"
            } else {
                "exception_discharge_low_temp"
            }),
            status_description: None,
        },
        other => HistoryErrorDescription {
            description: format!("{state_desc}{}", fault_name(other)),
            name_key: fault_name_key(other),
            status_description: None,
        },
    }
}
