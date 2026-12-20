//! 型号库与电芯编码字典：数据由 `tools/export-data-json.ts` 从 TypeScript 侧导出，
//! 两边共用同一份 JSON，避免手抄与漂移。

use crate::types::{MiCodeInfo, PowerBankModel};
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::OnceLock;

const MODELS_JSON: &str = include_str!("../data/models.json");
const BATTERY_CODE_MAPS_JSON: &str = include_str!("../data/battery_code_maps.json");

#[derive(Debug, Clone, Deserialize)]
pub struct BatteryCodeMaps {
    #[serde(rename = "ENTERPRISE_ZH")]
    pub enterprise_zh: HashMap<String, String>,
    #[serde(rename = "ENTERPRISE_EN")]
    pub enterprise_en: HashMap<String, String>,
    #[serde(rename = "PRODUCT_TYPE")]
    pub product_type: HashMap<String, String>,
    #[serde(rename = "BATTERY_TYPE")]
    pub battery_type: HashMap<String, String>,
    #[serde(rename = "YEAR_CODE")]
    pub year_code: HashMap<String, u32>,
    #[serde(rename = "MONTH_CODE")]
    pub month_code: HashMap<String, u32>,
    #[serde(rename = "DAY_CODE")]
    pub day_code: HashMap<String, u32>,
    #[serde(rename = "MI_CODE_INFO")]
    pub mi_code_info: HashMap<String, MiCodeInfo>,
}

static MODELS: OnceLock<Vec<PowerBankModel>> = OnceLock::new();
static MAPS: OnceLock<BatteryCodeMaps> = OnceLock::new();

pub fn models() -> &'static [PowerBankModel] {
    MODELS.get_or_init(|| {
        serde_json::from_str(MODELS_JSON).expect("models.json 解析失败（请重新运行 tools/export-data-json.ts）")
    })
}

pub fn maps() -> &'static BatteryCodeMaps {
    MAPS.get_or_init(|| {
        serde_json::from_str(BATTERY_CODE_MAPS_JSON)
            .expect("battery_code_maps.json 解析失败（请重新运行 tools/export-data-json.ts）")
    })
}

/// 按型号 ID 查找型号
pub fn find_model(id: u16) -> Option<&'static PowerBankModel> {
    models().iter().find(|m| m.id == id)
}

/// 官网支持型号列表中展示的型号
pub fn public_models() -> Vec<&'static PowerBankModel> {
    models().iter().filter(|m| m.is_show).collect()
}
