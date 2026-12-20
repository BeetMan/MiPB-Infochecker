//! 协议常量：帧格式与命令号。取值与官方前端实现（powerbank.mieco.net）及 TypeScript 版保持一致。

/// 帧头
pub const HEAD: u8 = 0xa5;

/// 主机 → 设备 输出报告固定长度（不足补 0）
pub const OUTPUT_REPORT_SIZE: usize = 32;

/// 普通命令载荷上限：报告 32 字节减去帧头、命令、长度和 CRC
pub const MAX_COMMAND_PAYLOAD: usize = OUTPUT_REPORT_SIZE - 4;

/// Hello 帧携带的固定标识
pub const HELLO_MAGIC: &[u8] = b"xiaomi-pb";

/// 官方实现发送 Hello 时把时间戳固定 +8 小时（北京时间偏移）。设备固件按此约定校验。
pub const HELLO_TIME_OFFSET_SEC: u32 = 8 * 3600;

/// 主机 → 设备 请求命令
pub mod cmd {
    /// 握手/保活。注意：请求命令字节是 0x00，设备以 0x10 应答
    pub const HELLO: u8 = 0x00;
    pub const GET_BATTERY_INFO: u8 = 0x01;
    pub const GET_CELL_STATUS: u8 = 0x02;
    pub const GET_HISTORY: u8 = 0x03;
    pub const GET_BATTERY_ID: u8 = 0x04;
    pub const DISCONNECT: u8 = 0x05;
    pub const GET_CELL_TEMP_MODEL: u8 = 0x08;
    pub const HEARTBEAT: u8 = 0x0a;
}

/// 设备 → 主机 响应命令
pub mod resp {
    pub const HELLO: u8 = 0x10;
    pub const BATTERY_INFO: u8 = 0x11;
    pub const CELL_STATUS: u8 = 0x12;
    pub const HISTORY: u8 = 0x13;
    pub const BATTERY_ID: u8 = 0x14;
    pub const CELL_TEMP_MODEL: u8 = 0x18;
}

/// 请求命令 → 可接受的响应命令（部分固件电池信息直接以 0x01 应答）
pub fn response_for(cmd: u8) -> &'static [u8] {
    match cmd {
        cmd::HELLO => &[resp::HELLO],
        cmd::GET_BATTERY_INFO => &[resp::BATTERY_INFO, cmd::GET_BATTERY_INFO],
        cmd::GET_CELL_STATUS => &[resp::CELL_STATUS],
        cmd::GET_HISTORY => &[resp::HISTORY],
        cmd::GET_BATTERY_ID => &[resp::BATTERY_ID],
        cmd::GET_CELL_TEMP_MODEL => &[resp::CELL_TEMP_MODEL],
        _ => &[],
    }
}

/// 设备型号 ID 大于该值时才支持「电芯温度阈值与型号」查询（官方逻辑）
pub const TEMP_MODEL_MIN_MODEL_ID: u16 = 14;

/// 历史记录单批最多条数（官方按 7 条分批拉取）
pub const HISTORY_BATCH_SIZE: u32 = 7;

/// 官方默认超时（毫秒）
pub mod timeouts {
    pub const HELLO: u64 = 1000;
    pub const BATTERY_INFO: u64 = 1000;
    pub const CELL_STATUS: u64 = 8000;
    pub const BATTERY_ID: u64 = 5000;
    pub const CELL_TEMP_MODEL: u64 = 5000;
    pub const HISTORY_BATCH: u64 = 2000;
}

/// 官方默认重试次数与退避基数
pub const RETRIES: u32 = 3;
pub const BACKOFF_BASE_MS: u64 = 500;

/// 官方保活间隔：每 15 秒发一次 Hello
pub const KEEPALIVE_INTERVAL_MS: u64 = 15_000;

/// WPB1007ZX 的历史记录帧 CRC 可能不符，且会丢弃时间戳早于此值的脏数据
pub const WPB1007ZX_MODEL: &str = "WPB1007ZX";
pub const WPB1007ZX_HISTORY_MIN_TIMESTAMP: u32 = 1_772_323_200;
