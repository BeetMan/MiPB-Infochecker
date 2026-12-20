import { describe, expect, it } from 'vitest';
import {
  Cmd,
  PowerBankClient,
  Resp,
  RequestAbortedError,
  buildCommand,
  buildHello,
  fromHex,
  padReport,
  parseFrames,
  snapshotToJson,
  toHex,
  type HidTransport,
} from '../src/index.js';

const HELLO_PAYLOAD = fromHex('0A 00 30 30 30 30 30 2F 44 45 4D 4F 30 30 30 30 30 30 30 30 30 31 00 00 00 00 01');
const BATTERY_PAYLOAD = fromHex('00 01 00 00 64 00 00 00 00 02 00 11 64 18 78 11 09 01');
const CELL_PAYLOAD = fromHex('00 18 78 11 08 01');
const CELL_ID_PAYLOAD = fromHex('00 01 41 54 4C 4E 43 44 47 39 47 2D 34 48 4A 51 54 45 53 54 30');

function frame(cmd: number, payload: Uint8Array): Uint8Array {
  const out = new Uint8Array(64);
  out.set(buildCommand(cmd, payload));
  return out;
}

interface FakeHistoryRecord {
  ts: number;
  cellId: number;
  state: number;
  value: number;
}

type HistoryFault = 'silent' | { status: number };

interface FakeOptions {
  /** 指定命令不响应 */
  silent?: number[];
  /** 指定命令首次返回 CRC 错误帧 */
  corruptOnce?: number[];
  /** 历史记录条数（模拟 device 侧） */
  historyRecords?: number;
  respondDelayMs?: number;
  /** 电芯数量（默认为 1，按请求范围切片返回） */
  cellCount?: number;
  /** 分电芯状态完整 payload（状态字节 + 每个电芯 5 字节），按请求范围切片返回 */
  cellPayload?: Uint8Array;
  /** 直接指定历史记录列表（默认为 historyRecords 条合成记录） */
  history?: FakeHistoryRecord[];
  /** 历史请求起始序号 → 故障 */
  historyFaults?: Record<number, HistoryFault>;
  /** 每次请求写出时回调（可模拟任意命令的断连） */
  onRequest?: (cmd: number) => void;
  /** 每次历史请求写出时回调（测试可用它模拟断连） */
  onHistoryRequest?: (start: number) => void;
}

/** 模拟充电宝固件的回环设备 */
class FakeDevice implements HidTransport {
  readonly written: Uint8Array[] = [];
  closed = false;
  private handler: ((data: Uint8Array) => void) | undefined;
  private readonly corrupted = new Set<number>();
  productName = 'XiaomiPowerBank';
  vendorId = 0x2717;
  productId = 0x5116;
  /** Hello 响应第 22 字节的充电状态：0 空闲 / 1 充电 / 2 放电 */
  helloChargeCode = 0;

  constructor(private readonly options: FakeOptions = {}) {}

  onReport(handler: (data: Uint8Array) => void): () => void {
    this.handler = handler;
    return () => {
      this.handler = undefined;
    };
  }

