//! mipb-ffi：把协议核心封装成 C ABI，供 Flutter（Dart `ffi`）调用。
//!
//! 设计约定：
//! - 所有接口都返回 **JSON 字符串**（UTF-8），Dart 侧统一解析，接口演进成本低；
//!   字符串由 `mipb_free_string` 释放。
//! - 成功：`{"ok":true,"data":...}`；失败：`{"ok":false,"error":"...","aborted":bool}`。
//! - 连接句柄是进程级全局的（`i64`），可以在后台 Isolate 里调用，避免阻塞 UI。
//! - 收发报文、日志、断开事件进入会话事件队列，由 `mipb_drain_events` 批量取走。
//!
//! 传输层有两种：桌面端用 hidapi 直连（`mipb_open`），
//! 移动端由宿主提供读写回调（`mipb_open_external`）。

mod external;
#[cfg(feature = "hid")]
mod hid;
mod push;

pub use external::{ExternalCloseFn, ExternalReadFn, ExternalTransport, ExternalWriteFn};
pub use push::PushTransport;

use mipb_core::client::{Client, ClientOptions, FrameEvent, ReadAllOptions, RequestOptions, TempModelMode, Transport};
use mipb_core::constants::HISTORY_BATCH_SIZE;
use mipb_core::error::Error;
use mipb_core::constants::{cmd, HELLO_TIME_OFFSET_SEC};
use mipb_core::frame::{build_command, build_request_frame, check_command_payload, check_output_report, from_hex, now_secs, to_hex};
use mipb_core::json::{public_models_json, snapshot_to_json};
use serde_json::{json, Value};
use std::collections::{HashMap, VecDeque};
use std::ffi::{CStr, CString};
use std::os::raw::{c_char, c_void};
use std::sync::atomic::{AtomicI64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

/// 事件队列上限（超出丢弃最旧事件）
const MAX_EVENTS: usize = 2000;

struct Session {
    client: Client,
    events: Arc<Mutex<VecDeque<Value>>>,
    disconnected: Arc<Mutex<Option<String>>>,
    info: Value,
    /// 推送式传输（Android / iOS 桥接），桌面端 hidapi 会话为 None
    push: Option<PushTransport>,
}

static SESSIONS: OnceLock<Mutex<HashMap<i64, Arc<Session>>>> = OnceLock::new();
static NEXT_HANDLE: AtomicI64 = AtomicI64::new(1);

fn sessions() -> &'static Mutex<HashMap<i64, Arc<Session>>> {
    SESSIONS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn now_millis() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

fn push_event(queue: &Arc<Mutex<VecDeque<Value>>>, event: Value) {
    let mut queue = queue.lock().unwrap();
    queue.push_back(event);
    while queue.len() > MAX_EVENTS {
        queue.pop_front();
    }
}

fn to_value<T: serde::Serialize>(value: T) -> Result<Value, Error> {
    serde_json::to_value(value).map_err(|e| Error::other(format!("序列化失败：{e}")))
}

fn arg_u8(args: &Value, key: &str, default: u8) -> u8 {
    match args.get(key) {
        Some(Value::Number(n)) => n.as_u64().unwrap_or(default as u64).min(255) as u8,
        Some(Value::String(s)) => {
            let trimmed = s.trim().trim_start_matches("0x").trim_start_matches("0X");
            u8::from_str_radix(trimmed, 16).unwrap_or(default)
        }
        _ => default,
    }
}

/// 创建会话并返回句柄（Rust 侧 API，C ABI 与测试共用）
pub fn open_session(transport: Box<dyn Transport>, info: Value) -> i64 {
    open_session_with(transport, None, info)
}

/// 创建会话；`push` 不为空时同时登记推送式传输（宿主喂数据 / 取帧）
pub fn open_session_with(transport: Box<dyn Transport>, push: Option<PushTransport>, info: Value) -> i64 {
    let events: Arc<Mutex<VecDeque<Value>>> = Arc::new(Mutex::new(VecDeque::new()));
    let disconnected: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));

    let frame_events = events.clone();
    let log_events = events.clone();
    let disconnect_events = events.clone();
    let disconnect_flag = disconnected.clone();

    let options = ClientOptions {
        on_frame: Some(Arc::new(move |event: &FrameEvent| {
            push_event(&frame_events, json!({ "type": "frame", "event": event.to_json() }));
        })),
        log: Some(Arc::new(move |message: &str| {
            push_event(&log_events, json!({ "type": "log", "message": message, "at": now_millis() }));
        })),
        on_disconnect: Some(Arc::new(move |message: &str| {
            *disconnect_flag.lock().unwrap() = Some(message.to_string());
            push_event(&disconnect_events, json!({ "type": "disconnect", "message": message, "at": now_millis() }));
        })),
        ..Default::default()
    };

    let client = Client::new(transport, options);
    let handle = NEXT_HANDLE.fetch_add(1, Ordering::SeqCst);
    sessions()
        .lock()
        .unwrap()
        .insert(handle, Arc::new(Session { client, events, disconnected, info, push }));
    handle
}

