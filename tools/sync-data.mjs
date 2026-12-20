#!/usr/bin/env node
/**
 * 一次更新 TS、Rust 与 Flutter 的型号库 / 电芯编码字典，并比较三端内容。
 *
 *   node tools/sync-data.mjs            # 提取官网数据 → 导出 JSON → 比较
 *   node tools/sync-data.mjs --offline  # 跳过提取，只导出并比较现有 TS 数据
 */
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const offline = process.argv.includes('--offline');

function run(command, args) {
  const result = spawnSync(command, args, { cwd: root, stdio: 'inherit' });
  if (result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} 失败（exit ${result.status ?? 'null'}）`);
  }
}

function readJson(path) {
  return JSON.parse(readFileSync(resolve(root, path), 'utf8'));
}

function same(a, b) {
  return JSON.stringify(a) === JSON.stringify(b);
}

if (!offline) {
  run(process.execPath, ['tools/extract-data.mjs']);
}
run('npx', ['tsx', 'tools/export-data-json.ts']);

const rustModels = readJson('crates/mipb-core/data/models.json');
const flutterModels = readJson('apps/flutter/assets/data/models.json');
const rustMaps = readJson('crates/mipb-core/data/battery_code_maps.json');
const flutterMaps = readJson('apps/flutter/assets/data/battery_code_maps.json');

const mismatches = [];
if (!same(rustModels, flutterModels)) mismatches.push('models.json：Rust 与 Flutter 不一致');
if (!same(rustMaps, flutterMaps)) mismatches.push('battery_code_maps.json：Rust 与 Flutter 不一致');

if (mismatches.length > 0) {
  console.error(mismatches.join('\n'));
  process.exit(1);
}

console.log(
  `数据已同步：型号 ${rustModels.length} 个，企业 ${Object.keys(rustMaps.ENTERPRISE_ZH).length} 家，小米码 ${Object.keys(rustMaps.MI_CODE_INFO).length} 条`,
);
