import { describe, expect, it } from 'vitest';
import {
  Cmd,
  PowerBankClient,
  RequestAbortedError,
  Resp,
  buildCommand,
  parseFrames,
  type HidTransport,
} from '@mipb/protocol';
import { abortClientOnTransportError } from '../src/transport.js';

function historyPayload(start: number, end: number): Uint8Array {
  const last = Math.min(end, 8);
  const count = Math.max(0, last - start + 1);
  const payload = new Uint8Array(1 + count * 8);
  let at = 1;
  for (let i = start; i <= last; i++) {
    const ts = 1_800_000_000 + i;
    payload.set([ts & 0xff, (ts >> 8) & 0xff, (ts >> 16) & 0xff, (ts >>> 24) & 0xff, 2, 0x01, 0x9c, 0x11], at);
    at += 8;
  }
  return payload;
}

class HistoryTransport implements HidTransport {
  readonly writes: Uint8Array[] = [];
  private handler: ((data: Uint8Array) => void) | undefined;
  connected = true;
  onHistoryWrite?: (start: number) => void;

  async write(data: Uint8Array): Promise<void> {
    this.writes.push(data.slice());
    if (!this.connected) throw new Error('设备连接已关闭');
    const { frames } = parseFrames(data);
    const request = frames[0];
    if (!request || request.cmd !== Cmd.GetHistory) return;
    const start = request.payload[0]! | (request.payload[1]! << 8);
    const end = request.payload[2]! | (request.payload[3]! << 8);
    this.onHistoryWrite?.(start);
    const payload = historyPayload(start, end);
    setTimeout(() => {
      const out = new Uint8Array(64);
      out.set(buildCommand(Resp.History, payload));
      this.handler?.(out);
    }, 1);
  }

  onReport(handler: (data: Uint8Array) => void): () => void {
    this.handler = handler;
    return () => {
      if (this.handler === handler) this.handler = undefined;
    };
  }

  close(): void {
    this.connected = false;
  }
}

describe('CLI 设备断开处理', () => {
  it('分页间隔拔出：释放客户端，保留取消错误且第二批不再写入', async () => {
    const transport = new HistoryTransport();
    const client = new PowerBankClient(transport, { retries: 3, backoffBaseMs: 5 });
    transport.onHistoryWrite = (start) => {
      if (start !== 1) return;
      setTimeout(() => {
        transport.connected = false;
        abortClientOnTransportError(client, new Error('USB 已拔出'));
      }, 30);
    };

    const error = await client.getHistory(8).catch((reason: unknown) => reason);
    expect(error).toBeInstanceOf(RequestAbortedError);
    expect((error as Error).message).toContain('USB 已拔出');
    const historyWrites = () =>
      transport.writes.filter((w) => parseFrames(w).frames[0]?.cmd === Cmd.GetHistory).length;
    expect(historyWrites()).toBe(1);

    const before = transport.writes.length;
    await expect(client.getBatteryInfo()).rejects.toBeInstanceOf(RequestAbortedError);
    expect(transport.writes).toHaveLength(before);
    client.dispose();
  });
});
