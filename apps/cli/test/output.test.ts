import { afterEach, describe, expect, it, vi } from 'vitest';
import type { HistoryRecord, HistoryResult } from '@mipb/protocol';
import { printHistory } from '../src/output.js';

function record(overrides: Partial<HistoryRecord> = {}): HistoryRecord {
  return {
    timestamp: 1_800_000_000,
    isoTime: '2027-01-15T08:00:00.000Z',
    cellId: 2,
    chargeState: { code: 0, description: '放电' },
    errorType: { code: 1, description: '电池2过压', nameKey: 'exception_cell_over_voltage' },
    value: 4500,
    statusDescription: '电池2过压',
    ...overrides,
  };
}

function history(partial: Partial<HistoryResult> = {}): HistoryResult {
  return {
    status: { code: 0, description: '成功' },
    records: [],
    filtered: [],
    alerts: [],
    complete: true,
    error: null,
    raw: new Uint8Array(),
    ...partial,
  };
}

function capture(fn: () => void): string {
  const lines: string[] = [];
  const spy = vi.spyOn(console, 'log').mockImplementation((...args: unknown[]) => {
    lines.push(args.map(String).join(' '));
  });
  try {
    fn();
  } finally {
    spy.mockRestore();
  }
  return lines.join('\n');
}

afterEach(() => vi.restoreAllMocks());

describe('CLI printHistory', () => {
  it('部分失败时显示读取不完整、原因和已保留记录', () => {
    const out = capture(() =>
      printHistory(
        history({
          records: [record()],
          alerts: ['电池2过压'],
          complete: false,
          error: '第 2 批读取失败：请求超时 (2000ms)',
        }),
      ),
    );
    expect(out).toContain('读取不完整：第 2 批读取失败：请求超时 (2000ms)');
    expect(out).toContain('已保留 1 条有效记录');
    expect(out).toContain('电池2过压');
    expect(out).toContain('提醒：电池2过压');
  });

  it('读取不完整且无有效记录时不会伪装成完整结果', () => {
    const out = capture(() => printHistory(history({ complete: false, error: '第 1 批读取失败：请求超时' })));
    expect(out).toContain('读取不完整：第 1 批读取失败：请求超时');
    expect(out).toContain('尚未读取到有效异常记录');
    expect(out).not.toContain('设备未报告历史异常');
  });

  it('全部被过滤时单独列出过滤明细', () => {
    const out = capture(() =>
      printHistory(
        history({
          filtered: [record({ timestamp: 0, isoTime: '1970-01-01T00:00:00.000Z' })],
        }),
      ),
    );
    expect(out).toContain('有效异常 0 条；设备返回的 1 条记录时间戳无效，已过滤');
    expect(out).toContain('已过滤的脏数据（1 条，固件时钟未校准）');
    expect(out).toContain('电池2过压');
    expect(out).not.toContain('设备未报告历史异常');
  });

  it('完整读取零条时说明不代表当前电芯正常', () => {
    const out = capture(() => printHistory(history(), 0));
    expect(out).toContain('记录 0 条');
    expect(out).toContain('不代表当前电芯正常');
    expect(out).not.toContain('读取不完整');
  });

  it('完整读取有记录时显示表格且不带不完整提示', () => {
    const out = capture(() => printHistory(history({ records: [record()], alerts: ['电池2过压'] }), 1));
    expect(out).toContain('电池2过压');
    expect(out).toContain('4500');
    expect(out).not.toContain('读取不完整');
  });

  it('未读取明细时区分设备报告 0 条与报告了条数', () => {
    expect(capture(() => printHistory(null, 0))).toContain('不代表当前电芯正常');
    const reported = capture(() => printHistory(null, 3));
    expect(reported).toContain('设备报告 3 条历史异常，但本次未读取明细');
  });
});
