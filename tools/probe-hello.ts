/**
 * Hello 握手排查：尝试不同长度/时序/次数，观察设备是否回 0x10。
 */
import HID from 'node-hid';

const HEAD = 0xa5;

function crc8(bytes: Uint8Array): number {
  let crc = 0;
  for (const b of bytes) {
    crc ^= b;
    for (let i = 0; i < 8; i++) crc = crc & 0x80 ? ((crc << 1) ^ 0x07) & 0xff : (crc << 1) & 0xff;
  }
  return crc;
}

function helloFrame(padTo = 32, offset = 28800, magic = 'xiaomi-pb'): Uint8Array {
  const r = new Uint8Array(Math.max(padTo, 17));
  r[0] = HEAD;
  r[1] = 0x10;
  r[2] = 0x0d;
  const ts = Math.floor(Date.now() / 1000) + offset;
  r[3] = ts & 0xff;
  r[4] = (ts >> 8) & 0xff;
  r[5] = (ts >> 16) & 0xff;
  r[6] = (ts >> 24) & 0xff;
  r.set(new TextEncoder().encode(magic), 7);
  r[16] = crc8(r.subarray(0, 16));
  return r;
}

function cmd(c: number, payload: number[] = [], pad = 32): Uint8Array {
  const head = [HEAD, c, payload.length, ...payload];
  const frame = new Uint8Array([...head, crc8(new Uint8Array(head))]);
  const out = new Uint8Array(pad);
  out.set(frame);
  return out;
}

const hex = (b: Uint8Array) => Array.from(b).map((x) => x.toString(16).padStart(2, '0').toUpperCase()).join(' ');
const t0 = Date.now();
const log = (...a: unknown[]) => console.log(`[${String(Date.now() - t0).padStart(5)}ms]`, ...a);

const dev = new HID.HID(HID.devices().find((d) => d.vendorId === 0x2717 && d.usagePage === 0xff00)!.path!);
dev.on('error', (e) => log('ERR', e));
dev.on('data', (buf: Buffer) => log('⬅', hex(new Uint8Array(buf)).replace(/((?:[0-9A-F]{2} ){24})[0-9A-F]{2} /, '$1… ')));

const write = (name: string, frame: Uint8Array) => {
  const n = dev.write(Buffer.concat([Buffer.from([0x00]), Buffer.from(frame)]));
  log(`➡ ${name} write=${n}B`, hex(frame.subarray(0, 18)));
};
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

(async () => {
  log('--- 1) 32B 填充 Hello');
  write('hello32', helloFrame(32));
  await sleep(1200);

  log('--- 2) 17B 精确长度 Hello');
  write('hello17', helloFrame(17));
  await sleep(1200);

  log('--- 3) 不带 0x00 reportId 前缀的 32B Hello');
  dev.write(Buffer.from(helloFrame(32)));
  await sleep(1200);

  log('--- 4) 连续 3 次 Hello（间隔 300ms）');
  for (let i = 0; i < 3; i++) {
    write(`hello#${i}`, helloFrame(32));
    await sleep(300);
  }
  await sleep(1000);

  log('--- 5) 心跳 0x0A');
  write('heartbeat', cmd(0x0a, [1]));
  await sleep(800);

  log('--- 6) 电池组信息后再发 Hello');
  write('battery', cmd(0x01));
  await sleep(500);
  write('hello32-after', helloFrame(32));
  await sleep(1500);

  log('--- 7) 不加 8h 偏移的 Hello');
  write('hello-utc', helloFrame(32, 0));
  await sleep(1200);

  dev.close();
  log('done');
})();
