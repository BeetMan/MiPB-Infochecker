//! FFI 会话层测试：验证 JSON 契约（`{"ok":true,"data":...}`）、事件队列与句柄生命周期。
//! 使用回环假设备，不依赖真实硬件。

use mipb_core::client::Transport;
use mipb_core::constants::{cmd, response_for};
use mipb_core::error::Result;
use mipb_core::frame::{build_command, from_hex, parse_frames};
use mipb_ffi::{call_json, close_session_json, drain_events_json, open_session};
use serde_json::{json, Value};
use std::collections::VecDeque;
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

struct FakeDevice {
    inbox: Arc<Mutex<VecDeque<Vec<u8>>>>,
    writes: Arc<Mutex<Vec<Vec<u8>>>>,
}

impl FakeDevice {
    fn new() -> (Self, Arc<Mutex<Vec<Vec<u8>>>>) {
        let inbox = Arc::new(Mutex::new(VecDeque::new()));
        let writes = Arc::new(Mutex::new(Vec::new()));
        (Self { inbox, writes: writes.clone() }, writes)
    }

    fn payload_for(command: u8, payload: &[u8]) -> Option<Vec<u8>> {
        Some(match command {
            cmd::HELLO => from_hex("0A 00 30 30 30 30 30 2F 44 45 4D 4F 30 30 30 30 30 30 30 30 30 31 00 00 00 00 01").unwrap(),
            cmd::GET_BATTERY_INFO => from_hex("00 01 00 00 64 00 00 00 00 00 00 11 64 18 78 11 09 01").unwrap(),
            cmd::GET_CELL_STATUS => from_hex("00 18 78 11 08 01").unwrap(),
            cmd::GET_BATTERY_ID => from_hex("00 01 41 54 4C 4E 43 44 47 39 47 2D 34 48 4A 51 54 45 53 54 30").unwrap(),
            cmd::GET_CELL_TEMP_MODEL => from_hex("00 3C 00 EC FF 42 4A 4E 35 30 30 00").unwrap(),
            cmd::GET_HISTORY => {
                let _ = payload;
                vec![0x00]
            }
            _ => return None,
        })
    }
}

impl Transport for FakeDevice {
    fn write(&self, frame: &[u8]) -> Result<()> {
        self.writes.lock().unwrap().push(frame.to_vec());
        let (frames, _) = parse_frames(frame);
        let Some(request) = frames.first() else { return Ok(()) };
        let Some(payload) = Self::payload_for(request.cmd, &request.payload) else { return Ok(()) };
        let resp_cmd = *response_for(request.cmd).first().unwrap_or(&request.cmd);
        let mut report = build_command(resp_cmd, &payload);
        report.resize(64, 0);
        self.inbox.lock().unwrap().push_back(report);
        Ok(())
    }

    fn read(&self, buf: &mut [u8], timeout_ms: i32) -> Result<usize> {
        let deadline = Instant::now() + Duration::from_millis(timeout_ms.max(0) as u64);
        loop {
            if let Some(report) = self.inbox.lock().unwrap().pop_front() {
                let n = report.len().min(buf.len());
                buf[..n].copy_from_slice(&report[..n]);
                return Ok(n);
            }
            if Instant::now() >= deadline {
                return Ok(0);
            }
            thread::sleep(Duration::from_millis(2));
        }
    }

    fn close(&self) {}

    fn product_name(&self) -> Option<String> {
        Some("XiaomiPowerBank".to_string())
    }
    fn vendor_id(&self) -> Option<u16> {
        Some(0x2717)
    }
    fn product_id(&self) -> Option<u16> {
        Some(0x5116)
    }
}

fn data_of(value: &Value) -> &Value {
    assert_eq!(value["ok"], true, "期望成功，实际：{value}");
    &value["data"]
}

