/**
 * 小米充电宝详情 —— 桌面应用主进程（Electron）
 *
 * 复用已验证的两块能力：
 *   - `@mipb/cli/transport`：node-hid 直连充电宝（N-API 原生模块，Electron 与 Node 通用）
 *   - `@mipb/cli/bridge`：本机 HTTP + SSE 桥接服务
 * 界面仍是 `apps/web` 的同一份 React 代码，只是固定走「本机桥接」通道（?desktop=1）。
 *
 * 相比浏览器版：无需 WebHID 设备选择器，启动即自动连接；设备热插拔后自动重连并刷新界面。
 */
import { app, BrowserWindow, Menu, dialog, shell } from 'electron';
import { randomBytes } from 'node:crypto';
import { existsSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { PowerBankClient, type HidTransport } from '@mipb/protocol';
import { NodeHidTransport, pickDevice, type HidDeviceInfo } from '@mipb/cli/transport';
import { startBridge, type BridgeHandle } from '@mipb/cli/bridge';

const APP_NAME = '小米移动电源详情';
const OFFICIAL_SITE = 'https://powerbank.mieco.net/';

/** 可切换的传输代理：桥接服务持有它，设备热插拔时无需重启服务 */
class TransportProxy implements HidTransport {
  private current: HidTransport | null = null;
  private off: (() => void) | null = null;
  private readonly handlers = new Set<(data: Uint8Array) => void>();

  get active(): HidTransport | null {
    return this.current;
  }

  attach(transport: HidTransport): void {
    this.detach();
    this.current = transport;
    this.off = transport.onReport((data) => {
      for (const handler of this.handlers) handler(data);
    });
  }

  detach(): void {
    this.off?.();
    this.off = null;
    this.current = null;
  }

  async write(frame: Uint8Array): Promise<void> {
    if (!this.current) throw new Error('设备未连接');
    await this.current.write(frame);
  }

  onReport(handler: (data: Uint8Array) => void): () => void {
    this.handlers.add(handler);
    return () => {
      this.handlers.delete(handler);
    };
  }

  async close(): Promise<void> {
    this.detach();
  }
}

interface Session {
  client: PowerBankClient;
  transport: NodeHidTransport;
  device: HidDeviceInfo;
  label: string;
}

const proxy = new TransportProxy();
let session: Session | null = null;
let bridge: BridgeHandle | null = null;
let win: BrowserWindow | null = null;
let attaching = false;

function resolveStaticDir(): string {
  const here = dirname(fileURLToPath(import.meta.url));
  const candidates = [
    join(process.resourcesPath ?? '', 'web'), // 打包后：Resources/web（extraResources）
    resolve(here, '../../web/dist'), // 开发：apps/web/dist
    resolve(here, '../web'),
  ];
  for (const dir of candidates) {
    if (dir && existsSync(join(dir, 'index.html'))) return dir;
  }
  return candidates[candidates.length - 1]!;
}

function dropSession(): void {
  if (!session) return;
  session.client.stopKeepalive();
  session.client.dispose();
  session.transport.close();
  session = null;
  proxy.detach();
}

/** 连接充电宝：握手成功后启动保活，失败返回 false（由调用方决定重试或提示） */
async function attachDevice(): Promise<boolean> {
  if (attaching) return false;
  attaching = true;
  try {
    dropSession();
    const device = pickDevice();
    if (!device) return false;

    let transport: NodeHidTransport | null = null;
    let client: PowerBankClient | null = null;
    try {
      transport = new NodeHidTransport(device.path, device.product, device.vendorId, device.productId, (error) => {
        console.error(`[mipb] 设备错误：${error.message}`);
        dropSession();
      });
      client = new PowerBankClient(transport);
      const hello = await client.hello();
      client.startKeepalive();
      session = { client, transport, device, label: `${hello.deviceName}（${hello.deviceModel}）` };
      proxy.attach(transport);
      console.log(`[mipb] 已连接：${session.label} SN ${hello.sn}`);
      return true;
    } catch (error) {
      console.error(`[mipb] 握手失败：${(error as Error).message}`);
      client?.dispose();
      transport?.close();
      return false;
    }
  } finally {
    attaching = false;
  }
}

/** 轮询等待设备出现（用户可能正在连按 8 次按键） */
async function waitForDevice(timeoutMs = 60_000): Promise<boolean> {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await attachDevice()) return true;
    await new Promise((r) => setTimeout(r, 2000));
  }
  return false;
}

async function promptForDevice(): Promise<boolean> {
  const { response } = await dialog.showMessageBox({
    type: 'warning',
    title: APP_NAME,
    message: '未检测到小米充电宝',
    detail:
      '请确认：\n' +
      '1. 用支持数据传输的 USB-C 线，把充电宝的「指定 USB-C 口」接到电脑\n' +
      '2. 连续快速按 8 次充电宝按键，进入数据传输模式\n\n' +
      '点击「重试」后会在 60 秒内持续检测。',
    buttons: ['重试', '仍然打开界面', '退出'],
    defaultId: 0,
    cancelId: 2,
  });
  if (response === 2) return false;
  if (response === 1) return true;
  return waitForDevice();
}

