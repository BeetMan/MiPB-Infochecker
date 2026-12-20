//! 电芯编码解析（0x14 响应中的字符串）。
//!
//! 编码结构（源自官方实现）：
//!   前 9 位为固定段：企业代码(4) + 产品类型(1) + 电池类型(1) + 日期码(3)
//!   其后为可变段：[分隔符(1)][校验位(1)][小米码(3)][流水号...]
//!   可变段若以 "-R-" / "R-" 开头表示梯次利用。

use crate::data::maps;
use crate::types::{BatteryCodeFixed, BatteryCodeInfo, BatteryCodeVariable, MiCodeInfo};

const UNKNOWN: &str = "--";

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ParsedBatteryCode {
    Info(BatteryCodeInfo),
    Invalid { error: String, raw: String },
}

impl ParsedBatteryCode {
    pub fn info(&self) -> Option<&BatteryCodeInfo> {
        match self {
            ParsedBatteryCode::Info(info) => Some(info),
            ParsedBatteryCode::Invalid { .. } => None,
        }
    }
}

pub fn parse_battery_code(code: &str) -> ParsedBatteryCode {
    let clean: Vec<char> = code.chars().filter(|c| !c.is_whitespace()).collect();
    if clean.len() < 9 {
        return ParsedBatteryCode::Invalid { error: "编码长度不足".to_string(), raw: code.to_string() };
    }

    let fixed_raw: String = clean[..9].iter().collect();
    let mut rest: Vec<char> = clean[9..].to_vec();
    let mut ladder_code = "无";
    if rest.len() >= 3 && rest[0] == '-' && rest[1] == 'R' && rest[2] == '-' {
        ladder_code = "-R";
        rest = rest[3..].to_vec();
    } else if rest.len() >= 2 && rest[0] == 'R' && rest[1] == '-' {
        ladder_code = "-R";
        rest = rest[2..].to_vec();
    }

    let enterprise_code: String = clean[0..4].iter().collect();
    let product_type_code = clean[4].to_string();
    let battery_type_code = clean[5].to_string();
    let date_code: String = clean[6..9].iter().collect();

    let date_chars: Vec<String> = date_code.chars().map(|c| c.to_string()).collect();
    let year = maps().year_code.get(&date_chars[0]);
    let month = maps().month_code.get(&date_chars[1]);
    let day = maps().day_code.get(&date_chars[2]);
    let production_date = match (year, month, day) {
        (Some(y), Some(m), Some(d)) => format!("{y}-{m:02}-{d:02}"),
        _ => UNKNOWN.to_string(),
    };

    let mut separator = String::new();
    let mut checksum = String::new();
    let mut mi_code = String::new();
    let mut variable_raw: String = rest.iter().collect();
    if rest.len() >= 5 {
        separator = rest[0].to_string();
        checksum = rest[1].to_string();
        mi_code = rest[2..5].iter().collect();
        variable_raw = rest[5..].iter().collect();
    }

    let composite_key = format!("{enterprise_code}{mi_code}");
    let mi_code_info = maps().mi_code_info.get(&composite_key).cloned().unwrap_or(MiCodeInfo {
        project: UNKNOWN.to_string(),
        supplier: UNKNOWN.to_string(),
        cell_model: UNKNOWN.to_string(),
    });

    ParsedBatteryCode::Info(BatteryCodeInfo {
        raw: code.to_string(),
        fixed: BatteryCodeFixed {
            raw: fixed_raw,
            assembly_factory: lookup(&maps().enterprise_zh, &enterprise_code),
            assembly_factory_en: lookup(&maps().enterprise_en, &enterprise_code),
            enterprise_code,
            product_type: lookup(&maps().product_type, &product_type_code),
            product_type_code,
            battery_type: lookup(&maps().battery_type, &battery_type_code),
            battery_type_code,
            date_code,
            production_date,
        },
        ladder_code: ladder_code.to_string(),
        separator,
        checksum,
        composite_key,
        mi_code,
        mi_code_info,
        variable: BatteryCodeVariable { raw: variable_raw },
    })
}

fn lookup(map: &std::collections::HashMap<String, String>, key: &str) -> String {
    map.get(key).cloned().unwrap_or_else(|| UNKNOWN.to_string())
}
