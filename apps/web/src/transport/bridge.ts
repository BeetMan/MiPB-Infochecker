import { fromHex, RequestAbortedError, toHex, type HidTransport } from '@mipb/protocol';

const DEV_BRIDGE_URL = 'http://127.0.0.1:8765';

/** 桥接托管页默认连当前来源；开发服务器仍指向本机 8765；显式 bridge 参数优先。 */
export function defaultBridgeBaseUrl(options: {
  search: string;
  origin: string;
  isDevServer: boolean;
}): string {
  const explicit = new URLSearchParams(options.search).get('bridge');
  if (explicit) return explicit;
  if (options.isDevServer) return DEV_BRIDGE_URL;
  return options.origin;
}

export interface BridgeDeviceInfo {
  productName?: string;
  vendorId?: number;
  productId?: number;
  path?: string;
}

export interface BridgeStatus {
  ok: boolean;
  bridge?: string;
  device?: BridgeDeviceInfo | null;
  connected: boolean;
}

/**
 * 本地桥接传输层：通过 HTTP + SSE 与本机 `mipb serve` 通信。
 * 适用于不支持 WebHID 的浏览器（Safari / Firefox）或手机远程查看。
 */
export class BridgeTransport implements HidTransport {
  private source: EventSource | null = null;
  private closed = false;
  private readonly handlers = new Set<(data: Uint8Array) => void>();

  private constructor(
    private readonly baseUrl: string,
    private readonly token: string | undefined,
    private readonly status: BridgeStatus,
    private readonly onError?: (message: string) => void,
  ) {}

  static async connect(baseUrl: string, token?: string, onError?: (message: string) => void): Promise<BridgeTransport> {
    const base = baseUrl.trim().replace(/\/+$/, '');
    if (!base) throw new Error('请填写桥接服务地址');

    let response: Response;
    try {
      response = await fetch(`${base}/api/status`, { headers: token ? { 'x-mipb-token': token } : {} });
    } catch {
      throw new Error(`无法连接桥接服务 ${base}，请确认已运行 npm run cli -- serve`);
    }
    if (response.status === 401) throw new Error('桥接服务密钥错误');
    if (!response.ok) throw new Error(`桥接服务不可用（HTTP ${response.status}）`);

    const status = (await response.json()) as BridgeStatus;
    if (!status.connected) throw new Error('桥接服务未连接充电宝（请检查 USB 连接与数据传输模式）');

    const transport = new BridgeTransport(base, token, status, onError);
    transport.openEvents();
    return transport;
  }

  private openEvents(): void {
    const query = this.token ? `?token=${encodeURIComponent(this.token)}` : '';
    const source = new EventSource(`${this.baseUrl}/api/events${query}`);
    source.addEventListener('report', (event) => {
      if (this.closed || this.source !== source) return;
      try {
        const { hex } = JSON.parse((event as MessageEvent<string>).data) as { hex: string };
        const data = fromHex(hex);
        for (const handler of this.handlers) handler(data);
      } catch (error) {
        this.fail(`桥接数据解析失败：${(error as Error).message}`);
      }
    });
    source.addEventListener('status', (event) => {
      if (this.closed || this.source !== source) return;
      try {
        const status = JSON.parse((event as MessageEvent<string>).data) as BridgeStatus;
        if (!status.connected) {
          this.fail('充电宝已断开（USB 已拔出或桥接设备离线）');
        }
      } catch (error) {
        this.fail(`桥接状态解析失败：${(error as Error).message}`);
      }
    });
    source.onerror = () => {
      if (this.closed || this.source !== source) return;
      this.fail('与桥接服务的连接中断');
    };
    this.source = source;
  }

  private fail(message: string): void {
    if (this.closed) return;
    const notify = this.onError;
    void this.close();
    notify?.(message);
  }

  get productName(): string | undefined {
    return this.status.device?.productName;
  }

  get vendorId(): number | undefined {
    return this.status.device?.vendorId;
  }

  get productId(): number | undefined {
    return this.status.device?.productId;
  }

  async write(frame: Uint8Array): Promise<void> {
    if (this.closed) throw new RequestAbortedError('桥接传输已关闭');
    const response = await fetch(`${this.baseUrl}/api/write`, {
      method: 'POST',
      headers: {
        'content-type': 'application/json',
        ...(this.token ? { 'x-mipb-token': this.token } : {}),
      },
      body: JSON.stringify({ hex: toHex(frame) }),
    });
    if (this.closed) throw new RequestAbortedError('桥接传输已关闭');
    if (!response.ok) {
      const body = (await response.json().catch(() => ({}))) as { error?: string };
      const message = body.error ?? `写入失败（HTTP ${response.status}）`;
      if (response.status === 503) {
        this.fail(message);
        throw new RequestAbortedError(message);
      }
      throw new Error(message);
    }
  }

  onReport(handler: (data: Uint8Array) => void): () => void {
    this.handlers.add(handler);
    return () => {
      this.handlers.delete(handler);
    };
  }

  async close(): Promise<void> {
    this.closed = true;
    const source = this.source;
    this.source = null;
    source?.close();
    this.handlers.clear();
  }
}
