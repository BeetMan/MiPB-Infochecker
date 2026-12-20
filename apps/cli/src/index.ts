#!/usr/bin/env -S npx tsx
/**
 * mipb —— 小米充电宝详情读取 CLI
 *
 * 用法：
 *   mipb info [--json] [--out <文件>] [--stay] [--no-history] [--temp-model]
 *   mipb watch [--interval <毫秒>]
 *   mipb raw <十六进制帧> [--wait <毫秒>]
 *   mipb record [--out <文件.jsonl>] [--duration <秒>]
 *   mipb decode <十六进制帧或报告>
 *   mipb models [--json]
 *   mipb devices
 *   mipb serve [--port 8765] [--host 127.0.0.1] [--token <密钥>] [--no-device]
 */
import { appendFileSync, existsSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import {
  Cmd,
  MODELS,
  PowerBankClient,
  Resp,
  decodeBatteryId,
  decodeBatteryInfo,
  decodeCellStatus,
  decodeCellTempModel,
  decodeHello,
  decodeHistory,
  fromHex,
  historyTableRows,
  parseFrames,
  snapshotRows,
  snapshotToJson,
  toAscii,
  toHex,
  type FrameEvent,
  type HidTransport,
} from '@mipb/protocol';
import { formatBridgeAccessUrl, isLoopbackHost, startBridge, type BridgeHandle } from './bridge.js';
import { printHistory, printJson, printRows } from './output.js';
import {
  NodeHidTransport,
  abortClientOnTransportError,
  findPowerBankDevices,
  listHidDevices,
  pickDevice,
  type HidDeviceInfo,
} from './transport.js';

const here = dirname(fileURLToPath(import.meta.url));
const WEB_DIST = resolve(here, '../../../apps/web/dist');

interface Args {
  positional: string[];
  flags: Record<string, string | boolean>;
}

function parseArgs(argv: string[]): Args {
  const positional: string[] = [];
  const flags: Record<string, string | boolean> = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i]!;
    if (!arg.startsWith('--')) {
      positional.push(arg);
      continue;
    }
    const [key, inlineValue] = arg.slice(2).split('=', 2);
    if (inlineValue !== undefined) {
      flags[key!] = inlineValue;
    } else if (i + 1 < argv.length && !argv[i + 1]!.startsWith('--')) {
      flags[key!] = argv[++i]!;
    } else {
      flags[key!] = true;
    }
  }
  return { positional, flags };
}

const num = (value: string | boolean | undefined, fallback: number): number => {
  const parsed = typeof value === 'string' ? Number(value) : NaN;
  return Number.isFinite(parsed) ? parsed : fallback;
};

const HELP = `mipb —— 小米充电宝详情读取工具

命令：
  info      读取全部信息（基础信息 / 电池 / 分电芯 / 电芯编码 / 异常记录）
            --json            输出 JSON
            --out <文件>      同时保存 JSON 到文件
            --stay            读取后保持连接（Ctrl+C 退出）
            --no-history      跳过异常记录
            --temp-model      强制查询电芯温度阈值与型号
  watch     持续刷新电池状态
            --interval <ms>   刷新间隔，默认 2000
  raw       发送原始帧并打印响应
            --wait <ms>       等待响应时间，默认 800
  record    录制全部收发报文（JSONL）
            --out <文件>      输出文件，默认 mipb-traffic.jsonl
            --duration <秒>   录制时长，默认直到 Ctrl+C
  decode    离线解析十六进制帧或输入报告
  models    列出支持的型号
  devices   列出本机 HID 设备
  serve     启动本地桥接服务（任何浏览器/手机均可访问 Web 界面）
            --port <端口>     默认 8765
            --host <地址>     默认 127.0.0.1；局域网监听必须配合 --token
            --token <密钥>    访问密钥
            --no-device       只提供静态页面，不连接设备

通用参数：
  --no-disconnect     结束时不发送断开命令，设备保持数据传输模式
  --path <HID 路径>   指定设备路径（多设备时）
  --pid <产品 ID>     指定产品 ID
  --verbose           打印收发报文
`;

