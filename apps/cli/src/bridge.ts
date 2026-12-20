import { createReadStream, existsSync, statSync } from 'node:fs';
import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http';
import { extname, join, normalize, resolve } from 'node:path';
import { fromHex, OUTPUT_REPORT_SIZE, padReport, toHex, type HidTransport } from '@mipb/protocol';

export interface BridgeOptions {
  host: string;
  port: number;
  /** 为空时只提供静态页面与状态接口（不接设备） */
  transport: HidTransport | null;
  device?: { productName?: string; vendorId?: number; productId?: number; path?: string };
  /** Web 界面构建产物目录（apps/web/dist） */
  staticDir?: string;
  /** 访问密钥；监听非本机地址时必填 */
  token?: string;
  log?: (message: string) => void;
  /**
   * 动态状态：桌面应用在设备热插拔时使用（transport 换成可切换的代理对象）。
   * 缺省时按构造参数 transport / device 计算。
   */
  getStatus?: () => { transport: HidTransport | null; device?: BridgeOptions['device'] };
}

type DisconnectAwareTransport = HidTransport & {
  onDisconnect?: (handler: (error: Error) => void) => () => void;
  connected?: boolean;
};

const MIME: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.webmanifest': 'application/manifest+json',
  '.woff2': 'font/woff2',
};

export const isLoopbackHost = (host: string) => host === '127.0.0.1' || host === 'localhost' || host === '::1';

const isUnspecifiedHost = (host: string) => host === '0.0.0.0' || host === '::';

/** 浏览器可打开的访问地址；token 做查询参数编码。 */
export function formatBridgeAccessUrl(baseUrl: string, token?: string): string {
  if (!token) return baseUrl;
  const url = new URL(baseUrl.endsWith('/') ? baseUrl : `${baseUrl}/`);
  url.searchParams.set('token', token);
  return url.toString().replace(/\/$/, '').replace(/\/\?/, '?');
}

export function displayHostForListen(host: string): string {
  if (isLoopbackHost(host) || isUnspecifiedHost(host)) return '127.0.0.1';
  return host;
}

function sendJson(res: ServerResponse, status: number, body: unknown): void {
  const payload = JSON.stringify(body);
  res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'content-length': Buffer.byteLength(payload) });
  res.end(payload);
}

async function readBody(req: IncomingMessage, limit = 4096): Promise<string> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    const buffer = chunk as Buffer;
    size += buffer.length;
    if (size > limit) throw new Error('请求体过大');
    chunks.push(buffer);
  }
  return Buffer.concat(chunks).toString('utf8');
}

/** 校验并补齐输出报告：超过 32 字节拒绝，不足则补零。 */
export function prepareOutputReport(hex: string): Uint8Array {
  const frame = fromHex(hex);
  if (frame.length === 0) throw new Error('帧内容为空');
  if (frame.length > OUTPUT_REPORT_SIZE) {
    throw new Error(`输出报告超过 ${OUTPUT_REPORT_SIZE} 字节（实际 ${frame.length}）`);
  }
  return padReport(frame);
}

export interface BridgeHandle {
  url: string;
  port: number;
  host: string;
  markDisconnected: (reason?: string) => void;
  attachTransport: (transport: HidTransport | null, device?: BridgeOptions['device']) => void;
  close: () => Promise<void>;
}

/**
 * 本地桥接服务：浏览器通过 HTTP + SSE 与本机 node-hid 通信。
 * 这样 Safari / Firefox / 手机浏览器无需 WebHID 也能查看充电宝详情。
 */
