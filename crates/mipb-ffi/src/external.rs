//! 外部传输：由宿主平台（Android UsbManager / iOS 桥接层）提供读写回调。
//!
//! 约定：
//! - `write` 收到的是已补零到 32 字节的完整帧（是否需要前置 reportId 由宿主决定）
//! - `read` 阻塞最多 `timeout_ms` 毫秒，返回写入的字节数；返回 0 表示超时，负数表示错误
//! - `close` 在连接关闭时调用一次

use mipb_core::client::Transport;
use mipb_core::error::{Error, Result};
use std::os::raw::{c_int, c_void};
use std::sync::atomic::{AtomicBool, Ordering};

pub type ExternalWriteFn = extern "C" fn(data: *const u8, len: usize, ctx: *mut c_void) -> c_int;
pub type ExternalReadFn = extern "C" fn(buf: *mut u8, len: usize, timeout_ms: c_int, ctx: *mut c_void) -> c_int;
pub type ExternalCloseFn = extern "C" fn(ctx: *mut c_void);

struct Context(*mut c_void);

// SAFETY: 上下文指针由宿主平台提供并在回调中原样传回，Rust 侧不访问其指向内容。
unsafe impl Send for Context {}
unsafe impl Sync for Context {}

pub struct ExternalTransport {
    write_fn: ExternalWriteFn,
    read_fn: ExternalReadFn,
    close_fn: ExternalCloseFn,
    ctx: Context,
    closed: AtomicBool,
}

impl ExternalTransport {
    pub fn new(write_fn: ExternalWriteFn, read_fn: ExternalReadFn, close_fn: ExternalCloseFn, ctx: *mut c_void) -> Self {
        Self { write_fn, read_fn, close_fn, ctx: Context(ctx), closed: AtomicBool::new(false) }
    }
}

impl Transport for ExternalTransport {
    fn write(&self, frame: &[u8]) -> Result<()> {
        if self.closed.load(Ordering::SeqCst) {
            return Err(Error::other("设备连接已关闭"));
        }
        let code = (self.write_fn)(frame.as_ptr(), frame.len(), self.ctx.0);
        if code != 0 {
            return Err(Error::other(format!("外部传输写入失败（错误码 {code}）")));
        }
        Ok(())
    }

    fn read(&self, buf: &mut [u8], timeout_ms: i32) -> Result<usize> {
        if self.closed.load(Ordering::SeqCst) {
            return Err(Error::aborted("设备连接已关闭"));
        }
        let code = (self.read_fn)(buf.as_mut_ptr(), buf.len(), timeout_ms, self.ctx.0);
        if code < 0 {
            return Err(Error::other(format!("外部传输读取失败（错误码 {code}）")));
        }
        Ok(code as usize)
    }

    fn close(&self) {
        if !self.closed.swap(true, Ordering::SeqCst) {
            (self.close_fn)(self.ctx.0);
        }
    }
}
