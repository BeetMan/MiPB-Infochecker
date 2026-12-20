import type { PowerBankModel } from './data/models.js';

/** 充电状态：0 空闲 / 1 充电 / 2 放电 */
export interface ChargeStatus {
  code: number;
  description: string;
}

export interface StatusCode {
  code: number;
  description: string;
}

/** 0x10 Hello 响应：型号、SN、充电状态 */
export interface HelloInfo {
  /** 型号 ID（2 字节小端） */
  modelId: number;
  model: PowerBankModel | null;
  /** 机身型号，如 WPB0525S */
  deviceModel: string;
  /** 产品名称 */
  deviceName: string;
  deviceNameEn: string;
  sn: string;
  chargingStatus: ChargeStatus;
  /** 官方未解释的尾部字节（部分固件有值） */
  extra: number[];
  raw: Uint8Array;
}

/** 0x11 电池组信息 */
export interface BatteryInfo {
  status: StatusCode;
  /** 激活状态：0 未激活 / 1 激活 */
  activateStatus: StatusCode;
  /** 循环次数 */
  cycleCount: number;
  /** 电池健康度（百分比） */
  batteryHealth: number;
  /** 当前充放电状态与故障码（原始字节 e[6]） */
  chargeState: {
    code: number;
    /** 高 2 位：0 放电 / 1 充电 / 2 空闲 */
    chgState: number;
    /** 低 6 位故障码 */
    faultType: number;
    description: string;
  };
  errorValue: number;
  /** 历史异常条数 */
  historyErrorCount: number;
  /** 串并联原始字节 */
  batterySeriesParallel: number;
  /** 电芯数量（串 × 并） */
  cellCount: number;
  /** 剩余电量（%） */
  batteryLevel: number;
  /** 电池温度（°C） */
  batteryTemperature: number;
  /** 电池串总电压（mV） */
  batteryVoltage: number;
  /** 电池电流（mA，原始无符号值，与官方一致） */
  batteryCurrent: number;
  /** 电池电流（mA，按有符号解析） */
  batteryCurrentSigned: number;
  raw: Uint8Array;
}

export interface CellStatusEntry {
  index: number;
  /** 温度（°C） */
  temperature: number;
  /** 电压（mV） */
  voltage: number;
  /** 电流（mA，有符号） */
  current: number;
}

/** 0x12 分电芯状态 */
export interface CellStatus {
  status: StatusCode;
  cells: CellStatusEntry[];
  raw: Uint8Array;
}

export interface HistoryRecord {
  /** 发生时间（秒级时间戳） */
  timestamp: number;
  /** ISO 时间字符串 */
  isoTime: string;
  cellId: number;
  chargeState: { code: number; description: string };
  errorType: { code: number; description: string; nameKey: string | null };
  /** 异常数值（温度类异常为有符号） */
  value: number;
  /** 过压/欠压类异常的可读描述 */
  statusDescription: string | null;
}

/** 0x13 历史异常记录 */
export interface HistoryResult {
  status: StatusCode;
  records: HistoryRecord[];
  /** 因时间戳早于阈值而被过滤的记录（仅 WPB1007ZX） */
  filtered: HistoryRecord[];
  /** 过压/欠压类异常描述列表 */
  alerts: string[];
  /** 是否完整读完全部分页（设备返回非零状态、超时或解析失败时为 false） */
  complete: boolean;
  /** 读取不完整时的失败原因；完整读取为 null */
  error: string | null;
  raw: Uint8Array;
}

export interface BatteryCodeInfo {
  raw: string;
  fixed: {
    raw: string;
    enterpriseCode: string;
    assemblyFactory: string;
    assemblyFactoryEn: string;
    productTypeCode: string;
    productType: string;
    batteryTypeCode: string;
    batteryType: string;
    dateCode: string;
    /** 生产日期 YYYY-MM-DD */
    productionDate: string;
  };
  /** 梯次利用标记：'-R' 或 '无' */
  ladderCode: string;
  separator: string;
  checksum: string;
  compositeKey: string;
  miCode: string;
  miCodeInfo: { project: string; supplier: string; cellModel: string };
  variable: { raw: string };
}

/** 0x14 电芯编码 */
export interface CellIdInfo {
  status: StatusCode;
  cellIndex: number;
  batteryId: string;
  parsed: BatteryCodeInfo | null;
  raw: Uint8Array;
}

/** 0x18 电芯温度阈值与型号 */
export interface CellTempModel {
  success: boolean;
  status: number;
  highTempThreshold: number;
  lowTempThreshold: number;
  tempRange: string;
  batteryModel: string;
  raw: Uint8Array;
}

/** 一次完整读取的快照 */
export interface DeviceSnapshot {
  capturedAt: string;
  transport?: {
    productName?: string;
    vendorId?: number;
    productId?: number;
  };
  hello: HelloInfo;
  battery: BatteryInfo;
  cells: CellStatus;
  cellIds: CellIdInfo[];
  history: HistoryResult | null;
  tempModel: CellTempModel | null;
  /** 响应命令（十六进制）→ 原始帧（十六进制） */
  raw: Record<string, string>;
}