function connect(flags: Args['flags'], onFrame?: (event: FrameEvent) => void): { client: PowerBankClient; transport: HidTransport; device: HidDeviceInfo } {
  const device = pickDevice({
    path: typeof flags.path === 'string' ? flags.path : undefined,
    pid: flags.pid !== undefined ? num(flags.pid, -1) : undefined,
  });
  if (!device) {
    console.error('未找到小米充电宝 HID 设备。\n');
    console.error('请确认：');
    console.error('  1. 用支持数据传输的 USB-C 线连接充电宝的「指定 USB-C 口」到电脑');
    console.error('  2. 连续快速按 8 次充电宝按键，进入数据传输模式');
    console.error('  3. 设备应显示为 XiaomiPowerBank（VID 0x2717）');
    console.error('\n可用 `mipb devices` 查看本机 HID 设备。');
    process.exit(1);
  }

  let clientRef: PowerBankClient | null = null;
  const transport = new NodeHidTransport(
    device.path,
    device.product,
    device.vendorId,
    device.productId,
    (error) => {
      console.error(`\n⚠️ 设备错误：${error.message}`);
      abortClientOnTransportError(clientRef, error);
    },
  );
  const client = new PowerBankClient(transport, {
    onFrame: (event) => {
      if (flags.verbose) {
        const arrow = event.direction === 'tx' ? '➡' : '⬅';
        const cmd = event.frame ? ` cmd=0x${event.frame.cmd.toString(16).padStart(2, '0')}${event.frame.crcOk ? '' : ' (CRC 错误)'}` : '';
        console.error(`${arrow}${cmd} ${event.hex}`);
      }
      onFrame?.(event);
    },
  });
  clientRef = client;
  return { client, transport, device };
}

/** 结束会话：默认发送断开命令让设备退出数据传输模式；--no-disconnect 时仅关闭本机句柄 */
async function closeSession(session: { client: PowerBankClient; transport: HidTransport }, flags: Args['flags']): Promise<void> {
  if (flags['no-disconnect'] === true) {
    session.client.stopKeepalive();
    session.client.dispose();
    session.transport.close();
    return;
  }
  await session.client.disconnect();
  session.client.dispose();
}

async function commandInfo(args: Args): Promise<void> {
  const session = connect(args.flags);
  const { client, device } = session;
  console.error(`已连接：${device.product ?? '未知产品'}（VID 0x${device.vendorId.toString(16).toUpperCase()} / PID 0x${device.productId.toString(16).toUpperCase()}）`);

  try {
    const snapshot = await client.readAll({
      history: args.flags['no-history'] !== true,
      tempModel: args.flags['temp-model'] === true ? 'always' : 'auto',
    });
    const json = snapshotToJson(snapshot);

    if (args.flags.json === true) {
      printJson(json);
    } else {
      printRows(snapshotRows(snapshot));
      printHistory(snapshot.history, snapshot.battery.historyErrorCount);
      console.log(`\n采集时间：${snapshot.capturedAt}`);
    }

    if (typeof args.flags.out === 'string') {
      writeFileSync(args.flags.out, JSON.stringify(json, null, 2));
      console.error(`已保存 JSON：${args.flags.out}`);
    }

    if (args.flags.stay === true) {
      console.error('\n保持连接中（Ctrl+C 退出并断开设备）…');
      client.startKeepalive();
      await new Promise<void>((resolvePromise) => {
        process.once('SIGINT', () => resolvePromise());
        process.once('SIGTERM', () => resolvePromise());
      });
    }
  } finally {
    await closeSession(session, args.flags);
  }
}

async function commandWatch(args: Args): Promise<void> {
  const session = connect(args.flags);
  const { client } = session;
  const interval = num(args.flags.interval, 2000);
  let running = true;
  process.once('SIGINT', () => (running = false));
  process.once('SIGTERM', () => (running = false));

  try {
    const hello = await client.hello();
    console.log(`${hello.deviceName}（${hello.deviceModel}） SN ${hello.sn}`);
    console.log('时间     电量  健康  循环  温度   电压    电流    状态');
    while (running) {
      const battery = await client.getBatteryInfo();
      const time = new Date().toLocaleTimeString('zh-CN', { hour12: false });
      console.log(
        [
          time,
          `${String(battery.batteryLevel).padStart(3)}%`,
          `${String(battery.batteryHealth).padStart(3)}%`,
          `${String(battery.cycleCount).padStart(4)}`,
          `${String(battery.batteryTemperature).padStart(3)}°C`,
          `${(battery.batteryVoltage / 1000).toFixed(2)}V`,
          `${(battery.batteryCurrentSigned / 1000).toFixed(2)}A`,
          battery.chargeState.description,
        ].join('  '),
      );
      await new Promise((r) => setTimeout(r, interval));
    }
  } finally {
    await closeSession(session, args.flags);
  }
}