fn session_of(handle: i64) -> Option<Arc<Session>> {
    sessions().lock().unwrap().get(&handle).cloned()
}

fn invalid_handle() -> Value {
    json!({ "ok": false, "error": "连接句柄无效或已关闭" })
}

fn dispatch(session: &Session, method: &str, args: &Value) -> Result<Value, Error> {
    let client = &session.client;
    match method {
        "hello" => to_value(client.hello()?),
        "battery" => to_value(client.get_battery_info()?),
        "cells" => {
            let start = arg_u8(args, "start", 1);
            let end = arg_u8(args, "end", 255);
            to_value(client.get_cell_status(start, end)?)
        }
        "cellId" => {
            let index = arg_u8(args, "index", 1);
            to_value(client.get_battery_id(index)?)
        }
        "tempModel" => to_value(client.get_cell_temp_model()?),
        "history" => {
            let total = args.get("total").and_then(|v| v.as_u64()).unwrap_or(0) as u32;
            let batch = args.get("batchSize").and_then(|v| v.as_u64()).unwrap_or(HISTORY_BATCH_SIZE as u64) as u32;
            to_value(client.get_history(total, batch)?)
        }
        "readAll" => {
            let history = args.get("history").and_then(|v| v.as_bool()).unwrap_or(true);
            let temp_model = match args.get("tempModel").and_then(|v| v.as_str()) {
                Some("always") => TempModelMode::Always,
                Some("never") => TempModelMode::Never,
                _ => TempModelMode::Auto,
            };
            let delay_ms = args.get("delayMs").and_then(|v| v.as_u64()).unwrap_or(30);
            let snapshot = client.read_all(ReadAllOptions { history, temp_model, delay_ms })?;
            Ok(snapshot_to_json(&snapshot))
        }
        "sendRaw" => {
            let hex = args.get("hex").and_then(|v| v.as_str()).unwrap_or("");
            let frame = from_hex(hex)?;
            check_output_report(&frame)?;
            client.send_raw_hex(hex)?;
            Ok(json!({ "sent": true }))
        }
        "buildFrame" => {
            let command = arg_u8(args, "cmd", 0);
            let payload = match args.get("payloadHex").and_then(|v| v.as_str()) {
                Some(hex) if !hex.trim().is_empty() => from_hex(hex)?,
                _ => Vec::new(),
            };
            let now = args.get("now").and_then(|v| v.as_u64()).unwrap_or_else(now_secs);
            let padded = build_request_frame(command, &payload, now, HELLO_TIME_OFFSET_SEC)?;
            let raw = if command == cmd::HELLO {
                padded.clone()
            } else {
                build_command(command, &payload)
            };
            Ok(json!({
                "preview": true,
                "cmd": format!("0x{command:02X}"),
                "hex": to_hex(&raw),
                "paddedHex": to_hex(&padded),
            }))
        }
        "sendCommand" => {
            // 只发送不等待响应（心跳、断开命令等）
            let command = arg_u8(args, "cmd", 0);
            let payload = match args.get("payloadHex").and_then(|v| v.as_str()) {
                Some(hex) if !hex.trim().is_empty() => from_hex(hex)?,
                _ => Vec::new(),
            };
            check_command_payload(&payload)?;
            let now = args.get("now").and_then(|v| v.as_u64()).unwrap_or_else(now_secs);
            let frame = build_request_frame(command, &payload, now, HELLO_TIME_OFFSET_SEC)?;
            client.send_raw(&frame)?;
            Ok(json!({ "sent": true, "queued": session.push.is_some(), "hex": to_hex(&frame) }))
        }
        "request" => {
            let command = arg_u8(args, "cmd", 0);
            let payload = match args.get("payloadHex").and_then(|v| v.as_str()) {
                Some(hex) if !hex.trim().is_empty() => from_hex(hex)?,
                _ => Vec::new(),
            };
            let mut options = RequestOptions::default();
            if let Some(timeout) = args.get("timeoutMs").and_then(|v| v.as_u64()) {
                options.timeout_ms = Some(timeout);
            }
            if let Some(retries) = args.get("retries").and_then(|v| v.as_u64()) {
                options.retries = Some(retries as u32);
            }
            if let Some(expect) = args.get("expectHex").and_then(|v| v.as_str()) {
                options.expect = Some(from_hex(expect)?);
            }
            let frame = client.request(command, &payload, options)?;
            Ok(json!({
                "cmd": format!("0x{:02X}", frame.cmd),
                "crcOk": frame.crc_ok,
                "payloadHex": to_hex(&frame.payload),
                "rawHex": to_hex(&frame.raw),
            }))
        }
        "keepalive" => {
            let start = args.get("start").and_then(|v| v.as_bool()).unwrap_or(true);
            if start {
                match args.get("intervalMs").and_then(|v| v.as_u64()) {
                    Some(interval) => client.start_keepalive_every(interval),
                    None => client.start_keepalive(),
                }
            } else {
                client.stop_keepalive();
            }
            Ok(json!({ "running": start }))
        }
        "abort" => {
            let reason = args.get("reason").and_then(|v| v.as_str()).unwrap_or("用户取消");
            client.abort_all(reason);
            Ok(json!({ "aborted": true }))
        }
        "status" => {
            let reason = session.disconnected.lock().unwrap().clone();
            Ok(json!({
                "connected": reason.is_none(),
                "disconnectReason": reason,
                "info": session.info,
            }))
        }
        "models" => Ok(public_models_json()),
        other => Err(Error::other(format!("未知方法：{other}"))),
    }
}

