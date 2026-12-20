import { isBatteryCodeInfo, parseBatteryCode } from './batteryCode.js';
import { WPB1007ZX_HISTORY_MIN_TIMESTAMP, WPB1007ZX_MODEL } from './constants.js';
import { findModel } from './data/models.js';
import { readCString } from './frame.js';
import {
  activateDescription,
  describeHistoryError,
  faultName,
  helloChargeStatusDescription,
  historyChargeStateDescription,
  packChargeStateDescription,
  statusDescription,
} from './faults.js';
import type {
  BatteryInfo,
  CellIdInfo,
  CellStatus,
  CellStatusEntry,
  CellTempModel,
  HelloInfo,
  HistoryRecord,
  HistoryResult,
  StatusCode,
} from './types.js';

const u16 = (d: Uint8Array, i: number) => (d[i + 1]! << 8) | d[i]!;
const i16 = (d: Uint8Array, i: number) => {
  const v = u16(d, i);
  return v > 0x7fff ? v - 0x10000 : v;
};
const i8 = (v: number) => (v > 127 ? v - 256 : v);
const u32 = (d: Uint8Array, i: number) => ((d[i + 3]! << 24) | (d[i + 2]! << 16) | (d[i + 1]! << 8) | d[i]!) >>> 0;

function requireLength(payload: Uint8Array, min: number, what: string): void {
  if (payload.length < min) {
    throw new Error(`${what}数据长度不足：需要 ${min} 字节，实际 ${payload.length}`);
  }
}

const ok = (code: number): StatusCode => ({ code, description: statusDescription(code) });

/** 0x10 设备状态响应（Hello 应答） */
export function decodeHello(payload: Uint8Array): HelloInfo {
  requireLength(payload, 23, 'Hello 响应');
  const modelId = u16(payload, 0);
  const model = findModel(modelId);
  const sn = readCString(payload.subarray(2, 22));
  const statusCode = payload[22]!;
  return {
    modelId,
    model,
    deviceModel: model?.model ?? '--',
    deviceName: model?.name ?? '--',
    deviceNameEn: model?.nameEn ?? '--',
    sn,
    chargingStatus: { code: statusCode, description: helloChargeStatusDescription(statusCode) },
    extra: Array.from(payload.subarray(23)),
    raw: payload,
  };
}

/** 0x11 电池组信息（18 字节） */
export function decodeBatteryInfo(payload: Uint8Array): BatteryInfo {
  requireLength(payload, 18, '电池组信息');
  const activate = payload[1]!;
  const stateByte = payload[6]!;
  const chgState = (stateByte >> 6) & 0x03;
  const faultType = stateByte & 0x3f;
  const sp = payload[11]!;
  const series = (sp >> 4) & 0x0f;
  const parallel = sp & 0x0f;
  const cellCount = (series === 0 && sp !== 0 ? 1 : series) * (parallel === 0 && sp !== 0 ? 1 : parallel);

  return {
    status: ok(payload[0]!),
    activateStatus: { code: activate, description: activateDescription(activate) },
    cycleCount: u16(payload, 2),
    batteryHealth: u16(payload, 4),
    chargeState: {
      code: stateByte,
      chgState,
      faultType,
      description: `状态:${packChargeStateDescription(chgState)}, 故障码:${faultType}`,
    },
    errorValue: u16(payload, 7),
    historyErrorCount: u16(payload, 9),
    batterySeriesParallel: sp,
    cellCount,
    batteryLevel: payload[12]!,
    batteryTemperature: i8(payload[13]!),
    batteryVoltage: u16(payload, 14),
    batteryCurrent: u16(payload, 16),
    batteryCurrentSigned: i16(payload, 16),
    raw: payload,
  };
}

/**
 * 0x12 分电芯状态：状态字节后每 5 字节一条（温度 int8 / 电压 u16 / 电流 i16）。
 *
 * 响应本身不含起始电芯编号；`start` 是请求里的起始编号（从 1 开始），
 * 独立解码默认从第 1 颗开始。
 */
export function decodeCellStatus(payload: Uint8Array, start = 1): CellStatus {
  requireLength(payload, 1, '电芯状态');
  const status = ok(payload[0]!);
  const cells: CellStatusEntry[] = [];
  if (status.code === 0) {
    const count = Math.floor((payload.length - 1) / 5);
    for (let i = 0; i < count; i++) {
      const at = 1 + i * 5;
      cells.push({
        index: start + i,
        temperature: i8(payload[at]!),
        voltage: u16(payload, at + 1),
        current: i16(payload, at + 3),
      });
    }
  }
  return { status, cells, raw: payload };
}

/** 0x13 历史异常记录：状态字节后每 8 字节一条 */
export function decodeHistory(payload: Uint8Array, deviceModel = ''): HistoryResult {
  requireLength(payload, 1, '历史信息');
  const status = ok(payload[0]!);
  const records: HistoryRecord[] = [];
  const filtered: HistoryRecord[] = [];
  const alerts: string[] = [];
  const count = Math.floor((payload.length - 1) / 8);

  for (let i = 0; i < count; i++) {
    const at = 1 + i * 8;
    const timestamp = u32(payload, at);
    const cellId = payload[at + 4]!;
    const stateByte = payload[at + 5]!;
    const chargeStateCode = stateByte & 0xc0;
    const errorType = stateByte & 0x3f;
    const rawValue = u16(payload, at + 6);
    const value = errorType === 3 || errorType === 4 ? (rawValue > 0x7fff ? rawValue - 0x10000 : rawValue) : rawValue;
    const desc = describeHistoryError(errorType, cellId, chargeStateCode);

    const record: HistoryRecord = {
      timestamp,
      isoTime: timestamp > 0 ? new Date(timestamp * 1000).toISOString() : '',
      cellId,
      chargeState: { code: chargeStateCode, description: historyChargeStateDescription(chargeStateCode) },
      errorType: { code: errorType, description: desc.description, nameKey: desc.nameKey },
      value,
      statusDescription: desc.statusDescription,
    };

    if (deviceModel === WPB1007ZX_MODEL && timestamp < WPB1007ZX_HISTORY_MIN_TIMESTAMP) {
      filtered.push(record);
    } else {
      records.push(record);
      if (desc.statusDescription) alerts.push(desc.statusDescription);
    }
  }

  return { status, records, filtered, alerts, complete: true, error: null, raw: payload };
}

/** 0x14 电芯编码：状态 + 电芯序号 + ASCII 编码 */
export function decodeBatteryId(payload: Uint8Array): CellIdInfo {
  requireLength(payload, 2, '电芯编码');
  const batteryId = payload.length > 2 ? readCString(payload.subarray(2, 31)) : '';
  const parsed = batteryId ? parseBatteryCode(batteryId) : null;
  return {
    status: ok(payload[0]!),
    cellIndex: payload[1]!,
    batteryId,
    parsed: parsed && isBatteryCodeInfo(parsed) ? parsed : null,
    raw: payload,
  };
}

/** 0x18 电芯温度阈值与型号 */
export function decodeCellTempModel(payload: Uint8Array): CellTempModel {
  requireLength(payload, 5, '电芯温度阈值与型号');
  const status = payload[0]!;
  const high = i16(payload, 1);
  const low = i16(payload, 3);
  const batteryModel = Array.from(payload.subarray(5))
    .filter((b) => b !== 0)
    .map((b) => String.fromCharCode(b))
    .join('');
  return {
    success: status === 0,
    status,
    highTempThreshold: high,
    lowTempThreshold: low,
    tempRange: `${low}℃~${high}℃`,
    batteryModel,
    raw: payload,
  };
}

export { faultName };
