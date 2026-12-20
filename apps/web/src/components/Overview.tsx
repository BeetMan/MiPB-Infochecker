import type { DeviceSnapshot } from '@mipb/protocol';
import { FieldTable, type Field } from './FieldTable';

function Ring({ percent }: { percent: number }) {
  const radius = 52;
  const circumference = 2 * Math.PI * radius;
  const value = Math.max(0, Math.min(100, percent));
  return (
    <svg viewBox="0 0 128 128" className="ring" role="img" aria-label={`剩余电量 ${value}%`}>
      <circle cx="64" cy="64" r={radius} className="ring-track" />
      <circle
        cx="64"
        cy="64"
        r={radius}
        className="ring-value"
        strokeDasharray={circumference}
        strokeDashoffset={circumference * (1 - value / 100)}
        transform="rotate(-90 64 64)"
      />
      <text x="64" y="62" className="ring-text">
        {value}%
      </text>
      <text x="64" y="84" className="ring-sub">
        剩余电量
      </text>
    </svg>
  );
}

function Tile({ label, value, sub }: { label: string; value: string; sub?: string }) {
  return (
    <div className="tile">
      <span className="tile-label">{label}</span>
      <span className="tile-value">{value}</span>
      {sub && <span className="tile-sub">{sub}</span>}
    </div>
  );
}

export function Overview({ snapshot }: { snapshot: DeviceSnapshot }) {
  const { hello, battery, tempModel } = snapshot;

  const basicFields: Field[] = [
    { label: '产品名称', value: hello.deviceName },
    { label: '产品型号', value: hello.deviceModel },
    { label: '设备 SN 码', value: <code>{hello.sn}</code> },
    { label: '充电状态', value: hello.chargingStatus.description },
    { label: '型号 ID', value: hello.modelId },
  ];

  const batteryFields: Field[] = [
    { label: '电池健康度', value: `${battery.batteryHealth}%` },
    { label: '电池循环次数', value: `${battery.cycleCount} 次` },
    { label: '电池温度', value: `${battery.batteryTemperature} °C` },
    { label: '电池串总电压', value: `${(battery.batteryVoltage / 1000).toFixed(2)} V` },
    { label: '电池电流', value: `${(battery.batteryCurrentSigned / 1000).toFixed(2)} A` },
    { label: '电芯数量', value: battery.cellCount },
    { label: '激活状态', value: battery.activateStatus.description },
    { label: '当前故障码', value: battery.chargeState.faultType === 0 ? '0（正常）' : battery.chargeState.faultType },
    { label: '历史异常条数', value: battery.historyErrorCount },
    { label: '工作温度范围', value: tempModel?.success ? tempModel.tempRange : (hello.model?.tempRange ?? '--') },
  ];

  return (
    <div className="stack">
      <section className="card hero">
        <Ring percent={battery.batteryLevel} />
        <div className="hero-body">
          <h2>{hello.deviceName}</h2>
          <p className="hero-sub">
            {hello.deviceModel} · SN {hello.sn}
          </p>
          <div className="tiles">
            <Tile label="电池温度" value={`${battery.batteryTemperature} °C`} />
            <Tile label="总电压" value={`${(battery.batteryVoltage / 1000).toFixed(2)} V`} />
            <Tile label="电流" value={`${(battery.batteryCurrentSigned / 1000).toFixed(2)} A`} />
            <Tile label="健康度" value={`${battery.batteryHealth}%`} sub={`循环 ${battery.cycleCount} 次`} />
          </div>
        </div>
      </section>

      <section className="card">
        <h3>基础信息</h3>
        <FieldTable fields={basicFields} />
      </section>

      <section className="card">
        <h3>电池信息</h3>
        <FieldTable fields={batteryFields} />
        {tempModel?.success && tempModel.batteryModel && (
          <p className="hint">电芯型号：{tempModel.batteryModel}</p>
        )}
      </section>
    </div>
  );
}