/// 调用会话方法，返回 `{"ok":true,"data":...}` 或 `{"ok":false,"error":...}`
pub fn call_json(handle: i64, method: &str, args: &Value) -> Value {
    let Some(session) = session_of(handle) else { return invalid_handle() };
    match dispatch(&session, method, args) {
        Ok(data) => json!({ "ok": true, "data": data }),
        Err(error) => json!({ "ok": false, "error": error.to_string(), "aborted": error.is_aborted() }),
    }
}

/// 取走会话事件（收发报文 / 日志 / 断开），最多 `max` 条
pub fn drain_events_json(handle: i64, max: usize) -> Value {
    let Some(session) = session_of(handle) else { return invalid_handle() };
    let mut queue = session.events.lock().unwrap();
    let mut events = Vec::new();
    while events.len() < max {
        match queue.pop_front() {
            Some(event) => events.push(event),
            None => break,
        }
    }
    json!({ "ok": true, "data": { "events": events, "remaining": queue.len() } })
}

/// 关闭会话；`send_disconnect` 为 true 时先通知设备退出数据传输模式。
///
/// 推送式会话不能直接 `close(true)`：句柄一旦移除，宿主就取不走断开帧。
/// 调用方应先停止保活、发送 0x05、等宿主写完，再 `close(false)`。
pub fn close_session_json(handle: i64, send_disconnect: bool) -> Value {
    let Some(session) = session_of(handle) else { return invalid_handle() };
    if send_disconnect && session.push.is_some() {
        return json!({
            "ok": false,
            "error": "推送式会话不能直接 close(true)：请先停止保活并发送 0x05，等待宿主写完后再 close(false)",
            "recoverable": true,
        });
    }
    let Some(session) = sessions().lock().unwrap().remove(&handle) else { return invalid_handle() };
    if send_disconnect {
        session.client.disconnect();
    }
    session.client.dispose();
    json!({ "ok": true, "data": { "closed": true } })
}

/// 列出可能是小米充电宝的 HID 设备（仅 hid 特性可用）
pub fn list_devices_json() -> Value {
    #[cfg(feature = "hid")]
    {
        match hid::list_power_bank_devices() {
            Ok(devices) => json!({ "ok": true, "data": { "devices": devices } }),
            Err(error) => json!({ "ok": false, "error": error.to_string() }),
        }
    }
    #[cfg(not(feature = "hid"))]
    {
        json!({ "ok": false, "error": "当前构建未包含 hidapi（桌面端专用），请改用外部传输" })
    }
}

