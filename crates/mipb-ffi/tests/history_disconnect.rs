//! 推送式会话在历史分页间隔期间拔出设备：必须作为断连取消错误上报，不能再发第二批。
//! 使用真实的 `PushTransport` + FFI 会话入口，覆盖读线程确认断连后的终态行为。

use mipb_core::constants::{cmd, response_for};
use mipb_core::frame::{build_command, from_hex, parse_frames, to_hex};
use mipb_ffi::{call_json, close_session_json, fail_transport_json, feed_report_json, open_push_json, take_outbound_json};
use serde_json::{json, Value};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

fn data_of(value: &Value) -> &Value {
    assert_eq!(value["ok"], true, "期望成功，实际：{value}");
    &value["data"]
}

fn first_history_hash(payload: &[u8]) -> u16 {
    u16::from_le_bytes([payload[0], payload[1]])
}

fn seven_records_payload() -> Vec<u8> {
    let mut payload = vec![0u8];
    for i in 1..=7u32 {
        let ts = 1_800_000_000 + i;
        payload.extend_from_slice(&ts.to_le_bytes());
        payload.push(2); // 电芯
        payload.push(0x01); // 过压类异常
        payload.extend_from_slice(&4500u16.to_le_bytes());
    }
    payload
}

#[test]
fn history_unplugged_between_batches_aborts_and_skips_second_batch() {
    let opened = open_push_json(None, None, None);
    let handle = data_of(&opened)["handle"].as_i64().unwrap();
    let late_history_requests = Arc::new(AtomicUsize::new(0));
    let late = late_history_requests.clone();

    let host = thread::spawn(move || {
        let deadline = Instant::now() + Duration::from_secs(5);
        while Instant::now() < deadline {
            let out = take_outbound_json(handle, 16);
            if out["ok"] != true {
                break;
            }
            let mut unplugged = false;
            for hex in data_of(&out)["frames"].as_array().unwrap() {
                let frame = from_hex(hex.as_str().unwrap()).unwrap();
                let (frames, _) = parse_frames(&frame);
                let Some(request) = frames.first() else { continue };
                if request.cmd != cmd::GET_HISTORY {
                    continue;
                }
                if first_history_hash(&request.payload) == 1 {
                    // 第一批成功返回 7 条
                    let resp_cmd = *response_for(cmd::GET_HISTORY).first().unwrap();
                    let mut report = build_command(resp_cmd, &seven_records_payload());
                    report.resize(64, 0);
                    feed_report_json(handle, &to_hex(&report));
                    // 在客户端 200ms 分页间隔内模拟拔出设备
                    thread::sleep(Duration::from_millis(30));
                    fail_transport_json(handle, "USB 设备已拔出");
                    unplugged = true;
                } else {
                    late.fetch_add(1, Ordering::SeqCst);
                }
            }
            if unplugged {
                // 再观察一段超过分页间隔与重试退避的时间，确认没有第二批出站帧。
                let until = Instant::now() + Duration::from_millis(450);
                while Instant::now() < until {
                    let out = take_outbound_json(handle, 16);
                    if out["ok"] == true {
                        for hex in data_of(&out)["frames"].as_array().unwrap() {
                            let frame = from_hex(hex.as_str().unwrap()).unwrap();
                            let (frames, _) = parse_frames(&frame);
                            if frames.first().is_some_and(|request| request.cmd == cmd::GET_HISTORY) {
                                late.fetch_add(1, Ordering::SeqCst);
                            }
                        }
                    }
                    thread::sleep(Duration::from_millis(5));
                }
                break;
            }
            thread::sleep(Duration::from_millis(2));
        }
    });

    let result = call_json(handle, "history", &json!({ "total": 8, "batchSize": 7 }));
    host.join().unwrap();

    assert_eq!(result["ok"], false, "分页间隔拔出不能当普通部分成功返回：{result}");
    assert_eq!(result["aborted"], true, "必须保留取消 / 断连语义：{result}");
    assert!(
        result["error"].as_str().unwrap_or("").contains("设备已断开"),
        "错误应说明设备已断开：{result}"
    );
    assert_eq!(
        late_history_requests.load(Ordering::SeqCst),
        0,
        "分页间隔拔出后不得再发出第二批请求"
    );

    let status = call_json(handle, "status", &Value::Null);
    assert_eq!(data_of(&status)["connected"], false);
    close_session_json(handle, false);
}
