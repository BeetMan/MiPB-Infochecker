import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';
import {
  buildCommand,
  crc8,
  decodeBatteryId,
  decodeBatteryInfo,
  decodeCellStatus,
  decodeCellTempModel,
  decodeHello,
  decodeHistory,
  fromHex,
  parseFrames,
  toHex,
} from '../src/index.js';

const vectors = JSON.parse(
  readFileSync(resolve(dirname(fileURLToPath(import.meta.url)), '../../../testdata/protocol-vectors.json'), 'utf8'),
) as {
  helloPayload: string;
  hello: {
    modelId: number;
    deviceModel: string;
    deviceName: string;
    sn: string;
    chargingStatus: string;
    extra: number[];
  };
  rxBattery: string;
  rxBatteryPad: number;
  battery: Record<string, number | string>;
  rxCells: string;
  rxCellsPad: number;
  cells: { status: string; items: Array<{ index: number; temperature: number; voltage: number; current: number }> };
  rxBatteryId: string;
  batteryId: Record<string, string | number>;
  rxHistoryEmpty: string;
  rxHistoryEmptyPad: number;
  tempModelPayload: string;
  tempModel: Record<string, string | number | boolean>;
  crc: Array<{ hex: string; crc: number }>;
  commands: Array<{ cmd: number; payload: string; hex: string }>;
  cellStatusOffset: {
    payload: string;
    defaultIndexes: number[];
    start2Indexes: number[];
    singleStart2: string;
    singleIndex: number;
  };
  wpb1007zxDirtyHistory: { payload: string; normalModel: string; filterModel: string };
};

function padReport(hex: string, pad: number): Uint8Array {
  return fromHex(hex + ' 00'.repeat(pad));
}

describe('共享真机向量', () => {
  it('两端独立解析同一份输入并核对预期字段', () => {
    const hello = decodeHello(fromHex(vectors.helloPayload));
    expect(hello.modelId).toBe(vectors.hello.modelId);
    expect(hello.deviceModel).toBe(vectors.hello.deviceModel);
    expect(hello.deviceName).toBe(vectors.hello.deviceName);
    expect(hello.sn).toBe(vectors.hello.sn);
    expect(hello.chargingStatus.description).toBe(vectors.hello.chargingStatus);
    expect(hello.extra).toEqual(vectors.hello.extra);

    const battery = decodeBatteryInfo(parseFrames(padReport(vectors.rxBattery, vectors.rxBatteryPad)).frames[0]!.payload);
    expect(battery.batteryLevel).toBe(vectors.battery.batteryLevel);
    expect(battery.batteryVoltage).toBe(vectors.battery.batteryVoltage);
    expect(battery.batteryTemperature).toBe(vectors.battery.batteryTemperature);
    expect(battery.cellCount).toBe(vectors.battery.cellCount);

    const cells = decodeCellStatus(parseFrames(padReport(vectors.rxCells, vectors.rxCellsPad)).frames[0]!.payload);
    expect(cells.cells).toEqual(vectors.cells.items);

    const id = decodeBatteryId(parseFrames(fromHex(
      vectors.rxBatteryId + ' 00'.repeat(10) + ' 80' + ' 00'.repeat(28),
    )).frames[0]!.payload);
    expect(id.batteryId).toBe(vectors.batteryId.batteryId);
    expect(id.parsed?.fixed.assemblyFactory).toBe(vectors.batteryId.assemblyFactory);
    expect(id.parsed?.miCodeInfo?.cellModel).toBe(vectors.batteryId.cellModel);

    const history = decodeHistory(parseFrames(padReport(vectors.rxHistoryEmpty, vectors.rxHistoryEmptyPad)).frames[0]!.payload);
    expect(history.records).toHaveLength(0);

    const temp = decodeCellTempModel(fromHex(vectors.tempModelPayload));
    expect(temp.batteryModel).toBe(vectors.tempModel.batteryModel);
    expect(temp.tempRange).toBe(vectors.tempModel.tempRange);

    for (const item of vectors.crc) {
      expect(crc8(fromHex(item.hex))).toBe(item.crc);
    }
    for (const item of vectors.commands) {
      const payload = item.payload ? Array.from(fromHex(item.payload)) : [];
      expect(toHex(buildCommand(item.cmd, payload))).toBe(item.hex);
    }

    const offset = vectors.cellStatusOffset;
    expect(decodeCellStatus(fromHex(offset.payload)).cells.map((cell) => cell.index)).toEqual(offset.defaultIndexes);
    expect(decodeCellStatus(fromHex(offset.payload), 2).cells.map((cell) => cell.index)).toEqual(offset.start2Indexes);
    expect(decodeCellStatus(fromHex(offset.singleStart2), 2).cells[0]!.index).toBe(offset.singleIndex);

    const dirty = vectors.wpb1007zxDirtyHistory;
    expect(decodeHistory(fromHex(dirty.payload), dirty.normalModel).records).toHaveLength(1);
    expect(decodeHistory(fromHex(dirty.payload), dirty.filterModel).filtered).toHaveLength(1);
  });
});