/// 打开 HID 设备；`path` 为空时自动选择第一个候选设备（仅 hid 特性可用）
pub fn open_hid_json(path: Option<&str>) -> Value {
    #[cfg(feature = "hid")]
    {
        let devices = match hid::list_power_bank_devices() {
            Ok(devices) => devices,
            Err(error) => return json!({ "ok": false, "error": error.to_string() }),
        };
        if devices.is_empty() {
            return json!({
                "ok": false,
                "error": "未找到小米充电宝：请确认充电宝已进入数据传输模式，并使用数据线连接电脑"
            });
        }
        let entry = match path {
            Some(path) => match devices.iter().find(|d| d.path == path) {
                Some(entry) => entry.clone(),
                None => return json!({ "ok": false, "error": format!("未找到指定设备：{path}") }),
            },
            None => devices[0].clone(),
        };
        match hid::HidTransport::open(&entry.path) {
            Ok(transport) => {
                let info = json!({
                    "path": entry.path,
                    "productName": entry.product_name,
                    "vendorId": entry.vendor_id,
                    "productId": entry.product_id,
                    "usagePage": entry.usage_page,
                    "usage": entry.usage,
                });
                let handle = open_session(Box::new(transport), info.clone());
                json!({ "ok": true, "data": { "handle": handle, "device": info } })
            }
            Err(error) => json!({ "ok": false, "error": error.to_string() }),
        }
    }
    #[cfg(not(feature = "hid"))]
    {
        let _ = path;
        json!({ "ok": false, "error": "当前构建未包含 hidapi（桌面端专用），请改用外部传输" })
    }
}

// ---------------------------------------------------------------------------
// 推送式传输（Android UsbManager / iOS 桥接层）
// ---------------------------------------------------------------------------

/// 建立推送式会话：宿主负责实际读写，Rust 侧只维护收发队列
pub fn open_push_json(product_name: Option<&str>, vendor_id: Option<u16>, product_id: Option<u16>) -> Value {
    let transport = PushTransport::new(product_name.map(|name| name.to_string()), vendor_id, product_id);
    let info = json!({
        "type": "push",
        "productName": product_name,
        "vendorId": vendor_id,
        "productId": product_id,
    });
    let handle = open_session_with(Box::new(transport.clone()), Some(transport), info.clone());
    json!({ "ok": true, "data": { "handle": handle, "device": info } })
}

fn push_of(handle: i64) -> std::result::Result<PushTransport, Value> {
    let Some(session) = session_of(handle) else { return Err(invalid_handle()) };
    match session.push.clone() {
        Some(push) => Ok(push),
        None => Err(json!({ "ok": false, "error": "该会话不是推送式传输（请用 mipb_open_push 建立）" })),
    }
}

/// 宿主送入一个输入报告（十六进制字符串，可含 reportId）
pub fn feed_report_json(handle: i64, hex: &str) -> Value {
    let push = match push_of(handle) {
        Ok(push) => push,
        Err(error) => return error,
    };
    let bytes = match from_hex(hex) {
        Ok(bytes) => bytes,
        Err(error) => return json!({ "ok": false, "error": format!("输入报告不是合法十六进制：{error}") }),
    };
    if bytes.is_empty() {
        return json!({ "ok": false, "error": "输入报告为空" });
    }
    match push.feed(&bytes) {
        Ok(()) => json!({ "ok": true, "data": { "fed": bytes.len() } }),
        Err(error) => json!({ "ok": false, "error": error.to_string(), "aborted": error.is_aborted() }),
    }
}

/// 取走待发送的帧（十六进制，已补零到 32 字节）
pub fn take_outbound_json(handle: i64, max: usize) -> Value {
    let push = match push_of(handle) {
        Ok(push) => push,
        Err(error) => return error,
    };
    let frames: Vec<String> = push.take_outbound(max).iter().map(|frame| to_hex(frame)).collect();
    json!({ "ok": true, "data": { "frames": frames, "remaining": push.outbound_len() } })
}

/// 宿主侧出错（设备拔出 / 端点读写失败）：让读线程立刻失败并触发断开事件
pub fn fail_transport_json(handle: i64, message: &str) -> Value {
    let push = match push_of(handle) {
        Ok(push) => push,
        Err(error) => return error,
    };
    push.fail(message);
    json!({ "ok": true, "data": { "failed": true } })
}

// ---------------------------------------------------------------------------
// C ABI
// ---------------------------------------------------------------------------

fn to_c_string(value: Value) -> *mut c_char {
    let text = value.to_string();
    CString::new(text)
        .unwrap_or_else(|_| CString::new("{\"ok\":false,\"error\":\"内部错误：结果包含 NUL 字符\"}").unwrap())
        .into_raw()
}

