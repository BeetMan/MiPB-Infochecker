/**
 * Hello 握手验证：请求命令字节 0x00 → 期望响应 0x10。
 */
import HID from 'node-hid';

function crc8(bytes: Uint8Array): number {
  let crc = 0;
  for (const b of bytes) {
    crc ^= b;
    for (let i = 0; i < 8; i++) crc = crc & 0x80 ? ((crc << 1) ^ 0x07) & 0xff : (crc << 1) & 0xff;
  }
  return crc;
}

function hello(cmdByte: number): Uint8Array {
  const r = new Uint8Array(32);
  r[0] = 0xa5;
  r[1] = cmdByte;
  r[2] = 0x0d;
  const ts = Math.floor(Date.now() / 1000) + 28800;
  r[3] = ts & 0xff;
  r[4] = (ts >> 8) & 0xff;
  r[5] = (ts >> 16) & 0xff;
  r[6] = (ts >> 24) & 0xff;
  r.set(new TextEncoder().encode('xiaomi-pb'), 7);
  r[16] = crc8(r.subarray(0, 16));
  return r;
}

const hex = (b: Uint8Array) => Array.from(b).map((x) => x.toString(16).padStart(2, '0').toUpperCase()).join(' ');
const dev = new HID.HID(HID.devices().find((d) => d.vendorId === 0x2717 && d.usagePage === 0xff00)!.path!);
dev.on('error', (e) => console.log('ERR', e));
dev.on('data', (buf: Buffer) => {
  const d = new Uint8Array(buf);
  const len = d[2];
  const payload = d.subarray(3, 3 + len);
  console.log(`⬅ cmd=0x${d[1].toString(16)} len=${len} crcOK=${crc8(d.subarray(0, 3 + len)) === d[3 + len]}`);
  console.log(`   payload: ${hex(payload)}`);
  console.log(`   ascii  : ${Array.from(payload).map((c) => (c >= 32 && c <= 126 ? String.fromCharCode(c) : '.')).join('')}`);
});

const write = (name: string, frame: Uint8Array) => {
  dev.write(Buffer.concat([Buffer.from([0x00]), Buffer.from(frame)]));
  console.log(`➡ ${name}: ${hex(frame.subarray(0, 17))}`);
};
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

(async () => {
  write('Hello(cmd=0x00)', hello(0x00));
  await sleep(800);
  dev.close();
})();