export async function startBridge(options: BridgeOptions): Promise<BridgeHandle> {
  const { host, port, staticDir, token } = options;
  const log = options.log ?? (() => {});

  if (!isLoopbackHost(host) && !token) {
    throw new Error('监听非本机地址时必须提供 --token <密钥>，避免局域网内任意设备向充电宝发送指令');
  }

  let liveTransport: DisconnectAwareTransport | null = options.transport;
  let liveDevice = options.device;
  let deviceOnline = Boolean(options.transport);
  let disconnectReason: string | null = options.transport ? null : '桥接服务未连接设备';
  let offReport: (() => void) | undefined;
  let offDisconnect: (() => void) | undefined;
  let sessionId = 0;

  const clients = new Set<ServerResponse>();
  const broadcast = (event: string, data: unknown) => {
    const payload = `event: ${event}\ndata: ${JSON.stringify(data)}\n\n`;
    for (const client of clients) {
      if (!client.writableEnded) client.write(payload);
    }
  };

  const currentState = () => {
    if (options.getStatus) {
      const state = options.getStatus();
      const connected = Boolean(state.transport) && deviceOnline;
      return {
        transport: connected ? state.transport : null,
        device: state.device,
        connected,
      };
    }
    const connected = deviceOnline && Boolean(liveTransport) && liveTransport?.connected !== false;
    return {
      transport: connected ? liveTransport : null,
      device: liveDevice,
      connected,
    };
  };

  const statusBody = () => {
    const state = currentState();
    return {
      ok: true,
      bridge: 'mipb-infochecker',
      device: state.device ?? null,
      connected: state.connected,
      disconnectReason: state.connected ? null : disconnectReason,
      sessionId,
    };
  };

  const bindTransport = (transport: DisconnectAwareTransport | null) => {
    offReport?.();
    offDisconnect?.();
    offReport = undefined;
    offDisconnect = undefined;
    if (!transport) return;
    const boundSession = sessionId;
    offReport = transport.onReport((data) => {
      if (boundSession !== sessionId || !deviceOnline) return;
      broadcast('report', { hex: toHex(data), at: Date.now() });
    });
    if (typeof transport.onDisconnect === 'function') {
      offDisconnect = transport.onDisconnect((error) => {
        if (boundSession !== sessionId) return;
        markDisconnected(error.message);
      });
    }
  };

  const markDisconnected = (reason = '设备已断开') => {
    if (!deviceOnline) return;
    deviceOnline = false;
    disconnectReason = reason;
    sessionId += 1;
    offReport?.();
    offDisconnect?.();
    offReport = undefined;
    offDisconnect = undefined;
    try {
      void liveTransport?.close();
    } catch {
      // 设备可能已拔出
    }
    broadcast('status', statusBody());
    log(`设备已断开：${reason}`);
  };

  const attachTransport = (transport: HidTransport | null, device?: BridgeOptions['device']) => {
    sessionId += 1;
    liveTransport = transport;
    liveDevice = device ?? liveDevice;
    deviceOnline = Boolean(transport);
    disconnectReason = transport ? null : '桥接服务未连接设备';
    bindTransport(transport);
    broadcast('status', statusBody());
  };

  bindTransport(liveTransport);

  const authorized = (req: IncomingMessage, url: URL): boolean => {
    if (!token) return true;
    return req.headers['x-mipb-token'] === token || url.searchParams.get('token') === token;
  };

  const server: Server = createServer(async (req, res) => {
    const url = new URL(req.url ?? '/', `http://${req.headers.host ?? 'localhost'}`);

    res.setHeader('access-control-allow-origin', req.headers.origin ?? '*');
    res.setHeader('access-control-allow-headers', 'content-type, x-mipb-token');
    res.setHeader('access-control-allow-methods', 'GET, POST, OPTIONS');
    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      res.end();
      return;
    }

    // 访问密钥只保护 /api/*（读取状态、订阅报文、发送指令）；静态界面资源无需鉴权，
    // 否则页面的 JS/CSS 会因不带 token 而 401，界面无法渲染。
    if (url.pathname.startsWith('/api/') && !authorized(req, url)) {
      sendJson(res, 401, { ok: false, error: '未授权：缺少或错误的访问密钥' });
      return;
    }

    if (url.pathname === '/api/status') {
      sendJson(res, 200, statusBody());
      return;
    }

    if (url.pathname === '/api/events' && req.method === 'GET') {
      res.writeHead(200, {
        'content-type': 'text/event-stream; charset=utf-8',
        'cache-control': 'no-cache, no-transform',
        connection: 'keep-alive',
        'x-accel-buffering': 'no',
      });
      res.write(`event: status\ndata: ${JSON.stringify(statusBody())}\n\n`);
      clients.add(res);
      req.on('close', () => clients.delete(res));
      return;
    }

    if (url.pathname === '/api/write' && req.method === 'POST') {
      const state = currentState();
      if (!state.transport || !state.connected) {
        sendJson(res, 503, { ok: false, error: '桥接服务未连接设备' });
        return;
      }
      try {
        const body = JSON.parse((await readBody(req)) || '{}') as { hex?: string };
        if (!body.hex) throw new Error('缺少 hex 参数');
        const frame = prepareOutputReport(body.hex);
        await state.transport.write(frame);
        broadcast('tx', { hex: toHex(frame), at: Date.now() });
        sendJson(res, 200, { ok: true });
      } catch (error) {
        const message = (error as Error).message;
        if (!currentState().connected) {
          sendJson(res, 503, { ok: false, error: '桥接服务未连接设备' });
          return;
        }
        sendJson(res, 400, { ok: false, error: message });
      }
      return;
    }

    // 静态资源（Web 界面构建产物）
    if (staticDir && existsSync(staticDir)) {
      const relative = normalize(decodeURIComponent(url.pathname)).replace(/^(\.\.[/\\])+/, '').replace(/^[/\\]+/, '');
      let file = resolve(join(staticDir, relative));
      if (!file.startsWith(resolve(staticDir))) {
        sendJson(res, 403, { ok: false, error: '非法路径' });
        return;
      }
      if (!existsSync(file) || statSync(file).isDirectory()) file = resolve(join(staticDir, 'index.html'));
      if (existsSync(file)) {
        res.writeHead(200, { 'content-type': MIME[extname(file)] ?? 'application/octet-stream' });
        createReadStream(file).pipe(res);
        return;
      }
    }

    sendJson(res, 404, { ok: false, error: '未找到资源；请先执行 npm run build 生成 Web 界面' });
  });

  // SSE 保活，避免中间代理断开
  const heartbeat = setInterval(() => {
    for (const client of clients) if (!client.writableEnded) client.write(': keepalive\n\n');
  }, 15_000);

  await new Promise<void>((resolvePromise, reject) => {
    server.once('error', reject);
    server.listen(port, host, () => resolvePromise());
  });

  const address = server.address();
  const actualPort = typeof address === 'object' && address ? address.port : port;
  const url = `http://${displayHostForListen(host)}:${actualPort}`;
  log(`桥接服务已启动：${url}`);

  return {
    url,
    port: actualPort,
    host,
    markDisconnected,
    attachTransport,
    close: async () => {
      clearInterval(heartbeat);
      offReport?.();
      offDisconnect?.();
      for (const client of clients) client.end();
      clients.clear();
      await new Promise<void>((resolvePromise) => server.close(() => resolvePromise()));
    },
  };
}
