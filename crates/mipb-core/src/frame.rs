//! 帧编解码：CRC-8、请求帧构造、输入报告解析、十六进制与 ASCII 工具。

use crate::constants::{cmd, HEAD, HELLO_MAGIC, HELLO_TIME_OFFSET_SEC, MAX_COMMAND_PAYLOAD, OUTPUT_REPORT_SIZE};
use crate::error::{Error, Result};
use serde::Serialize;

/// CRC-8：多项式 0x07，初值 0x00，MSB-first，无反射，无异或输出。
/// 校验范围为「帧头 + 命令 + 长度 + 载荷」，校验值紧跟其后。
pub fn crc8(data: &[u8]) -> u8 {
    crc8_range(data, 0, data.len())
}

pub fn crc8_range(data: &[u8], start: usize, end: usize) -> u8 {
    let mut crc: u8 = 0;
    for &byte in &data[start..end.min(data.len())] {
        crc ^= byte;
        for _ in 0..8 {
            crc = if crc & 0x80 != 0 { ((crc << 1) ^ 0x07) & 0xff } else { (crc << 1) & 0xff };
        }
    }
    crc
}

/// 普通命令载荷不得超过 28 字节，否则无法装进 32 字节输出报告。
pub fn check_command_payload(payload: &[u8]) -> Result<()> {
    if payload.len() > MAX_COMMAND_PAYLOAD {
        return Err(Error::other(format!(
            "命令载荷超过 {MAX_COMMAND_PAYLOAD} 字节（实际 {}）",
            payload.len()
        )));
    }
    Ok(())
}

/// 原始输出报告不得超过 32 字节。
pub fn check_output_report(frame: &[u8]) -> Result<()> {
    if frame.is_empty() {
        return Err(Error::other("帧内容为空"));
    }
    if frame.len() > OUTPUT_REPORT_SIZE {
        return Err(Error::other(format!(
            "输出报告超过 {OUTPUT_REPORT_SIZE} 字节（实际 {}）",
            frame.len()
        )));
    }
    Ok(())
}

/// 构造通用请求帧（不含补零）：[0xA5, cmd, len, payload..., crc8]
pub fn build_command(command: u8, payload: &[u8]) -> Vec<u8> {
    let mut frame = Vec::with_capacity(4 + payload.len());
    frame.push(HEAD);
    frame.push(command);
    frame.push(payload.len() as u8);
    frame.extend_from_slice(payload);
    let crc = crc8(&frame);
    frame.push(crc);
    frame
}

/// 按请求规则构造输出报告：Hello 走专用布局，其余命令补零到 32 字节。
pub fn build_request_frame(command: u8, payload: &[u8], now_sec: u64, hello_offset_sec: u32) -> Result<Vec<u8>> {
    if command == cmd::HELLO {
        return Ok(build_hello(now_sec, hello_offset_sec));
    }
    check_command_payload(payload)?;
    Ok(pad_report(&build_command(command, payload)))
}

/// 构造 Hello 帧（握手 / 保活）：
/// [0xA5, 0x00, 0x0D, 时间戳(4, 小端), "xiaomi-pb"(9), crc8]，其余补 0 至 32 字节。
pub fn build_hello(now_sec: u64, offset_sec: u32) -> Vec<u8> {
    let mut frame = vec![0u8; OUTPUT_REPORT_SIZE];
    frame[0] = HEAD;
    frame[1] = cmd::HELLO;
    frame[2] = 0x0d;
    let ts = now_sec.wrapping_add(offset_sec as u64) as u32;
    frame[3..7].copy_from_slice(&ts.to_le_bytes());
    frame[7..7 + HELLO_MAGIC.len()].copy_from_slice(HELLO_MAGIC);
    frame[16] = crc8_range(&frame, 0, 16);
    frame
}

