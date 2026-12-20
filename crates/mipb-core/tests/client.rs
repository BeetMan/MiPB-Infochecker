//! 客户端行为测试：用回环假设备覆盖握手、超时重试、历史分批去重、整体读取、保活与断开。
//! 假设备的应答报文同样取自真机（WPB0525S）抓包。

use mipb_core::client::{Client, ClientOptions, Direction, FrameEvent, ReadAllOptions, RequestOptions, TempModelMode, Transport};
use mipb_core::constants::{cmd, response_for};
use mipb_core::error::{Error, Result};
use mipb_core::frame::{build_command, from_hex, parse_frames, to_hex};
use mipb_core::json::snapshot_to_json;
use std::collections::{HashMap, VecDeque};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Clone, Copy)]
struct HistoryRec {
    ts: u32,
    cell_id: u8,
    state: u8,
    value: u16,
}

/// 指定起始序号的历史批次故障（用于模拟部分读取失败）。
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum HistoryFault {
    /// 该批不响应（超时）
    Silent,
    /// 该批请求写出时传输层报「已断开」（主动取消语义）
    Aborted,
    /// 该批返回非零设备状态码
    Status(u8),
}

#[derive(Clone)]
struct Script {
    delay_ms: u64,
    /// 命令 → 前 N 次不响应（模拟超时）
    drop_first: HashMap<u8, u32>,
    hello: Vec<u8>,
    battery: Vec<u8>,
    cells: Vec<u8>,
    cell_id: Vec<u8>,
    history: Vec<HistoryRec>,
    temp_model: Option<Vec<u8>>,
    /// 历史批次起始序号 → 该批故障
    history_faults: HashMap<u32, HistoryFault>,
    /// 模拟设备在两次读取之间被拔出：为 true 时 read 返回错误、write 也失败。
    fail_read: Arc<AtomicBool>,
    /// 温度阈值与型号查询直接返回「已断开」中止错误（验证可选查询不吞断连）。
    abort_temp_model: bool,
}

impl Default for Script {
    fn default() -> Self {
        Self {
            delay_ms: 0,
            drop_first: HashMap::new(),
            hello: from_hex("0A 00 30 30 30 30 30 2F 44 45 4D 4F 30 30 30 30 30 30 30 30 30 31 00 00 00 00 01").unwrap(),
            battery: from_hex("00 01 00 00 64 00 00 00 00 00 00 11 64 18 78 11 09 01").unwrap(),
            cells: from_hex("00 18 78 11 08 01").unwrap(),
            cell_id: from_hex("00 01 41 54 4C 4E 43 44 47 39 47 2D 34 48 4A 51 54 45 53 54 30").unwrap(),
            history: Vec::new(),
            temp_model: None,
            history_faults: HashMap::new(),
            fail_read: Arc::new(AtomicBool::new(false)),
            abort_temp_model: false,
        }
    }
}

type Inbox = Arc<Mutex<VecDeque<Vec<u8>>>>;
type Writes = Arc<Mutex<Vec<Vec<u8>>>>;

struct Loopback {
    script: Arc<Mutex<Script>>,
    inbox: Inbox,
    writes: Writes,
    closed: Arc<Mutex<bool>>,
}

impl Loopback {
    fn new(script: Script) -> (Self, Inbox, Writes, Arc<Mutex<bool>>) {
        let (loopback, inbox, writes, closed, _script) = Self::new_shared(script);
        (loopback, inbox, writes, closed)
    }

    /// 允许测试在运行中修改脚本（例如两次读取之间改变模拟充电状态）。
    fn new_shared(script: Script) -> (Self, Inbox, Writes, Arc<Mutex<bool>>, Arc<Mutex<Script>>) {
        let inbox: Inbox = Arc::new(Mutex::new(VecDeque::new()));
        let writes: Writes = Arc::new(Mutex::new(Vec::new()));
        let closed = Arc::new(Mutex::new(false));
        let shared = Arc::new(Mutex::new(script));
        (
            Self { script: shared.clone(), inbox: inbox.clone(), writes: writes.clone(), closed: closed.clone() },
            inbox,
            writes,
            closed,
            shared,
        )
    }
}

fn response_report(resp_cmd: u8, payload: &[u8]) -> Vec<u8> {
    let mut report = build_command(resp_cmd, payload);
    report.resize(64, 0);
    report
}

