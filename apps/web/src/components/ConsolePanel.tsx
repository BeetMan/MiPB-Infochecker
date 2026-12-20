import { useState } from 'react';
import { Cmd, buildCommand, buildHello, fromHex, toAscii, toHex, type FrameEvent } from '@mipb/protocol';

interface Props {
  frames: FrameEvent[];
  cellCount: number;
  onSend: (hex: string) => Promise<void>;
  onClear: () => void;
}

function formatTime(at: number): string {
  const date = new Date(at);
  const pad = (value: number, length = 2) => String(value).padStart(length, '0');
  return `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}.${pad(date.getMilliseconds(), 3)}`;
}

export function ConsolePanel({ frames, cellCount, onSend, onClear }: Props) {
  const [hex, setHex] = useState('');
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const cellEnd = Math.max(1, cellCount);
  const presets = [
    { label: 'Hello（握手）', build: () => toHex(buildHello()) },
    { label: '电池组信息', build: () => toHex(buildCommand(Cmd.GetBatteryInfo)) },
    { label: `分电芯状态 1-${cellEnd}`, build: () => toHex(buildCommand(Cmd.GetCellStatus, [1, cellEnd])) },
    { label: '电芯 1 编码', build: () => toHex(buildCommand(Cmd.GetBatteryId, [1])) },
    { label: '历史记录 1-7', build: () => toHex(buildCommand(Cmd.GetHistory, [1, 0, 7, 0])) },
    { label: '温度阈值与型号', build: () => toHex(buildCommand(Cmd.GetCellTempModel)) },
    { label: '心跳', build: () => toHex(buildCommand(Cmd.Heartbeat, [1])) },
    { label: '断开设备', build: () => toHex(buildCommand(Cmd.Disconnect)) },
  ];

  const send = async (value: string) => {
    setError(null);
    setSending(true);
    try {
      fromHex(value); // 校验格式
      await onSend(value);
      setHex('');
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    } finally {
      setSending(false);
    }
  };

  return (
    <div className="stack">
      <section className="card">
        <h3>预设命令</h3>
        <div className="chips">
          {presets.map((preset) => (
            <button key={preset.label} type="button" className="chip" disabled={sending} onClick={() => void send(preset.build())}>
              {preset.label}
            </button>
          ))}
        </div>

        <h3 className="mt">自定义帧</h3>
        <div className="form-row">
          <label className="grow">
            十六进制（自动补零至 32 字节）
            <input
              type="text"
              value={hex}
              onChange={(event) => setHex(event.target.value)}
              placeholder="A5 01 00 9D"
              onKeyDown={(event) => {
                if (event.key === 'Enter' && hex.trim()) void send(hex);
              }}
            />
          </label>
          <button type="button" className="btn btn-primary" disabled={sending || !hex.trim()} onClick={() => void send(hex)}>
            发送
          </button>
        </div>
        {error && <p className="alert alert-error">{error}</p>}
        <p className="hint">调试台发送的帧不会等待应答，设备响应会实时出现在下方报文日志中。</p>
      </section>

      <section className="card">
        <div className="card-head">
          <h3>报文日志（{frames.length}）</h3>
          <button type="button" className="btn btn-ghost btn-sm" onClick={onClear}>
            清空
          </button>
        </div>
        {frames.length === 0 ? (
          <p className="hint">暂无报文。</p>
        ) : (
          <div className="table-scroll">
            <table className="table mono">
              <thead>
                <tr>
                  <th>时间</th>
                  <th>方向</th>
                  <th>命令</th>
                  <th>CRC</th>
                  <th>报文</th>
                </tr>
              </thead>
              <tbody>
                {frames.map((frame, index) => (
                  <tr key={`${frame.at}-${index}`}>
                    <td>{formatTime(frame.at)}</td>
                    <td>
                      <span className={frame.direction === 'tx' ? 'badge badge-tx' : 'badge badge-rx'}>
                        {frame.direction === 'tx' ? '发送' : '接收'}
                      </span>
                    </td>
                    <td>{frame.frame ? `0x${frame.frame.cmd.toString(16).padStart(2, '0').toUpperCase()}` : '--'}</td>
                    <td>{frame.frame ? (frame.frame.crcOk ? '通过' : '失败') : '--'}</td>
                    <td>
                      <div className="hex">{frame.hex.replace(/(.{2})/g, '$1 ').trim()}</div>
                      {frame.frame && frame.frame.payload.length > 0 && (
                        <div className="ascii">ASCII: {toAscii(frame.frame.payload)}</div>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
}