async function commandRaw(args: Args): Promise<void> {
  const hex = args.positional[0];
  if (!hex) {
    console.error('用法：mipb raw <十六进制帧> [--wait <毫秒>]');
    process.exit(1);
  }
  const frames: FrameEvent[] = [];
  const session = connect(args.flags, (event) => {
    if (event.direction === 'rx') frames.push(event);
  });
  const { client } = session;
  const wait = num(args.flags.wait, 800);

  try {
    await client.sendRaw(hex);
    await new Promise((r) => setTimeout(r, wait));
    if (frames.length === 0) {
      console.log('（无响应）');
    }
    for (const event of frames) {
      console.log(`⬅ ${event.hex}`);
      if (event.frame) {
        console.log(`   命令 0x${event.frame.cmd.toString(16).padStart(2, '0')}，载荷 ${event.frame.payload.length} 字节，CRC ${event.frame.crcOk ? '通过' : '失败'}`);
        console.log(`   ASCII: ${toAscii(event.frame.payload)}`);
      }
    }
  } finally {
    await closeSession(session, args.flags);
  }
}

async function commandRecord(args: Args): Promise<void> {
  const out = typeof args.flags.out === 'string' ? args.flags.out : 'mipb-traffic.jsonl';
  const duration = num(args.flags.duration, 0);
  const session = connect(args.flags, (event) => {
    appendFileSync(
      out,
      JSON.stringify({
        at: new Date(event.at).toISOString(),
        dir: event.direction,
        hex: event.hex,
        cmd: event.frame ? `0x${event.frame.cmd.toString(16).padStart(2, '0')}` : undefined,
        len: event.frame?.length,
        crcOk: event.frame?.crcOk,
      }) + '\n',
    );
  });
  const { client, device } = session;

  console.error(`录制中：${out}（设备 ${device.product ?? ''}）`);
  try {
    writeFileSync(out, '');
    await client.readAll();
    console.error('已完成一次完整读取，继续录制直到 Ctrl+C…');
    client.startKeepalive();
    if (duration > 0) {
      await new Promise((r) => setTimeout(r, duration * 1000));
    } else {
      await new Promise<void>((resolvePromise) => {
        process.once('SIGINT', () => resolvePromise());
        process.once('SIGTERM', () => resolvePromise());
      });
    }
  } finally {
    await closeSession(session, args.flags);
    console.error(`已保存：${out}`);
  }
}

function commandDecode(args: Args): void {
  const hex = args.positional[0];
  if (!hex) {
    console.error('用法：mipb decode <十六进制帧或输入报告>');
    process.exit(1);
  }
  const { frames } = parseFrames(fromHex(hex));
  if (frames.length === 0) {
    console.error('未解析出有效帧（需以 0xA5 开头）');
    process.exit(1);
  }
  for (const frame of frames) {
    const base = {
      cmd: `0x${frame.cmd.toString(16).padStart(2, '0')}`,
      length: frame.length,
      crcOk: frame.crcOk,
      hex: toHex(frame.raw),
      payloadAscii: toAscii(frame.payload),
    };
    let decoded: unknown = null;
    try {
      switch (frame.cmd) {
        case Resp.Hello:
          decoded = decodeHello(frame.payload);
          break;
        case Resp.BatteryInfo:
        case Cmd.GetBatteryInfo:
          decoded = decodeBatteryInfo(frame.payload);
          break;
        case Resp.CellStatus:
          decoded = decodeCellStatus(frame.payload);
          break;
        case Resp.History:
          decoded = decodeHistory(frame.payload);
          break;
        case Resp.BatteryId:
          decoded = decodeBatteryId(frame.payload);
          break;
        case Resp.CellTempModel:
          decoded = decodeCellTempModel(frame.payload);
          break;
        default:
          decoded = null;
      }
    } catch (error) {
      decoded = { error: (error as Error).message };
    }
    printJson({
      ...base,
      decoded:
        decoded && typeof decoded === 'object' && 'raw' in (decoded as Record<string, unknown>)
          ? Object.fromEntries(Object.entries(decoded as Record<string, unknown>).filter(([key]) => key !== 'raw'))
          : decoded,
    });
  }
}