impl Transport for Loopback {
    fn write(&self, frame: &[u8]) -> Result<()> {
        self.writes.lock().unwrap().push(frame.to_vec());
        let (frames, _) = parse_frames(frame);
        let Some(request) = frames.first() else { return Ok(()) };

        let mut script = self.script.lock().unwrap();
        if let Some(count) = script.drop_first.get_mut(&request.cmd) {
            if *count > 0 {
                *count -= 1;
                return Ok(());
            }
        }
        if script.fail_read.load(Ordering::SeqCst) {
            return Err(Error::other("设备已拔出"));
        }

        let payload = match request.cmd {
            cmd::HELLO => Some(script.hello.clone()),
            cmd::GET_BATTERY_INFO => Some(script.battery.clone()),
            cmd::GET_CELL_STATUS => {
                // 设备响应不带起始编号：按请求范围从脚本的电芯列表里切片返回。
                let p = &request.payload;
                let start = usize::from(p.first().copied().unwrap_or(1)).max(1);
                let end = usize::from(p.get(1).copied().unwrap_or(255));
                let total = script.cells.len().saturating_sub(1) / 5;
                let last = end.min(total);
                let mut out = vec![script.cells.first().copied().unwrap_or(0)];
                if start <= last {
                    for i in start..=last {
                        let at = 1 + (i - 1) * 5;
                        out.extend_from_slice(&script.cells[at..at + 5]);
                    }
                }
                Some(out)
            }
            cmd::GET_BATTERY_ID => Some(script.cell_id.clone()),
            cmd::GET_CELL_TEMP_MODEL => {
                if script.abort_temp_model {
                    return Err(Error::aborted("设备已断开，取消请求"));
                }
                script.temp_model.clone()
            }
            cmd::GET_HISTORY => {
                let p = &request.payload;
                let start = u16::from_le_bytes([p[0], p[1]]) as u32;
                let end = u16::from_le_bytes([p[2], p[3]]) as u32;
                match script.history_faults.get(&start) {
                    Some(HistoryFault::Silent) => return Ok(()),
                    Some(HistoryFault::Aborted) => return Err(Error::aborted("设备已断开，取消请求")),
                    Some(HistoryFault::Status(code)) => Some(vec![*code]),
                    None => {
                        let mut out = vec![0u8];
                        for (index, record) in script.history.iter().enumerate() {
                            let index = index as u32 + 1;
                            if index >= start && index <= end {
                                out.extend_from_slice(&record.ts.to_le_bytes());
                                out.push(record.cell_id);
                                out.push(record.state);
                                out.extend_from_slice(&record.value.to_le_bytes());
                            }
                        }
                        Some(out)
                    }
                }
            }
            _ => None,
        };
        let delay = script.delay_ms;
        drop(script);

        let Some(payload) = payload else { return Ok(()) };
        let resp_cmd = *response_for(request.cmd).first().unwrap_or(&request.cmd);
        let report = response_report(resp_cmd, &payload);
        let inbox = self.inbox.clone();
        thread::spawn(move || {
            if delay > 0 {
                thread::sleep(Duration::from_millis(delay));
            }
            inbox.lock().unwrap().push_back(report);
        });
        Ok(())
    }

