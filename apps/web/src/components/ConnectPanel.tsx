import { useState } from 'react';
import { MODELS } from '@mipb/protocol';

interface Props {
  connecting: boolean;
  webHidSupported: boolean;
  desktopMode: boolean;
  error: string | null;
  bridgeUrl: string;
  bridgeToken: string;
  onBridgeUrlChange: (value: string) => void;
  onBridgeTokenChange: (value: string) => void;
  onConnectWebHid: () => void;
  onConnectBridge: () => void;
}

const isAndroid = typeof navigator !== 'undefined' && /Android/i.test(navigator.userAgent);

export function ConnectPanel({
  connecting,
  webHidSupported,
  desktopMode,
  error,
  bridgeUrl,
  bridgeToken,
  onBridgeUrlChange,
  onBridgeTokenChange,
  onConnectWebHid,
  onConnectBridge,
}: Props) {
  const [showModels, setShowModels] = useState(false);
  const [showBridge, setShowBridge] = useState(desktopMode || !webHidSupported);
  const models = MODELS.filter((model) => model.isShow);

  return (
    <div className="page">
      <header className="page-header">
        <img src="/icon.svg" alt="" className="logo" />
        <div>
          <h1>小米移动电源详情</h1>
          <p className="subtitle">连接小米移动电源，查看设备详细信息及异常记录</p>
        </div>
      </header>

      {error && <div className="alert alert-error">{error}</div>}

      <section className="card">
        <h2>查看方法</h2>
        <ol className="steps">
          <li>
            <strong>第一步</strong>
            <p>用支持数据传输的 USB-C 线，将充电宝的「指定 USB-C 口」连接至电脑或手机</p>
            <p className="hint">
              不同型号的「指定 USB-C 口」不同，详见{' '}
              <button type="button" className="link" onClick={() => setShowModels((v) => !v)}>
                支持的设备型号
              </button>
            </p>
          </li>
          <li>
            <strong>第二步</strong>
            <p>连续快速按 8 次移动电源上的按键，进入数据传输模式</p>
          </li>
          <li>
            <strong>第三步</strong>
            <p>
              {desktopMode
                ? '应用会自动连接充电宝；若未自动连接，点击下方「重新连接」'
                : '点击下方「建立连接」，在配对弹窗中选择「XiaomiPowerBank」完成连接'}
            </p>
          </li>
        </ol>

        <div className="actions">
          {!desktopMode && (
            <button type="button" className="btn btn-primary" disabled={connecting || !webHidSupported} onClick={onConnectWebHid}>
              {connecting ? '正在连接…' : webHidSupported ? '建立连接' : '当前浏览器不支持 WebHID'}
            </button>
          )}
          {desktopMode ? (
            <button type="button" className="btn btn-primary" disabled={connecting} onClick={onConnectBridge}>
              {connecting ? '正在连接…' : '重新连接'}
            </button>
          ) : (
            <button type="button" className="btn btn-ghost" onClick={() => setShowBridge((v) => !v)}>
              {showBridge ? '收起桥接连接' : '使用本机桥接连接'}
            </button>
          )}
        </div>

        {desktopMode ? (
          <p className="hint">桌面应用通过本机 USB 直接读取充电宝，无需浏览器与 WebHID。</p>
        ) : (
          <>
            {!webHidSupported && (
              <p className="hint">
                当前浏览器不提供 WebHID（Safari / Firefox / iOS 均不支持）。可改用 Chrome、Edge、Opera，或使用下方「本机桥接」方式。
                {isAndroid && ' Android 需 Android 17 及以上、Chrome 158 及以上才提供 WebHID。'}
              </p>
            )}
            {webHidSupported && isAndroid && (
              <p className="hint">当前手机浏览器支持 WebHID，可用 USB-C 线直连充电宝；若未弹出设备选择，请改用「本机桥接」。</p>
            )}
          </>
        )}
      </section>

      {showBridge && !desktopMode && (
        <section className="card">
          <h2>本机桥接连接</h2>
          <p className="hint">
            在电脑上运行 <code>npm run cli -- serve</code>，即可让任意浏览器（含 Safari、Firefox、手机）查看插在电脑上的充电宝。
          </p>
          <div className="form-row">
            <label>
              桥接地址
              <input
                type="text"
                value={bridgeUrl}
                onChange={(event) => onBridgeUrlChange(event.target.value)}
                placeholder="http://127.0.0.1:8765"
              />
            </label>
            <label>
              访问密钥（可选）
              <input type="text" value={bridgeToken} onChange={(event) => onBridgeTokenChange(event.target.value)} placeholder="--token 指定的值" />
            </label>
          </div>
          <button type="button" className="btn btn-primary" disabled={connecting} onClick={onConnectBridge}>
            {connecting ? '正在连接…' : '通过桥接连接'}
          </button>
        </section>
      )}

      {showModels && (
        <section className="card">
          <h2>支持的设备型号</h2>
          <div className="table-scroll">
            <table className="table">
              <thead>
                <tr>
                  <th>编号</th>
                  <th>产品名称</th>
                  <th>型号</th>
                  <th>指定 USB-C 口</th>
                </tr>
              </thead>
              <tbody>
                {models.map((model, index) => (
                  <tr key={model.id}>
                    <td>{index + 1}</td>
                    <td>{model.name}</td>
                    <td>{model.model}</td>
                    <td>{model.connection}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}
    </div>
  );
}
