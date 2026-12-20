import { useCallback, useEffect, useRef, useState } from 'react';
import { PowerBankClient, snapshotToJson, type DeviceSnapshot, type FrameEvent, type HidTransport } from '@mipb/protocol';
import { BridgeTransport } from '../transport/bridge';
import { WebHidTransport, requestWebHidDevice } from '../transport/webhid';

export type ConnectionKind = 'webhid' | 'bridge';
export type ConnectionStatus = 'idle' | 'connecting' | 'connected' | 'error';

const MAX_FRAMES = 400;
const LIVE_INTERVAL_MS = 2000;

const HANDSHAKE_HINT =
  '设备未响应握手。请确认：① 使用充电宝的「指定 USB-C 口」；② 使用支持数据传输的 USB-C 线；③ 连接后连续快速按 8 次按键进入数据传输模式；④ 在设备选择弹窗中选择 XiaomiPowerBank。';

function friendlyError(error: unknown): string {
  if (error instanceof DOMException && error.name === 'NotAllowedError') return '未获得设备访问授权，请重新点击连接并在弹窗中选择设备';
  if (error instanceof DOMException && error.name === 'NotFoundError') return '未选择设备';
  return error instanceof Error ? error.message : String(error);
}

export function useDevice() {
  const [status, setStatus] = useState<ConnectionStatus>('idle');
  const [error, setError] = useState<string | null>(null);
  const [kind, setKind] = useState<ConnectionKind | null>(null);
  const [snapshot, setSnapshot] = useState<DeviceSnapshot | null>(null);
  const [frames, setFrames] = useState<FrameEvent[]>([]);
  const [busy, setBusy] = useState(false);
  const [live, setLive] = useState(false);

  const sessionRef = useRef<{ client: PowerBankClient; transport: HidTransport } | null>(null);
  const busyRef = useRef(false);
  busyRef.current = busy;

  const pushFrame = useCallback((event: FrameEvent) => {
    setFrames((prev) => {
      const next = [event, ...prev];
      return next.length > MAX_FRAMES ? next.slice(0, MAX_FRAMES) : next;
    });
  }, []);

  const handleUnexpectedDisconnect = useCallback((message: string) => {
    const session = sessionRef.current;
    session?.client.abortAll(message);
    session?.client.dispose();
    void Promise.resolve(session?.transport.close()).catch(() => {});
    sessionRef.current = null;
    setLive(false);
    setBusy(false);
    setSnapshot(null);
    setStatus('error');
    setError(message);
  }, []);

  /** 建立会话：握手 → 完整读取 → 启动保活 */
  const open = useCallback(
    async (transport: HidTransport, connectionKind: ConnectionKind) => {
      const client = new PowerBankClient(transport, { onFrame: pushFrame });
      sessionRef.current = { client, transport };
      setKind(connectionKind);
      setBusy(true);
      try {
        let hello;
        try {
          hello = await client.hello();
        } catch {
          throw new Error(HANDSHAKE_HINT);
        }
        const result = await client.readAll({ hello });
        setSnapshot(result);
        client.startKeepalive();
        setStatus('connected');
        setError(null);
      } catch (err) {
        client.dispose();
        sessionRef.current = null;
        await Promise.resolve(transport.close()).catch(() => {});
        throw err;
      } finally {
        setBusy(false);
      }
    },
    [pushFrame],
  );

  const connectWebHid = useCallback(async () => {
    setStatus('connecting');
    setError(null);
    try {
      const device = await requestWebHidDevice();
      const transport = await WebHidTransport.create(device, () => handleUnexpectedDisconnect('设备已断开连接'));
      await open(transport, 'webhid');
    } catch (err) {
      setStatus('error');
      setError(friendlyError(err));
    }
  }, [handleUnexpectedDisconnect, open]);

  const connectBridge = useCallback(
    async (baseUrl: string, token?: string) => {
      setStatus('connecting');
      setError(null);
      try {
        const transport = await BridgeTransport.connect(baseUrl, token, (message) => handleUnexpectedDisconnect(message));
        await open(transport, 'bridge');
      } catch (err) {
        setStatus('error');
        setError(friendlyError(err));
      }
    },
    [handleUnexpectedDisconnect, open],
  );

  /** 刷新：full=重新读取全部信息；否则只刷新电池与分电芯状态（实时模式用） */
  const refresh = useCallback(async (full = true) => {
    const session = sessionRef.current;
    if (!session || busyRef.current) return;
    setBusy(true);
    try {
      if (full) {
        setSnapshot(await session.client.readAll());
      } else {
        const battery = await session.client.getBatteryInfo();
        const cells = await session.client.getCellStatus(1, Math.max(1, battery.cellCount));
        setSnapshot((prev) => (prev ? { ...prev, capturedAt: new Date().toISOString(), battery, cells } : prev));
      }
      setError(null);
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setBusy(false);
    }
  }, []);

  const disconnect = useCallback(async () => {
    const session = sessionRef.current;
    if (!session) return;
    setBusy(true);
    try {
      await session.client.disconnect();
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      session.client.dispose();
      sessionRef.current = null;
      setSnapshot(null);
      setFrames([]);
      setKind(null);
      setLive(false);
      setStatus('idle');
      setBusy(false);
    }
  }, []);

  const sendRaw = useCallback(async (hex: string) => {
    const session = sessionRef.current;
    if (!session) throw new Error('未连接设备');
    if (busyRef.current) throw new Error('正在读取数据，请稍后再发送自定义帧');
    await session.client.sendRaw(hex);
  }, []);

  const clearFrames = useCallback(() => setFrames([]), []);

  const exportJson = useCallback(() => {
    if (!snapshot) return;
    const blob = new Blob([JSON.stringify(snapshotToJson(snapshot), null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `mipb-${snapshot.hello.deviceModel}-${Date.now()}.json`;
    link.click();
    URL.revokeObjectURL(url);
  }, [snapshot]);

  useEffect(() => {
    if (!live || status !== 'connected') return;
    const timer = setInterval(() => void refresh(false), LIVE_INTERVAL_MS);
    return () => clearInterval(timer);
  }, [live, status, refresh]);

  useEffect(
    () => () => {
      const session = sessionRef.current;
      session?.client.dispose();
      void Promise.resolve(session?.transport.close()).catch(() => {});
      sessionRef.current = null;
    },
    [],
  );

  return {
    status,
    error,
    kind,
    snapshot,
    frames,
    busy,
    live,
    setLive,
    connectWebHid,
    connectBridge,
    refresh,
    disconnect,
    sendRaw,
    clearFrames,
    exportJson,
  };
}
