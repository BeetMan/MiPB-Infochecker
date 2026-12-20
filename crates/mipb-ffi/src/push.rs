//! 推送式传输：由宿主（Android `UsbManager` / iOS 桥接层）完成实际 USB 读写。
//!
//! 与 `external.rs` 的回调式不同，这里不要求宿主提供能被 Rust 线程**同步调用并返回数据**
//! 的原生函数指针（Dart 的 `NativeCallable.listener` 只能异步投递，无法同步返回读到的字节），
//! 而是改成队列模型：
//!
//! - 宿主把收到的输入报告用 [`PushTransport::feed`] 送进来；
//! - Rust 写出的帧进入出站队列，由宿主用 [`PushTransport::take_outbound`] 取走发送；
//! - 宿主侧出错（设备拔出、读写失败）时调用 [`PushTransport::fail`]，
//!   读线程会立刻报错并触发会话的断开事件。
//!
//! 句柄可克隆（内部 `Arc`），会话持有一份给客户端用，FFI 层再留一份给宿主喂数据。

use mipb_core::client::Transport;
use mipb_core::error::{Error, Result};
use std::collections::VecDeque;
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

/// 入站 / 出站队列上限（超出时丢弃最旧的入站报告，出站则报错防止无限堆积）
const MAX_INBOUND: usize = 256;
const MAX_OUTBOUND: usize = 256;

struct Shared {
    inbound: VecDeque<Vec<u8>>,
    outbound: VecDeque<Vec<u8>>,
    closed: bool,
    failure: Option<String>,
}

struct Inner {
    shared: Mutex<Shared>,
    signal: Condvar,
    product_name: Option<String>,
    vendor_id: Option<u16>,
    product_id: Option<u16>,
}

#[derive(Clone)]
pub struct PushTransport {
    inner: Arc<Inner>,
}

impl PushTransport {
    pub fn new(product_name: Option<String>, vendor_id: Option<u16>, product_id: Option<u16>) -> Self {
        Self {
            inner: Arc::new(Inner {
                shared: Mutex::new(Shared {
                    inbound: VecDeque::new(),
                    outbound: VecDeque::new(),
                    closed: false,
                    failure: None,
                }),
                signal: Condvar::new(),
                product_name,
                vendor_id,
                product_id,
            }),
        }
    }

    /// 宿主送入一个输入报告（原始字节，可含 reportId）
    pub fn feed(&self, report: &[u8]) -> Result<()> {
        let mut shared = self.inner.shared.lock().unwrap();
        if shared.closed {
            return Err(Error::aborted("设备连接已关闭"));
        }
        if let Some(reason) = shared.failure.clone() {
            return Err(Error::other(reason));
        }
        if shared.inbound.len() >= MAX_INBOUND {
            shared.inbound.pop_front();
        }
        shared.inbound.push_back(report.to_vec());
        drop(shared);
        self.inner.signal.notify_all();
        Ok(())
    }

    /// 取走待发送的帧（已补零到 32 字节）
    pub fn take_outbound(&self, max: usize) -> Vec<Vec<u8>> {
        let mut shared = self.inner.shared.lock().unwrap();
        let mut frames = Vec::new();
        while frames.len() < max {
            match shared.outbound.pop_front() {
                Some(frame) => frames.push(frame),
                None => break,
            }
        }
        frames
    }

    /// 出站队列里还剩多少帧
    pub fn outbound_len(&self) -> usize {
        self.inner.shared.lock().unwrap().outbound.len()
    }

    /// 宿主侧出错（设备拔出、端点读写失败等），读线程会立刻失败并触发断开事件
    pub fn fail(&self, reason: &str) {
        let mut shared = self.inner.shared.lock().unwrap();
        if shared.failure.is_none() {
            shared.failure = Some(reason.to_string());
        }
        shared.inbound.clear();
        drop(shared);
        self.inner.signal.notify_all();
    }

    fn wait_report(&self, buf: &mut [u8], timeout_ms: i32) -> Result<usize> {
        let deadline = Instant::now() + Duration::from_millis(timeout_ms.max(0) as u64);
        let mut shared = self.inner.shared.lock().unwrap();
        loop {
            if let Some(reason) = shared.failure.clone() {
                return Err(Error::other(reason));
            }
            if shared.closed {
                return Err(Error::aborted("设备连接已关闭"));
            }
            if let Some(report) = shared.inbound.pop_front() {
                let n = report.len().min(buf.len());
                buf[..n].copy_from_slice(&report[..n]);
                return Ok(n);
            }
            let now = Instant::now();
            if now >= deadline {
                return Ok(0);
            }
            let wait = deadline - now;
            let (guard, _) = self.inner.signal.wait_timeout(shared, wait).unwrap();
            shared = guard;
        }
    }
}

impl Transport for PushTransport {
    fn write(&self, frame: &[u8]) -> Result<()> {
        let mut shared = self.inner.shared.lock().unwrap();
        if shared.closed {
            return Err(Error::aborted("设备连接已关闭"));
        }
        if let Some(reason) = shared.failure.clone() {
            return Err(Error::other(reason));
        }
        if shared.outbound.len() >= MAX_OUTBOUND {
            return Err(Error::other("出站队列已满：宿主没有及时把帧发出去"));
        }
        shared.outbound.push_back(frame.to_vec());
        drop(shared);
        self.inner.signal.notify_all();
        Ok(())
    }

    fn read(&self, buf: &mut [u8], timeout_ms: i32) -> Result<usize> {
        self.wait_report(buf, timeout_ms)
    }

    fn close(&self) {
        let mut shared = self.inner.shared.lock().unwrap();
        shared.closed = true;
        shared.inbound.clear();
        shared.outbound.clear();
        drop(shared);
        self.inner.signal.notify_all();
    }

    fn product_name(&self) -> Option<String> {
        self.inner.product_name.clone()
    }

    fn vendor_id(&self) -> Option<u16> {
        self.inner.vendor_id
    }

    fn product_id(&self) -> Option<u16> {
        self.inner.product_id
    }
}
