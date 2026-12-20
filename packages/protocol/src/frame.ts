import { HEAD, HELLO_MAGIC, HELLO_TIME_OFFSET_SEC, OUTPUT_REPORT_SIZE } from './constants.js';

/**
 * CRC-8：多项式 0x07，初值 0x00，MSB-first，无反射，无异或输出。
 * 校验范围为「帧头 + 命令 + 长度 + 载荷」，校验值紧跟其后。
 */
export function crc8(data: Uint8Array, start = 0, end: number = data.length): number {
  let crc = 0;
  for (let i = start; i < end; i++) {
    crc ^= data[i]!;
    for (let bit = 0; bit < 8; bit++) {
      crc = crc & 0x80 ? ((crc << 1) ^ 0x07) & 0xff : (crc << 1) & 0xff;
    }
  }
  return crc;
}

/** 构造通用请求帧（不含补零）：[0xA5, cmd, len, payload..., crc8] */
export function buildCommand(cmd: number, payload: Uint8Array | number[] = []): Uint8Array {
  const body = Array.from(payload);
  const frame = new Uint8Array(3 + body.length + 1);
  frame[0] = HEAD;
  frame[1] = cmd & 0xff;
  frame[2] = body.length;
  frame.set(body, 3);
  frame[frame.length - 1] = crc8(frame, 0, frame.length - 1);
  return frame;
}

/**
 * 构造 Hello 帧（握手 / 保活）：
 * [0xA5, 0x00, 0x0D, 时间戳(4, 小端), "xiaomi-pb"(9), crc8]，其余补 0 至 32 字节。
 *
 * @param nowSec 当前时间（秒级时间戳），默认取系统时间
 * @param offsetSec 时间戳偏移，默认与官方一致 +8 小时
 */
export function buildHello(nowSec: number = Math.floor(Date.now() / 1000), offsetSec = HELLO_TIME_OFFSET_SEC): Uint8Array {
  const frame = new Uint8Array(OUTPUT_REPORT_SIZE);
  frame[0] = HEAD;
  frame[1] = 0x00;
  frame[2] = 0x0d;
  const ts = (nowSec + offsetSec) >>> 0;
  frame[3] = ts & 0xff;
  frame[4] = (ts >>> 8) & 0xff;
  frame[5] = (ts >>> 16) & 0xff;
  frame[6] = (ts >>> 24) & 0xff;
  frame.set(new TextEncoder().encode(HELLO_MAGIC), 7);
  frame[16] = crc8(frame, 0, 16);
  return frame;
}

/** 把帧补零到输出报告长度 */
export function padReport(frame: Uint8Array, size = OUTPUT_REPORT_SIZE): Uint8Array {
  if (frame.length >= size) return frame;
  const out = new Uint8Array(size);
  out.set(frame);
  return out;
}

export interface ParsedFrame {
  /** 命令字节 */
  cmd: number;
  /** 载荷长度字段 */
  length: number;
  payload: Uint8Array;
  /** 帧内携带的 CRC */
  crc: number;
  /** CRC 是否校验通过 */
  crcOk: boolean;
  /** 完整帧（含帧头与 CRC） */
  raw: Uint8Array;
}

/**
 * 从输入报告中切出所有帧。一个报告可能包含多个帧，或帧后跟补零。
 * 遇到不完整的尾部时停止并返回剩余字节。
 */
export function parseFrames(data: Uint8Array): { frames: ParsedFrame[]; remaining: Uint8Array } {
  const frames: ParsedFrame[] = [];
  let i = 0;
  while (i < data.length) {
    if (data[i] !== HEAD) {
      i++;
      continue;
    }
    if (i + 3 > data.length) break;
    const length = data[i + 2]!;
    const total = 3 + length + 1;
    if (i + total > data.length) break;
    const raw = data.subarray(i, i + total);
    const crc = data[i + 3 + length]!;
    frames.push({
      cmd: data[i + 1]!,
      length,
      payload: data.subarray(i + 3, i + 3 + length),
      crc,
      crcOk: crc === crc8(data, i, i + 3 + length),
      raw,
    });
    i += total;
  }
  return { frames, remaining: data.subarray(i) };
}

/** 单帧解析：仅当数据恰好是一个帧时使用，否则抛错 */
export function parseFrame(data: Uint8Array): ParsedFrame {
  if (data.length < 4) throw new Error(`帧长度错误：至少 4 字节，实际 ${data.length}`);
  if (data[0] !== HEAD) throw new Error(`帧头错误：期望 0xA5，实际 0x${data[0]!.toString(16)}`);
  const length = data[2]!;
  const total = 3 + length + 1;
  if (data.length < total) throw new Error(`数据长度错误：帧需要 ${total} 字节，实际 ${data.length}`);
  return parseFrames(data.subarray(0, total)).frames[0]!;
}

export function toHex(data: Uint8Array, sep = ''): string {
  return Array.from(data)
    .map((b) => b.toString(16).padStart(2, '0').toUpperCase())
    .join(sep);
}

export function fromHex(hex: string): Uint8Array {
  const clean = hex.replace(/[\s,:-]/g, '');
  if (clean.length % 2 !== 0 || !/^[0-9a-fA-F]*$/.test(clean)) {
    throw new Error(`非法十六进制字符串：${hex}`);
  }
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = Number.parseInt(clean.slice(i * 2, i * 2 + 2), 16);
  return out;
}

export function toAscii(data: Uint8Array): string {
  return Array.from(data)
    .map((b) => (b >= 0x20 && b <= 0x7e ? String.fromCharCode(b) : '.'))
    .join('');
}

/** 读取以 NUL 结尾的 ASCII 字符串（无 NUL 则取全部） */
export function readCString(data: Uint8Array): string {
  let end = data.indexOf(0);
  if (end < 0) end = data.length;
  return Array.from(data.subarray(0, end))
    .filter((b) => b >= 0x20 && b <= 0x7e)
    .map((b) => String.fromCharCode(b))
    .join('')
    .trim();
}
