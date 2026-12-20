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
    if (history == null ||
        (!incomplete && records.isEmpty && alerts.isEmpty && filtered.isEmpty)) {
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
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        children: [
          Row(
            children: [
              Icon(
                noReported ? Icons.verified_outlined : Icons.info_outline,
                size: 18,
                color: noReported
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(note, style: theme.textTheme.bodyMedium),
              ),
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
                Chip(
                  avatar: Icon(Icons.error_outline, size: 18, color: theme.colorScheme.error),
                  label: Text(alert),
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
        for (final record in records)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 6,
                  height: 40,
                  margin: const EdgeInsets.only(right: 12, top: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.error,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        record.errorDescription,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${record.localTime} · 电芯 ${record.cellId} · '
                        '${record.chargeState.description} · 异常值 ${record.value}'
                        '${record.nameKey == null ? '' : ' · ${record.nameKey}'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (filtered.isNotEmpty)
          CollapsibleCard(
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