  async write(data: Uint8Array): Promise<void> {
    this.written.push(data.slice());
    const { frames } = parseFrames(data);
    const request = frames[0];
    if (!request) return;
    this.options.onRequest?.(request.cmd);
    if (this.options.silent?.includes(request.cmd)) return;

    const respond = (payload: Uint8Array, cmd: number) => {
      const response = frame(cmd, payload);
      if (this.options.corruptOnce?.includes(cmd) && !this.corrupted.has(cmd)) {
        this.corrupted.add(cmd);
        response[response[2]! + 3] ^= 0xff; // 破坏 CRC
      }
      this.handler?.(response);
    };
    const delay = this.options.respondDelayMs ?? 1;

    switch (request.cmd) {
      case Cmd.Hello: {
        const payload = HELLO_PAYLOAD.slice();
        payload[22] = this.helloChargeCode;
        setTimeout(() => respond(payload, Resp.Hello), delay);
        break;
      }
      case Cmd.GetBatteryInfo:
        setTimeout(() => respond(BATTERY_PAYLOAD, Resp.BatteryInfo), delay);
        break;
      case Cmd.GetCellStatus: {
        // 响应不含起始编号：按请求范围切片返回对应数量的电芯。
        const start = request.payload[0] ?? 1;
        const end = request.payload[1] ?? start;
        const source = this.options.cellPayload ?? CELL_PAYLOAD;
        const total = this.options.cellCount ?? Math.max(1, Math.floor((source.length - 1) / 5));
        const first = Math.max(1, start);
        const last = Math.min(end, total);
        const count = Math.max(0, last - first + 1);
        const payload = new Uint8Array(1 + count * 5);
        payload[0] = source[0] ?? 0;
        for (let i = 0; i < count; i++) {
          const at = 1 + (first - 1 + i) * 5;
          payload.set(source.subarray(at, at + 5), 1 + i * 5);
        }
        setTimeout(() => respond(payload, Resp.CellStatus), delay);
        break;
      }
      case Cmd.GetBatteryId:
        setTimeout(() => respond(CELL_ID_PAYLOAD, Resp.BatteryId), delay);
        break;
      case Cmd.GetCellTempModel:
        setTimeout(() => respond(fromHex('00 3C 00 EC FF 42 4A 4E 35 30 30'), Resp.CellTempModel), delay);
        break;
      case Cmd.GetHistory: {
        const start = request.payload[0]! | (request.payload[1]! << 8);
        const end = request.payload[2]! | (request.payload[3]! << 8);
        this.options.onHistoryRequest?.(start);
        const fault = this.options.historyFaults?.[start];
        if (fault === 'silent') return;
        if (fault && typeof fault === 'object') {
          setTimeout(() => respond(new Uint8Array([fault.status]), Resp.History), delay);
          break;
        }
        const list =
          this.options.history ??
          Array.from({ length: this.options.historyRecords ?? 2 }, (_, i) => ({
            ts: 1_800_000_000 + i + 1, // 高于 WPB1007ZX 脏数据阈值
            cellId: 1,
            state: 0x01,
            value: 0x119c,
          }));
        const last = Math.min(end, list.length);
        const payload = new Uint8Array(1 + Math.max(0, last - start + 1) * 8);
        let at = 1;
        for (let i = start; i <= last; i++) {
          const r = list[i - 1]!;
          payload.set(
            [
              r.ts & 0xff,
              (r.ts >> 8) & 0xff,
              (r.ts >> 16) & 0xff,
              (r.ts >>> 24) & 0xff,
              r.cellId,
              r.state,
              r.value & 0xff,
              (r.value >> 8) & 0xff,
            ],
            at,
          );
          at += 8;
        }
        setTimeout(() => respond(payload, Resp.History), delay);
        break;
      }
      default:
        break;
    }
  }

  close(): void {
    this.closed = true;
  }
}

const newClient = (device: FakeDevice, options = {}) =>
  new PowerBankClient(device, { backoffBaseMs: 1, ...options });

