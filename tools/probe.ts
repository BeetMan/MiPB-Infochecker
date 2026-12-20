/**
 * 真机连通性探针：验证 macOS 下 HID 访问权限 + 官方协议握手。
 * 用法：npm run probe
 */
import HID from 'node-hid';

const VID = 0x2717; // Xiaomi
const HEAD = 0xa5;

function crc8(bytes: Uint8Array): number {
  let crc = 0;
  for (const b of bytes) {
    crc ^= b;
    for (let i = 0; i < 8; i++) {
      crc = crc & 0x80 ? ((crc << 1) ^ 0x07) & 0xff : (crc << 1) & 0xff;
    }
  }
  return crc;
}

function helloFrame(): Uint8Array {
  const r = new Uint8Array(32);
  r[0] = HEAD;
  r[1] = 0x10;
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

function cmd(cmd: number, payload: number[] = []): Uint8Array {
  const head = [HEAD, cmd, payload.length, ...payload];
  const frame = new Uint8Array([...head, crc8(new Uint8Array(head))]);
  const out = new Uint8Array(32);
  out.set(frame);
  return out;
}

const hex = (b: Uint8Array) => Array.from(b).map((x) => x.toString(16).padStart(2, '0').toUpperCase()).join(' ');

const all = HID.devices();
const mine = all.filter((d) => d.vendorId === VID || d.vendorId === 0x1a86);
console.log('匹配到的 HID 设备：');
for (const d of mine) console.log(' ', d.path, `VID=0x${d.vendorId.toString(16)} PID=0x${d.productId.toString(16)}`, d.product, d.manufacturer, d.serialNumber, d.usagePage, d.usage, d.interface);

const target = mine.find((d) => d.vendorId === VID && (d.usagePage ?? 0) !== 0x01);
if (!target) {
  console.error('未找到小米充电宝 HID 接口');
  process.exit(1);
}

const dev = new HID.HID(target.path!);
dev.on('error', (e) => console.error('HID error:', e));
dev.on('data', (buf: Buffer) => {
  let data = new Uint8Array(buf);
  if (data[0] !== HEAD && data[1] === HEAD) data = data.subarray(1); // 兼容带 reportId 前缀
  console.log(`⬅ [${data.length}] ${hex(data)}`);
});

const send = (name: string, frame: Uint8Array) => {
  const out = Buffer.concat([Buffer.from([0x00]), Buffer.from(frame)]);
  const written = dev.write(out);
  console.log(`➡ ${name} (${written}B): ${hex(frame.subarray(0, 20))}…`);
};

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

(async () => {
  send('Hello', helloFrame());
  await sleep(400);
  send('电池组信息 0x01', cmd(0x01));
  await sleep(400);
  send('电池编号 0x04 (电芯1)', cmd(0x04, [1]));
  await sleep(400);
  send('电芯状态 0x02 (1-4)', cmd(0x02, [1, 4]));
  await sleep(400);
  send('温度阈值与型号 0x08', cmd(0x08));
  await sleep(400);
  send('历史信息 0x03 (1-7)', cmd(0x03, [1, 0, 7, 0]));
  await sleep(1200);
  dev.close();
  console.log('完成');
})();
