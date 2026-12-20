//! 真机冒烟测试：列出设备 → 打开 → 握手 → 一次性读取全部信息。
//!
//! 用法：`cargo run -p mipb-ffi --example probe`
//! 不会发送断开命令，充电宝保持数据传输模式。

use mipb_ffi::{call_json, close_session_json, drain_events_json, list_devices_json, open_hid_json};
use serde_json::{json, Value};

fn main() {
    let devices = list_devices_json();
    println!("== 候选设备 ==\n{}\n", serde_json::to_string_pretty(&devices).unwrap());
    if devices["ok"] != true {
        return;
    }

    let opened = open_hid_json(None);
    println!("== 打开设备 ==\n{}\n", serde_json::to_string_pretty(&opened).unwrap());
    let Some(handle) = opened["data"]["handle"].as_i64() else { return };

    let hello = call_json(handle, "hello", &Value::Null);
    println!("== 握手 ==\n{}\n", serde_json::to_string_pretty(&hello).unwrap());

    let snapshot = call_json(handle, "readAll", &json!({ "history": true, "tempModel": "auto", "delayMs": 30 }));
    println!("== 完整快照 ==\n{}\n", serde_json::to_string_pretty(&snapshot).unwrap());

    let events = drain_events_json(handle, 500);
    let frames = events["data"]["events"]
        .as_array()
        .map(|list| list.iter().filter(|e| e["type"] == "frame").count())
        .unwrap_or(0);
    println!("== 事件 ==\n共 {frames} 条收发报文\n");

    println!("== 关闭 ==\n{}", close_session_json(handle, false));
}
