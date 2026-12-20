/**
 * 从官网前端静态资源中提取「型号库」与「电芯编码字典」，生成 TS 数据模块。
 * 数据来源：https://powerbank.mieco.net/ 的公开前端分包（ModelData / XiaomiPowerBankPanel）。
 *
 * 用法：node tools/extract-data.mjs
 * 产物：packages/protocol/src/data/models.ts、packages/protocol/src/data/batteryCodeMaps.ts
 */
import { mkdirSync, readFileSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const cacheDir = resolve(root, '.cache/mieco');
const CDN = 'https://cdn.cnbj1.fds.api.mi-img.com/eco--usb-device-web/static/assets/';
const FILES = {
  panel: 'XiaomiPowerBankPanel-e78f7b53.js',
  models: 'ModelData-39c8b172.js',
};

mkdirSync(cacheDir, { recursive: true });
for (const [key, file] of Object.entries(FILES)) {
  const path = resolve(cacheDir, file);
  if (!existsSync(path)) {
    const res = await fetch(CDN + file);
    if (!res.ok) throw new Error(`下载失败 ${file}: ${res.status}`);
    writeFileSync(path, Buffer.from(await res.arrayBuffer()));
    console.log('已下载', file);
  }
  FILES[key] = path;
}

/**
 * 在源码中定位 marker（空格视为可选，兼容压缩代码），取平衡的花括号/方括号块并安全求值为 JS 值。
 * where='before'：块起始符在 marker 之前（形如 `{A:"x",...}` 取 A 所在对象）
 * where='after' ：块起始符在 marker 之后（形如 `miCodeInfo:{...}`）
 */
function extractBlock(src, marker, { open = '{', close = '}', where = 'before' } = {}) {
  const re = new RegExp(marker.replace(/[.*+?^${}()|[\]\\]/g, '\\$&').replace(/ /g, '\\s*'));
  const found = re.exec(src);
  if (!found) throw new Error(`未找到标记: ${marker}`);
  const start = where === 'before' ? src.lastIndexOf(open, found.index) : src.indexOf(open, found.index);
  if (start < 0) throw new Error(`未找到起始 ${open}: ${marker}`);
  let depth = 0;
  let inStr = null;
  for (let i = start; i < src.length; i++) {
    const ch = src[i];
    if (inStr) {
      if (ch === '\\') i++;
      else if (ch === inStr) inStr = null;
      continue;
    }
    if (ch === '"' || ch === "'" || ch === '`') inStr = ch;
    else if (ch === open) depth++;
    else if (ch === close && --depth === 0) {
      const text = src.slice(start, i + 1);
      return new Function(`return (${text});`)();
    }
  }
  throw new Error(`括号未闭合: ${marker}`);
}

const panel = readFileSync(FILES.panel, 'utf8');
const modelSrc = readFileSync(FILES.models, 'utf8');

const banner = '// 本文件由 tools/extract-data.mjs 自动生成（数据取自 powerbank.mieco.net 公开前端资源），请勿手改。\n';

// ---------- 型号库 ----------
const models = extractBlock(modelSrc, 'const n =', { open: '[', close: ']', where: 'after' });
const modelTs = `${banner}
export interface PowerBankModel {
  /** 设备 Hello 响应中的型号 ID（小端 2 字节） */
  id: number;
  name: string;
  nameEn: string;
  /** 机身型号，如 WPB0525S */
  model: string;
  /** 官方要求的「指定 USB-C 口」 */
  connection: string;
  /** 是否在官网支持型号列表中展示 */
  isShow: boolean;
  tempRange: string;
  supportsQI2?: boolean;
}

export const MODELS: PowerBankModel[] = ${JSON.stringify(models, null, 2)};

export function findModel(id: number | string | null | undefined): PowerBankModel | null {
  if (id === null || id === undefined) return null;
  const n = typeof id === 'string' ? Number.parseInt(id.replace(/^0x/i, ''), 16) : id;
  if (!Number.isFinite(n)) return null;
  return MODELS.find((m) => m.id === n) ?? null;
}
`;
writeFileSync(resolve(root, 'packages/protocol/src/data/models.ts'), modelTs);
console.log(`models.ts: ${models.length} 个型号`);

// ---------- 电芯编码字典 ----------
const enterpriseZh = extractBlock(panel, 'ATLN: "宁德新能源科技有限公司"');
const enterpriseEn = extractBlock(panel, 'ATLN: "Ningde Amperex Technology Limited"');
const productType = extractBlock(panel, 'C: "单体电池"');
const batteryType = extractBlock(panel, 'A: "磷酸锰铁锂电池"');
const yearMap = extractBlock(panel, 'F: 2025');
const miCodeInfo = extractBlock(panel, 'miCodeInfo:', { where: 'after' });

const mapsTs = `${banner}
/** 电芯编码前 4 位：企业代码 → 中文名 */
export const ENTERPRISE_ZH: Record<string, string> = ${JSON.stringify(enterpriseZh, null, 2)};

/** 企业代码 → 英文名 */
export const ENTERPRISE_EN: Record<string, string> = ${JSON.stringify(enterpriseEn, null, 2)};

/** 第 5 位：产品类型代码 */
export const PRODUCT_TYPE: Record<string, string> = ${JSON.stringify(productType, null, 2)};

/** 第 6 位：电池类型代码 */
export const BATTERY_TYPE: Record<string, string> = ${JSON.stringify(batteryType, null, 2)};

/** 第 7 位：年份代码 */
export const YEAR_CODE: Record<string, number> = ${JSON.stringify(yearMap, null, 2)};

/** 第 8 位：月份代码（1-9, A=10, B=11, C=12） */
export const MONTH_CODE: Record<string, number> = {
  '1': 1, '2': 2, '3': 3, '4': 4, '5': 5, '6': 6, '7': 7, '8': 8, '9': 9,
  A: 10, B: 11, C: 12,
};

/** 第 9 位：日期代码（1-9, A-H=10-17, J-N=18-22, P=23, R=24, S=25, T=26, V=27, W=28, X=29, Y=30, 0=31） */
export const DAY_CODE: Record<string, number> = {
  '1': 1, '2': 2, '3': 3, '4': 4, '5': 5, '6': 6, '7': 7, '8': 8, '9': 9,
  A: 10, B: 11, C: 12, D: 13, E: 14, F: 15, G: 16, H: 17,
  J: 18, K: 19, L: 20, M: 21, N: 22,
  P: 23, R: 24, S: 25, T: 26, V: 27, W: 28, X: 29, Y: 30, '0': 31,
};

export interface MiCodeInfo {
  project: string;
  supplier: string;
  cellModel: string;
}

/** 企业代码 + 小米码（第 10-12 位）→ 项目 / 供应商 / 电芯型号 */
export const MI_CODE_INFO: Record<string, MiCodeInfo> = ${JSON.stringify(miCodeInfo, null, 2)};
`;
writeFileSync(resolve(root, 'packages/protocol/src/data/batteryCodeMaps.ts'), mapsTs);
console.log(
  `batteryCodeMaps.ts: 企业 ${Object.keys(enterpriseZh).length} 家，小米码 ${Object.keys(miCodeInfo).length} 条`,
);
