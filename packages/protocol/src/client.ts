import {
  BACKOFF_BASE_MS,
  Cmd,
  HISTORY_BATCH_SIZE,
  KEEPALIVE_INTERVAL_MS,
  RESPONSE_FOR,
  RETRIES,
  Resp,
  TEMP_MODEL_MIN_MODEL_ID,
  Timeouts,
  WPB1007ZX_MODEL,
} from './constants.js';
import { decodeBatteryId, decodeBatteryInfo, decodeCellStatus, decodeCellTempModel, decodeHello, decodeHistory } from './decoders.js';
import { buildCommand, buildHello, fromHex, padReport, parseFrames, toHex, type ParsedFrame } from './frame.js';
import type {
  BatteryInfo,
  CellIdInfo,
  CellStatus,
  CellTempModel,
  DeviceSnapshot,
  HelloInfo,
  HistoryRecord,
  HistoryResult,
} from './types.js';

/** 与平台无关的 HID 传输层：CLI（node-hid）、Web（WebHID）、本地桥接（WebSocket）均实现此接口 */
export interface HidTransport {
  /** 发送一个输出报告（32 字节帧，调用方保证已补零） */
  write(frame: Uint8Array): Promise<void> | void;
  /** 注册输入报告回调，返回的函数用于取消注册 */
  onReport(handler: (data: Uint8Array) => void): () => void;
  close(): Promise<void> | void;
  readonly productName?: string;
  readonly vendorId?: number;
  readonly productId?: number;
}

export interface FrameEvent {
  direction: 'tx' | 'rx';
  /** 接收方向为解析后的帧；发送方向为 null（发送帧由调用方构造） */
  frame: ParsedFrame | null;
  raw: Uint8Array;
  hex: string;
  at: number;
}

export interface ClientOptions {
  log?: (message: string) => void;
  onFrame?: (event: FrameEvent) => void;
  /** 当前时间（秒），便于测试注入 */
  now?: () => number;
  helloOffsetSec?: number;
  retries?: number;
  backoffBaseMs?: number;
  /** 是否容忍某响应帧 CRC 错误（默认仅 WPB1007ZX 的历史记录帧） */
  tolerateCrcError?: (cmd: number, deviceModel: string) => boolean;
}

const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/** 请求被主动取消（设备拔出、断开连接、释放客户端）。此类错误不会触发重试。 */
export class RequestAbortedError extends Error {
  constructor(message = '请求已取消') {
    super(message);
    this.name = 'RequestAbortedError';
  }
}

class PendingRequest {
  readonly promise: Promise<ParsedFrame>;
  settled = false;
  private resolveFn!: (frame: ParsedFrame) => void;
  private rejectFn!: (error: Error) => void;
  private timer: ReturnType<typeof setTimeout> | undefined;

  constructor(
    readonly expect: readonly number[],
    timeoutMs: number,
    private readonly onSettle: (req: PendingRequest) => void,
  ) {
    this.promise = new Promise<ParsedFrame>((resolve, reject) => {
      this.resolveFn = resolve;
      this.rejectFn = reject;
    });
    // 避免无人 await 时产生 unhandled rejection（调用方始终会 await）
    this.promise.catch(() => {});
    this.timer = setTimeout(() => this.reject(new Error(`请求超时 (${timeoutMs}ms)`)), timeoutMs);
  }

  resolve(frame: ParsedFrame): void {
    if (this.settled) return;
    this.settled = true;
    clearTimeout(this.timer);
    this.onSettle(this);
    this.resolveFn(frame);
  }

  reject(error: Error): void {
    if (this.settled) return;
    this.settled = true;
    clearTimeout(this.timer);
    this.onSettle(this);
    this.rejectFn(error);
  }
}

export class PowerBankClient {
  private readonly pending = new Map<number, PendingRequest[]>();
  private readonly lastRaw = new Map<number, string>();
  private readonly offReport: () => void;
  private keepaliveTimer: ReturnType<typeof setInterval> | undefined;
  private disposed = false;
  /** 断连 / 主动取消后的终态：后续请求和发送直接失败，不再访问传输层。 */
  private abortError: RequestAbortedError | null = null;

  /** 最近一次 Hello 得到的机身型号（用于历史记录兼容处理） */
  deviceModel = '';
  /** 最近一次 Hello 信息 */
  lastHello: HelloInfo | null = null;
  /** 显式 hello() 之后、尚未被完整读取复用的结果（首读复用以避免重复握手） */
  private helloFresh = false;

  constructor(
    private readonly transport: HidTransport,
    private readonly options: ClientOptions = {},
  ) {
    this.offReport = transport.onReport((data) => this.handleReport(data));
  }

  private get retries(): number {
    return this.options.retries ?? RETRIES;
  }

  private get backoffBaseMs(): number {
    return this.options.backoffBaseMs ?? BACKOFF_BASE_MS;
  }