    fn read(&self, buf: &mut [u8], timeout_ms: i32) -> Result<usize> {
        let deadline = Instant::now() + Duration::from_millis(timeout_ms.max(0) as u64);
        loop {
            if self.script.lock().unwrap().fail_read.load(Ordering::SeqCst) {
                return Err(Error::other("设备已拔出"));
            }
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

    fn close(&self) {
        *self.closed.lock().unwrap() = true;
    }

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

fn fast_options() -> ClientOptions {
    ClientOptions { timeout_override_ms: Some(200), backoff_base_ms: Some(1), retries: Some(3), ..Default::default() }
}

fn written_commands(writes: &Writes) -> Vec<u8> {
    writes
        .lock()
        .unwrap()
        .iter()
        .filter_map(|frame| parse_frames(frame).0.first().map(|f| f.cmd))
        .collect()
}

#[test]
fn hello_and_battery_info() {
    let (transport, _inbox, _writes, _closed) = Loopback::new(Script::default());
    let client = Client::new(Box::new(transport), fast_options());

    let hello = client.hello().unwrap();
    assert_eq!(hello.model_id, 10);
    assert_eq!(hello.sn, "00000/DEMO0000000001");
    assert_eq!(hello.device_model, "WPB0525S");

    let battery = client.get_battery_info().unwrap();
    assert_eq!(battery.battery_level, 100);
    assert_eq!(battery.battery_voltage, 4472);
    assert_eq!(battery.cell_count, 1);
    client.dispose();
}

#[test]
fn retries_after_timeout_with_backoff() {
    let mut script = Script::default();
    script.drop_first.insert(cmd::GET_BATTERY_INFO, 2);
    let (transport, _inbox, writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), fast_options());

    let battery = client.get_battery_info().unwrap();
    assert_eq!(battery.battery_level, 100);
    assert_eq!(written_commands(&writes).iter().filter(|&&c| c == cmd::GET_BATTERY_INFO).count(), 3);
    client.dispose();
}

#[test]
fn request_fails_after_retries_exhausted() {
    let mut script = Script::default();
    script.drop_first.insert(cmd::GET_BATTERY_INFO, 99);
    let (transport, _inbox, writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), fast_options());

    let error = client.get_battery_info().unwrap_err();
    assert!(error.to_string().contains("请求超时"), "{error}");
    assert_eq!(written_commands(&writes).iter().filter(|&&c| c == cmd::GET_BATTERY_INFO).count(), 3);
    client.dispose();
}

#[test]
fn history_is_paged_deduped_and_sorted() {
    let mut script = Script::default();
    // 15 条记录，其中第 8 条与第 1 条完全相同（跨批次重复），用于验证去重
    for i in 0..15u32 {
        script.history.push(HistoryRec { ts: 1_700_000_000 + i * 100, cell_id: 1, state: 0x01, value: 4000 + i as u16 });
    }
    script.history[7] = script.history[0];

    let (transport, _inbox, writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), fast_options());
    client.hello().unwrap();

    let history = client.get_history(15, 7).unwrap();
    assert_eq!(history.status.code, 0);
    assert_eq!(history.records.len(), 14, "重复记录应被去重");

    // 倒序
    let timestamps: Vec<u32> = history.records.iter().map(|r| r.timestamp).collect();
    let mut sorted = timestamps.clone();
    sorted.sort_by(|a, b| b.cmp(a));
    assert_eq!(timestamps, sorted);

    // 分批请求范围：1-7、8-14、15-15
    let ranges: Vec<(u8, u8)> = writes
        .lock()
        .unwrap()
        .iter()
        .filter_map(|frame| {
            let (frames, _) = parse_frames(frame);
            let request = frames.first()?;
            (request.cmd == cmd::GET_HISTORY).then(|| (request.payload[0], request.payload[2]))
        })
        .collect();
    assert_eq!(ranges, vec![(1, 7), (8, 14), (15, 15)]);
    client.dispose();
}

#[test]
fn read_all_builds_snapshot_json() {
    let mut script = Script::default();
    script.battery[9] = 2; // 历史异常 2 条
    script.history = vec![
        HistoryRec { ts: 1_700_000_000, cell_id: 1, state: 0x01, value: 4500 },
        HistoryRec { ts: 1_700_000_100, cell_id: 0, state: 0x40 | 3, value: 0xfffb },
    ];
    script.temp_model = Some(from_hex("00 3C 00 EC FF 42 4A 4E 35 30 30 00").unwrap());

    let events: Arc<Mutex<Vec<FrameEvent>>> = Arc::new(Mutex::new(Vec::new()));
    let sink = events.clone();
    let options = ClientOptions {
        on_frame: Some(Arc::new(move |event: &FrameEvent| sink.lock().unwrap().push(event.clone()))),
        ..fast_options()
    };

    let (transport, _inbox, _writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), options);
    let snapshot = client
        .read_all(ReadAllOptions { history: true, temp_model: TempModelMode::Always, delay_ms: 0 })
        .unwrap();

    let json = snapshot_to_json(&snapshot);
    assert_eq!(json["device"]["sn"], "00000/DEMO0000000001");
    assert_eq!(json["device"]["model"], "WPB0525S");
    assert_eq!(json["battery"]["batteryLevel"], 100);
    assert_eq!(json["battery"]["batteryVoltage"], 4472);
    assert_eq!(json["cells"]["cells"][0]["voltage"], 4472);
    assert_eq!(json["cellIds"][0]["batteryId"], "ATLNCDG9G-4HJQTEST0");
    assert_eq!(json["cellIds"][0]["parsed"]["fixed"]["assemblyFactory"], "宁德新能源科技有限公司");
    assert_eq!(json["history"]["records"].as_array().unwrap().len(), 2);
    assert_eq!(json["history"]["complete"], true);
    assert!(json["history"]["error"].is_null());
    assert_eq!(json["tempModel"]["batteryModel"], "BJN500");
    assert!(json["raw"]["0x11"].as_str().unwrap().starts_with("A511"));

    // 收发事件都应产生
    let events = events.lock().unwrap();
    assert!(events.iter().any(|e| e.direction == Direction::Tx));
    assert!(events.iter().any(|e| e.direction == Direction::Rx && e.frame.as_ref().is_some_and(|f| f.crc_ok)));
    client.dispose();
}

