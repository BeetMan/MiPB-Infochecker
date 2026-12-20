import type { DeviceSnapshot } from '@mipb/protocol';
import { FieldTable, type Field } from './FieldTable';

export function CellsPanel({ snapshot }: { snapshot: DeviceSnapshot }) {
  const { cells, cellIds, battery, tempModel } = snapshot;
  const idsByIndex = new Map(cellIds.map((cell) => [cell.cellIndex, cell]));

  if (cells.cells.length === 0) {
    return (
      <section className="card">
        <h3>分电池信息</h3>
        <p className="hint">暂无数据，点击「刷新」重新获取。</p>
      </section>
    );
  }

  return (
    <div className="stack">
      <section className="card">
        <h3>分电池信息</h3>
        <div className="table-scroll">
          <table className="table">
            <thead>
              <tr>
                <th>电池</th>
                <th>电压</th>
                <th>电流</th>
                <th>温度</th>
              </tr>
            </thead>
            <tbody>
              {cells.cells.map((cell) => (
                <tr key={cell.index}>
                  <td>电池 {cell.index}</td>
                  <td>{(cell.voltage / 1000).toFixed(2)} V</td>
                  <td>{(cell.current / 1000).toFixed(2)} A</td>
                  <td>{cell.temperature} °C</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <p className="hint">
          电池串总电压 {(battery.batteryVoltage / 1000).toFixed(2)} V · 电芯数量 {battery.cellCount}
        </p>
      </section>

      {cellIds.map((cell) => {
        const parsed = cell.parsed;
        const fields: Field[] = parsed
          ? [
              { label: '电芯编码', value: <code>{cell.batteryId}</code> },
              { label: '生产厂商', value: parsed.fixed.assemblyFactory },
              { label: '电芯型号', value: parsed.miCodeInfo.cellModel },
              { label: '项目代号', value: parsed.miCodeInfo.project },
              { label: '电池类型', value: parsed.fixed.batteryType },
              { label: '产品类型', value: parsed.fixed.productType },
              { label: '生产日期', value: parsed.fixed.productionDate },
              { label: '梯次利用', value: parsed.ladderCode },
            ]
          : [{ label: '电芯编码', value: cell.batteryId || '--' }];

        return (
          <section className="card" key={`id-${cell.cellIndex}`}>
            <h3>电芯 {cell.cellIndex} 编码</h3>
            <FieldTable fields={fields} />
            {!idsByIndex.has(cell.cellIndex) && <p className="hint">未获取到该电芯编码</p>}
          </section>
        );
      })}

      {tempModel?.success && (
        <section className="card">
          <h3>电芯规格</h3>
          <FieldTable
            fields={[
              { label: '电芯型号', value: tempModel.batteryModel || '--' },
              { label: '工作温度范围', value: tempModel.tempRange },
            ]}
          />
        </section>
      )}
    </div>
  );
}