function commandModels(args: Args): void {
  const list = MODELS.filter((m) => m.isShow);
  if (args.flags.json === true) {
    printJson(MODELS);
    return;
  }
  console.log('ID   型号        接口  温度范围      产品名称');
  for (const model of list) {
    console.log(
      [
        String(model.id).padEnd(4),
        model.model.padEnd(11),
        model.connection.padEnd(5),
        model.tempRange.padEnd(13),
        model.name,
      ].join(' '),
    );
  }
  console.log(`\n共 ${list.length} 个公开型号（另有 ${MODELS.length - list.length} 个未公开型号，可用 --json 查看）`);
}

function commandDevices(): void {
  const all = listHidDevices();
  const mine = findPowerBankDevices();
  console.log('本机 HID 设备：');
  for (const d of all) {
    const mark = mine.some((m) => m.path === d.path) ? '★' : ' ';
    console.log(
      `${mark} VID 0x${d.vendorId.toString(16).padStart(4, '0')} PID 0x${d.productId.toString(16).padStart(4, '0')}  usagePage 0x${(d.usagePage ?? 0).toString(16).padStart(4, '0')}  ${d.product ?? '(无名称)'}  ${d.path}`,
    );
  }
  console.log(`\n★ = 可能是小米充电宝（共 ${mine.length} 个）`);
}

async function commandServe(args: Args): Promise<void> {
  const host = typeof args.flags.host === 'string' ? args.flags.host : '127.0.0.1';
  const port = num(args.flags.port, 8765);
  const token = typeof args.flags.token === 'string' ? args.flags.token : undefined;

  let client: PowerBankClient | null = null;
  let transport: HidTransport | null = null;
  let device: HidDeviceInfo | null = null;
  let bridge: BridgeHandle | null = null;

  if (args.flags['no-device'] !== true) {
    const connected = connect(args.flags);
    client = connected.client;
    transport = connected.transport;
    device = connected.device;
    try {
      const hello = await client.hello();
      console.log(`设备已就绪：${hello.deviceName}（${hello.deviceModel}），SN ${hello.sn}`);
      client.startKeepalive();
    } catch (error) {
      console.error(`握手失败：${(error as Error).message}`);
      await client.disconnect();
      client.dispose();
      process.exit(1);
    }
  }

  bridge = await startBridge({
    host,
    port,
    transport,
    device: device
      ? { productName: device.product, vendorId: device.vendorId, productId: device.productId, path: device.path }
      : undefined,
    staticDir: WEB_DIST,
    token,
    log: (message) => console.log(message),
  });

  const hidTransport = transport as (HidTransport & { onDisconnect?: (handler: (error: Error) => void) => () => void }) | null;
  hidTransport?.onDisconnect?.((error) => {
    abortClientOnTransportError(client, error);
    bridge?.markDisconnected(error.message);
  });

  console.log(`在浏览器打开：${formatBridgeAccessUrl(bridge.url, token)}`);
  if (!isLoopbackHost(host)) {
    console.log(
      `当前监听 ${host}:${bridge.port}。手机或其他设备请改用电脑的局域网地址访问，例如 http://192.168.x.x:${bridge.port}${
        token ? `?token=${encodeURIComponent(token)}` : ''
      }`,
    );
  }
  if (!existsSync(WEB_DIST)) {
    console.log('提示：未找到 Web 界面构建产物，先执行 `npm run build`；或用 `npm run web` 启动开发服务器后访问其地址。');
  }

  const shutdown = async () => {
    console.log('\n正在关闭…');
    if (bridge) await bridge.close();
    if (client) {
      await client.disconnect();
      client.dispose();
    }
    process.exit(0);
  };
  process.once('SIGINT', () => void shutdown());
  process.once('SIGTERM', () => void shutdown());
}

async function main(): Promise<void> {
  const [command, ...rest] = process.argv.slice(2);
  const args = parseArgs(rest);

  switch (command) {
    case 'info':
      await commandInfo(args);
      break;
    case 'watch':
      await commandWatch(args);
      break;
    case 'raw':
      await commandRaw(args);
      break;
    case 'record':
      await commandRecord(args);
      break;
    case 'decode':
      commandDecode(args);
      break;
    case 'models':
      commandModels(args);
      break;
    case 'devices':
      commandDevices();
      break;
    case 'serve':
      await commandServe(args);
      break;
    case undefined:
    case 'help':
    case '--help':
    case '-h':
      console.log(HELP);
      break;
    default:
      console.error(`未知命令：${command}\n`);
      console.log(HELP);
      process.exit(1);
  }
}

main().catch((error: unknown) => {
  console.error(`\n❌ ${(error as Error).message}`);
  if (process.argv.includes('--verbose')) console.error((error as Error).stack);
  process.exit(1);
});
