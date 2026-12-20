//! 与平台无关的客户端：请求/应答、超时重试、保活、历史分批与去重。
//!
//! 传输层通过 [`Transport`] 抽象：桌面用 hidapi、Android 用 JNI/UsbManager、测试用回环假设备。
//! 读取在独立线程里轮询（50ms 超时），写入与读取共用一把锁，延迟可接受且实现简单。

use crate::constants::{cmd, resp, timeouts, BACKOFF_BASE_MS, HISTORY_BATCH_SIZE, KEEPALIVE_INTERVAL_MS, RETRIES, TEMP_MODEL_MIN_MODEL_ID, WPB1007ZX_MODEL};
use crate::decoders::{
    decode_battery_id, decode_battery_info, decode_cell_status_from, decode_cell_temp_model, decode_hello, decode_history,
};
use crate::error::{Error, Result};
use crate::frame::{build_command, build_hello, build_request_frame, check_output_report, from_hex, now_secs, pad_report, parse_frames, strip_report_id, to_ascii, to_hex, unix_to_iso8601, ParsedFrame, DEFAULT_HELLO_OFFSET};
use crate::types::{BatteryInfo, CellIdInfo, CellStatus, CellTempModel, DeviceSnapshot, HelloInfo, HistoryRecord, HistoryResult, TransportInfo};
use serde::Serialize;
use std::collections::{BTreeMap, HashMap, VecDeque};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::mpsc::{self, RecvTimeoutError, Sender};
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

