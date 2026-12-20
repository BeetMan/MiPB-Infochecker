import { useEffect, useMemo, useRef, useState } from 'react';
import { ConnectPanel } from './components/ConnectPanel';
import { CellsPanel } from './components/CellsPanel';
import { ConsolePanel } from './components/ConsolePanel';
import { HistoryPanel } from './components/HistoryPanel';
import { Overview } from './components/Overview';
import { useDevice } from './hooks/useDevice';
import { defaultBridgeBaseUrl } from './transport/bridge';
import { isWebHidSupported } from './transport/webhid';

type Tab = 'details' | 'cells' | 'history' | 'console';

const TABS: Array<{ key: Tab; label: string }> = [
  { key: 'details', label: '详细信息' },
  { key: 'cells', label: '分电池信息' },
  { key: 'history', label: '异常记录' },
  { key: 'console', label: '调试台' },
];

export default function App() {
  const device = useDevice();
  const [tab, setTab] = useState<Tab>('details');
  const webHidSupported = useMemo(() => isWebHidSupported(), []);
  const params = useMemo(() => new URLSearchParams(window.location.search), []);
  const [bridgeUrl, setBridgeUrl] = useState(
    defaultBridgeBaseUrl({
      search: window.location.search,
      origin: window.location.origin,
      isDevServer: import.meta.env.DEV,
    }),
  );
  const [bridgeToken, setBridgeToken] = useState(params.get('token') ?? '');
  /** 桌面应用（Electron）内固定走本机桥接，隐藏 WebHID 入口 */
  const desktopMode = params.get('desktop') === '1';
  const autoconnect = params.get('autoconnect') === '1';
  const startedRef = useRef(false);

  useEffect(() => {
    if (!autoconnect || startedRef.current) return;
    startedRef.current = true;
    void device.connectBridge(bridgeUrl, bridgeToken || undefined);
  }, [autoconnect, bridgeUrl, bridgeToken, device]);

  if (device.status !== 'connected' || !device.snapshot) {
    return (
      <ConnectPanel
        connecting={device.status === 'connecting'}
        webHidSupported={webHidSupported}
        desktopMode={desktopMode}
        error={device.error}
        bridgeUrl={bridgeUrl}
        bridgeToken={bridgeToken}
        onBridgeUrlChange={setBridgeUrl}
        onBridgeTokenChange={setBridgeToken}
        onConnectWebHid={() => void device.connectWebHid()}
        onConnectBridge={() => void device.connectBridge(bridgeUrl, bridgeToken || undefined)}
      />
    );
  }

  const { snapshot } = device;

  return (
    <div className="page">
      <header className="page-header">
        <img src="/icon.svg" alt="" className="logo" />
        <div className="grow">
          <h1>小米移动电源详情</h1>
          <p className="subtitle">
            {snapshot.hello.deviceName}（{snapshot.hello.deviceModel}）· {device.kind === 'webhid' ? 'WebHID 直连' : '本机桥接'}
          </p>
        </div>
        <div className="header-actions">
          <button type="button" className="btn btn-ghost btn-sm" disabled={device.busy} onClick={() => void device.refresh(true)}>
            {device.busy ? '读取中…' : '刷新'}
          </button>
          <label className="switch">
            <input type="checkbox" checked={device.live} onChange={(event) => device.setLive(event.target.checked)} />
            <span>实时</span>
          </label>
          <button type="button" className="btn btn-ghost btn-sm" onClick={device.exportJson}>
            导出 JSON
          </button>
          <button type="button" className="btn btn-danger btn-sm" onClick={() => void device.disconnect()}>
            断开连接
          </button>
        </div>
      </header>

      {device.error && <div className="alert alert-error">{device.error}</div>}

      <nav className="tabs" role="tablist">
        {TABS.map((item) => (
          <button
            key={item.key}
            type="button"
            role="tab"
            aria-selected={tab === item.key}
            className={tab === item.key ? 'tab active' : 'tab'}
            onClick={() => setTab(item.key)}
          >
            {item.label}
            {item.key === 'history' && snapshot.battery.historyErrorCount > 0 && (
              <span className="tab-badge">{snapshot.battery.historyErrorCount}</span>
            )}
          </button>
        ))}
      </nav>

      <main>
        {tab === 'details' && <Overview snapshot={snapshot} />}
        {tab === 'cells' && <CellsPanel snapshot={snapshot} />}
        {tab === 'history' && <HistoryPanel snapshot={snapshot} />}
        {tab === 'console' && (
          <ConsolePanel
            frames={device.frames}
            cellCount={snapshot.battery.cellCount}
            onSend={device.sendRaw}
            onClear={device.clearFrames}
          />
        )}
      </main>

      <footer className="footer">
        采集时间：{new Date(snapshot.capturedAt).toLocaleString('zh-CN', { hour12: false })}
        {device.live && ' · 实时刷新中（每 2 秒）'}
      </footer>
    </div>
  );
}
