/**
 * 故障码与状态码字典。
 *
 * 注意：官方前端存在两套不一致的故障表（历史记录显示用 faultCodeMap，
 * 国际化 nameKey 用 FAULTS，5/6/7 含义互相冲突）。这里以历史记录显示用的
 * faultCodeMap 为准，并补齐官方缺失的 nameKey。
 */

/** 历史记录 / 电池组信息中的故障码（低 6 位） */
export const FAULT_NAMES: Record<number, string> = {
  0: '正常',
  1: '电池过压',
  2: '电池欠压',
  3: '过温',
  4: '低温',
  5: '过流',
  6: '短路',
  7: '电芯压差异常',
};

export const FAULT_ABBR: Record<number, string> = {
  0: '',
  1: 'OV',
  2: 'UV',
  3: 'OT',
  4: 'UT',
  5: 'OC',
  6: 'SC',
  7: '',
};

/** 故障码 → 国际化 key（用于多语言界面） */
export const FAULT_NAME_KEYS: Record<number, string> = {
  0: 'normal',
  1: 'exception_cell_over_voltage',
  2: 'exception_cell_under_voltage',
  3: 'exception_discharge_high_temp',
  4: 'exception_discharge_low_temp',
  5: 'exception_over_current',
  6: 'exception_short_circuit',
  7: 'exception_cell_voltage_diff',
  8: 'exception_mos',
  9: 'exception_afe',
};

export function faultName(code: number): string {
  return FAULT_NAMES[code] ?? '--';
}

export function faultNameKey(code: number): string | null {
  return FAULT_NAME_KEYS[code] ?? null;
}

/** 电池组信息 e[6] 高 2 位：0 放电 / 1 充电 / 2 空闲 */
export function packChargeStateDescription(chgState: number): string {
  switch (chgState) {
    case 0:
      return '放电';
    case 1:
      return '充电';
    case 2:
      return '空闲';
    default:
      return '--';
  }
}

/** 历史记录状态字节高 2 位（0xC0 掩码）：0 放电 / 64 充电 / 128 空闲 */
export function historyChargeStateDescription(code: number): string {
  switch (code & 0xc0) {
    case 0:
      return '放电';
    case 0x40:
      return '充电';
    case 0x80:
      return '空闲';
    default:
      return '--';
  }
}

/** Hello 响应中的充电状态：0 空闲 / 1 充电 / 2 放电 */
export function helloChargeStatusDescription(code: number): string {
  switch (code) {
    case 0:
      return '空闲';
    case 1:
      return '充电';
    case 2:
      return '放电';
    default:
      return '--';
  }
}

export function statusDescription(code: number): string {
  return code === 0 ? '成功' : '失败';
}

export function activateDescription(code: number): string {
  return code === 0 ? '未激活' : code === 1 ? '激活' : '保留';
}

/** 电池组信息 e[6] 低 6 位故障码（官方另有一套 0-3 的映射，用于 chargeErrorNow 展示） */
export function chargeErrorDescription(code: number): string {
  switch (code) {
    case 0:
      return '正常';
    case 1:
      return '温度异常';
    case 2:
      return '电压异常';
    case 3:
      return '电流异常';
    default:
      return '--';
  }
}

/**
 * 历史记录异常类型的可读描述与 nameKey。
 * 1/2 为电芯过压/欠压（带电芯号），3/4 为高低温（带充放电状态）。
 */
export function describeHistoryError(
  errorType: number,
  cellId: number,
  chargeStateCode: number,
): { description: string; nameKey: string | null; statusDescription: string | null } {
  const stateDesc = historyChargeStateDescription(chargeStateCode);
  let description: string;
  let nameKey: string | null;
  let statusDescription: string | null = null;

  switch (errorType) {
    case 1:
      description = `电池${cellId}过压`;
      statusDescription = description;
      nameKey = 'exception_cell_over_voltage';
      break;
    case 2:
      description = `电池${cellId}欠压`;
      statusDescription = description;
      nameKey = 'exception_cell_under_voltage';
      break;
    case 3:
      description = `${stateDesc}高温`;
      nameKey =
        chargeStateCode === 0x80
          ? 'exception_idle_high_temp'
          : chargeStateCode === 0x40
            ? 'exception_charge_high_temp'
            : 'exception_discharge_high_temp';
      break;
    case 4:
      description = `${stateDesc}低温`;
      nameKey = chargeStateCode === 0x40 ? 'exception_charge_low_temp' : 'exception_discharge_low_temp';
      break;
    default:
      description = `${stateDesc}${faultName(errorType)}`;
      nameKey = faultNameKey(errorType);
  }
  return { description, nameKey, statusDescription };
}