/// 与平台无关的 HID 传输层。
///
/// 方法全部取 `&self`：读线程与写线程会并发调用同一个句柄，
/// 具体实现的线程安全由实现方保证（hidapi 的同一设备句柄支持并发读写）。
pub trait Transport: Send + Sync {
    /// 发送一个输出报告（调用方保证已补零到 32 字节）
    fn write(&self, frame: &[u8]) -> Result<()>;
    /// 阻塞读取一个输入报告；返回 0 表示超时无数据
    fn read(&self, buf: &mut [u8], timeout_ms: i32) -> Result<usize>;
    fn close(&self);
    fn product_name(&self) -> Option<String> {
        None
    }
    fn vendor_id(&self) -> Option<u16> {
        None
    }
    fn product_id(&self) -> Option<u16> {
        None
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Direction {
    Tx,
    Rx,
}

/// 收发报文事件（调试台 / 录制用）
#[derive(Debug, Clone)]
pub struct FrameEvent {
    pub direction: Direction,
    /// 接收方向为解析后的帧；发送方向为 None
    pub frame: Option<ParsedFrame>,
    pub raw: Vec<u8>,
    pub hex: String,
    /// 毫秒时间戳
    pub at: u64,
}

impl FrameEvent {
    pub fn to_json(&self) -> serde_json::Value {
        serde_json::json!({
            "direction": self.direction,
            "cmd": self.frame.as_ref().map(|f| format!("0x{:02X}", f.cmd)),
            "crcOk": self.frame.as_ref().map(|f| f.crc_ok),
            "hex": self.hex,
            "ascii": self.frame.as_ref().map(|f| to_ascii(&f.payload)),
            "at": self.at,
        })
    }
}

type FrameCallback = Arc<dyn Fn(&FrameEvent) + Send + Sync>;
type LogCallback = Arc<dyn Fn(&str) + Send + Sync>;
type NowFn = Arc<dyn Fn() -> u64 + Send + Sync>;
type CrcPolicy = Arc<dyn Fn(u8, &str) -> bool + Send + Sync>;
type DisconnectCallback = Arc<dyn Fn(&str) + Send + Sync>;

#[derive(Clone, Default)]
pub struct ClientOptions {
    pub on_frame: Option<FrameCallback>,
    pub log: Option<LogCallback>,
    /// 当前时间（秒），便于测试注入
    pub now: Option<NowFn>,
    pub hello_offset_sec: Option<u32>,
    pub retries: Option<u32>,
    pub backoff_base_ms: Option<u64>,
    /// 统一覆盖所有请求的超时（测试与调试用）
    pub timeout_override_ms: Option<u64>,
    /// 是否容忍某响应帧 CRC 错误（默认仅 WPB1007ZX 的历史记录帧）
    pub tolerate_crc_error: Option<CrcPolicy>,
    /// 读线程因设备拔出/句柄错误而退出时回调（UI 可据此标记「已断开」）
    pub on_disconnect: Option<DisconnectCallback>,
}

#[derive(Debug, Clone, Default)]
pub struct RequestOptions {
    pub timeout_ms: Option<u64>,
    pub retries: Option<u32>,
    pub expect: Option<Vec<u8>>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TempModelMode {
    Auto,
    Always,
    Never,
}

#[derive(Debug, Clone, Copy)]
pub struct ReadAllOptions {
    pub history: bool,
    pub temp_model: TempModelMode,
    pub delay_ms: u64,
}

impl Default for ReadAllOptions {
    fn default() -> Self {
        Self { history: true, temp_model: TempModelMode::Auto, delay_ms: 30 }
    }
}

struct Pending {
    id: u64,
    tx: Sender<Result<ParsedFrame>>,
}

struct Shared {
    transport: Arc<dyn Transport>,
    pending: Arc<Mutex<HashMap<u8, VecDeque<Pending>>>>,
    last_raw: Arc<Mutex<BTreeMap<u8, String>>>,
    device_model: Arc<Mutex<String>>,
    disposed: Arc<AtomicBool>,
    /// 读线程确认断连或主动取消后的终态：后续请求直接返回该中止错误，不再写入传输层。
    aborted: Mutex<Option<Error>>,
    /// 断连 / 取消时同步通知保活线程停止，避免设备拔出后继续写 Hello。
    keepalive_stop: Arc<AtomicBool>,
    next_id: AtomicU64,
    options: ClientOptions,
}

impl Shared {
    fn log(&self, message: &str) {
        if let Some(log) = &self.options.log {
            log(message);
        }
    }

    fn emit(&self, direction: Direction, raw: &[u8], frame: Option<ParsedFrame>) {
        if let Some(on_frame) = &self.options.on_frame {
            on_frame(&FrameEvent {
                direction,
                frame,
                raw: raw.to_vec(),
                hex: to_hex(raw),
                at: now_millis(),
            });
        }
    }

    fn handle_report(&self, data: &[u8]) {
        let (frames, _) = parse_frames(data);
        if frames.is_empty() && !data.is_empty() && data[0] == crate::constants::HEAD {
            self.log(&format!("收到不完整帧：{}", to_hex(data)));
        }
        for frame in frames {
            self.emit(Direction::Rx, &frame.raw, Some(frame.clone()));
            self.last_raw.lock().unwrap().insert(frame.cmd, to_hex(&frame.raw));

            let pending = {
                let mut map = self.pending.lock().unwrap();
                map.get_mut(&frame.cmd).and_then(|queue| queue.pop_front())
            };
            let Some(pending) = pending else { continue };

            if !frame.crc_ok {
                let tolerate = match &self.options.tolerate_crc_error {
                    Some(policy) => policy(frame.cmd, &self.device_model.lock().unwrap()),
                    None => self.device_model.lock().unwrap().as_str() == WPB1007ZX_MODEL && frame.cmd == resp::HISTORY,
                };
                if !tolerate {
                    let _ = pending.tx.send(Err(Error::other(format!(
                        "CRC 校验失败：帧内 0x{:02X}，计算 0x{:02X}",
                        frame.crc,
                        frame.computed_crc()
                    ))));
                    continue;
                }
                self.log(&format!("⚠️ 忽略 CRC 错误（命令 0x{:x}）", frame.cmd));
            }
            let _ = pending.tx.send(Ok(frame));
        }
    }

    fn mark_terminal(&self, reason: Error) {
        self.keepalive_stop.store(true, Ordering::SeqCst);
        let mut terminal = self.aborted.lock().unwrap();
        if terminal.is_none() {
            *terminal = Some(reason);
        }
    }

    fn abort_all(&self, reason: Error) {
        self.mark_terminal(reason.clone());
        let mut map = self.pending.lock().unwrap();
        for (_, queue) in map.iter_mut() {
            for pending in queue.drain(..) {
                let _ = pending.tx.send(Err(reason.clone()));
            }
        }
        map.clear();
    }

    /// 已确认断连 / 取消时返回首个中止错误；用于在分页间隔等没有在途请求的空档也会直接终止后续请求。
    fn terminal_error(&self) -> Option<Error> {
        self.aborted.lock().unwrap().clone()
    }
}

pub struct Client {
    shared: Arc<Shared>,
    keepalive_stop: Arc<AtomicBool>,
    reader: Mutex<Option<JoinHandle<()>>>,
    keepalive: Mutex<Option<JoinHandle<()>>>,
    hello: Mutex<HelloCache>,
}

#[derive(Default)]
struct HelloCache {
    info: Option<HelloInfo>,
    /// 显式 hello() 之后、尚未被完整读取复用的结果。
    /// 连接时握手一次后首读直接复用它；之后的完整刷新会重新握手以更新充电状态。
    fresh: bool,
}

impl Client {
    pub fn new(transport: Box<dyn Transport>, options: ClientOptions) -> Self {
        let transport: Arc<dyn Transport> = Arc::from(transport);
        let keepalive_stop = Arc::new(AtomicBool::new(false));
        let shared = Arc::new(Shared {
            transport,
            pending: Arc::new(Mutex::new(HashMap::new())),
            last_raw: Arc::new(Mutex::new(BTreeMap::new())),
            device_model: Arc::new(Mutex::new(String::new())),
            disposed: Arc::new(AtomicBool::new(false)),
            aborted: Mutex::new(None),
            keepalive_stop: keepalive_stop.clone(),
            next_id: AtomicU64::new(1),
            options,
        });

        let reader_shared = shared.clone();
        let reader = thread::spawn(move || {
            let mut buf = [0u8; 256];
            while !reader_shared.disposed.load(Ordering::SeqCst) {
                match reader_shared.transport.read(&mut buf, 50) {
                    Ok(0) => continue,
                    Ok(n) => reader_shared.handle_report(strip_report_id(&buf[..n])),
                    Err(error) => {
                        reader_shared.log(&format!("读取失败：{error}"));
                        reader_shared.abort_all(Error::aborted(format!("设备已断开：{error}")));
                        if let Some(on_disconnect) = &reader_shared.options.on_disconnect {
                            on_disconnect(&error.to_string());
                        }
                        break;
                    }
                }
            }
        });

        Self {
            shared,
            keepalive_stop,
            reader: Mutex::new(Some(reader)),
            keepalive: Mutex::new(None),
            hello: Mutex::new(HelloCache::default()),
        }
    }

    fn retries(&self) -> u32 {
        self.shared.options.retries.unwrap_or(RETRIES)
    }

    fn backoff_base_ms(&self) -> u64 {
        self.shared.options.backoff_base_ms.unwrap_or(BACKOFF_BASE_MS)
    }

    fn now(&self) -> u64 {
        self.shared.options.now.as_ref().map(|f| f()).unwrap_or_else(now_secs)
    }

    fn hello_offset(&self) -> u32 {
        self.shared.options.hello_offset_sec.unwrap_or(DEFAULT_HELLO_OFFSET)
    }

    fn register(&self, id: u64, expect: &[u8], tx: Sender<Result<ParsedFrame>>) {
        let mut map = self.shared.pending.lock().unwrap();
        for &command in expect {
            map.entry(command).or_default().push_back(Pending { id, tx: tx.clone() });
        }
    }

    fn unregister(&self, id: u64, expect: &[u8]) {
        let mut map = self.shared.pending.lock().unwrap();
        for &command in expect {
            if let Some(queue) = map.get_mut(&command) {
                queue.retain(|p| p.id != id);
                if queue.is_empty() {
                    map.remove(&command);
                }
            }
        }
    }

    /// 发送请求并等待对应响应帧（超时重试 + 指数退避）
    pub fn request(&self, command: u8, payload: &[u8], opts: RequestOptions) -> Result<ParsedFrame> {
        if self.shared.disposed.load(Ordering::SeqCst) {
            return Err(Error::other("客户端已释放"));
        }
        if let Some(error) = self.shared.terminal_error() {
            return Err(error);
        }
        let timeout = self.shared.options.timeout_override_ms.or(opts.timeout_ms).unwrap_or(timeouts::BATTERY_INFO);
        let retries = opts.retries.unwrap_or(self.retries()).max(1);
        let expect = opts.expect.clone().unwrap_or_else(|| crate::constants::response_for(command).to_vec());
        let frame = build_request_frame(command, payload, self.now(), self.hello_offset())?;

        let mut last_error = Error::other("请求失败");
        for attempt in 1..=retries {
            if let Some(error) = self.shared.terminal_error() {
                return Err(error);
            }
            let id = self.shared.next_id.fetch_add(1, Ordering::SeqCst);
            let (tx, rx) = mpsc::channel();
            self.register(id, &expect, tx);

            self.shared.emit(Direction::Tx, &frame, None);
            let outcome = (|| -> Result<ParsedFrame> {
                self.shared.transport.write(&frame)?;
                match rx.recv_timeout(Duration::from_millis(timeout)) {
                    Ok(result) => result,
                    Err(RecvTimeoutError::Timeout) => Err(Error::other(format!("请求超时 ({timeout}ms)"))),
                    Err(RecvTimeoutError::Disconnected) => Err(Error::aborted("请求通道已关闭")),
                }
            })();
            self.unregister(id, &expect);

            match outcome {
                Ok(frame) => return Ok(frame),
                Err(error) => {
                    if error.is_aborted() {
                        self.shared.mark_terminal(error.clone());
                        return Err(error);
                    }
                    // 传输层写完前读线程可能已经确认设备断开：以断连终态为准，不重试。
                    if let Some(terminal) = self.shared.terminal_error() {
                        return Err(terminal);
                    }
                    last_error = error;
                    if attempt < retries {
                        let delay = self.backoff_base_ms() * 2u64.pow(attempt - 1);
                        self.shared.log(&format!(
                            "命令 0x{command:x} 第 {attempt} 次失败（{last_error}），{delay}ms 后重试"
                        ));
                        thread::sleep(Duration::from_millis(delay));
                        if let Some(terminal) = self.shared.terminal_error() {
                            return Err(terminal);
                        }
                    }
                }
            }
        }
        Err(last_error)
    }

    /// 直接发送原始帧（调试台用），不等待响应
    pub fn send_raw(&self, frame: &[u8]) -> Result<()> {
        if self.shared.disposed.load(Ordering::SeqCst) {
            return Err(Error::other("客户端已释放"));
        }
        if let Some(error) = self.shared.terminal_error() {
            return Err(error);
        }
        check_output_report(frame)?;
        let padded = pad_report(frame);
        self.shared.emit(Direction::Tx, &padded, None);
        let result = self.shared.transport.write(&padded);
        if let Err(error) = &result {
            if error.is_aborted() {
                self.shared.mark_terminal(error.clone());
            }
        }
        result
    }

    pub fn send_raw_hex(&self, hex: &str) -> Result<()> {
        self.send_raw(&from_hex(hex)?)
    }

    /// 握手：获取型号、SN、充电状态
    pub fn hello(&self) -> Result<HelloInfo> {
        let frame = self.request(cmd::HELLO, &[], RequestOptions { timeout_ms: Some(timeouts::HELLO), ..Default::default() })?;
        let info = decode_hello(&frame.payload)?;
        *self.shared.device_model.lock().unwrap() = info.device_model.clone();
        {
            let mut cache = self.hello.lock().unwrap();
            cache.info = Some(info.clone());
            cache.fresh = true;
        }
        self.shared.log(&format!("握手成功：{}（{}），SN {}", info.device_name, info.device_model, info.sn));
        Ok(info)
    }

    pub fn last_hello(&self) -> Option<HelloInfo> {
        self.hello.lock().unwrap().info.clone()
    }

    /// 取一次「已握手但尚未被完整读取使用」的结果，避免首读重复握手。
    fn take_fresh_hello(&self) -> Option<HelloInfo> {
        let mut cache = self.hello.lock().unwrap();
        if !cache.fresh {
            return None;
        }
        cache.fresh = false;
        cache.info.clone()
    }

    /// 完整读取用的 Hello：已握手则复用一次；否则（或后续刷新）重新握手更新充电状态。
    /// 保活线程只写出 Hello 帧，不会改动这里的缓存，二者互不影响。
    fn hello_for_read(&self) -> Result<HelloInfo> {
        if let Some(info) = self.take_fresh_hello() {
            return Ok(info);
        }
        let info = self.hello()?;
        // hello() 会把结果标为待复用；本次读取已经用过它，下一次完整刷新仍需重新握手。
        self.hello.lock().unwrap().fresh = false;
        Ok(info)
    }

    /// 电池组信息：电量、健康度、循环次数、温度、电压、电流
    pub fn get_battery_info(&self) -> Result<BatteryInfo> {
        let frame = self.request(cmd::GET_BATTERY_INFO, &[], RequestOptions { timeout_ms: Some(timeouts::BATTERY_INFO), ..Default::default() })?;
        decode_battery_info(&frame.payload)
    }

    /// 分电芯状态（默认查询全部电芯）
    pub fn get_cell_status(&self, start: u8, end: u8) -> Result<CellStatus> {
        let frame = self.request(cmd::GET_CELL_STATUS, &[start, end], RequestOptions { timeout_ms: Some(timeouts::CELL_STATUS), ..Default::default() })?;
        decode_cell_status_from(&frame.payload, start as u16)
    }

    /// 单个电芯编码
    pub fn get_battery_id(&self, cell_index: u8) -> Result<CellIdInfo> {
        let frame = self.request(cmd::GET_BATTERY_ID, &[cell_index], RequestOptions { timeout_ms: Some(timeouts::BATTERY_ID), ..Default::default() })?;
        decode_battery_id(&frame.payload)
    }

    /// 电芯温度阈值与型号（部分型号支持）
    pub fn get_cell_temp_model(&self) -> Result<CellTempModel> {
        let frame = self.request(cmd::GET_CELL_TEMP_MODEL, &[], RequestOptions { timeout_ms: Some(timeouts::CELL_TEMP_MODEL), ..Default::default() })?;
        decode_cell_temp_model(&frame.payload)
    }

    /// 历史异常记录：按 7 条一批分页拉取，按时间倒序去重
    pub fn get_history(&self, total: u32, batch_size: u32) -> Result<HistoryResult> {
        let mut records: Vec<HistoryRecord> = Vec::new();
        let mut filtered: Vec<HistoryRecord> = Vec::new();
        let mut alerts: Vec<String> = Vec::new();
        let mut seen: std::collections::HashSet<String> = std::collections::HashSet::new();
        let mut seen_alerts: std::collections::HashSet<String> = std::collections::HashSet::new();
        let mut status = crate::types::StatusCode { code: 0, description: "成功".to_string() };
        let mut raw: Vec<u8> = Vec::new();
        let device_model = self.shared.device_model.lock().unwrap().clone();
        let batch_size = batch_size.max(1);
        let batches = total.div_ceil(batch_size);
        let mut complete = true;
        let mut error: Option<String> = None;

        for b in 0..batches {
            let start = b * batch_size + 1;
            let end = ((b + 1) * batch_size).min(total);
            let payload = [(start & 0xff) as u8, ((start >> 8) & 0xff) as u8, (end & 0xff) as u8, ((end >> 8) & 0xff) as u8];
            let frame = match self.request(
                cmd::GET_HISTORY,
                &payload,
                RequestOptions { timeout_ms: Some(timeouts::HISTORY_BATCH), ..Default::default() },
            ) {
                Ok(frame) => frame,
                Err(err) => {
                    // 实际断连 / 主动取消必须继续上报给连接层，不能伪装成「部分成功」。
                    if err.is_aborted() {
                        return Err(err);
                    }
                    complete = false;
                    error = Some(format!("第 {} 批读取失败：{}", b + 1, err));
                    break;
                }
            };
            let result = match decode_history(&frame.payload, &device_model) {
                Ok(result) => result,
                Err(err) => {
                    complete = false;
                    error = Some(format!("第 {} 批解析失败：{}", b + 1, err));
                    break;
                }
            };
            raw = frame.payload.clone();
            status = result.status.clone();
            if result.status.code != 0 {
                complete = false;
                error = Some(format!(
                    "第 {} 批返回失败状态：{}（状态码 {}）",
                    b + 1,
                    result.status.description,
                    result.status.code
                ));
                break;
            }
            for record in result.records {
                let key = format!("{}_{}_{}", record.timestamp, record.cell_id, record.error_type.code);
                if !seen.insert(key) {
                    continue;
                }
                // 提醒由有效记录派生；重复记录被跳过时，对应提醒也不再重复。
                if let Some(description) = &record.status_description {
                    if seen_alerts.insert(description.clone()) {
                        alerts.push(description.clone());
                    }
                }
                records.push(record);
            }
            filtered.extend(result.filtered);
            if b + 1 < batches {
                thread::sleep(Duration::from_millis(200));
            }
        }

        records.sort_by(|a, b| b.timestamp.cmp(&a.timestamp));
        records.truncate(total as usize);
        Ok(HistoryResult { status, records, filtered, alerts, complete, error, raw })
    }

    /// 一次性读取全部信息
    pub fn read_all(&self, options: ReadAllOptions) -> Result<DeviceSnapshot> {
        let delay = Duration::from_millis(options.delay_ms);
        let hello = self.hello_for_read()?;
        let battery = self.get_battery_info()?;
        thread::sleep(delay);

        let cell_count = battery.cell_count.max(1);
        let cells = self.get_cell_status(1, cell_count.min(0xff) as u8)?;
        thread::sleep(delay);

        let mut cell_ids = Vec::new();
        for index in 1..=cell_count {
            cell_ids.push(self.get_battery_id(index.min(0xff) as u8)?);
            thread::sleep(delay);
        }

        let mut history = None;
        if options.history && battery.history_error_count > 0 {
            history = Some(self.get_history(battery.history_error_count as u32, HISTORY_BATCH_SIZE)?);
            thread::sleep(delay);
        }

        let mut temp_model = None;
        let should_query = match options.temp_model {
            TempModelMode::Always => true,
            TempModelMode::Never => false,
            TempModelMode::Auto => hello.model_id > TEMP_MODEL_MIN_MODEL_ID,
        };
        if should_query {
            match self.get_cell_temp_model() {
                Ok(value) => temp_model = Some(value),
                // 断连 / 取消不是可忽略的型号不支持，继续上报给连接层。
                Err(error) if error.is_aborted() => return Err(error),
                Err(error) => self.shared.log(&format!("电芯温度阈值与型号查询失败：{error}")),
            }
        }

        let transport = TransportInfo {
            product_name: self.shared.transport.product_name(),
            vendor_id: self.shared.transport.vendor_id(),
            product_id: self.shared.transport.product_id(),
        };

        let raw = self
            .shared
            .last_raw
            .lock()
            .unwrap()
            .iter()
            .map(|(command, hex)| (format!("0x{command:02x}"), hex.clone()))
            .collect();

        Ok(DeviceSnapshot {
            captured_at: unix_to_iso8601(now_secs()),
            transport,
            hello,
            battery,
            cells,
            cell_ids,
            history,
            temp_model,
            raw,
        })
    }

    /// 启动保活（每 15 秒发送一次 Hello，与官方一致）
    pub fn start_keepalive(&self) {
        self.start_keepalive_every(KEEPALIVE_INTERVAL_MS);
    }

    /// 以指定间隔启动保活
    pub fn start_keepalive_every(&self, interval_ms: u64) {
        let mut handle = self.keepalive.lock().unwrap();
        if handle.is_some() {
            return;
        }
        if self.shared.terminal_error().is_some() || self.shared.disposed.load(Ordering::SeqCst) {
            return;
        }
        self.keepalive_stop.store(false, Ordering::SeqCst);
        let stop = self.keepalive_stop.clone();
        let transport = self.shared.transport.clone();
        let now = self.shared.options.now.clone();
        let offset = self.hello_offset();
        let on_frame = self.shared.options.on_frame.clone();
        let log = self.shared.options.log.clone();

        *handle = Some(thread::spawn(move || {
            let interval = Duration::from_millis(interval_ms.max(50));
            let mut next = Instant::now() + interval;
            while !stop.load(Ordering::SeqCst) {
                let tick = Instant::now();
                if tick < next {
                    // 分片睡眠，保证既能及时响应停止信号，又能按精确间隔发送
                    thread::sleep((next - tick).min(Duration::from_millis(100)));
                    continue;
                }
                if stop.load(Ordering::SeqCst) {
                    break;
                }
                let secs = now.as_ref().map(|f| f()).unwrap_or_else(now_secs);
                let frame = build_hello(secs, offset);
                if let Some(callback) = &on_frame {
                    callback(&FrameEvent {
                        direction: Direction::Tx,
                        frame: None,
                        raw: frame.clone(),
                        hex: to_hex(&frame),
                        at: now_millis(),
                    });
                }
                let result = transport.write(&frame);
                if let Err(error) = result {
                    if let Some(log) = &log {
                        log(&format!("保活发送失败：{error}"));
                    }
                }
                next = Instant::now() + interval;
            }
        }));
    }

    pub fn stop_keepalive(&self) {
        self.keepalive_stop.store(true, Ordering::SeqCst);
        if let Some(handle) = self.keepalive.lock().unwrap().take() {
            let _ = handle.join();
        }
    }

    /// 通知设备退出数据传输模式并关闭连接
    pub fn disconnect(&self) {
        self.stop_keepalive();
        let frame = pad_report(&build_command(cmd::DISCONNECT, &[]));
        self.shared.emit(Direction::Tx, &frame, None);
        let result = self.shared.transport.write(&frame);
        if let Err(error) = result {
            self.shared.log(&format!("发送断开命令失败：{error}"));
        }
        self.shared.abort_all(Error::aborted("设备已断开，取消请求"));
        self.shared.transport.close();
    }

    /// 取消所有在途请求（设备拔出时调用）
    pub fn abort_all(&self, reason: &str) {
        self.shared.abort_all(Error::aborted(reason));
    }

    /// 释放资源（不再接收报告，并关闭传输层）
    pub fn dispose(&self) {
        self.stop_keepalive();
        self.shared.disposed.store(true, Ordering::SeqCst);
        self.shared.abort_all(Error::aborted("客户端已释放"));
        if let Some(handle) = self.reader.lock().unwrap().take() {
            let _ = handle.join();
        }
        self.shared.transport.close();
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        self.dispose();
    }
}

fn now_millis() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}
