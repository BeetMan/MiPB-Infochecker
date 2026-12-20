import { afterEach, describe, expect, it } from 'vitest';
import { PowerBankClient, RequestAbortedError, type HidTransport } from '@mipb/protocol';
import { startBridge, type BridgeHandle } from '../../cli/src/bridge.js';
import { BridgeTransport } from '../src/transport/bridge.js';

class MemoryTransport implements HidTransport {
  readonly writes: Uint8Array[] = [];
  connected = true;
  private reportHandler: ((data: Uint8Array) => void) | undefined;
  private readonly disconnectHandlers = new Set<(error: Error) => void>();

  async write(frame: Uint8Array): Promise<void> {
    if (!this.connected) throw new Error('设备连接已关闭');
    this.writes.push(Uint8Array.from(frame));
  }

  onReport(handler: (data: Uint8Array) => void): () => void {
    this.reportHandler = handler;
    return () => {
      if (this.reportHandler === handler) this.reportHandler = undefined;
    };
  }

  onDisconnect(handler: (error: Error) => void): () => void {
    this.disconnectHandlers.add(handler);
    return () => {
      this.disconnectHandlers.delete(handler);
    };
  }

  fail(message = 'USB 已拔出'): void {
    this.connected = false;
    for (const handler of this.disconnectHandlers) handler(new Error(message));
  }

  close(): void {
    this.connected = false;
  }
}

class FakeEventSource {
  onerror: ((event: Event) => void) | null = null;
  private readonly listeners = new Map<string, Set<(event: MessageEvent<string>) => void>>();

  constructor(readonly url: string) {}

  addEventListener(type: string, handler: (event: MessageEvent<string>) => void): void {
    const set = this.listeners.get(type) ?? new Set();
    set.add(handler);
    this.listeners.set(type, set);
  }

  close(): void {
    this.listeners.clear();
  }
}

describe('桥接 503 断开', () => {
  let bridge: BridgeHandle | undefined;
  const originalFetch = globalThis.fetch;
  const originalEventSource = globalThis.EventSource;

  afterEach(async () => {
    globalThis.fetch = originalFetch;
    globalThis.EventSource = originalEventSource;
    await bridge?.close();
    bridge = undefined;
  });

  it('503 断开后只发送一次写入请求，关闭后的传输层不再写入', async () => {
    globalThis.EventSource = FakeEventSource as unknown as typeof EventSource;

    const device = new MemoryTransport();
    bridge = await startBridge({
      host: '127.0.0.1',
      port: 0,
      transport: device,
      device: { productName: 'XiaomiPowerBank', vendorId: 0x2717, productId: 0x5116, path: 'mock-1' },
    });

    let writeCount = 0;
    globalThis.fetch = (async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input);
      if (url.includes('/api/write')) writeCount += 1;
      return originalFetch(input, init);
    }) as typeof fetch;

    const transport = await BridgeTransport.connect(bridge.url);
    const client = new PowerBankClient(transport, { retries: 3, backoffBaseMs: 20 });

    bridge.markDisconnected('USB 已拔出');
    await expect(client.getBatteryInfo()).rejects.toBeInstanceOf(RequestAbortedError);
    await new Promise((resolve) => setTimeout(resolve, 120));
    expect(writeCount).toBe(1);

    await transport.close();
    await expect(transport.write(new Uint8Array(32))).rejects.toBeInstanceOf(RequestAbortedError);
    expect(writeCount).toBe(1);

    client.dispose();
  });

  it('会话释放后立即终止请求重试', async () => {
    const writes: number[] = [];
    const transport: HidTransport = {
      async write() {
        writes.push(Date.now());
        throw new Error('写入失败');
      },
      onReport() {
        return () => {};
      },
      close() {},
    };
    const client = new PowerBankClient(transport, { retries: 3, backoffBaseMs: 40 });
    const pending = client.getBatteryInfo();
    await new Promise((resolve) => setTimeout(resolve, 10));
    client.dispose();
    await expect(pending).rejects.toBeInstanceOf(RequestAbortedError);
    await new Promise((resolve) => setTimeout(resolve, 150));
    expect(writes).toHaveLength(1);
  });
});
