import type { HistoryRecord, HistoryResult, InfoRow } from '@mipb/protocol';

/** 终端显示宽度：CJK 字符按 2 列计算 */
function displayWidth(text: string): number {
  let width = 0;
  for (const char of text) {
    const code = char.codePointAt(0) ?? 0;
    width += code >= 0x1100 && (code <= 0x115f || (code >= 0x2e80 && code <= 0xa4cf) || (code >= 0xac00 && code <= 0xd7a3) || (code >= 0xf900 && code <= 0xfaff) || (code >= 0xfe30 && code <= 0xfe6f) || (code >= 0xff00 && code <= 0xff60) || (code >= 0xffe0 && code <= 0xffe6)) ? 2 : 1;
  }
  return width;
}

function pad(text: string, width: number): string {
  return text + ' '.repeat(Math.max(0, width - displayWidth(text)));
}

/** 分组打印「字段 / 值」行 */
export function printRows(rows: InfoRow[]): void {
  const groups = new Map<string, InfoRow[]>();
  for (const row of rows) {
    const list = groups.get(row.group) ?? [];
    list.push(row);
    groups.set(row.group, list);
  }
  const labelWidth = Math.max(...rows.map((r) => displayWidth(r.label)), 8);

  for (const [group, list] of groups) {
    console.log(`\n■ ${group}`);
    for (const row of list) {
      console.log(`  ${pad(row.label, labelWidth)}  ${row.value}`);
    }
  }
}

function printHistoryTable(records: HistoryRecord[]): void {
  const headers = ['发生时间(UTC)', '电芯', '异常类型', '数值'];
  const body = records.map((r) => [
    r.isoTime ? r.isoTime.replace('T', ' ').replace(/\.\d+Z$/, '') : '--',
    String(r.cellId),
    r.errorType.description,
    r.errorType.code === 3 || r.errorType.code === 4 ? `${r.value} °C` : String(r.value),
  ]);
  const widths = headers.map((h, i) => Math.max(displayWidth(h), ...body.map((row) => displayWidth(row[i] ?? ''))));
  const line = (cells: string[]) => cells.map((cell, i) => pad(cell, widths[i]!)).join('  ');

  console.log(`  ${line(headers)}`);
  console.log(`  ${widths.map((w) => '-'.repeat(w)).join('  ')}`);
  for (const row of body) console.log(`  ${line(row)}`);
}

/** 打印异常历史：区分零条、全部被过滤、读取不完整与完整读取。 */
export function printHistory(history: HistoryResult | null, reportedCount = 0): void {
  console.log('\n■ 异常记录');
  if (!history) {
    if (reportedCount > 0) {
      console.log(`  设备报告 ${reportedCount} 条历史异常，但本次未读取明细，可重新运行读取`);
    } else {
      console.log('  设备未报告历史异常（记录 0 条）；记录为 0 不代表当前电芯正常');
    }
    return;
  }

  const records = history.records;
  const filtered = history.filtered;
  const incomplete = history.complete === false || history.error != null;
  if (incomplete) {
    console.log(`  ⚠ 读取不完整：${history.error ?? '未读取完全部分页'}`);
  }
  if (history.alerts.length > 0) {
    console.log(`  提醒：${history.alerts.join('、')}`);
  }

  if (records.length > 0) {
    if (incomplete) console.log(`  已保留 ${records.length} 条有效记录：`);
    printHistoryTable(records);
  } else if (incomplete) {
    console.log('  尚未读取到有效异常记录，可重新运行读取');
  } else if (filtered.length > 0) {
    console.log(`  有效异常 0 条；设备返回的 ${filtered.length} 条记录时间戳无效，已过滤`);
  } else {
    console.log('  设备未报告历史异常（记录 0 条）；记录为 0 不代表当前电芯正常');
  }

  if (filtered.length > 0) {
    console.log(`  已过滤的脏数据（${filtered.length} 条，固件时钟未校准）：`);
    printHistoryTable(filtered);
  }
}

export function printJson(value: unknown): void {
  console.log(JSON.stringify(value, null, 2));
}
