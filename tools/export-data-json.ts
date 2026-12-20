/**
 * 把 TS 侧的型号库与电芯编码字典导出为 JSON，供 Rust 核心（include_str!）与 Flutter 资源共用，
 * 避免同一份数据在三种语言里各抄一遍。
 *
 * 用法：npx tsx tools/export-data-json.ts
 */
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { MODELS } from '../packages/protocol/src/data/models.js';
import {
  BATTERY_TYPE,
  DAY_CODE,
  ENTERPRISE_EN,
  ENTERPRISE_ZH,
  MI_CODE_INFO,
  MONTH_CODE,
  PRODUCT_TYPE,
  YEAR_CODE,
} from '../packages/protocol/src/data/batteryCodeMaps.js';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const targets = [resolve(root, 'crates/mipb-core/data'), resolve(root, 'apps/flutter/assets/data')];

const models = MODELS;
const batteryCodeMaps = {
  ENTERPRISE_ZH,
  ENTERPRISE_EN,
  PRODUCT_TYPE,
  BATTERY_TYPE,
  YEAR_CODE,
  MONTH_CODE,
  DAY_CODE,
  MI_CODE_INFO,
};

for (const dir of targets) {
  mkdirSync(dir, { recursive: true });
  writeFileSync(resolve(dir, 'models.json'), `${JSON.stringify(models, null, 2)}\n`);
  writeFileSync(resolve(dir, 'battery_code_maps.json'), `${JSON.stringify(batteryCodeMaps, null, 2)}\n`);
  console.log(`已写入 ${dir}`);
}

console.log(`型号 ${models.length} 个，企业 ${Object.keys(ENTERPRISE_ZH).length} 家，小米码 ${Object.keys(MI_CODE_INFO).length} 条`);
