import { afterEach, describe, expect, it } from 'vitest';
import { toHex, type HidTransport } from '@mipb/protocol';
import {
  displayHostForListen,
  formatBridgeAccessUrl,
  prepareOutputReport,
  startBridge,
  type BridgeHandle,
} from '../src/bridge.js';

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

  emitReport(data: Uint8Array): void {
    this.reportHandler?.(data);
  }

  fail(message = 'USB 已拔出'): void {
    this.connected = false;
    for (const handler of this.disconnectHandlers) handler(new Error(message));
  }

  close(): void {
    this.connected = false;
  }
}

async function readStatus(base: string): Promise<{ connected: boolean }> {
  const response = await fetch(`${base}/api/status`);
  return (await response.json()) as { connected: boolean };
}

async function postWrite(base: string, hex: string): Promise<Response> {
  return fetch(`${base}/api/write`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ hex }),
  });
}

async function collectSseUntil(base: string, predicate: (text: string) => boolean, ms: number): Promise<string> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), ms);
  const response = await fetch(`${base}/api/events`, { signal: controller.signal });
  const reader = response.body?.getReader();
  if (!reader) {
    clearTimeout(timer);
    return '';
  }
  const decoder = new TextDecoder();
  let text = '';
  try {
    while (!predicate(text)) {
      const { done, value } = await reader.read();
      if (done) break;
      text += decoder.decode(value, { stream: true });
    }
    return text;
  } catch (error) {
    if ((error as Error).name === 'AbortError') return text;
    throw error;
  } finally {
    clearTimeout(timer);
    controller.abort();
  }
}

describe('桥接输出报告', () => {
  it('短帧补零到 32 字节，32 字节保持原样，超过 32 字节拒绝', () => {
    const short = prepareOutputReport('A5 01 00 9D');
    expect(short.length).toBe(32);
    expect(toHex(short.subarray(0, 4)).replaceAll(' ', '')).toBe('A501009D');
    expect(short.subarray(4).every((byte) => byte === 0)).toBe(true);

    const exact = new Uint8Array(32);
    exact.set([0xa5, 0x01, 0x00, 0x9d]);
    expect(Array.from(prepareOutputReport(toHex(exact)))).toEqual(Array.from(exact));

    expect(() => prepareOutputReport(toHex(new Uint8Array(33)))).toThrow(/超过 32 字节/);
  });
});

describe('桥接访问地址', () => {
  it('非默认端口与局域网来源使用实际地址，并编码 token', () => {
    expect(displayHostForListen('0.0.0.0')).toBe('127.0.0.1');
    expect(formatBridgeAccessUrl('http://127.0.0.1:9011', 'a+b&c=1')).toBe(
      'http://127.0.0.1:9011?token=a%2Bb%26c%3D1',
    );
    expect(formatBridgeAccessUrl('http://192.168.1.8:9011')).toBe('http://192.168.1.8:9011');
  });
});

describe('模拟桥接断开与会话', () => {
  let bridge: BridgeHandle | undefined;

  afterEach(async () => {
    await bridge?.close();
    bridge = undefined;
  });

  it('临时端口启动后，断开时状态与写入反映 USB 已拔出，旧会话不影响新会话', async () => {
    const first = new MemoryTransport();
    bridge = await startBridge({
      host: '127.0.0.1',
      port: 0,
      transport: first,
      device: { productName: 'XiaomiPowerBank', vendorId: 0x2717, productId: 0x5116, path: 'mock-1' },
    });

    expect(bridge.port).toBeGreaterThan(0);
    expect(bridge.url).toBe(`http://127.0.0.1:${bridge.port}`);
    expect((await readStatus(bridge.url)).connected).toBe(true);

    const padded = await postWrite(bridge.url, 'A5 01 00 9D');
    expect(padded.status).toBe(200);
    expect(first.writes).toHaveLength(1);
    expect(first.writes[0]?.length).toBe(32);

    const exact = new Uint8Array(32).fill(0x11);
    exact[0] = 0xa5;
    const exactResponse = await postWrite(bridge.url, toHex(exact));
    expect(exactResponse.status).toBe(200);
    expect(Array.from(first.writes[1] ?? [])).toEqual(Array.from(exact));

    const tooLong = await postWrite(bridge.url, toHex(new Uint8Array(33).fill(0x22)));
    expect(tooLong.status).toBe(400);
    expect(first.writes).toHaveLength(2);

    const ssePromise = collectSseUntil(bridge.url, (text) => text.includes('"connected":false'), 1000);
    await new Promise((resolve) => setTimeout(resolve, 40));
    first.fail('USB 已拔出');
    const sseText = await ssePromise;
    expect(sseText).toContain('"connected":false');

    expect((await readStatus(bridge.url)).connected).toBe(false);
    const writeAfter = await postWrite(bridge.url, 'A5 01 00 9D');
    expect(writeAfter.status).toBe(503);
    expect(first.writes).toHaveLength(2);

    const second = new MemoryTransport();
    bridge.attachTransport(second, {
      productName: 'XiaomiPowerBank',
      vendorId: 0x2717,
      productId: 0x5116,
      path: 'mock-2',
    });
    first.emitReport(Uint8Array.from([0xa5, 0x10]));
    expect((await readStatus(bridge.url)).connected).toBe(true);

    const writeNew = await postWrite(bridge.url, 'A5 01 00 9D');
    expect(writeNew.status).toBe(200);
    expect(second.writes).toHaveLength(1);
    expect(first.writes).toHaveLength(2);
  });
});
