import { describe, expect, it } from 'vitest';
import {
  buildCommand,
  buildHello,
  crc8,
  decodeBatteryId,
  decodeBatteryInfo,
  decodeCellStatus,
  decodeCellTempModel,
  decodeHello,
  decodeHistory,
  fromHex,
  parseFrames,
  parseBatteryCode,
  isBatteryCodeInfo,
  toHex,
  snapshotToJson,
  Cmd,
  Resp,
  OUTPUT_REPORT_SIZE,
} from '../src/index.js';

/** 真机（WPB0525S）抓取的输入报告：64 字节，帧后补零 */
const RX_BATTERY = fromHex(
  'A5 11 12 00 01 00 00 64 00 00 00 00 00 00 11 64 18 78 11 09 01 81' + ' 00'.repeat(42),
);
const RX_CELLS = fromHex('A5 12 06 00 18 78 11 08 01 B1' + ' 00'.repeat(55));
const RX_BATTERY_ID = fromHex(
  'A5 14 20 00 01 41 54 4C 4E 43 44 47 39 47 2D 34 48 4A 51 54 45 53 54 30' + ' 00'.repeat(10) + ' 80' + ' 00'.repeat(28),
);
const RX_HISTORY_EMPTY = fromHex('A5 13 01 00 BB' + ' 00'.repeat(60));
const HELLO_PAYLOAD = fromHex('0A 00 30 30 30 30 30 2F 44 45 4D 4F 30 30 30 30 30 30 30 30 30 31 00 00 00 00 01');

describe('crc8', () => {
  it('与真机请求帧的校验值一致', () => {
    // 这些 CRC 来自真机交互验证过的请求帧
    expect(crc8(fromHex('A5 01 00'))).toBe(0x9d);
    expect(crc8(fromHex('A5 02 02 01 04'))).toBe(0xed);
    expect(crc8(fromHex('A5 04 01 01'))).toBe(0x08);
    expect(crc8(fromHex('A5 08 00'))).toBe(0x20);
    expect(crc8(fromHex('A5 03 04 01 00 07 00'))).toBe(0x08);
    expect(crc8(fromHex('A5 0A 01 01'))).toBe(0x24);
  });

  it('空数据返回 0', () => {
    expect(crc8(new Uint8Array(0))).toBe(0);
  });
});

describe('请求帧构造', () => {
  it('buildCommand 生成 [A5, cmd, len, payload, crc]', () => {
    expect(toHex(buildCommand(Cmd.GetBatteryInfo))).toBe('A501009D');
    expect(toHex(buildCommand(Cmd.GetCellStatus, [1, 4]))).toBe('A502020104ED');
    expect(toHex(buildCommand(Cmd.GetBatteryId, [1]))).toBe('A504010108');
  });

  it('buildHello 命令字节为 0x00、携带 xiaomi-pb 与时间戳', () => {
    const frame = buildHello(1_700_000_000);
    expect(frame.length).toBe(OUTPUT_REPORT_SIZE);
    expect(frame[0]).toBe(0xa5);
    expect(frame[1]).toBe(Cmd.Hello);
    expect(frame[2]).toBe(0x0d);
    const ts = 1_700_000_000 + 8 * 3600;
    expect(Array.from(frame.subarray(3, 7))).toEqual([ts & 0xff, (ts >> 8) & 0xff, (ts >> 16) & 0xff, (ts >>> 24) & 0xff]);
    expect(Buffer.from(frame.subarray(7, 16)).toString('ascii')).toBe('xiaomi-pb');
    expect(frame[16]).toBe(crc8(frame, 0, 16));
    expect(Array.from(frame.subarray(17)).every((b) => b === 0)).toBe(true);
  });
});

describe('帧解析', () => {
  it('从 64 字节报告中切出单帧并校验 CRC', () => {
    const { frames, remaining } = parseFrames(RX_BATTERY);
    expect(frames).toHaveLength(1);
    expect(frames[0]!.cmd).toBe(Resp.BatteryInfo);
    expect(frames[0]!.length).toBe(0x12);
    expect(frames[0]!.crcOk).toBe(true);
    expect(remaining.length).toBe(0);
  });

  it('支持一个报告内多帧', () => {
    const combined = new Uint8Array(RX_CELLS.length + RX_HISTORY_EMPTY.length);
    combined.set(RX_CELLS, 0);
    combined.set(RX_HISTORY_EMPTY, RX_CELLS.length);
    const { frames } = parseFrames(combined);
    expect(frames.map((f) => f.cmd)).toEqual([Resp.CellStatus, Resp.History]);
  });

  it('CRC 错误可被识别', () => {
    const bad = RX_BATTERY.slice();
    bad[21] = 0x00; // 破坏 CRC 字节
    const { frames } = parseFrames(bad);
    expect(frames[0]!.crcOk).toBe(false);
  });

  it('尾部不完整时返回 remaining', () => {
    const { frames, remaining } = parseFrames(fromHex('00 00 A5 11 12 00'));
    expect(frames).toHaveLength(0);
    expect(remaining.length).toBeGreaterThan(0);
  });
});

