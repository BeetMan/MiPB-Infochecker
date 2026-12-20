//! 推送式传输测试：模拟「宿主」从出站队列取帧、回灌输入报告，
//! 验证 Android / iOS 桥接路径上的完整会话流程（不依赖真实硬件）。

use mipb_core::constants::{cmd, response_for, HELLO_TIME_OFFSET_SEC};
use mipb_core::frame::{build_command, build_hello, from_hex, parse_frames, to_hex};
use mipb_ffi::{
    call_json, close_session_json, drain_events_json, fail_transport_json, feed_report_json, open_push_json,
    take_outbound_json,
};
use serde_json::{json, Value};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

fn payload_for(command: u8) -> Option<Vec<u8>> {
    Some(match command {
        cmd::HELLO => from_hex("0A 00 30 30 30 30 30 2F 44 45 4D 4F 30 30 30 30 30 30 30 30 30 31 00 00 00 00 01").unwrap(),
        cmd::GET_BATTERY_INFO => from_hex("00 01 00 00 64 00 00 00 00 00 00 11 64 18 78 11 09 01").unwrap(),
        cmd::GET_CELL_STATUS => from_hex("00 18 78 11 08 01").unwrap(),
        cmd::GET_BATTERY_ID => from_hex("00 01 41 54 4C 4E 43 44 47 39 47 2D 34 48 4A 51 54 45 53 54 30").unwrap(),
        _ => return None,
    })
}

fn data_of(value: &Value) -> &Value {
    assert_eq!(value["ok"], true, "期望成功，实际：{value}");
    &value["data"]
}

/// 模拟宿主：不断取走出站帧并回灌对应的响应报告
fn spawn_host(handle: i64, stop: Arc<AtomicBool>) -> thread::JoinHandle<()> {
    thread::spawn(move || {
        while !stop.load(Ordering::SeqCst) {
            let out = take_outbound_json(handle, 16);
            if out["ok"] != true {
                break;
            }
            for hex in data_of(&out)["frames"].as_array().unwrap() {
                let frame = from_hex(hex.as_str().unwrap()).unwrap();
                let (frames, _) = parse_frames(&frame);
                let Some(request) = frames.first() else { continue };
                let Some(payload) = payload_for(request.cmd) else { continue };
                let resp_cmd = *response_for(request.cmd).first().unwrap_or(&request.cmd);
                let mut report = build_command(resp_cmd, &payload);
                report.resize(64, 0);
                feed_report_json(handle, &to_hex(&report));
            }
            thread::sleep(Duration::from_millis(2));
        }
    })
}

#[test]
fn push_session_round_trip() {
    let opened = open_push_json(Some("XiaomiPowerBank"), Some(0x2717), Some(0x5116));
    let handle = data_of(&opened)["handle"].as_i64().unwrap();
    assert_eq!(data_of(&opened)["device"]["productName"], "XiaomiPowerBank");

    let stop = Arc::new(AtomicBool::new(false));
    let host = spawn_host(handle, stop.clone());

    let hello = call_json(handle, "hello", &Value::Null);
    assert_eq!(data_of(&hello)["sn"], "00000/DEMO0000000001");
    assert_eq!(data_of(&hello)["deviceModel"], "WPB0525S");

    let battery = call_json(handle, "battery", &Value::Null);
    assert_eq!(data_of(&battery)["batteryLevel"], 100);
    assert_eq!(data_of(&battery)["batteryVoltage"], 4472);

    let snapshot = call_json(handle, "readAll", &json!({ "history": false, "tempModel": "never", "delayMs": 0 }));
    let snapshot = data_of(&snapshot);
    assert_eq!(snapshot["device"]["sn"], "00000/DEMO0000000001");
    assert_eq!(snapshot["cells"]["cells"][0]["voltage"], 4472);
    assert_eq!(snapshot["cellIds"][0]["batteryId"], "ATLNCDG9G-4HJQTEST0");
    assert_eq!(snapshot["transport"]["productName"], "XiaomiPowerBank");
    assert_eq!(snapshot["transport"]["vendorId"], 0x2717);

    // 事件队列里应有收发报文
    let events = data_of(&drain_events_json(handle, 200))["events"].as_array().unwrap().clone();
    assert!(events.iter().any(|e| e["type"] == "frame" && e["event"]["direction"] == "tx"));
    assert!(events.iter().any(|e| e["type"] == "frame" && e["event"]["direction"] == "rx"));

    stop.store(true, Ordering::SeqCst);
    host.join().unwrap();
    assert_eq!(close_session_json(handle, false)["ok"], true);
}

#[test]
fn push_session_reports_host_failure_as_disconnect() {
    let opened = open_push_json(None, None, None);
    let handle = data_of(&opened)["handle"].as_i64().unwrap();

    // 宿主侧出错后，正在等待的请求应立刻失败，并产生断开事件
    let failing = thread::spawn(move || {
        thread::sleep(Duration::from_millis(80));
        fail_transport_json(handle, "USB 设备已拔出");
    });
    let result = call_json(handle, "battery", &json!({ "timeoutMs": 3000, "retries": 1 }));
    failing.join().unwrap();

    assert_eq!(result["ok"], false);
    let events = data_of(&drain_events_json(handle, 200))["events"].as_array().unwrap().clone();
    assert!(
        events.iter().any(|e| e["type"] == "disconnect"),
        "应产生断开事件，实际：{events:?}"
    );
    let status = call_json(handle, "status", &Value::Null);
    assert_eq!(data_of(&status)["connected"], false);

    close_session_json(handle, false);
}

