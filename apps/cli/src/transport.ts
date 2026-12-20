import { createRequire } from 'node:module';
import type { HidTransport, PowerBankClient } from '@mipb/protocol';

const require = createRequire(import.meta.url);

/**
 * 设备断开时终止协议客户端：记录断连原因、停止保活并释放客户端，
 * 后续请求（包括历史分页的下一次写入）会直接以取消错误终止。
 */
export function abortClientOnTransportError(client: PowerBankClient | null | undefined, error: Error): void {
  if (!client) return;
  client.stopKeepalive();
  client.abortAll(error);
  client.dispose();
}

export interface HidDeviceInfo {
  path: string;
  vendorId: number;
  productId: number;
  product?: string;
  manufacturer?: string;
  serialNumber?: string;
  usagePage?: number;
  usage?: number;
  interface?: number;
}

/** 官方支持的两种厂商 ID：小米自有（0x2717）与沁恒 CH340（0x1A86） */
export const SUPPORTED_VENDORS = [0x2717, 0x1a86];

const VENDOR_DEFINED_USAGE_PAGE = 0xff00;
const GENERIC_DESKTOP_USAGE_PAGE = 0x01;

type NodeHidModule = {
  devices(): HidDeviceInfo[];
  HID: new (path: string) => {
    write(data: Buffer): number;
    close(): void;
    on(event: 'data', handler: (data: Buffer) => void): void;
    on(event: 'error', handler: (error: Error) => void): void;
  };
};

function loadNodeHid(): NodeHidModule {
  try {
    return require('node-hid') as NodeHidModule;
  } catch (error) {
    throw new Error(
      `无法加载 node-hid（原生模块）：${(error as Error).message}\n请先执行 npm install，或在项目根目录运行 npm run cli。`,
    );
  }
}

export function listHidDevices(): HidDeviceInfo[] {
  return loadNodeHid().devices();
}

/** 列出可能是小米充电宝的 HID 接口（排除键盘鼠标等通用桌面设备） */
export function findPowerBankDevices(): HidDeviceInfo[] {
  return listHidDevices()
    .filter((d) => SUPPORTED_VENDORS.includes(d.vendorId))
    .filter((d) => (d.usagePage ?? 0) !== GENERIC_DESKTOP_USAGE_PAGE)
    .sort((a, b) => {
      const score = (d: HidDeviceInfo) => (d.usagePage === VENDOR_DEFINED_USAGE_PAGE ? 0 : 1);
      return score(a) - score(b);
    });
}

/** 选择要连接的设备：优先厂商自定义 usagePage，其次路径匹配 */
export function pickDevice(options: { path?: string; pid?: number } = {}): HidDeviceInfo | null {
  const candidates = findPowerBankDevices();
  if (options.path) return candidates.find((d) => d.path === options.path) ?? null;
  if (options.pid !== undefined) return candidates.find((d) => d.productId === options.pid) ?? null;
  return candidates[0] ?? null;
}

export class NodeHidTransport implements HidTransport {
  private readonly device: InstanceType<NodeHidModule['HID']>;
  private readonly handlers = new Set<(data: Uint8Array) => void>();
  private readonly disconnectHandlers = new Set<(error: Error) => void>();
  private closed = false;

  constructor(
    readonly path: string,
    readonly productName?: string,
    readonly vendorId?: number,
    readonly productId?: number,
    private readonly onError?: (error: Error) => void,
  ) {
    const { HID } = loadNodeHid();
    this.device = new HID(path);
    this.device.on('data', (buffer: Buffer) => {
      let data = new Uint8Array(buffer);
      // 兼容个别平台在数据前附加 reportId 的情况
      if (data[0] !== 0xa5 && data[1] === 0xa5) data = data.subarray(1);
      for (const handler of this.handlers) handler(data);
    });
    this.device.on('error', (error: Error) => {
      this.handleDisconnect(error);
      this.onError?.(error);
    });
  }

  get connected(): boolean {
    return !this.closed;
  }

  async write(frame: Uint8Array): Promise<void> {
    if (this.closed) throw new Error('设备连接已关闭');
    // node-hid 要求首字节为 reportId；本协议使用 reportId 0。
    // 调用方应先把报告补齐到 32 字节，这里只追加 reportId。
    const buffer = Buffer.alloc(frame.length + 1);
    buffer[0] = 0x00;
    Buffer.from(frame.buffer, frame.byteOffset, frame.byteLength).copy(buffer, 1);
    try {
      this.device.write(buffer);
    } catch (error) {
      const failure = error instanceof Error ? error : new Error(String(error));
      this.handleDisconnect(failure);
      this.onError?.(failure);
      throw failure;
    }
  }

  onReport(handler: (data: Uint8Array) => void): () => void {
    this.handlers.add(handler);
    return () => {
      this.handlers.delete(handler);
    };
  }

  onDisconnect(handler: (error: Error) => void): () => void {
    this.disconnectHandlers.add(handler);
    return () => {
      this.disconnectHandlers.delete(handler);
    };
  }

  close(): void {
    if (this.closed) return;
    this.closed = true;
    this.handlers.clear();
    try {
      this.device.close();
    } catch {
      // 设备可能已拔出
    }
  }

  private handleDisconnect(error: Error): void {
    if (this.closed) return;
    this.close();
    for (const handler of this.disconnectHandlers) handler(error);
  }
}