describe('PowerBankClient', () => {
  it('readAll 一次性读取全部信息', async () => {
    const device = new FakeDevice();
    const client = newClient(device);
    const snapshot = await client.readAll({ delayMs: 0 });

    expect(snapshot.hello.deviceModel).toBe('WPB0525S');
    expect(snapshot.hello.sn).toBe('00000/DEMO0000000001');
    expect(snapshot.battery.batteryLevel).toBe(100);
    expect(snapshot.battery.historyErrorCount).toBe(2);
    expect(snapshot.cells.cells).toHaveLength(1);
    expect(snapshot.cellIds[0]!.batteryId).toBe('ATLNCDG9G-4HJQTEST0');
    expect(snapshot.history!.records).toHaveLength(2);
    expect(snapshot.history!.records[0]!.timestamp).toBeGreaterThan(snapshot.history!.records[1]!.timestamp);
    expect(snapshot.history!.complete).toBe(true);
    expect(snapshot.history!.error).toBeNull();
    // 型号 ID 10 ≤ 14，默认不查询温度阈值
    expect(snapshot.tempModel).toBeNull();
    expect(snapshot.raw['0x11']).toBeTruthy();
    expect(client.deviceModel).toBe('WPB0525S');
    client.dispose();
  });

  it('tempModel=always 时查询温度阈值', async () => {
    const client = newClient(new FakeDevice());
    const snapshot = await client.readAll({ delayMs: 0, tempModel: 'always' });
    expect(snapshot.tempModel).toEqual(
      expect.objectContaining({ success: true, highTempThreshold: 60, lowTempThreshold: -20, batteryModel: 'BJN500' }),
    );
    client.dispose();
  });

  it('历史记录分批拉取（每批 7 条）并去重', async () => {
    const device = new FakeDevice({ historyRecords: 20 });
    const client = newClient(device);
    const history = await client.getHistory(20);
    const historyRequests = device.written.filter((w) => w[1] === Cmd.GetHistory);
    expect(historyRequests).toHaveLength(3); // ceil(20/7)
    expect(history.records).toHaveLength(20);
    const timestamps = history.records.map((r) => r.timestamp);
    expect(new Set(timestamps).size).toBe(20);
    client.dispose();
  });

  it('超时后重试，最终成功', async () => {
    const device = new FakeDevice({ silent: [Cmd.GetBatteryInfo] });
    const client = newClient(device);
    // 第一次请求超时，随后恢复响应
    const promise = client.getBatteryInfo();
    setTimeout(() => {
      device['options'].silent = [];
    }, 15);
    const info = await promise;
    expect(info.batteryLevel).toBe(100);
    expect(device.written.filter((w) => w[1] === Cmd.GetBatteryInfo).length).toBeGreaterThan(1);
    client.dispose();
  });

  it('重试耗尽后抛出超时错误', async () => {
    const device = new FakeDevice({ silent: [Cmd.GetBatteryInfo] });
    const client = newClient(device, { retries: 2 });
    await expect(client.request(Cmd.GetBatteryInfo, [], { timeoutMs: 10 })).rejects.toThrow(/请求超时/);
    expect(device.written).toHaveLength(2);
    client.dispose();
  });

  it('CRC 错误帧会被拒绝并重试', async () => {
    const device = new FakeDevice({ corruptOnce: [Resp.BatteryInfo] });
    const client = newClient(device);
    const info = await client.getBatteryInfo();
    expect(info.batteryHealth).toBe(100);
    expect(device.written.filter((w) => w[1] === Cmd.GetBatteryInfo)).toHaveLength(2);
    client.dispose();
  });

  it('可容忍的 CRC 错误（WPB1007ZX 历史记录）不重试', async () => {
    const device = new FakeDevice({ corruptOnce: [Resp.History], historyRecords: 1 });
    const client = newClient(device);
    client.deviceModel = 'WPB1007ZX';
    const history = await client.getHistory(1);
    expect(history.records).toHaveLength(1);
    expect(device.written.filter((w) => w[1] === Cmd.GetHistory)).toHaveLength(1);
    client.dispose();
  });

  it('保活按间隔发送 Hello', async () => {
    const device = new FakeDevice();
    const client = newClient(device);
    client.startKeepalive(10);
    await new Promise((r) => setTimeout(r, 45));
    client.stopKeepalive();
    const hellos = device.written.filter((w) => w[1] === Cmd.Hello);
    expect(hellos.length).toBeGreaterThanOrEqual(3);
    expect(toHex(hellos[0]!.subarray(0, 2))).toBe('A500');
    client.dispose();
  });

  it('disconnect 发送断开命令并关闭传输层', async () => {
    const device = new FakeDevice();
    const client = newClient(device);
    await client.disconnect();
    const last = device.written.at(-1)!;
    expect(toHex(last.subarray(0, 4))).toBe('A50500' + toHex(buildCommand(Cmd.Disconnect).subarray(3, 4)));
    expect(device.closed).toBe(true);
    client.dispose();
  });

  it('sendRaw 发送补零后的原始帧', async () => {
    const device = new FakeDevice();
    const client = newClient(device);
    await client.sendRaw('A5 01 00 9D');
    expect(device.written[0]!.length).toBe(32);
    expect(toHex(device.written[0]!.subarray(0, 4))).toBe('A501009D');
    client.dispose();
  });

  it('abortAll 取消在途请求', async () => {
    const device = new FakeDevice({ silent: [Cmd.GetBatteryInfo] });
    const client = newClient(device);
    const promise = client.request(Cmd.GetBatteryInfo, [], { timeoutMs: 1000 });
    client.abortAll(new Error('设备已断开'));
    await expect(promise).rejects.toThrow('设备已断开');
    client.dispose();
  });

  it('Hello 帧时间戳可通过 now 注入', async () => {
    const device = new FakeDevice();
    const client = newClient(device, { now: () => 1_700_000_000 });
    await client.hello();
    expect(toHex(device.written[0]!)).toBe(toHex(buildHello(1_700_000_000)));
    client.dispose();
  });

  it('padReport 保持 32 字节输出报告', () => {
    expect(padReport(fromHex('A5 01 00 9D')).length).toBe(32);
  });

  it('分电芯编号按请求 start 推算（2～2、2～3、1～全部）', async () => {
    // 与 Rust client.rs 的 three_cell_payload 相同的输入向量：3 颗电芯
    const device = new FakeDevice({ cellPayload: fromHex('00 18 78 11 08 01 F6 70 11 9C FF 14 30 11 0A 00') });
    const client = newClient(device);

    // 响应不带起始编号：查询 2～2 只回一条，编号也必须是 2。
    const single = await client.getCellStatus(2, 2);
    expect(single.cells).toHaveLength(1);
    expect(single.cells[0]!.index).toBe(2);
    expect(single.cells[0]!.temperature).toBe(-10);
    expect(single.cells[0]!.voltage).toBe(4464);

    const pair = await client.getCellStatus(2, 3);
    expect(pair.cells.map((c) => c.index)).toEqual([2, 3]);
    expect(pair.cells[1]!.voltage).toBe(4400);

    const all = await client.getCellStatus(1, 3);
    expect(all.cells.map((c) => c.index)).toEqual([1, 2, 3]);
    expect(all.cells[0]!.voltage).toBe(4472);

    const ranges = device.written.filter((w) => w[1] === Cmd.GetCellStatus).map((w) => [w[3], w[4]]);
    expect(ranges).toEqual([
      [2, 2],
      [2, 3],
      [1, 3],
    ]);
    client.dispose();
  });

  it('历史第二批返回失败码：保留首批 7 条并标记读取不完整', async () => {
    const device = new FakeDevice({ historyRecords: 8, historyFaults: { 8: { status: 1 } } });
    const client = newClient(device);

    const history = await client.getHistory(8);
    expect(history.records).toHaveLength(7);
    expect(history.complete).toBe(false);
    expect(history.status.code).toBe(1);
    expect(history.error).toContain('第 2 批');
    expect(history.error).toContain('状态码 1');
    expect(history.records[0]!.timestamp).toBe(1_800_000_007);
    client.dispose();
  });

  it(
    '历史第二批超时：保留首批 7 条并给出超时原因',
    async () => {
      const device = new FakeDevice({ historyRecords: 8, historyFaults: { 8: 'silent' } });
      const client = newClient(device, { retries: 1 });

      const history = await client.getHistory(8);
      expect(history.records).toHaveLength(7);
      expect(history.complete).toBe(false);
      expect(history.status.code).toBe(0); // 沿用上一批设备状态，不伪造失败码
      expect(history.error).toContain('超时');
      expect(history.error).toContain('第 2 批');
      client.dispose();
    },
    10_000,
  );

  it('历史第二批断连：RequestAbortedError 继续上报给连接层', async () => {
    let client!: PowerBankClient;
    const device = new FakeDevice({
      historyRecords: 8,
      onHistoryRequest: (start) => {
        if (start === 8) setTimeout(() => client.abortAll(new RequestAbortedError('设备已断开')), 0);
      },
    });
    client = newClient(device);

    await expect(client.getHistory(8)).rejects.toThrow('设备已断开');
    expect(device.written.filter((w) => w[1] === Cmd.GetHistory)).toHaveLength(2);
    client.dispose();
  });

  it('历史去重时同步去除重复提醒', async () => {
    const records: FakeHistoryRecord[] = Array.from({ length: 8 }, (_, i) => ({
      ts: 1_800_000_000 + i * 100,
      cellId: 2,
      state: 0x01,
      value: 4500 + i,
    }));
    records[7] = { ...records[0]! };
    const device = new FakeDevice({ history: records });
    const client = newClient(device);

    const history = await client.getHistory(8);
    expect(history.complete).toBe(true);
    expect(history.error).toBeNull();
    expect(history.records).toHaveLength(7);
    expect(history.alerts).toEqual(['电池2过压']);
    client.dispose();
  });

  it('首次连接已握手时首读复用，后续完整刷新更新 Hello 充电状态', async () => {
    const device = new FakeDevice();
    const client = newClient(device);
    const helloWrites = () => device.written.filter((w) => w[1] === Cmd.Hello).length;

    await client.hello();
    const first = await client.readAll({ delayMs: 0 });
    expect(first.hello.chargingStatus.description).toBe('空闲');
    expect(helloWrites()).toBe(1); // 首读复用已握手结果，不重复握手

    device.helloChargeCode = 1;
    const second = await client.readAll({ delayMs: 0 });
    expect(second.hello.chargingStatus.code).toBe(1);
    expect(second.hello.chargingStatus.description).toBe('充电');
    expect(helloWrites()).toBe(2);

    const json = snapshotToJson(second) as { device: { chargingStatus: { code: number; description: string } } };
    expect(json.device.chargingStatus.code).toBe(1);
    expect(json.device.chargingStatus.description).toBe('充电');
    client.dispose();
  });

  it('保活与主动读取分开：保活不改写 Hello 缓存，完整刷新仍会主动握手', async () => {
    const device = new FakeDevice();
    const client = newClient(device);
    const helloWrites = () => device.written.filter((w) => w[1] === Cmd.Hello).length;

    await client.hello();
    await client.readAll({ delayMs: 0 });
    device.helloChargeCode = 2;
    client.startKeepalive(10);
    await new Promise((r) => setTimeout(r, 45));
    client.stopKeepalive();
    expect(helloWrites()).toBeGreaterThan(1);
    expect(client.lastHello?.chargingStatus.code).toBe(0);

    const before = helloWrites();
    const refreshed = await client.readAll({ delayMs: 0 });
    expect(refreshed.hello.chargingStatus.code).toBe(2);
    expect(refreshed.hello.chargingStatus.description).toBe('放电');
    expect(helloWrites()).toBe(before + 1);
    client.dispose();
  });

  it('分页间隔拔出：第一批后断连，第二批不再写入并上报 RequestAbortedError', async () => {
    let client!: PowerBankClient;
    const device = new FakeDevice({
      historyRecords: 8,
      onHistoryRequest: (start) => {
        if (start === 1) {
          // 第一批已返回、两批之间的 200ms 间隔内拔出设备。
          setTimeout(() => client.abortAll(new RequestAbortedError('USB 已拔出')), 30);
        }
      },
    });
    client = newClient(device, { retries: 3, backoffBaseMs: 10 });

    const error = await client.getHistory(8).catch((reason: unknown) => reason);
    expect(error).toBeInstanceOf(RequestAbortedError);
    expect((error as Error).message).toContain('USB 已拔出');
    expect(device.written.filter((w) => w[1] === Cmd.GetHistory)).toHaveLength(1);

    // 终态保留：断开后的后续请求直接失败，不再写入传输层。
    const writesBefore = device.written.length;
    await expect(client.getBatteryInfo()).rejects.toBeInstanceOf(RequestAbortedError);
    expect(device.written).toHaveLength(writesBefore);
    client.dispose();
  });

  it('readAll 可选温度型号查询遇到断连时继续上报 RequestAbortedError', async () => {
    let client!: PowerBankClient;
    const device = new FakeDevice({
      onRequest: (cmd) => {
        if (cmd === Cmd.GetCellTempModel) {
          setTimeout(() => client.abortAll(new RequestAbortedError('USB 已拔出')), 0);
        }
      },
    });
    client = newClient(device, { retries: 3, backoffBaseMs: 1 });

    await expect(client.readAll({ delayMs: 0, tempModel: 'always' })).rejects.toBeInstanceOf(RequestAbortedError);
    expect(device.written.filter((w) => w[1] === Cmd.GetCellTempModel)).toHaveLength(1);
    client.dispose();
  });
});
