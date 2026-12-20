import { createElement } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it } from 'vitest';
import type { DeviceSnapshot, HistoryRecord, HistoryResult } from '@mipb/protocol';
import { HistoryPanel } from '../src/components/HistoryPanel';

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

function render(historyValue: HistoryResult | null, reported = 0): string {
  const snapshot = {
    battery: { historyErrorCount: reported },
    history: historyValue,
  } as unknown as DeviceSnapshot;
  return renderToStaticMarkup(createElement(HistoryPanel, { snapshot }));
}

describe('Web HistoryPanel', () => {
  it('部分失败时显示读取不完整、原因和已保留的有效记录', () => {
    const html = render(
      history({
        records: [record()],
        alerts: ['电池2过压'],
        complete: false,
        error: '第 2 批读取失败：请求超时 (2000ms)',
      }),
      8,
    );
    expect(html).toContain('异常记录（1 条）');
    expect(html).toContain('读取不完整：第 2 批读取失败：请求超时 (2000ms)');
    expect(html).toContain('已保留 1 条有效记录');
    expect(html).toContain('电池2过压');
    expect(html).toContain('过压 / 欠压提醒：电池2过压');
  });

  it('读取不完整且没有有效记录时仍明确提示失败', () => {
    const html = render(history({ complete: false, error: '第 2 批读取失败：请求超时' }), 8);
    expect(html).toContain('异常记录（读取不完整）');
    expect(html).toContain('读取不完整：第 2 批读取失败：请求超时');
    expect(html).toContain('尚未读取到有效异常记录');
    expect(html).not.toContain('设备未报告历史异常');
  });

  it('全部被过滤时展示过滤数量与可展开明细', () => {
    const html = render(
      history({
        filtered: [record({ timestamp: 0, isoTime: '1970-01-01T00:00:00.000Z' })],
      }),
      1,
    );
    expect(html).toContain('异常记录（已过滤 1 条）');
    expect(html).toContain('有效异常 0 条');
    expect(html).toContain('<details>');
    expect(html).toContain('已过滤的脏数据（1 条，固件时钟未校准）');
    expect(html).toContain('电池2过压');
    expect(html).not.toContain('设备未报告历史异常');
  });

  it('零条历史不宣称当前电芯正常', () => {
    const zero = render(history(), 0);
    expect(zero).toContain('设备未报告历史异常（记录 0 条）');
    expect(zero).toContain('不代表当前电芯正常');
    expect(zero).not.toContain('设备未记录异常。');

    const skipped = render(null, 3);
    expect(skipped).toContain('设备报告 3 条历史异常，但本次未读取明细');
  });

  it('完整读取有记录时正常展示表格且无不完整提示', () => {
    const html = render(history({ records: [record()], alerts: ['电池2过压'] }), 1);
    expect(html).toContain('异常记录（1 条）');
    expect(html).toContain('电池2过压');
    expect(html).toContain('4500');
    expect(html).not.toContain('读取不完整');
  });
});