describe('响应解码（真机报文）', () => {
  it('Hello：型号 ID、SN、充电状态', () => {
    const hello = decodeHello(HELLO_PAYLOAD);
    expect(hello.modelId).toBe(10);
    expect(hello.deviceModel).toBe('WPB0525S');
    expect(hello.deviceName).toBe('小米金沙江充电宝 超薄磁吸 5000 27W');
    expect(hello.sn).toBe('00000/DEMO0000000001');
    expect(hello.chargingStatus.description).toBe('空闲');
    expect(hello.extra).toEqual([0, 0, 0, 1]);
  });

  it('电池组信息', () => {
    const frame = parseFrames(RX_BATTERY).frames[0]!;
    const info = decodeBatteryInfo(frame.payload);
    expect(info.status.description).toBe('成功');
    expect(info.activateStatus.description).toBe('激活');
    expect(info.cycleCount).toBe(0);
    expect(info.batteryHealth).toBe(100);
    expect(info.batteryLevel).toBe(100);
    expect(info.batteryTemperature).toBe(24);
    expect(info.batteryVoltage).toBe(4472);
    expect(info.batteryCurrent).toBe(265);
    expect(info.batteryCurrentSigned).toBe(265);
    expect(info.cellCount).toBe(1);
    expect(info.historyErrorCount).toBe(0);
    expect(info.chargeState.chgState).toBe(0);
    expect(info.chargeState.faultType).toBe(0);
  });

  it('电池组信息：负温度与放电电流按有符号解析', () => {
    const payload = fromHex('00 01 05 00 64 00 40 00 00 00 00 21 50 F6 00 00 9C FF');
    const info = decodeBatteryInfo(payload);
    expect(info.cycleCount).toBe(5);
    expect(info.chargeState.chgState).toBe(1); // 0x40 >> 6 = 1 → 充电
    expect(info.batteryTemperature).toBe(-10);
    expect(info.batteryCurrent).toBe(0xff9c);
    expect(info.batteryCurrentSigned).toBe(-100);
    expect(info.cellCount).toBe(2); // 0x21 → 2 串 1 并
  });

  it('分电芯状态', () => {
    const frame = parseFrames(RX_CELLS).frames[0]!;
    const cells = decodeCellStatus(frame.payload);
    expect(cells.status.description).toBe('成功');
    expect(cells.cells).toEqual([{ index: 1, temperature: 24, voltage: 4472, current: 264 }]);
  });

  it('分电芯状态：多电芯与负电流', () => {
    const payload = fromHex('00' + '18 78 11 08 01' + 'F6 70 11 9C FF');
    const cells = decodeCellStatus(payload);
    expect(cells.cells).toHaveLength(2);
    expect(cells.cells[1]).toEqual({ index: 2, temperature: -10, voltage: 4464, current: -100 });
  });

  it('分电芯状态：编号按请求 start 偏移（独立解码默认从 1 开始）', () => {
    const payload = fromHex('00' + '18 78 11 08 01' + 'F6 70 11 9C FF');
    expect(decodeCellStatus(payload).cells.map((c) => c.index)).toEqual([1, 2]);
    expect(decodeCellStatus(payload, 2).cells.map((c) => c.index)).toEqual([2, 3]);

    const single = fromHex('00 F6 70 11 9C FF');
    expect(decodeCellStatus(single, 2).cells).toHaveLength(1);
    expect(decodeCellStatus(single, 2).cells[0]!.index).toBe(2);
  });

  it('电芯编码与编码拆解', () => {
    const frame = parseFrames(RX_BATTERY_ID).frames[0]!;
    const id = decodeBatteryId(frame.payload);
    expect(id.status.description).toBe('成功');
    expect(id.cellIndex).toBe(1);
    expect(id.batteryId).toBe('ATLNCDG9G-4HJQTEST0');
    expect(id.parsed).not.toBeNull();

    const parsed = id.parsed!;
    expect(parsed.fixed.enterpriseCode).toBe('ATLN');
    expect(parsed.fixed.assemblyFactory).toBe('宁德新能源科技有限公司');
    expect(parsed.fixed.productType).toBe('单体电池');
    expect(parsed.fixed.batteryType).toBe('钴酸锂电池');
    expect(parsed.fixed.productionDate).toBe('2026-09-16');
    expect(parsed.miCode).toBe('HJQ');
    expect(parsed.miCodeInfo).toEqual({ project: 'WPB0525S/WPB1026S', supplier: 'ATL', cellModel: '436678N' });
    expect(parsed.ladderCode).toBe('无');
    expect(parsed.variable.raw).toBe('TEST0');
  });

  it('电芯编码：梯次利用标记与未知企业', () => {
    const parsed = parseBatteryCode('XXXXCDG9G-R-HJQ12345');
    expect(isBatteryCodeInfo(parsed)).toBe(true);
    if (!isBatteryCodeInfo(parsed)) return;
    expect(parsed.ladderCode).toBe('-R');
    expect(parsed.fixed.assemblyFactory).toBe('--');
    expect(parsed.miCodeInfo.cellModel).toBe('--');

    expect(parseBatteryCode('SHORT')).toEqual({ error: '编码长度不足', raw: 'SHORT' });
  });

  it('历史记录：空记录', () => {
    const frame = parseFrames(RX_HISTORY_EMPTY).frames[0]!;
    const history = decodeHistory(frame.payload);
    expect(history.status.description).toBe('成功');
    expect(history.records).toHaveLength(0);
    expect(history.complete).toBe(true);
    expect(history.error).toBeNull();
  });

  it('历史记录：过压 / 高温（负温）/ 低温解析', () => {
    // 3 条记录：电池2过压、充电高温(-5℃)、放电低温(-12℃)
    const record = (ts: number, cellId: number, state: number, value: number) => {
      const b = [ts & 0xff, (ts >> 8) & 0xff, (ts >> 16) & 0xff, (ts >>> 24) & 0xff, cellId, state, value & 0xff, (value >> 8) & 0xff];
      return b.map((x) => x.toString(16).padStart(2, '0')).join(' ');
    };
    const payload = fromHex(
      ['00', record(1_700_000_000, 2, 0x01, 4500), record(1_700_000_100, 0, 0x40 | 3, 0xfffb), record(1_700_000_200, 0, 0x04, 0xfff4)].join(' '),
    );
    const history = decodeHistory(payload);
    expect(history.records).toHaveLength(3);

    const [overVoltage, highTemp, lowTemp] = history.records;
    expect(overVoltage!.errorType.description).toBe('电池2过压');
    expect(overVoltage!.errorType.nameKey).toBe('exception_cell_over_voltage');
    expect(overVoltage!.value).toBe(4500);
    expect(overVoltage!.isoTime).toBe(new Date(1_700_000_000 * 1000).toISOString());
    expect(history.alerts).toEqual(['电池2过压']);

    expect(highTemp!.chargeState.description).toBe('充电');
    expect(highTemp!.errorType.description).toBe('充电高温');
    expect(highTemp!.errorType.nameKey).toBe('exception_charge_high_temp');
    expect(highTemp!.value).toBe(-5);

    expect(lowTemp!.chargeState.description).toBe('放电');
    expect(lowTemp!.errorType.description).toBe('放电低温');
    expect(lowTemp!.value).toBe(-12);
  });

  it('历史记录：WPB1007ZX 过滤早于阈值的脏数据', () => {
    const payload = fromHex('00 00 00 00 00 01 01 00 00');
    const normal = decodeHistory(payload, 'WPB0525S');
    expect(normal.records).toHaveLength(1);
    expect(normal.filtered).toHaveLength(0);

    const filtered = decodeHistory(payload, 'WPB1007ZX');
    expect(filtered.records).toHaveLength(0);
    expect(filtered.filtered).toHaveLength(1);
  });

  it('snapshotToJson 保留历史读取完整性与失败原因', () => {
    const snapshot = {
      capturedAt: '',
      transport: {},
      hello: decodeHello(HELLO_PAYLOAD),
      battery: decodeBatteryInfo(parseFrames(RX_BATTERY).frames[0]!.payload),
      cells: decodeCellStatus(parseFrames(RX_CELLS).frames[0]!.payload),
      cellIds: [],
      history: { ...decodeHistory(fromHex('00')), complete: false, error: '第 2 批超时' },
      tempModel: null,
      raw: {},
    };
    const json = snapshotToJson(snapshot) as {
      history: { complete: boolean; error: string | null };
    };
    expect(json.history.complete).toBe(false);
    expect(json.history.error).toBe('第 2 批超时');
  });

  it('电芯温度阈值与型号', () => {
    const payload = fromHex('00 3C 00 EC FF 42 4A 4E 35 30 30 00');
    const model = decodeCellTempModel(payload);
    expect(model.success).toBe(true);
    expect(model.highTempThreshold).toBe(60);
    expect(model.lowTempThreshold).toBe(-20);
    expect(model.tempRange).toBe('-20℃~60℃');
    expect(model.batteryModel).toBe('BJN500');
  });

  it('长度不足时抛出可读错误', () => {
    expect(() => decodeHello(fromHex('0A 00'))).toThrow(/Hello 响应数据长度不足/);
    expect(() => decodeBatteryInfo(fromHex('00 01'))).toThrow(/电池组信息数据长度不足/);
    expect(() => decodeCellTempModel(fromHex('00 3C'))).toThrow(/长度不足/);
  });
});
