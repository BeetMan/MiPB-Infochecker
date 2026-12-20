import type { BatteryCodeInfo, CellIdInfo, DeviceSnapshot, HistoryRecord } from './types.js';

export const formatVoltage = (mv: number): string => `${(mv / 1000).toFixed(2)} V`;
export const formatCurrent = (ma: number): string => `${(ma / 1000).toFixed(2)} A`;
export const formatTemperature = (c: number): string => `${c} °C`;
export const formatPercent = (v: number): string => `${v}%`;

export interface InfoRow {
  group: string;
  label: string;
  value: string;
}

/** 电芯编码的可读拆解 */
export function batteryCodeRows(cell: CellIdInfo): InfoRow[] {
  const parsed: BatteryCodeInfo | null = cell.parsed;
  const group = `电芯 ${cell.cellIndex} 编码`;
  if (!parsed) return [{ group, label: '电芯编码', value: cell.batteryId || '--' }];
  return [
    { group, label: '电芯编码', value: cell.batteryId || '--' },
    { group, label: '生产厂商', value: parsed.fixed.assemblyFactory },
    { group, label: '电芯型号', value: parsed.miCodeInfo.cellModel },
    { group, label: '项目代号', value: parsed.miCodeInfo.project },
    { group, label: '电池类型', value: parsed.fixed.batteryType },
    { group, label: '产品类型', value: parsed.fixed.productType },
    { group, label: '生产日期', value: parsed.fixed.productionDate },
    { group, label: '梯次利用', value: parsed.ladderCode },
  ];
}

/** 把快照整理成「分组 / 字段 / 值」的行列表，供 CLI 表格与 Web 详情页共用 */
export function snapshotRows(snapshot: DeviceSnapshot): InfoRow[] {
  const { hello, battery, cells, cellIds, tempModel } = snapshot;
  const rows: InfoRow[] = [
    { group: '基础信息', label: '产品名称', value: hello.deviceName },
    { group: '基础信息', label: '产品型号', value: hello.deviceModel },
    { group: '基础信息', label: '设备 SN 码', value: hello.sn },
    { group: '基础信息', label: '充电状态', value: hello.chargingStatus.description },
    { group: '基础信息', label: '型号 ID', value: String(hello.modelId) },
    { group: '电池信息', label: '当前剩余电量', value: formatPercent(battery.batteryLevel) },
    { group: '电池信息', label: '电池健康度', value: formatPercent(battery.batteryHealth) },
    { group: '电池信息', label: '电池循环次数', value: `${battery.cycleCount} 次` },
    { group: '电池信息', label: '电池温度', value: formatTemperature(battery.batteryTemperature) },
    { group: '电池信息', label: '电池串总电压', value: formatVoltage(battery.batteryVoltage) },
    { group: '电池信息', label: '电池电流', value: formatCurrent(battery.batteryCurrentSigned) },
    { group: '电池信息', label: '电芯数量', value: String(battery.cellCount) },
    { group: '电池信息', label: '激活状态', value: battery.activateStatus.description },
    { group: '电池信息', label: '当前故障码', value: String(battery.chargeState.faultType) },
    { group: '电池信息', label: '历史异常条数', value: String(battery.historyErrorCount) },
  ];

  if (tempModel?.success) {
    rows.push({ group: '电芯规格', label: '电芯型号', value: tempModel.batteryModel || '--' });
    rows.push({ group: '电芯规格', label: '工作温度范围', value: tempModel.tempRange });
  }

  for (const cell of cells.cells) {
    rows.push({ group: '分电池信息', label: `电池 ${cell.index} 电压`, value: formatVoltage(cell.voltage) });
    rows.push({ group: '分电池信息', label: `电池 ${cell.index} 电流`, value: formatCurrent(cell.current) });
    rows.push({ group: '分电池信息', label: `电池 ${cell.index} 温度`, value: formatTemperature(cell.temperature) });
  }

  for (const cell of cellIds) rows.push(...batteryCodeRows(cell));

  return rows;
}

/** 历史异常记录表格行 */
export function historyTableRows(records: HistoryRecord[]): Array<{ time: string; type: string; value: string; cell: string }> {
  return records.map((r) => ({
    time: r.isoTime ? r.isoTime.replace('T', ' ').replace(/\.\d+Z$/, ' UTC') : '--',
    type: r.errorType.description,
    value: r.errorType.code === 3 || r.errorType.code === 4 ? formatTemperature(r.value) : String(r.value),
    cell: String(r.cellId),
  }));
}

/** 快照转成可 JSON 序列化的普通对象（去掉 Uint8Array），用于导出与桥接传输 */
export function snapshotToJson(snapshot: DeviceSnapshot): Record<string, unknown> {
  const { hello, battery, cells, cellIds, history, tempModel } = snapshot;
  return {
    capturedAt: snapshot.capturedAt,
    transport: snapshot.transport,
    device: {
      modelId: hello.modelId,
      name: hello.deviceName,
      nameEn: hello.deviceNameEn,
      model: hello.deviceModel,
      sn: hello.sn,
      chargingStatus: hello.chargingStatus,
      extra: hello.extra,
    },
    battery: {
      status: battery.status,
      activateStatus: battery.activateStatus,
      cycleCount: battery.cycleCount,
      batteryHealth: battery.batteryHealth,
      chargeState: battery.chargeState,
      errorValue: battery.errorValue,
      historyErrorCount: battery.historyErrorCount,
      batterySeriesParallel: battery.batterySeriesParallel,
      cellCount: battery.cellCount,
      batteryLevel: battery.batteryLevel,
      batteryTemperature: battery.batteryTemperature,
      batteryVoltage: battery.batteryVoltage,
      batteryCurrent: battery.batteryCurrent,
      batteryCurrentSigned: battery.batteryCurrentSigned,
    },
    cells: { status: cells.status, cells: cells.cells },
    cellIds: cellIds.map((c) => ({
      status: c.status,
      cellIndex: c.cellIndex,
      batteryId: c.batteryId,
      parsed: c.parsed,
    })),
    history: history
      ? {
          status: history.status,
          records: history.records,
          filtered: history.filtered,
          alerts: history.alerts,
          complete: history.complete,
          error: history.error,
        }
      : null,
    tempModel: tempModel
      ? {
          success: tempModel.success,
          status: tempModel.status,
          highTempThreshold: tempModel.highTempThreshold,
          lowTempThreshold: tempModel.lowTempThreshold,
          tempRange: tempModel.tempRange,
          batteryModel: tempModel.batteryModel,
        }
      : null,
    raw: snapshot.raw,
  };
}