#[test]
fn session_call_returns_json_contract() {
    let (device, _writes) = FakeDevice::new();
    let handle = open_session(Box::new(device), json!({ "type": "fake" }));

    let hello = call_json(handle, "hello", &Value::Null);
    assert_eq!(data_of(&hello)["sn"], "00000/DEMO0000000001");
    assert_eq!(data_of(&hello)["deviceModel"], "WPB0525S");

    let battery = call_json(handle, "battery", &Value::Null);
    assert_eq!(data_of(&battery)["batteryLevel"], 100);
    assert_eq!(data_of(&battery)["batteryVoltage"], 4472);

    let cells = call_json(handle, "cells", &json!({ "start": 1, "end": 1 }));
    assert_eq!(data_of(&cells)["cells"][0]["voltage"], 4472);

    let cell_id = call_json(handle, "cellId", &json!({ "index": 1 }));
    assert_eq!(data_of(&cell_id)["batteryId"], "ATLNCDG9G-4HJQTEST0");

    let temp_model = call_json(handle, "tempModel", &Value::Null);
    assert_eq!(data_of(&temp_model)["batteryModel"], "BJN500");

    let snapshot = call_json(handle, "readAll", &json!({ "history": false, "tempModel": "always", "delayMs": 0 }));
    let snapshot = data_of(&snapshot);
    assert_eq!(snapshot["device"]["sn"], "00000/DEMO0000000001");
    assert_eq!(snapshot["battery"]["batteryLevel"], 100);
    assert_eq!(snapshot["tempModel"]["batteryModel"], "BJN500");
    assert!(snapshot["raw"]["0x11"].as_str().unwrap().starts_with("A511"));

    let models = call_json(handle, "models", &Value::Null);
    assert!(data_of(&models).as_array().unwrap().iter().any(|m| m["model"] == "WPB0525S"));

    let status = call_json(handle, "status", &Value::Null);
    assert_eq!(data_of(&status)["connected"], true);

    assert_eq!(close_session_json(handle, false)["ok"], true);
    // 关闭后句柄失效
    assert_eq!(call_json(handle, "hello", &Value::Null)["ok"], false);
}

#[test]
fn unknown_method_and_bad_handle_report_errors() {
    let (device, _writes) = FakeDevice::new();
    let handle = open_session(Box::new(device), json!({ "type": "fake" }));

    let unknown = call_json(handle, "nope", &Value::Null);
    assert_eq!(unknown["ok"], false);
    assert!(unknown["error"].as_str().unwrap().contains("未知方法"));

    assert_eq!(call_json(9999, "hello", &Value::Null)["ok"], false);
    assert_eq!(drain_events_json(9999, 10)["ok"], false);
    assert_eq!(close_session_json(9999, false)["ok"], false);
    close_session_json(handle, false);
}

#[test]
fn events_queue_collects_frames_and_logs() {
    let (device, _writes) = FakeDevice::new();
    let handle = open_session(Box::new(device), json!({ "type": "fake" }));

    call_json(handle, "hello", &Value::Null);
    call_json(handle, "battery", &Value::Null);

    let drained = drain_events_json(handle, 100);
    let events = data_of(&drained)["events"].as_array().unwrap().clone();
    assert!(events.iter().any(|e| e["type"] == "frame" && e["event"]["direction"] == "tx"));
    assert!(events.iter().any(|e| e["type"] == "frame" && e["event"]["direction"] == "rx"));
    assert!(events.iter().any(|e| e["type"] == "log" && e["message"].as_str().unwrap().contains("握手成功")));

    // 取走后队列为空
    let empty = drain_events_json(handle, 100);
    assert_eq!(data_of(&empty)["events"].as_array().unwrap().len(), 0);
    close_session_json(handle, false);
}

#[test]
fn send_raw_and_custom_request() {
    let (device, writes) = FakeDevice::new();
    let handle = open_session(Box::new(device), json!({ "type": "fake" }));

    let sent = call_json(handle, "sendRaw", &json!({ "hex": "A5 0A 01 01 24" }));
    assert_eq!(data_of(&sent)["sent"], true);
    assert_eq!(writes.lock().unwrap().last().unwrap().len(), 32);

    // 自定义请求：期望 0x11 响应
    let response = call_json(
        handle,
        "request",
        &json!({ "cmd": "0x01", "payloadHex": "", "timeoutMs": 300, "retries": 1, "expectHex": "11" }),
    );
    assert_eq!(data_of(&response)["cmd"], "0x11");
    assert_eq!(data_of(&response)["crcOk"], true);
    close_session_json(handle, false);
}
