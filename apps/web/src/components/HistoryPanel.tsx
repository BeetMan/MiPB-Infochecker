import type { DeviceSnapshot, HistoryRecord } from '@mipb/protocol';

function formatTime(isoTime: string): string {
  if (!isoTime) return '--';
  return isoTime.replace('T', ' ').replace(/\.\d+Z$/, ' UTC');
}

function HistoryTable({ records }: { records: HistoryRecord[] }) {
  return (
    <div className="table-scroll">
      <table className="table">
        <thead>
          <tr>
            <th>发生时间</th>
            <th>电芯</th>
            <th>异常类型</th>
            <th>数值</th>
          </tr>
        </thead>
        <tbody>
          {records.map((record, index) => (
            <tr key={`${record.timestamp}-${record.cellId}-${record.errorType.code}-${index}`}>
              <td>{formatTime(record.isoTime)}</td>
              <td>{record.cellId}</td>
              <td>{record.errorType.description}</td>
              <td>{record.errorType.code === 3 || record.errorType.code === 4 ? `${record.value} °C` : record.value}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/** 历史异常面板：区分零条、全部被过滤、读取不完整与完整读取。 */
export function HistoryPanel({ snapshot }: { snapshot: DeviceSnapshot }) {
  const history = snapshot.history;
  const reported = snapshot.battery.historyErrorCount;

  if (!history) {
    return (
      <section className="card">
        <h3>异常记录</h3>
        <p className="hint">
          {reported === 0
            ? '设备未报告历史异常（记录 0 条）。记录为 0 不代表当前电芯正常，请结合电芯数据判断。'
            : `设备报告 ${reported} 条历史异常，但本次未读取明细，可点击「刷新」重试。`}
        </p>
      </section>
    );
  }

  const records = history.records;
  const filtered = history.filtered;
  const alerts = history.alerts;
  const incomplete = history.complete === false || history.error != null;
  const reason = history.error ?? '未读取完全部分页';

  if (!incomplete && records.length === 0 && alerts.length === 0 && filtered.length === 0) {
    return (
      <section className="card">
        <h3>异常记录</h3>
        <p className="hint">
          {reported === 0
            ? '设备未报告历史异常（记录 0 条）。记录为 0 不代表当前电芯正常，请结合电芯数据判断。'
            : `设备报告 ${reported} 条历史异常，但未返回有效明细，可点击「刷新」重试。`}
        </p>
      </section>
    );
  }

  const title =
    records.length > 0
      ? `异常记录（${records.length} 条）`
      : incomplete
        ? '异常记录（读取不完整）'
        : filtered.length > 0
          ? `异常记录（已过滤 ${filtered.length} 条）`
          : `异常记录提醒（${alerts.length} 条）`;

  return (
    <section className="card">
      <h3>{title}</h3>
      {incomplete && (
        <p className="alert alert-error">
          读取不完整：{reason}
          {records.length > 0 ? `；已保留 ${records.length} 条有效记录` : ''}
        </p>
      )}
      {alerts.length > 0 && <p className="hint">过压 / 欠压提醒：{alerts.join('、')}</p>}
      {records.length > 0 && <HistoryTable records={records} />}
      {records.length === 0 &&
        alerts.length === 0 &&
        (incomplete ? (
          <p className="hint">尚未读取到有效异常记录，可点击「刷新」重试。</p>
        ) : (
          <p className="hint">有效异常 0 条；设备返回的 {filtered.length} 条记录时间戳无效，已过滤。</p>
        ))}
      {filtered.length > 0 && (
        <details>
          <summary className="hint">已过滤的脏数据（{filtered.length} 条，固件时钟未校准）</summary>
          <HistoryTable records={filtered} />
        </details>
      )}
    </section>
  );
}
