import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import 'widgets.dart';

/// 历史异常记录区块。
///
/// 有异常时是可折叠卡片（默认折叠，概览页可置顶强调）；没有异常时只占一行。
/// 需要区分：零条、全部被过滤、部分失败（读取不完整）与完整读取。
class HistorySection extends StatelessWidget {
  const HistorySection({super.key, required this.controller, this.pinned = false});

  final MipbController controller;

  /// 置顶显示时用错误色底强调
  final bool pinned;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    if (snapshot == null) return const SizedBox.shrink();

    final history = snapshot.history;
    final reported = snapshot.battery.historyErrorCount;
    final theme = Theme.of(context);

    final records = history?.records ?? const <HistoryRecord>[];
    final filtered = history?.filtered ?? const <HistoryRecord>[];
    final alerts = history?.alerts ?? const <String>[];
    final incomplete = history != null && (!history.complete || history.error != null);

    // 没有任何可展示的明细：只占一行紧凑卡片。
    if (history == null || (!incomplete && records.isEmpty && alerts.isEmpty && filtered.isEmpty)) {
      final bool noReported = reported == 0;
      final String note;
      if (noReported) {
        // 零条历史异常只说明设备没有记录，不能据此推断当前电芯正常。
        note = '设备未报告历史异常（记录 0 条）。记录为 0 不代表当前电芯正常，请结合电芯数据判断';
      } else if (history == null) {
        note = '设备报告 $reported 条历史异常，但本次未读取明细，可刷新重试';
      } else {
        note = '设备报告 $reported 条历史异常，但未返回有效明细，可刷新重试';
      }
      return SectionCard(
        title: '异常记录',
        icon: Icons.history_edu,
        trailing: Text(
          '$reported 条',
          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                noReported ? Icons.verified_outlined : Icons.info_outline,
                size: 18,
                color: noReported ? theme.colorScheme.onSurfaceVariant : theme.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(note, style: theme.textTheme.bodyMedium)),
            ],
          ),
        ],
      );
    }

    final detail = history;
    final reason = detail.error ?? '未读取完全部分页';
    final latest = records.isEmpty ? null : records.first;

    final String title;
    final String summary;
    if (records.isNotEmpty) {
      // 摘要按有效记录展示（过滤掉的记录不计入）。
      title = '异常记录（${records.length} 条）';
      summary = incomplete
          ? '读取不完整：$reason · 最近：${latest!.errorDescription} · ${latest.localTime}'
          : '最近：${latest!.errorDescription} · ${latest.localTime}';
    } else if (incomplete) {
      title = '异常记录（读取不完整）';
      summary = '读取不完整：$reason';
    } else if (filtered.isNotEmpty) {
      title = '异常记录（已过滤 ${filtered.length} 条）';
      summary = '返回的 ${filtered.length} 条记录时间戳无效，有效异常 0 条';
    } else {
      title = '异常记录（提醒 ${alerts.length} 条）';
      summary = alerts.isEmpty ? '过压 / 欠压提醒' : alerts.first;
    }

    return CollapsibleCard(
      title: title,
      icon: Icons.warning_amber,
      highlight: pinned,
      // 默认折叠：置顶时先给一行摘要，点开再看明细（展开带高度动画）
      initiallyExpanded: false,
      summary: summary,
      children: [
        if (incomplete) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: theme.colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: theme.colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '读取不完整：$reason'
                    '${records.isEmpty ? '' : '；已保留 ${records.length} 条有效记录'}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (alerts.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final alert in alerts)
                Text(
                  alert,
                  style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.error),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (records.isEmpty && alerts.isEmpty && filtered.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '有效异常 0 条；设备返回的 ${filtered.length} 条记录时间戳无效，已过滤',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        if (records.isNotEmpty) _HistoryTable(records: records),
        if (filtered.isNotEmpty)
          CollapsibleCard(
            margin: const EdgeInsets.only(top: 8),
            title: '已过滤的脏数据（${filtered.length} 条）',
            icon: Icons.filter_alt_off,
            // 只有过滤数据时直接展开明细，方便查看这类设备的原始返回。
            initiallyExpanded: records.isEmpty && alerts.isEmpty,
            summary: '设备返回但时间戳无效的记录，默认不计入异常',
            children: [
              for (final record in filtered)
                KeyValueRow(
                  label: record.localTime,
                  value: '${record.errorDescription} · 值 ${record.value}',
                ),
            ],
          ),
      ],
    );
  }
}

class _HistoryTable extends StatelessWidget {
  const _HistoryTable({required this.records});
  final List<HistoryRecord> records;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final stacked = bounds.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 25;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!stacked)
              DefaultTextStyle(
                style: theme.textTheme.bodySmall!,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: _row(const Text('时间'), const Text('类型'), const Text('异常值')),
                ),
              ),
            for (final (index, record) in records.indexed) ...[
              if (index > 0 || !stacked)
                Divider(color: theme.colorScheme.onSurface.withValues(alpha: .1)),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: _record(context, record, stacked),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _row(Widget time, Widget type, Widget value) => Row(
    children: [
      Expanded(flex: 4, child: time),
      const SizedBox(width: 8),
      Expanded(flex: 5, child: type),
      const SizedBox(width: 8),
      Expanded(
        flex: 2,
        child: Align(alignment: Alignment.centerRight, child: value),
      ),
    ],
  );

  Widget _record(BuildContext context, HistoryRecord record, bool stacked) {
    final theme = Theme.of(context);
    final detail = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(record.errorDescription, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          '电芯 ${record.cellId} · ${record.chargeState.description}',
          style: theme.textTheme.bodySmall,
        ),
        if (record.nameKey != null) Text(record.nameKey!, style: theme.textTheme.bodySmall),
      ],
    );
    final value = Text(
      '${record.value}',
      style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.error),
    );
    if (!stacked) {
      return _row(Text(record.localTime, style: theme.textTheme.bodyMedium), detail, value);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(record.localTime, style: theme.textTheme.bodySmall),
        const SizedBox(height: 6),
        detail,
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('异常值', style: theme.textTheme.bodySmall),
            value,
          ],
        ),
      ],
    );
  }
}