#[test]
fn push_helpers_reject_non_push_sessions() {
    // 不存在的句柄
    assert_eq!(feed_report_json(4242, "A5 11 00 00")["ok"], false);
    assert_eq!(take_outbound_json(4242, 4)["ok"], false);
    assert_eq!(fail_transport_json(4242, "x")["ok"], false);

    // 非法十六进制
    let opened = open_push_json(None, None, None);
    let handle = data_of(&opened)["handle"].as_i64().unwrap();
    assert_eq!(feed_report_json(handle, "ZZ")["ok"], false);
    assert_eq!(feed_report_json(handle, "")["ok"], false);
    close_session_json(handle, false);
}

fn take_all(handle: i64) -> Vec<Vec<u8>> {
    let mut frames = Vec::new();
    loop {
        let out = take_outbound_json(handle, 16);
        let batch = data_of(&out)["frames"].as_array().unwrap().clone();
        if batch.is_empty() {
            break;
        }
        for hex in batch {
            frames.push(from_hex(hex.as_str().unwrap()).unwrap());
        }
    }
    frames
}

fn disconnect_frames(frames: &[Vec<u8>]) -> usize {
    frames
        .iter()
        .filter(|frame| frame.len() >= 2 && frame[1] == cmd::DISCONNECT)
        .count()
}

#[test]
fn push_close_semantics_and_console_preview() {
    let opened = open_push_json(Some("XiaomiPowerBank"), Some(0x2717), Some(0x5116));
    let handle = data_of(&opened)["handle"].as_i64().unwrap();

    // 预览只构造帧，不写出站队列
    let preview = call_json(handle, "buildFrame", &json!({ "cmd": "0x01", "payloadHex": "" }));
    assert_eq!(data_of(&preview)["preview"], true);
    assert_eq!(take_outbound_json(handle, 8)["data"]["frames"].as_array().unwrap().len(), 0);

    let now = 1_700_000_000u64;
    let hello_preview = call_json(handle, "buildFrame", &json!({ "cmd": "0x00", "now": now }));
    let expected_hello = to_hex(&build_hello(now, HELLO_TIME_OFFSET_SEC));
    assert_eq!(data_of(&hello_preview)["paddedHex"], expected_hello);
    assert_eq!(data_of(&hello_preview)["hex"], expected_hello);
    assert_eq!(take_outbound_json(handle, 8)["data"]["frames"].as_array().unwrap().len(), 0);

    let payload28 = "11".repeat(28);
    let ok28 = call_json(handle, "buildFrame", &json!({ "cmd": "0x01", "payloadHex": payload28 }));
    assert_eq!(ok28["ok"], true, "{ok28}");
    let payload29 = "11".repeat(29);
    let bad29 = call_json(handle, "buildFrame", &json!({ "cmd": "0x01", "payloadHex": payload29 }));
    assert_eq!(bad29["ok"], false);
    assert!(bad29["error"].as_str().unwrap().contains("28"));

    let raw32 = format!("A5{}", "00".repeat(31));
    let send32 = call_json(handle, "sendRaw", &json!({ "hex": raw32 }));
    assert_eq!(send32["ok"], true, "{send32}");
    let _ = take_all(handle);
    let raw33 = format!("A5{}", "00".repeat(32));
    let send33 = call_json(handle, "sendRaw", &json!({ "hex": raw33 }));
    assert_eq!(send33["ok"], false);
    assert_eq!(take_outbound_json(handle, 8)["data"]["frames"].as_array().unwrap().len(), 0);

    // 普通关闭不发送 0x05
    let ordinary = open_push_json(None, None, None);
    let ordinary_handle = data_of(&ordinary)["handle"].as_i64().unwrap();
    let recorded = std::sync::Arc::new(std::sync::Mutex::new(Vec::<Vec<u8>>::new()));
    let recorded_host = recorded.clone();
    let stop = Arc::new(AtomicBool::new(false));
    let stop_host = stop.clone();
    let host = thread::spawn(move || {
        while !stop_host.load(Ordering::SeqCst) {
            let out = take_outbound_json(ordinary_handle, 16);
            if out["ok"] != true {
                break;
            }
            for hex in data_of(&out)["frames"].as_array().unwrap() {
                recorded_host.lock().unwrap().push(from_hex(hex.as_str().unwrap()).unwrap());
            }
            thread::sleep(Duration::from_millis(2));
        }
    });
    assert_eq!(call_json(ordinary_handle, "sendCommand", &json!({ "cmd": "0x0A", "payloadHex": "01" }))["ok"], true);
    thread::sleep(Duration::from_millis(20));
    stop.store(true, Ordering::SeqCst);
    host.join().unwrap();
    recorded.lock().unwrap().extend(take_all(ordinary_handle));
    assert_eq!(disconnect_frames(&recorded.lock().unwrap()), 0);
    assert_eq!(close_session_json(ordinary_handle, false)["ok"], true);

    // 推送式直接 close(true) 报错并保留句柄，随后仍可按两步关闭
    let exiting = open_push_json(None, None, None);
    let exit_handle = data_of(&exiting)["handle"].as_i64().unwrap();
    let refused = close_session_json(exit_handle, true);
    assert_eq!(refused["ok"], false);
    assert_eq!(refused["recoverable"], true);
    assert_eq!(call_json(exit_handle, "status", &Value::Null)["ok"], true);

    assert_eq!(call_json(exit_handle, "keepalive", &json!({ "start": false }))["ok"], true);
    let queued = call_json(exit_handle, "sendCommand", &json!({ "cmd": "0x05" }));
    assert_eq!(queued["ok"], true, "{queued}");
    assert_eq!(data_of(&queued)["queued"], true);
    let outbound = take_all(exit_handle);
    assert_eq!(disconnect_frames(&outbound), 1, "主动退出应恰好写出一次 0x05，实际：{outbound:?}");
    assert_eq!(close_session_json(exit_handle, false)["ok"], true);

    close_session_json(handle, false);
}