#[test]
fn keepalive_sends_hello_periodically() {
    let (transport, _inbox, writes, _closed) = Loopback::new(Script::default());
    let client = Client::new(Box::new(transport), fast_options());

    client.start_keepalive_every(120);
    thread::sleep(Duration::from_millis(500));
    client.stop_keepalive();

    let hello_count = written_commands(&writes).iter().filter(|&&c| c == cmd::HELLO).count();
    assert!(hello_count >= 3, "保活应至少发送 3 次 Hello，实际 {hello_count}");
    client.dispose();
}

#[test]
fn disconnect_sends_command_and_closes_transport() {
    let (transport, _inbox, writes, closed) = Loopback::new(Script::default());
    let client = Client::new(Box::new(transport), fast_options());

    client.disconnect();
    assert_eq!(written_commands(&writes).last(), Some(&cmd::DISCONNECT));
    assert!(*closed.lock().unwrap());
}

#[test]
fn custom_request_accepts_explicit_expectation() {
    let (transport, _inbox, _writes, _closed) = Loopback::new(Script::default());
    let client = Client::new(Box::new(transport), fast_options());

    let frame = client
        .request(
            cmd::HEARTBEAT,
            &[0x01],
            RequestOptions { timeout_ms: Some(50), retries: Some(1), expect: Some(vec![0x10]) },
        )
        .unwrap_err();
    assert!(frame.to_string().contains("超时"));
    client.dispose();
}

#[test]
fn send_raw_hex_pads_to_report_size() {
    let (transport, _inbox, writes, _closed) = Loopback::new(Script::default());
    let client = Client::new(Box::new(transport), fast_options());

    client.send_raw_hex("A5 0A 01 01 24").unwrap();
    let last = writes.lock().unwrap().last().cloned().unwrap();
    assert_eq!(last.len(), 32);
    assert_eq!(to_hex(&last[..5]), "A50A010124");
    client.dispose();
}

/// 3 颗电芯的模拟响应：编号由请求 start 推算，响应本身不带起始编号。
fn three_cell_payload() -> Vec<u8> {
    from_hex("00 18 78 11 08 01 F6 70 11 9C FF 14 30 11 0A 00").unwrap()
}

#[test]
fn cell_status_indices_follow_requested_range() {
    let mut script = Script::default();
    script.cells = three_cell_payload();
    let (transport, _inbox, writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), fast_options());

    // 查询 2～2：响应只有一条，编号必须从请求的 start=2 算起，而不是从 1 开始。
    let single = client.get_cell_status(2, 2).unwrap();
    assert_eq!(single.cells.len(), 1);
    assert_eq!(single.cells[0].index, 2);
    assert_eq!(single.cells[0].temperature, -10);
    assert_eq!(single.cells[0].voltage, 4464);

    // 查询 2～3 与 1～全部
    let pair = client.get_cell_status(2, 3).unwrap();
    assert_eq!(pair.cells.iter().map(|c| c.index).collect::<Vec<_>>(), vec![2, 3]);
    assert_eq!(pair.cells[1].voltage, 4400);

    let all = client.get_cell_status(1, 3).unwrap();
    assert_eq!(all.cells.iter().map(|c| c.index).collect::<Vec<_>>(), vec![1, 2, 3]);
    assert_eq!(all.cells[0].voltage, 4472);

    // 写入的请求范围也要与查询一致
    let ranges: Vec<(u8, u8)> = writes
        .lock()
        .unwrap()
        .iter()
        .filter_map(|frame| {
            let (frames, _) = parse_frames(frame);
            let request = frames.first()?;
            (request.cmd == cmd::GET_CELL_STATUS).then(|| (request.payload[0], request.payload[1]))
        })
        .collect();
    assert_eq!(ranges, vec![(2, 2), (2, 3), (1, 3)]);
    client.dispose();
}

/// 8 条有效历史（全部是「电池2过压」，时间戳递增）。
fn script_with_history(n: u32) -> Script {
    let mut script = Script::default();
    for i in 0..n {
        script.history.push(HistoryRec {
            ts: 1_700_000_000 + i * 100,
            cell_id: 2,
            state: 0x01,
            value: 4500 + i as u16,
        });
    }
    script
}

