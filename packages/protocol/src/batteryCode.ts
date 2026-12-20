import {
  BATTERY_TYPE,
  DAY_CODE,
  ENTERPRISE_EN,
  ENTERPRISE_ZH,
  MI_CODE_INFO,
  MONTH_CODE,
  PRODUCT_TYPE,
  YEAR_CODE,
  type MiCodeInfo,
} from './data/batteryCodeMaps.js';
import type { BatteryCodeInfo } from './types.js';

const UNKNOWN = '--';

/**
 * 解析电芯编码（0x14 响应中的字符串）。
 *
 * 编码结构（源自官方实现）：
 *   前 9 位为固定段：企业代码(4) + 产品类型(1) + 电池类型(1) + 日期码(3)
 *   其后为可变段：[分隔符(1)][校验位(1)][小米码(3)][流水号...]
 *   可变段若以 "-R-" / "R-" 开头表示梯次利用。
 */
export function parseBatteryCode(code: string): BatteryCodeInfo | { error: string; raw: string } {
  const clean = (code ?? '').replace(/\s+/g, '');
  if (clean.length < 9) return { error: '编码长度不足', raw: code };

  const fixedRaw = clean.slice(0, 9);
  let rest = clean.slice(9);
  let ladderCode = '无';
  if (rest.startsWith('-R-')) {
    ladderCode = '-R';
    rest = rest.slice(3);
  } else if (rest.startsWith('R-')) {
    ladderCode = '-R';
    rest = rest.slice(2);
  }

  const enterpriseCode = fixedRaw.slice(0, 4);
  const productTypeCode = fixedRaw[4]!;
  const batteryTypeCode = fixedRaw[5]!;
  const dateCode = fixedRaw.slice(6, 9);

  const year = YEAR_CODE[dateCode[0]!];
  const month = MONTH_CODE[dateCode[1]!];
  const day = DAY_CODE[dateCode[2]!];
  const productionDate =
    year !== undefined && month !== undefined && day !== undefined
      ? `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`
      : UNKNOWN;

  let separator = '';
  let checksum = '';
  let miCode = '';
  let variableRaw = rest;
  if (rest.length >= 5) {
    separator = rest.slice(0, 1);
    checksum = rest.slice(1, 2);
    miCode = rest.slice(2, 5);
    variableRaw = rest.slice(5);
  }

  const compositeKey = enterpriseCode + miCode;
  const miCodeInfo: MiCodeInfo = MI_CODE_INFO[compositeKey] ?? { project: UNKNOWN, supplier: UNKNOWN, cellModel: UNKNOWN };

  return {
    raw: code,
    fixed: {
      raw: fixedRaw,
      enterpriseCode,
      assemblyFactory: ENTERPRISE_ZH[enterpriseCode] ?? UNKNOWN,
      assemblyFactoryEn: ENTERPRISE_EN[enterpriseCode] ?? UNKNOWN,
      productTypeCode,
      productType: PRODUCT_TYPE[productTypeCode] ?? UNKNOWN,
      batteryTypeCode,
      batteryType: BATTERY_TYPE[batteryTypeCode] ?? UNKNOWN,
      dateCode,
      productionDate,
    },
    ladderCode,
    separator,
    checksum,
    compositeKey,
    miCode,
    miCodeInfo,
    variable: { raw: variableRaw },
  };
}

export function isBatteryCodeInfo(v: BatteryCodeInfo | { error: string }): v is BatteryCodeInfo {
  return !('error' in v);
}