unsafe fn opt_c_str(ptr: *const c_char) -> Option<String> {
    if ptr.is_null() {
        return None;
    }
    let text = CStr::from_ptr(ptr).to_string_lossy().to_string();
    if text.trim().is_empty() {
        None
    } else {
        Some(text)
    }
}

unsafe fn parse_args(ptr: *const c_char) -> Value {
    match opt_c_str(ptr) {
        Some(text) => serde_json::from_str(&text).unwrap_or(Value::Null),
        None => Value::Null,
    }
}

/// 释放由本库返回的字符串
#[no_mangle]
pub extern "C" fn mipb_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(unsafe { CString::from_raw(ptr) });
    }
}

/// 库版本与构建特性
#[no_mangle]
pub extern "C" fn mipb_version() -> *mut c_char {
    to_c_string(json!({
        "ok": true,
        "data": { "version": env!("CARGO_PKG_VERSION"), "hid": cfg!(feature = "hid") }
    }))
}

/// 列出候选设备
#[no_mangle]
pub extern "C" fn mipb_list_devices() -> *mut c_char {
    to_c_string(list_devices_json())
}

/// 打开 HID 设备（path 传 NULL 表示自动选择）
#[no_mangle]
pub extern "C" fn mipb_open(path: *const c_char) -> *mut c_char {
    let path = unsafe { opt_c_str(path) };
    to_c_string(open_hid_json(path.as_deref()))
}

/// 使用宿主提供的读写回调建立连接（Android / iOS 桥接层）
#[no_mangle]
pub extern "C" fn mipb_open_external(
    write: ExternalWriteFn,
    read: ExternalReadFn,
    close: ExternalCloseFn,
    ctx: *mut c_void,
) -> *mut c_char {
    let transport = ExternalTransport::new(write, read, close, ctx);
    let handle = open_session(Box::new(transport), json!({ "type": "external" }));
    to_c_string(json!({ "ok": true, "data": { "handle": handle } }))
}

/// 建立推送式连接（推荐移动端使用）：宿主喂入输入报告、取走待发送帧
#[no_mangle]
pub extern "C" fn mipb_open_push(product_name: *const c_char, vendor_id: u32, product_id: u32) -> *mut c_char {
    let product_name = unsafe { opt_c_str(product_name) };
    to_c_string(open_push_json(
        product_name.as_deref(),
        u16::try_from(vendor_id).ok(),
        u16::try_from(product_id).ok(),
    ))
}

/// 宿主送入一个输入报告（十六进制字符串）
#[no_mangle]
pub extern "C" fn mipb_feed_report(handle: i64, hex: *const c_char) -> *mut c_char {
    let hex = unsafe { opt_c_str(hex) };
    to_c_string(match hex {
        Some(hex) => feed_report_json(handle, &hex),
        None => json!({ "ok": false, "error": "缺少输入报告内容" }),
    })
}

/// 取走待发送的帧（十六进制）
#[no_mangle]
pub extern "C" fn mipb_take_outbound(handle: i64, max: u32) -> *mut c_char {
    to_c_string(take_outbound_json(handle, max as usize))
}

/// 宿主侧出错（设备拔出 / 读写失败）
#[no_mangle]
pub extern "C" fn mipb_fail_transport(handle: i64, message: *const c_char) -> *mut c_char {
    let message = unsafe { opt_c_str(message) }.unwrap_or_else(|| "宿主传输失败".to_string());
    to_c_string(fail_transport_json(handle, &message))
}

/// 调用会话方法：`method` 见 dispatch，`args` 为 JSON 对象（可传 NULL）
#[no_mangle]
pub extern "C" fn mipb_call(handle: i64, method: *const c_char, args: *const c_char) -> *mut c_char {
    let method = match unsafe { opt_c_str(method) } {
        Some(method) => method,
        None => return to_c_string(json!({ "ok": false, "error": "缺少方法名" })),
    };
    let args = unsafe { parse_args(args) };
    to_c_string(call_json(handle, &method, &args))
}

/// 取走会话事件
#[no_mangle]
pub extern "C" fn mipb_drain_events(handle: i64, max: u32) -> *mut c_char {
    to_c_string(drain_events_json(handle, max as usize))
}

/// 关闭会话
#[no_mangle]
pub extern "C" fn mipb_close(handle: i64, send_disconnect: bool) -> *mut c_char {
    to_c_string(close_session_json(handle, send_disconnect))
}
