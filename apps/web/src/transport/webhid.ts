import type { HidTransport } from '@mipb/protocol';

/** 官方支持的厂商 ID：小米自有 0x2717、沁恒 CH340 0x1A86 */
export const WEBHID_VENDORS = [0x2717, 0x1a86];

/** WebHID 最小类型声明（避免引入 @types/w3c-web-hid） */
interface WebHidInputReportEvent extends Event {
  readonly reportId: number;
  readonly data: DataView;
}

interface WebHidDevice {
  readonly opened: boolean;
  readonly productName: string;
  readonly vendorId: number;
  readonly productId: number;
  open(): Promise<void>;
  close(): Promise<void>;
  sendReport(reportId: number, data: BufferSource): Promise<void>;
  addEventListener(type: 'inputreport', handler: (event: WebHidInputReportEvent) => void): void;
  removeEventListener(type: 'inputreport', handler: (event: WebHidInputReportEvent) => void): void;
  addEventListener(type: 'disconnect', handler: () => void): void;
  removeEventListener(type: 'disconnect', handler: () => void): void;
}

interface WebHidApi {
  requestDevice(options: { filters: Array<{ vendorId: number }> }): Promise<WebHidDevice[]>;
  addEventListener(type: 'disconnect', handler: (event: { device: WebHidDevice }) => void): void;
  removeEventListener(type: 'disconnect', handler: (event: { device: WebHidDevice }) => void): void;
}

function hidApi(): WebHidApi | null {
  const nav = typeof navigator === 'undefined' ? undefined : (navigator as unknown as { hid?: WebHidApi });
  return nav?.hid ?? null;
}

export function isWebHidSupported(): boolean {
  return hidApi() !== null;
}

/** 弹出设备选择器并返回用户选中的设备（需在用户手势中调用） */
export async function requestWebHidDevice(): Promise<WebHidDevice> {
  const hid = hidApi();
  if (!hid) throw new Error('当前浏览器不支持 WebHID');
  const devices = await hid.requestDevice({ filters: WEBHID_VENDORS.map((vendorId) => ({ vendorId })) });
  const device = devices[0];
  if (!device) throw new Error('未选择设备');
  return device;
}

/** WebHID 传输层：桌面 Chromium 与 Android Chrome 可用 */
export class WebHidTransport implements HidTransport {
  private readonly handlers = new Set<(data: Uint8Array) => void>();

  private constructor(
    private readonly device: WebHidDevice,
    private readonly onDisconnect?: () => void,
  ) {
    device.addEventListener('inputreport', this.handleInput);
    device.addEventListener('disconnect', this.handleDisconnect);
  }

  static async create(device: WebHidDevice, onDisconnect?: () => void): Promise<WebHidTransport> {
    const transport = new WebHidTransport(device, onDisconnect);
    if (!device.opened) await device.open();
    return transport;
  }

  private readonly handleInput = (event: WebHidInputReportEvent): void => {
    let data = new Uint8Array(event.data.buffer, event.data.byteOffset, event.data.byteLength);
    // 兼容个别固件/平台在数据前附加 reportId 的情况
    if (data[0] !== 0xa5 && data[1] === 0xa5) data = data.subarray(1);
    for (const handler of this.handlers) handler(data);
  };

  private readonly handleDisconnect = (): void => {
    this.onDisconnect?.();
  };

  get productName(): string {
    return this.device.productName;
  }

  get vendorId(): number {
    return this.device.vendorId;
  }

  get productId(): number {
    return this.device.productId;
  }

  async write(frame: Uint8Array): Promise<void> {
    // 协议使用 reportId 0；数据本身不包含 reportId 字节
    await this.device.sendReport(0, new Uint8Array(frame));
  }

  onReport(handler: (data: Uint8Array) => void): () => void {
    this.handlers.add(handler);
    return () => {
      this.handlers.delete(handler);
    };
  }

  async close(): Promise<void> {
    this.handlers.clear();
    this.device.removeEventListener('inputreport', this.handleInput);
    this.device.removeEventListener('disconnect', this.handleDisconnect);
    try {
      if (this.device.opened) await this.device.close();
    } catch {
      // 设备可能已拔出
    }
  }
}