  private log(message: string): void {
    this.options.log?.(message);
  }

  private emit(direction: 'tx' | 'rx', raw: Uint8Array, frame: ParsedFrame | null): void {
    this.options.onFrame?.({ direction, frame, raw, hex: toHex(raw), at: Date.now() });
  }

  private handleReport(data: Uint8Array): void {
    const { frames } = parseFrames(data);
    if (frames.length === 0 && data.length > 0 && data[0] === 0xa5) {
      this.log(`收到不完整帧：${toHex(data)}`);
    }
    for (const frame of frames) {
      this.emit('rx', frame.raw, frame);
      this.lastRaw.set(frame.cmd, toHex(frame.raw));
      const queue = this.pending.get(frame.cmd);
      const request = queue?.[0];
      if (!request) continue;
      if (!frame.crcOk) {
        const tolerate = this.options.tolerateCrcError ?? ((cmd, model) => model === WPB1007ZX_MODEL && cmd === Resp.History);
        if (!tolerate(frame.cmd, this.deviceModel)) {
          request.reject(
            new Error(
              `CRC 校验失败：帧内 0x${frame.crc.toString(16).toUpperCase().padStart(2, '0')}，计算 0x${this.crcOf(frame)}`,
            ),
          );
          continue;
        }
        this.log(`⚠️ 忽略 CRC 错误（命令 0x${frame.cmd.toString(16)}）`);
      }
      request.resolve(frame);
    }
  }

  private crcOf(frame: ParsedFrame): string {
    // 仅用于日志：重新计算该帧 CRC
    let crc = 0;
    const body = frame.raw.subarray(0, frame.raw.length - 1);
    for (const b of body) {
      crc ^= b;
      for (let i = 0; i < 8; i++) crc = crc & 0x80 ? ((crc << 1) ^ 0x07) & 0xff : (crc << 1) & 0xff;
    }
    return crc.toString(16).toUpperCase().padStart(2, '0');
  }

  private register(request: PendingRequest): void {
    for (const cmd of request.expect) {
      const queue = this.pending.get(cmd) ?? [];
      queue.push(request);
      this.pending.set(cmd, queue);
    }
  }

  private unregister(request: PendingRequest): void {
    for (const cmd of request.expect) {
      const queue = this.pending.get(cmd);
      if (!queue) continue;
      const index = queue.indexOf(request);
      if (index >= 0) queue.splice(index, 1);
      if (queue.length === 0) this.pending.delete(cmd);
    }
  }

  private terminalError(): RequestAbortedError | null {
    // dispose() 也会通过 abortAll 记录终态；优先保留最先发生的断连原因。
    if (this.abortError) return this.abortError;
    if (this.disposed) return new RequestAbortedError('客户端已释放');
    return null;
  }

  private recordAbort(error: RequestAbortedError): void {
    this.stopKeepalive();
    if (!this.abortError) this.abortError = error;
  }

  /** 发送请求并等待对应响应帧（超时重试 + 指数退避） */
  async request(
    cmd: number,
    payload: Uint8Array | number[] = [],
    opts: { timeoutMs?: number; retries?: number; expect?: readonly number[] } = {},
  ): Promise<ParsedFrame> {
    const initialTerminal = this.terminalError();
    if (initialTerminal) throw initialTerminal;
    const timeoutMs = opts.timeoutMs ?? Timeouts.batteryInfo;
    const retries = opts.retries ?? this.retries;
    const expect = opts.expect ?? RESPONSE_FOR[cmd] ?? [];
    const frame = cmd === Cmd.Hello ? buildHello(this.options.now?.() ?? Math.floor(Date.now() / 1000), this.options.helloOffsetSec) : padReport(buildCommand(cmd, payload));

    let lastError: Error = new Error('请求失败');
    for (let attempt = 1; attempt <= retries; attempt++) {
      const terminal = this.terminalError();
      if (terminal) throw terminal;
      const request = new PendingRequest(expect, timeoutMs, (req) => this.unregister(req));
      this.register(request);
      try {
        this.emit('tx', frame, null);
        await this.transport.write(frame);
        return await request.promise;
      } catch (error) {
        request.reject(error instanceof Error ? error : new Error(String(error)));
        if (error instanceof RequestAbortedError) {
          // 主动取消 / 传输层已关闭：记录终态，后续分页或请求不再写入。
          this.recordAbort(error);
          throw error;
        }
        const terminal = this.terminalError();
        if (terminal) throw terminal;
        lastError = error instanceof Error ? error : new Error(String(error));
        if (attempt < retries) {
          const delay = this.backoffBaseMs * 2 ** (attempt - 1);
          this.log(`命令 0x${cmd.toString(16)} 第 ${attempt} 次失败（${lastError.message}），${delay}ms 后重试`);
          await sleep(delay);
          const afterSleep = this.terminalError();
          if (afterSleep) throw afterSleep;
        }
      }
    }
    throw lastError;
  }

