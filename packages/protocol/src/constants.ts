/** 协议常量：帧格式与命令号。取值与官方前端实现（powerbank.mieco.net）保持一致。 */

/** 帧头 */
export const HEAD = 0xa5;

/** 主机 → 设备 输出报告固定长度（不足补 0） */
export const OUTPUT_REPORT_SIZE = 32;

/** Hello 帧携带的固定标识 */
export const HELLO_MAGIC = 'xiaomi-pb';

/**
 * 官方实现发送 Hello 时把时间戳固定 +8 小时（北京时间偏移）。
 * 设备固件按此约定校验，实测必须保留，否则部分设备不回包。
 */
export const HELLO_TIME_OFFSET_SEC = 8 * 3600;

/** 主机 → 设备 请求命令 */
export const Cmd = {
  /** 握手/保活。注意：请求命令字节是 0x00，设备以 0x10 应答 */
  Hello: 0x00,
  GetBatteryInfo: 0x01,
  GetCellStatus: 0x02,
  GetHistory: 0x03,
  GetBatteryId: 0x04,
  Disconnect: 0x05,
  GetCellTempModel: 0x08,
  Heartbeat: 0x0a,
} as const;

/** 设备 → 主机 响应命令 */
export const Resp = {
  Hello: 0x10,
  BatteryInfo: 0x11,
  CellStatus: 0x12,
  History: 0x13,
  BatteryId: 0x14,
  CellTempModel: 0x18,
} as const;

/** 请求命令 → 可接受的响应命令（部分固件电池信息直接以 0x01 应答） */
export const RESPONSE_FOR: Record<number, readonly number[]> = {
  [Cmd.Hello]: [Resp.Hello],
  [Cmd.GetBatteryInfo]: [Resp.BatteryInfo, Cmd.GetBatteryInfo],
  [Cmd.GetCellStatus]: [Resp.CellStatus],
  [Cmd.GetHistory]: [Resp.History],
  [Cmd.GetBatteryId]: [Resp.BatteryId],
  [Cmd.GetCellTempModel]: [Resp.CellTempModel],
};

/** 设备型号 ID 大于该值时才支持「电芯温度阈值与型号」查询（官方逻辑） */
export const TEMP_MODEL_MIN_MODEL_ID = 14;

/** 历史记录单批最多条数（官方按 7 条分批拉取） */
export const HISTORY_BATCH_SIZE = 7;

/** 官方默认超时（毫秒） */
export const Timeouts = {
  hello: 1000,
  batteryInfo: 1000,
  cellStatus: 8000,
  batteryId: 5000,
  cellTempModel: 5000,
  historyBatch: 2000,
} as const;

/** 官方默认重试次数与退避基数 */
export const RETRIES = 3;
export const BACKOFF_BASE_MS = 500;

/** 官方保活间隔：每 15 秒发一次 Hello */
export const KEEPALIVE_INTERVAL_MS = 15_000;

/**
 * WPB1007ZX 的历史记录帧 CRC 可能不符，官方对该型号的 0x13 帧放行。
 * 同时该型号会丢弃时间戳早于此值的记录（固件时钟未校准的脏数据）。
 */
export const WPB1007ZX_MODEL = 'WPB1007ZX';
export const WPB1007ZX_HISTORY_MIN_TIMESTAMP = 1772323200;
