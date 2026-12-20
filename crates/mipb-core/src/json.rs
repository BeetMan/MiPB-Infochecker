//! JSON 输出：与 TypeScript 版 `snapshotToJson` 的结构保持一致，便于两端交叉验证与 Flutter 界面复用。

use crate::data;
use crate::types::DeviceSnapshot;
use serde_json::{json, Value};

/// 快照转成可 JSON 序列化的对象（去掉原始字节），用于导出与界面展示
pub fn snapshot_to_json(snapshot: &DeviceSnapshot) -> Value {
    json!({
        "capturedAt": snapshot.captured_at,
        "transport": snapshot.transport,
        "device": {
            "modelId": snapshot.hello.model_id,
            "name": snapshot.hello.device_name,
            "nameEn": snapshot.hello.device_name_en,
            "model": snapshot.hello.device_model,
            "sn": snapshot.hello.sn,
            "chargingStatus": snapshot.hello.charging_status,
            "extra": snapshot.hello.extra,
        },
        "battery": snapshot.battery,
        "cells": { "status": snapshot.cells.status, "cells": snapshot.cells.cells },
        "cellIds": snapshot.cell_ids,
        "history": snapshot.history,
        "tempModel": snapshot.temp_model,
        "raw": snapshot.raw,
    })
}

/// 官网支持型号列表中展示的型号（界面「支持的设备型号」用）
pub fn public_models_json() -> Value {
    json!(data::public_models())
}

/// 全部型号（含未公开型号）
pub fn all_models_json() -> Value {
    json!(data::models())
}