  /** 直接发送原始帧（调试台用），不等待响应 */
  async sendRaw(frame: Uint8Array | string): Promise<void> {
    const terminal = this.terminalError();
    if (terminal) throw terminal;
    const bytes = typeof frame === 'string' ? fromHex(frame) : frame;
    const padded = padReport(bytes);
    this.emit('tx', padded, null);
    try {
      await this.transport.write(padded);
    } catch (error) {
      if (error instanceof RequestAbortedError) this.recordAbort(error);
      throw error;
    }
  }

  /** 握手：获取型号、SN、充电状态 */
  async hello(timeoutMs: number = Timeouts.hello): Promise<HelloInfo> {
    const frame = await this.request(Cmd.Hello, [], { timeoutMs });
    const info = decodeHello(frame.payload);
    this.lastHello = info;
    this.deviceModel = info.deviceModel;
    this.helloFresh = true;
    this.log(`握手成功：${info.deviceName}（${info.deviceModel}），SN ${info.sn}`);
    return info;
  }

  /** 电池组信息：电量、健康度、循环次数、温度、电压、电流 */
  async getBatteryInfo(): Promise<BatteryInfo> {
    const frame = await this.request(Cmd.GetBatteryInfo, [], { timeoutMs: Timeouts.batteryInfo });
    return decodeBatteryInfo(frame.payload);
  }

  /** 分电芯状态（默认查询第 1 颗；只给 start 时查询该颗） */
  async getCellStatus(start = 1, end: number = start): Promise<CellStatus> {
    const frame = await this.request(Cmd.GetCellStatus, [start & 0xff, end & 0xff], { timeoutMs: Timeouts.cellStatus });
    return decodeCellStatus(frame.payload, start);
  }

  /** 单个电芯编码 */
  async getBatteryId(cellIndex: number): Promise<CellIdInfo> {
    const frame = await this.request(Cmd.GetBatteryId, [cellIndex & 0xff], { timeoutMs: Timeouts.batteryId });
    return decodeBatteryId(frame.payload);
  }

  /** 电芯温度阈值与型号（部分型号支持） */
  async getCellTempModel(): Promise<CellTempModel> {
    const frame = await this.request(Cmd.GetCellTempModel, [], { timeoutMs: Timeouts.cellTempModel });
    return decodeCellTempModel(frame.payload);
  }

  /** 历史异常记录：按 7 条一批分页拉取，按时间倒序去重 */
  async getHistory(total: number, batchSize = HISTORY_BATCH_SIZE): Promise<HistoryResult> {
    const records: HistoryRecord[] = [];
    const filtered: HistoryRecord[] = [];
    const alerts: string[] = [];
    const seen = new Set<string>();
    const seenAlerts = new Set<string>();
    let status = { code: 0, description: '成功' };
    let raw: Uint8Array = new Uint8Array(0);
    const size = Math.max(1, Math.floor(batchSize));
    const batches = Math.ceil(total / size);
    let complete = true;
    let error: string | null = null;

    for (let b = 0; b < batches; b++) {
      const start = b * size + 1;
      const end = Math.min((b + 1) * size, total);
      let frame: ParsedFrame;
      try {
        frame = await this.request(
          Cmd.GetHistory,
          [start & 0xff, (start >> 8) & 0xff, end & 0xff, (end >> 8) & 0xff],
          { timeoutMs: Timeouts.historyBatch },
        );
      } catch (err) {
        // 实际断连 / 主动取消必须继续上报给连接层，不能伪装成「部分成功」。
        if (err instanceof RequestAbortedError) throw err;
        complete = false;
        error = `第 ${b + 1} 批读取失败：${err instanceof Error ? err.message : String(err)}`;
        break;
      }
      let result: HistoryResult;
      try {
        result = decodeHistory(frame.payload, this.deviceModel);
      } catch (err) {
        complete = false;
        error = `第 ${b + 1} 批解析失败：${err instanceof Error ? err.message : String(err)}`;
        break;
      }
      raw = frame.payload;
      status = result.status;
      if (result.status.code !== 0) {
        complete = false;
        error = `第 ${b + 1} 批返回失败状态：${result.status.description}（状态码 ${result.status.code}）`;
        break;
      }

      for (const record of result.records) {
        const key = `${record.timestamp}_${record.cellId}_${record.errorType.code}`;
        if (seen.has(key)) continue;
        seen.add(key);
        // 提醒由有效记录派生；重复记录被跳过时，对应提醒也不再重复。
        const description = record.statusDescription;
        if (description && !seenAlerts.has(description)) {
          seenAlerts.add(description);
          alerts.push(description);
        }
        records.push(record);
      }
      filtered.push(...result.filtered);
      if (b < batches - 1) await sleep(200);
    }

    records.sort((a, b) => b.timestamp - a.timestamp);
    return { status, records: records.slice(0, total), filtered, alerts, complete, error, raw };
  }