#[test]
fn history_keeps_partial_records_on_nonzero_device_status() {
    let mut script = script_with_history(8);
    script.history_faults.insert(8, HistoryFault::Status(1));
    let (transport, _inbox, _writes, _closed) = Loopback::new(script);
    let mut options = fast_options();
    options.retries = Some(1);
    let client = Client::new(Box::new(transport), options);
    client.hello().unwrap();

    let history = client.get_history(8, 7).unwrap();
    assert_eq!(history.records.len(), 7, "首批 7 条有效记录必须保留");
    assert!(!history.complete, "第二批返回失败状态时必须标记读取不完整");
    assert_eq!(history.status.code, 1, "沿用设备返回的失败状态码");
    let error = history.error.expect("应给出失败原因");
    assert!(error.contains("第 2 批"), "{error}");
    assert!(error.contains("状态码 1"), "{error}");
    assert_eq!(history.records[0].timestamp, 1_700_000_600, "保留的记录仍按时间倒序");
    assert_eq!(history.alerts, vec!["电池2过压".to_string()]);
    client.dispose();
}

#[test]
fn history_keeps_partial_records_when_later_batch_times_out() {
    let mut script = script_with_history(8);
    script.history_faults.insert(8, HistoryFault::Silent);
    let (transport, _inbox, _writes, _closed) = Loopback::new(script);
    let mut options = fast_options();
    options.retries = Some(1);
    let client = Client::new(Box::new(transport), options);
    client.hello().unwrap();

    let history = client.get_history(8, 7).unwrap();
    assert_eq!(history.records.len(), 7, "超时也必须返回首批有效记录");
    assert!(!history.complete);
    assert_eq!(history.status.code, 0, "status 仍是上一批设备状态，不伪造失败码");
    let error = history.error.expect("应给出超时原因");
    assert!(error.contains("超时"), "{error}");
    assert!(error.contains("第 2 批"), "{error}");
    client.dispose();
}

#[test]
fn history_propagates_disconnect_abort_to_connection_layer() {
    let mut script = script_with_history(8);
    script.history_faults.insert(8, HistoryFault::Aborted);
    let (transport, _inbox, writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), fast_options());
    client.hello().unwrap();

    let error = client.get_history(8, 7).unwrap_err();
    assert!(error.is_aborted(), "断连 / 主动取消必须继续上报：{error}");
    assert!(error.to_string().contains("设备已断开"), "{error}");
    let history_writes = written_commands(&writes).iter().filter(|&&c| c == cmd::GET_HISTORY).count();
    assert_eq!(history_writes, 2, "aborted 不重试，只写首批与失败的第二批");
    client.dispose();
}

#[test]
fn history_dedupes_records_and_alerts_together() {
    let mut script = script_with_history(8);
    script.history[7] = script.history[0]; // 第 8 条跨批次重复第 1 条
    let (transport, _inbox, _writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), fast_options());
    client.hello().unwrap();

    let history = client.get_history(8, 7).unwrap();
    assert!(history.complete);
    assert!(history.error.is_none());
    assert_eq!(history.records.len(), 7, "重复记录应被去掉");
    assert_eq!(history.alerts, vec!["电池2过压".to_string()], "重复提醒应随记录一起去重");
    client.dispose();
}

#[test]
fn read_all_reuses_handshake_once_then_refreshes_charging_status() {
    let (transport, _inbox, writes, _closed, script) = Loopback::new_shared(Script::default());
    let client = Client::new(Box::new(transport), fast_options());
    let hello_writes = || {
        written_commands(&writes).iter().filter(|&&c| c == cmd::HELLO).count()
    };

    let hello = client.hello().unwrap();
    assert_eq!(hello.charging_status.code, 0);
    let first = client
        .read_all(ReadAllOptions { history: false, temp_model: TempModelMode::Never, delay_ms: 0 })
        .unwrap();
    assert_eq!(first.hello.charging_status.description, "空闲");
    // 首次连接已握手：首读复用该结果，不重复握手。
    assert_eq!(hello_writes(), 1);

    // 两次读取之间模拟充电状态改变（Hello 响应第 22 字节：0 空闲 / 1 充电 / 2 放电）。
    script.lock().unwrap().hello[22] = 1;
    let second = client
        .read_all(ReadAllOptions { history: false, temp_model: TempModelMode::Never, delay_ms: 0 })
        .unwrap();
    assert_eq!(second.hello.charging_status.code, 1);
    assert_eq!(second.hello.charging_status.description, "充电");
    assert_eq!(second.hello.sn, "00000/DEMO0000000001", "其它 Hello 字段保持不变");
    assert_eq!(hello_writes(), 2, "第二次完整刷新应主动重新握手一次");

    let json = snapshot_to_json(&second);
    assert_eq!(json["device"]["chargingStatus"]["code"], 1);
    assert_eq!(json["device"]["chargingStatus"]["description"], "充电");
    client.dispose();
}