/// 把帧补零到输出报告长度
pub fn pad_report(frame: &[u8]) -> Vec<u8> {
    if frame.len() >= OUTPUT_REPORT_SIZE {
        return frame.to_vec();
    }
    let mut out = vec![0u8; OUTPUT_REPORT_SIZE];
    out[..frame.len()].copy_from_slice(frame);
    out
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ParsedFrame {
    /// 命令字节
    pub cmd: u8,
    /// 载荷长度字段
    pub length: u8,
    pub payload: Vec<u8>,
    /// 帧内携带的 CRC
    pub crc: u8,
    /// CRC 是否校验通过
    pub crc_ok: bool,
    /// 完整帧（含帧头与 CRC）
    pub raw: Vec<u8>,
}

impl ParsedFrame {
    /// 重新计算该帧 CRC（仅用于日志）
    pub fn computed_crc(&self) -> u8 {
        crc8(&self.raw[..self.raw.len().saturating_sub(1)])
    }
}

/// 从输入报告中切出所有帧。一个报告可能包含多个帧，或帧后跟补零。
/// 遇到不完整的尾部时停止并返回剩余字节。
pub fn parse_frames(data: &[u8]) -> (Vec<ParsedFrame>, Vec<u8>) {
    let mut frames = Vec::new();
    let mut i = 0usize;
    while i < data.len() {
        if data[i] != HEAD {
            i += 1;
            continue;
        }
        if i + 3 > data.len() {
            break;
        }
        let length = data[i + 2] as usize;
        let total = 3 + length + 1;
        if i + total > data.len() {
            break;
        }
        let raw = data[i..i + total].to_vec();
        let crc = data[i + 3 + length];
        frames.push(ParsedFrame {
            cmd: data[i + 1],
            length: length as u8,
            payload: data[i + 3..i + 3 + length].to_vec(),
            crc,
            crc_ok: crc == crc8_range(data, i, i + 3 + length),
            raw,
        });
        i += total;
    }
    (frames, data[i..].to_vec())
}

/// 单帧解析：仅当数据恰好是一个帧时使用，否则报错
pub fn parse_frame(data: &[u8]) -> Result<ParsedFrame> {
    if data.len() < 4 {
        return Err(Error::other(format!("帧长度错误：至少 4 字节，实际 {}", data.len())));
    }
    if data[0] != HEAD {
        return Err(Error::other(format!("帧头错误：期望 0xA5，实际 0x{:x}", data[0])));
    }
    let total = 3 + data[2] as usize + 1;
    if data.len() < total {
        return Err(Error::other(format!("数据长度错误：帧需要 {} 字节，实际 {}", total, data.len())));
    }
    let (frames, _) = parse_frames(&data[..total]);
    frames.into_iter().next().ok_or_else(|| Error::other("帧解析失败"))
}

pub fn to_hex(data: &[u8]) -> String {
    data.iter().map(|b| format!("{b:02X}")).collect()
}

pub fn from_hex(hex: &str) -> Result<Vec<u8>> {
    let clean: String = hex.chars().filter(|c| !matches!(c, ' ' | ',' | ':' | '-' | '\n' | '\r' | '\t')).collect();
    if clean.len() % 2 != 0 || !clean.chars().all(|c| c.is_ascii_hexdigit()) {
        return Err(Error::other(format!("非法十六进制字符串：{hex}")));
    }
    (0..clean.len() / 2)
        .map(|i| u8::from_str_radix(&clean[i * 2..i * 2 + 2], 16).map_err(|e| Error::other(e.to_string())))
        .collect()
}

pub fn to_ascii(data: &[u8]) -> String {
    data.iter().map(|&b| if (0x20..=0x7e).contains(&b) { b as char } else { '.' }).collect()
}

/// 读取以 NUL 结尾的 ASCII 字符串（无 NUL 则取全部）
pub fn read_c_string(data: &[u8]) -> String {
    let end = data.iter().position(|&b| b == 0).unwrap_or(data.len());
    data[..end]
        .iter()
        .filter(|&&b| (0x20..=0x7e).contains(&b))
        .map(|&b| b as char)
        .collect::<String>()
        .trim()
        .to_string()
}

/// 兼容个别平台在数据前附加 reportId 的情况
pub fn strip_report_id(data: &[u8]) -> &[u8] {
    if data.len() >= 2 && data[0] != HEAD && data[1] == HEAD {
        &data[1..]
    } else {
        data
    }
}

/// 秒级时间戳 → ISO 8601（UTC，毫秒固定 000），与 JS `new Date(ts*1000).toISOString()` 一致
pub fn unix_to_iso8601(secs: u64) -> String {
    let days = (secs / 86_400) as i64;
    let rem = secs % 86_400;
    let (year, month, day) = civil_from_days(days);
    format!(
        "{year:04}-{month:02}-{day:02}T{:02}:{:02}:{:02}.000Z",
        rem / 3600,
        (rem % 3600) / 60,
        rem % 60
    )
}

/// Howard Hinnant 的 days-from-civil 反算法：1970-01-01 起的天数 → 年月日
fn civil_from_days(z: i64) -> (i64, u32, u32) {
    let z = z + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe as i64 + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (if m <= 2 { y + 1 } else { y }, m, d)
}

/// 当前系统时间（秒）
pub fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// 官方 Hello 帧默认时间戳（系统时间 + 8 小时）
pub fn default_hello_now() -> u64 {
    now_secs()
}

pub const DEFAULT_HELLO_OFFSET: u32 = HELLO_TIME_OFFSET_SEC;