function createWindow(url: string, token: string): void {
  win = new BrowserWindow({
    width: 1120,
    height: 840,
    minWidth: 420,
    minHeight: 560,
    title: APP_NAME,
    backgroundColor: '#0b1020',
    webPreferences: { contextIsolation: true, nodeIntegration: false, sandbox: true },
  });

  win.webContents.setWindowOpenHandler(({ url: target }) => {
    if (/^https?:/i.test(target)) void shell.openExternal(target);
    return { action: 'deny' };
  });

  // 桥接端口是随机分配的，必须把地址一并传给界面（?bridge=），否则界面会默认连 8765
  const query = `bridge=${encodeURIComponent(url)}&token=${token}&autoconnect=1&desktop=1`;
  void win.loadURL(`${url}/?${query}`);
  win.on('closed', () => {
    win = null;
  });

  win.webContents.on('did-fail-load', (_event, code, description, failedUrl) => {
    console.error(`[mipb] 页面加载失败：${description}（${code}）${failedUrl}`);
  });

  /**
   * 冒烟自测：设置 MIPB_SELFTEST_OUT=/path/shot.png 时，界面加载 6 秒后自动截取窗口内容并退出。
   * 截图由 Electron 自己抓取，不受窗口层级、显示器与系统权限影响，可用于自动化验证。
   */
  const selfTestOut = process.env.MIPB_SELFTEST_OUT;
  if (selfTestOut) {
    win.webContents.once('did-finish-load', () => {
      setTimeout(() => {
        void win?.webContents
          .capturePage()
          .then((image) => {
            writeFileSync(selfTestOut, image.toPNG());
            console.log(`[mipb] 自测截图已保存：${selfTestOut}`);
          })
          .catch((error: Error) => console.error(`[mipb] 自测截图失败：${error.message}`))
          .finally(() => app.quit());
      }, 6000);
    });
  }
}

async function redetect(): Promise<void> {
  const ok = await attachDevice();
  if (!ok) {
    const { response } = await dialog.showMessageBox({ type: 'info', title: APP_NAME, message: '仍未检测到充电宝', buttons: ['好'], defaultId: 0 });
    void response;
    return;
  }
  win?.webContents.reload();
}

/** 发送断开命令，让充电宝退出数据传输模式（之后需重新连按 8 次按键） */
async function exitDataMode(): Promise<void> {
  if (!session) {
    await dialog.showMessageBox({ type: 'info', title: APP_NAME, message: '当前没有连接充电宝', buttons: ['好'] });
    return;
  }
  const { response } = await dialog.showMessageBox({
    type: 'question',
    title: APP_NAME,
    message: '让充电宝退出数据传输模式？',
    detail: '发送断开命令后，充电宝会退出数据传输模式；再次使用需要重新连按 8 次按键。',
    buttons: ['发送断开命令', '取消'],
    defaultId: 1,
    cancelId: 1,
  });
  if (response !== 0) return;
  try {
    await session.client.disconnect();
  } catch (error) {
    console.error(`[mipb] 断开失败：${(error as Error).message}`);
  }
  dropSession();
  win?.webContents.reload();
}

function buildMenu(): void {
  const isMac = process.platform === 'darwin';
  const template: Electron.MenuItemConstructorOptions[] = [
    ...(isMac
      ? [
          {
            label: APP_NAME,
            submenu: [{ role: 'about' as const, label: `关于${APP_NAME}` }, { type: 'separator' as const }, { role: 'hide' as const }, { role: 'quit' as const }],
          },
        ]
      : []),
    {
      label: '设备',
      submenu: [
        { label: '重新检测设备', click: () => void redetect() },
        { label: '让充电宝退出数据传输模式…', click: () => void exitDataMode() },
        { type: 'separator' },
        { label: '刷新界面', accelerator: 'CmdOrCtrl+R', click: () => win?.webContents.reload() },
        ...(isMac ? [] : [{ type: 'separator' as const }, { role: 'quit' as const, label: '退出' }]),
      ],
    },
    {
      label: '帮助',
      submenu: [
        { label: '打开小米官方网页版', click: () => void shell.openExternal(OFFICIAL_SITE) },
        {
          label: '关于',
          click: () =>
            void dialog.showMessageBox({
              title: APP_NAME,
              message: `${APP_NAME} ${app.getVersion()}`,
              detail: '跨平台 GUI（Electron）\n协议核心：@mipb/protocol\nUSB 传输：node-hid',
              buttons: ['好'],
            }),
        },
      ],
    },
  ];
  Menu.setApplicationMenu(Menu.buildFromTemplate(template));
}

async function main(): Promise<void> {
  const token = randomBytes(16).toString('hex');
  bridge = await startBridge({
    host: '127.0.0.1',
    port: 0,
    transport: proxy,
    staticDir: resolveStaticDir(),
    token,
    getStatus: () => ({
      transport: proxy.active,
      device: session
        ? { productName: session.device.product, vendorId: session.device.vendorId, productId: session.device.productId, path: session.device.path }
        : undefined,
    }),
    log: (message) => console.log(`[mipb] ${message}`),
  });

  if (!(await attachDevice())) {
    const proceed = await promptForDevice();
    if (!proceed) {
      app.quit();
      return;
    }
  }

  buildMenu();
  createWindow(bridge.url, token);

  // 设备被拔出后自动重连；重连成功刷新界面
  setInterval(() => {
    if (session || attaching) return;
    void attachDevice().then((ok) => {
      if (ok) win?.webContents.reload();
    });
  }, 3000);
}

app.setName(APP_NAME);

if (!app.requestSingleInstanceLock()) {
  app.quit();
} else {
  app.on('second-instance', () => {
    if (win) {
      if (win.isMinimized()) win.restore();
      win.show();
      win.focus();
    }
  });

  app.whenReady().then(() => void main());

  app.on('window-all-closed', () => app.quit());

  // 退出时只关闭本机句柄，不发送断开命令：充电宝保持数据传输模式，方便接着用官网或 CLI
  app.on('before-quit', () => {
    void bridge?.close();
    dropSession();
  });
}