#[test]
fn keepalive_does_not_update_or_consume_handshake_cache() {
    let (transport, _inbox, writes, _closed, script) = Loopback::new_shared(Script::default());
    let client = Client::new(Box::new(transport), fast_options());
    let hello_writes = || {
        written_commands(&writes).iter().filter(|&&c| c == cmd::HELLO).count()
    };

    client.hello().unwrap();
    let first = client
        .read_all(ReadAllOptions { history: false, temp_model: TempModelMode::Never, delay_ms: 0 })
        .unwrap();
    assert_eq!(first.hello.charging_status.code, 0);

    script.lock().unwrap().hello[22] = 2; // 放电
    client.start_keepalive_every(40);
    thread::sleep(Duration::from_millis(200));
    client.stop_keepalive();
    assert!(hello_writes() > 1, "保活期间应写出过 Hello 帧");
    // 保活只写帧，不改写主动读取的 Hello 缓存（二者分开处理）。
    assert_eq!(client.last_hello().unwrap().charging_status.code, 0);

    let before = hello_writes();
    let refreshed = client
        .read_all(ReadAllOptions { history: false, temp_model: TempModelMode::Never, delay_ms: 0 })
        .unwrap();
    assert_eq!(refreshed.hello.charging_status.code, 2);
    assert_eq!(refreshed.hello.charging_status.description, "放电");
    assert_eq!(hello_writes(), before + 1, "完整刷新应主动握手一次");
    client.dispose();
}

#[test]
fn history_propagates_abort_when_device_unplugged_between_batches() {
    let (transport, _inbox, writes, _closed, script) = Loopback::new_shared(script_with_history(8));
    let fail_read = script.lock().unwrap().fail_read.clone();
    let unplug = thread::spawn(move || {
        // 第一批已读完、正处于两批之间的 200ms 空档时模拟拔出。
        thread::sleep(Duration::from_millis(30));
        fail_read.store(true, Ordering::SeqCst);
    });
    let client = Client::new(Box::new(transport), fast_options());

    let error = client.get_history(8, 7).unwrap_err();
    unplug.join().unwrap();
    assert!(error.is_aborted(), "分页间隔断连必须作为取消错误上报：{error}");
    assert!(error.to_string().contains("设备已断开"), "{error}");
    let history_writes = written_commands(&writes).iter().filter(|&&c| c == cmd::GET_HISTORY).count();
    assert_eq!(history_writes, 1, "第一批之后已断开：第二批不得继续写入");

    // 断连终态保留：后续请求直接失败且不再触碰传输层。
    let follow_up = client.get_battery_info().unwrap_err();
    assert!(follow_up.is_aborted(), "{follow_up}");
    let battery_writes = written_commands(&writes).iter().filter(|&&c| c == cmd::GET_BATTERY_INFO).count();
    assert_eq!(battery_writes, 0, "断开后的后续请求不应再写入");
    client.dispose();
}

#[test]
fn read_all_propagates_abort_from_optional_temp_model_query() {
    let mut script = Script::default();
    script.abort_temp_model = true;
    let (transport, _inbox, writes, _closed) = Loopback::new(script);
    let client = Client::new(Box::new(transport), fast_options());

    let error = client
        .read_all(ReadAllOptions { history: false, temp_model: TempModelMode::Always, delay_ms: 0 })
        .unwrap_err();
    assert!(error.is_aborted(), "可选温度型号查询不得吞掉断连错误：{error}");
    assert!(error.to_string().contains("设备已断开"), "{error}");

    let again = client.get_cell_temp_model().unwrap_err();
    assert!(again.is_aborted(), "{again}");
    let queries = written_commands(&writes).iter().filter(|&&c| c == cmd::GET_CELL_TEMP_MODEL).count();
    assert_eq!(queries, 1, "中止后再次请求不应继续写入");
    client.dispose();
}
