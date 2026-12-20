//! 桌面端 HID 传输（hidapi）：设备枚举与读写。
//!
//! 设备筛选规则与 TypeScript 版 `apps/cli/src/transport.ts` 保持一致：
//! 只保留小米（0x2717）与沁恒 CH340（0x1A86）厂商、且排除通用桌面设备（键盘鼠标），
//! 厂商自定义 usagePage（0xFF00）优先。

use hidapi::{HidApi, HidDevice};
use mipb_core::client::Transport;
use mipb_core::error::{Error, Result};
use serde::Serialize;
use std::ffi::CString;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

/// 官方支持的两种厂商 ID
pub const SUPPORTED_VENDORS: [u16; 2] = [0x2717, 0x1a86];

const VENDOR_DEFINED_USAGE_PAGE: u16 = 0xff00;
const GENERIC_DESKTOP_USAGE_PAGE: u16 = 0x01;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HidDeviceEntry {
    pub path: String,
    pub vendor_id: u16,
    pub product_id: u16,
    pub product_name: Option<String>,
    pub manufacturer: Option<String>,
    pub serial_number: Option<String>,
    pub usage_page: u16,
    pub usage: u16,
    pub interface_number: i32,
}

/// 列出可能是小米充电宝的 HID 接口
pub fn list_power_bank_devices() -> Result<Vec<HidDeviceEntry>> {
    let api = HidApi::new().map_err(|e| Error::other(format!("无法初始化 HID：{e}")))?;
    let mut devices: Vec<HidDeviceEntry> = api
        .device_list()
        .filter(|d| SUPPORTED_VENDORS.contains(&d.vendor_id()))
        .filter(|d| d.usage_page() != GENERIC_DESKTOP_USAGE_PAGE)
        .map(|d| HidDeviceEntry {
            path: d.path().to_string_lossy().to_string(),
            vendor_id: d.vendor_id(),
            product_id: d.product_id(),
            product_name: d.product_string().map(|s| s.to_string()),
            manufacturer: d.manufacturer_string().map(|s| s.to_string()),
            serial_number: d.serial_number().map(|s| s.to_string()),
            usage_page: d.usage_page(),
            usage: d.usage(),
            interface_number: d.interface_number(),
        })
        .collect();
    devices.sort_by_key(|d| if d.usage_page == VENDOR_DEFINED_USAGE_PAGE { 0 } else { 1 });
    Ok(devices)
}

pub struct HidTransport {
    device: HidDevice,
    /// 串行化写入，避免保活帧与请求帧交叉
    write_lock: Mutex<()>,
    closed: AtomicBool,
    product_name: Option<String>,
    vendor_id: u16,
    product_id: u16,
}

// SAFETY: hidapi 的设备句柄支持「一个线程阻塞读 + 另一个线程写」（node-hid 同样如此使用）；
// 写入侧额外用 write_lock 串行化，读取只发生在唯一的读线程中。
unsafe impl Sync for HidTransport {}

impl HidTransport {
    pub fn open(path: &str) -> Result<Self> {
        let api = HidApi::new().map_err(|e| Error::other(format!("无法初始化 HID：{e}")))?;
        let c_path = CString::new(path).map_err(|_| Error::other("设备路径包含非法字符"))?;
        let device = api.open_path(&c_path).map_err(|e| Error::other(format!("打开设备失败：{e}")))?;
        let entry = api.device_list().find(|d| d.path().to_string_lossy() == path);
        Ok(Self {
            device,
            write_lock: Mutex::new(()),
            closed: AtomicBool::new(false),
            product_name: entry.and_then(|d| d.product_string().map(|s| s.to_string())),
            vendor_id: entry.map(|d| d.vendor_id()).unwrap_or(0),
            product_id: entry.map(|d| d.product_id()).unwrap_or(0),
        })
    }
}

impl Transport for HidTransport {
    fn write(&self, frame: &[u8]) -> Result<()> {
        if self.closed.load(Ordering::SeqCst) {
            return Err(Error::other("设备连接已关闭"));
        }
        let _guard = self.write_lock.lock().unwrap();
        // hidapi / node-hid 要求首字节为 reportId；本协议使用 reportId 0
        let mut report = Vec::with_capacity(frame.len() + 1);
        report.push(0x00);
        report.extend_from_slice(frame);
        let written = self.device.write(&report).map_err(|e| Error::other(format!("写入失败：{e}")))?;
        check_write_length(written, report.len())
    }

    fn read(&self, buf: &mut [u8], timeout_ms: i32) -> Result<usize> {
        if self.closed.load(Ordering::SeqCst) {
            return Err(Error::aborted("设备连接已关闭"));
        }
        self.device.read_timeout(buf, timeout_ms).map_err(|e| Error::other(format!("读取失败：{e}")))
    }

    fn close(&self) {
        // 句柄本身在最后一个 Arc 释放时由 hidapi 关闭；这里先让读写立刻失败
        self.closed.store(true, Ordering::SeqCst);
    }

    fn product_name(&self) -> Option<String> {
        self.product_name.clone()
    }

    fn vendor_id(&self) -> Option<u16> {
        Some(self.vendor_id)
    }

    fn product_id(&self) -> Option<u16> {
        Some(self.product_id)
    }
}

fn check_write_length(written: usize, expected: usize) -> Result<()> {
    #[cfg(windows)]
    let complete = {
        // 默认 C 后端（未启用 windows-native 特性）在调用方数据短于设备
        // OutputReportByteLength 时补零到该长度（本机 WPB0525S 实测为 65），
        // 返回的是补齐后的长度而不是调用方长度。0 仅作为兼容放宽保留：
        // 当前 C 后端同步完成时返回的是 bytes_written，真机未触发 0。
        written == 0 || written >= expected
    };
    #[cfg(not(windows))]
    let complete = written == expected;

    if !complete {
        let note = if cfg!(windows) && written > 0 && written < expected {
            "（设备输出报告长度小于待写报告）"
        } else {
            ""
        };
        return Err(Error::other(format!("写入长度不符：{written} / {expected}{note}")));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::check_write_length;

    #[test]
    fn write_length_check_follows_hidapi_backend() {
        // 32 字节报告加上 1 字节 report ID。
        assert!(check_write_length(33, 33).is_ok());
        assert!(check_write_length(32, 33).is_err());
        // 0 是 Windows 侧保留的兼容放宽，不是已确认的默认后端行为。
        assert_eq!(check_write_length(0, 33).is_ok(), cfg!(windows));
        // 真机实测 Windows hidapi 返回补齐后的 OutputReportByteLength（65）。
        assert_eq!(check_write_length(65, 33).is_ok(), cfg!(windows));
    }
}