  /** 一次性读取全部信息 */
  async readAll(
    options: { history?: boolean; tempModel?: 'auto' | 'always' | 'never'; delayMs?: number; hello?: HelloInfo } = {},
  ): Promise<DeviceSnapshot> {
    const delay = options.delayMs ?? 30;
    let hello: HelloInfo;
    if (options.hello) {
      hello = options.hello;
      this.lastHello = hello;
      if (hello.deviceModel) this.deviceModel = hello.deviceModel;
      this.helloFresh = false;
    } else if (this.helloFresh && this.lastHello) {
      hello = this.lastHello;
      this.helloFresh = false;
    } else {
      hello = await this.hello();
      // 本次完整读取已经使用了这次握手，下一次完整刷新仍需重新握手更新充电状态。
      this.helloFresh = false;
    }
    const battery = await this.getBatteryInfo();
    await sleep(delay);

    const cellCount = Math.max(1, battery.cellCount);
    const cells = await this.getCellStatus(1, cellCount);
    await sleep(delay);

    const cellIds: CellIdInfo[] = [];
    for (let index = 1; index <= cellCount; index++) {
      cellIds.push(await this.getBatteryId(index));
      await sleep(delay);
    }

    let history: HistoryResult | null = null;
    if (options.history !== false && battery.historyErrorCount > 0) {
      history = await this.getHistory(battery.historyErrorCount);
      await sleep(delay);
    }

    let tempModel: CellTempModel | null = null;
    const mode = options.tempModel ?? 'auto';
    const shouldQuery = mode === 'always' || (mode === 'auto' && hello.modelId > TEMP_MODEL_MIN_MODEL_ID);
    if (shouldQuery) {
      try {
        tempModel = await this.getCellTempModel();
      } catch (error) {
        // 断连 / 取消不是可忽略的型号不支持，继续上报给连接层。
        if (error instanceof RequestAbortedError) throw error;
        this.log(`电芯温度阈值与型号查询失败：${(error as Error).message}`);
      }
    }

    const raw: Record<string, string> = {};
    for (const [cmd, hex] of this.lastRaw) raw[`0x${cmd.toString(16).padStart(2, '0')}`] = hex;

    return {
      capturedAt: new Date().toISOString(),
      transport: {
        productName: this.transport.productName,
        vendorId: this.transport.vendorId,
        productId: this.transport.productId,
      },
      hello,
      battery,
      cells,
      cellIds,
      history,
      tempModel,
      raw,
    };
  }

  /** 启动保活（默认每 15 秒发送一次 Hello，与官方一致） */
  startKeepalive(intervalMs = KEEPALIVE_INTERVAL_MS): void {
    if (this.keepaliveTimer || this.disposed || this.abortError) return;
    this.keepaliveTimer = setInterval(() => {
      if (this.disposed || this.abortError) return;
      const frame = buildHello(this.options.now?.() ?? Math.floor(Date.now() / 1000), this.options.helloOffsetSec);
      this.emit('tx', frame, null);
      void Promise.resolve(this.transport.write(frame)).catch((error: unknown) => {
        this.log(`保活发送失败：${(error as Error).message}`);
      });
    }, intervalMs);
  }

  stopKeepalive(): void {
    if (!this.keepaliveTimer) return;
    clearInterval(this.keepaliveTimer);
    this.keepaliveTimer = undefined;
  }

  /** 通知设备退出数据传输模式并关闭连接 */
  async disconnect(): Promise<void> {
    this.stopKeepalive();
    try {
      const frame = padReport(buildCommand(Cmd.Disconnect));
      this.emit('tx', frame, null);
      await this.transport.write(frame);
    } catch (error) {
      this.log(`发送断开命令失败：${(error as Error).message}`);
    }
    this.abortAll(new RequestAbortedError('设备已断开，取消请求'));
    try {
      await this.transport.close();
    } catch (error) {
      this.log(`关闭连接失败：${(error as Error).message}`);
    }
  }

  /** 取消所有在途请求（设备拔出时调用） */
  abortAll(reason: Error | string): void {
    const error = reason instanceof RequestAbortedError ? reason : new RequestAbortedError(typeof reason === 'string' ? reason : reason.message);
    this.recordAbort(error);
    const terminal = this.abortError ?? error;
    for (const queue of [...this.pending.values()]) {
      for (const request of [...queue]) request.reject(terminal);
    }
    this.pending.clear();
  }

  /** 释放资源（不再接收报告） */
  dispose(): void {
    this.stopKeepalive();
    this.disposed = true;
    this.abortAll(new RequestAbortedError('客户端已释放'));
    this.offReport();
  }
}
