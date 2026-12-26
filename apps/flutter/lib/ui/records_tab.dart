import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/mipb_controller.dart';
import '../services/record_store.dart';
import 'scroll_surface.dart';
import 'theme.dart';
import 'widgets.dart';

/// 当前设备的读取记录，放在概览的滚动视口内。
class RecordSection extends StatelessWidget {
  const RecordSection({super.key, required this.controller});

  final MipbController controller;

  @override
  Widget build(BuildContext context) {
    final store = controller.records;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final log = controller.deviceLog;
        final archiveIssue = _archiveIssue(store);
        if (log == null || log.records.isEmpty) {
          return SliverToBoxAdapter(
            child: CollapsibleCard(
              title: '读取记录',
              icon: Icons.timeline,
              initiallyExpanded: archiveIssue != null,
              summary: archiveIssue ?? (controller.demoMode ? '演示模式下归档只读' : '还没有记录，点「保存本次记录」开始归档'),
              children: [
                if (archiveIssue != null) ...[
                  _ArchiveIssueBanner(message: archiveIssue, onRetry: store.load),
                  const SizedBox(height: 12),
                ],
                const Text(
                  '每次保存都会记下电量、温度、电压、健康度、循环次数等字段，'
                  '并与上一条对比，方便观察充电宝的老化与异常。',
                ),
              ],
            ),
          );
        }

        final records = log.records;
        final latest = records.last;
        final latestSummary =
            '最近 ${_stamp(latest)} · 电量 ${latest.level}% · '
            '健康度 ${latest.health}% · 循环 ${latest.cycles} 次';
        return CollapsibleCard.sliver(
          key: ValueKey(log.sn),
          title: '读取记录（${records.length} 条）',
          icon: Icons.timeline,
          initiallyExpanded: true,
          summary: archiveIssue == null ? latestSummary : '归档不可用 · $latestSummary',
          trailing: controller.demoMode
              ? null
              : IconButton(
                  tooltip: '清空记录',
                  icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                  onPressed: () => _confirmClear(context),
                ),
          body: _RecordList(
            controller: controller,
            log: log,
            leading: archiveIssue == null
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _ArchiveIssueBanner(message: archiveIssue, onRetry: store.load),
                  ),
          ),
        );
      },
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final deviceSn = controller.snapshot?.device.sn;
    if (deviceSn == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('清空这台充电宝的记录？'),
        content: const Text('删除后无法恢复，「我的充电宝」标记会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await _runStoreOperation(context, '清空记录', () => controller.clearRecords(deviceSn: deviceSn));
    }
  }
}

String? _archiveIssue(RecordStore store) => switch (store.archiveStatus) {
  RecordArchiveStatus.readFailed => '无法读取 records.json，读取记录归档不可用；设备读取功能不受影响',
  RecordArchiveStatus.parseFailed => 'records.json 内容无法解析，已保留原文件，读取记录归档不可用；设备读取功能不受影响',
  RecordArchiveStatus.notLoaded ||
  RecordArchiveStatus.firstUse ||
  RecordArchiveStatus.ready => null,
};

/// 归档读取失败时的持久提示。写入失败是操作级错误，由对应操作弹出可重试的 SnackBar。
class _ArchiveIssueBanner extends StatelessWidget {
  const _ArchiveIssueBanner({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final text = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 20, color: theme.colorScheme.onErrorContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          );
          final retry = TextButton(
            onPressed: () => unawaited(onRetry()),
            child: const Text('重试读取'),
          );
          if (bounds.maxWidth < MediaQuery.textScalerOf(context).scale(13) * 23) {
            return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [text, retry]);
          }
          return Row(
            children: [
              Expanded(child: text),
              const SizedBox(width: 8),
              retry,
            ],
          );
        },
      ),
    );
  }
}

/// 执行一次会写归档的操作；失败时不能把界面状态当作成功，并提供原操作重试。
Future<void> _runStoreOperation(
  BuildContext context,
  String action,
  Future<void> Function() operation,
) async {
  try {
    await operation();
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$action失败：修改未写入记录归档，请检查存储后重试'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '重试',
          onPressed: () => unawaited(_runStoreOperation(context, action, operation)),
        ),
      ),
    );
  }
}

/// 归档按时间正序存储，概览和「我的充电宝」都从最近一次读取开始显示。
class _RecordList extends StatelessWidget {
  const _RecordList({required this.controller, required this.log, this.leading});

  final MipbController controller;
  final DeviceLog log;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final records = log.records;
    return SliverMainAxisGroup(
      slivers: [
        if (leading != null) SliverToBoxAdapter(child: leading),
        if (records.isEmpty)
          const SliverToBoxAdapter(child: Text('这台还没有保存过记录'))
        else
          SliverList.builder(
            itemCount: records.length,
            findChildIndexCallback: (key) {
              final i = records.indexOf((key as ObjectKey).value as ReadRecord);
              return i < 0 ? null : records.length - 1 - i;
            },
            itemBuilder: (_, index) {
              final i = records.length - 1 - index;
              final target = records[i];
              return _RecordTile(
                key: ObjectKey(target),
                record: target,
                previous: i > 0 ? records[i - 1] : null,
                index: i + 1,
                onDelete: controller.demoMode
                    ? null
                    : () => unawaited(
                        _runStoreOperation(
                          context,
                          '删除记录',
                          () => controller.deleteMatchingRecord(log.sn, target),
                        ),
                      ),
              );
            },
          ),
      ],
    );
  }
}

/// 一条记录：时间 + 关键值 + 变化标签，点开看全部字段
class _RecordTile extends StatefulWidget {
  const _RecordTile({
    super.key,
    required this.record,
    required this.previous,
    required this.index,
    required this.onDelete,
  });

  final ReadRecord record;
  final ReadRecord? previous;
  final int index;
  final VoidCallback? onDelete;

  @override
  State<_RecordTile> createState() => _RecordTileState();
}

class _RecordTileState extends State<_RecordTile> with AutomaticKeepAliveClientMixin {
  bool _expanded = false;

  @override
  bool get wantKeepAlive => _expanded;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final record = widget.record;
    final deltas = computeDeltas(widget.previous, widget.record);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                setState(() => _expanded = !_expanded);
                updateKeepAlive();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '#${widget.index}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _stamp(record),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          // 每项整体换行，避免「循环」和数字被拆到两行
                          Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            children: [
                              for (final item in <String>[
                                '电量 ${record.level}%',
                                '${record.temperature} °C',
                                '${record.voltageVolt.toStringAsFixed(2)} V',
                                '健康度 ${record.health}%',
                                '循环 ${record.cycles} 次',
                              ])
                                Text(
                                  item,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 220),
                      child: Icon(
                        Icons.expand_more,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // 变化标签：没有上一条时不显示
          if (deltas.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final delta in deltas) _DeltaChip(delta: delta)],
              ),
            ),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InfoGrid(
                          items: [
                            InfoItem('电量', '${record.level} %'),
                            InfoItem('温度', '${record.temperature} °C'),
                            InfoItem('电压', '${record.voltageVolt.toStringAsFixed(3)} V'),
                            InfoItem('电流', '${record.currentAmp.toStringAsFixed(3)} A'),
                            InfoItem('功率', '${record.powerWatt.toStringAsFixed(2)} W'),
                            InfoItem('健康度', '${record.health} %'),
                            InfoItem('循环次数', '${record.cycles} 次'),
                            InfoItem('电芯数量', '${record.cellCount} 颗'),
                            InfoItem('故障码', '${record.faultType}'),
                            InfoItem('历史异常', '${record.historyErrors} 条'),
                            if (record.cellVoltages.isNotEmpty)
                              InfoItem(
                                '分电芯电压',
                                '${record.cellVoltages.map((v) => (v / 1000).toStringAsFixed(3)).join(' / ')} V',
                              ),
                            if (record.cellTemperatures.isNotEmpty)
                              InfoItem(
                                '分电芯温度',
                                '${record.cellTemperatures.map((t) => '$t').join(' / ')} °C',
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (widget.onDelete != null)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                              onPressed: widget.onDelete,
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('删除这条'),
                            ),
                          ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          if (widget.index > 1) const Divider(height: 16),
        ],
      ),
    );
  }
}

class _DeltaChip extends StatelessWidget {
  const _DeltaChip({required this.delta});

  final RecordDelta delta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final (background, foreground) = delta.worse
        ? (theme.colorScheme.errorContainer, theme.colorScheme.onErrorContainer)
        : delta.better
        ? (
            dark ? Colors.green.shade900 : Colors.green.shade50,
            dark ? Colors.green.shade200 : Colors.green.shade800,
          )
        : (theme.colorScheme.surfaceContainerHighest, theme.colorScheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(8)),
      child: Text(
        delta.changed ? '${delta.label} ${delta.diffText}' : '${delta.label} 无变化',
        style: theme.textTheme.labelSmall?.copyWith(color: foreground),
      ),
    );
  }
}

/// 「我的充电宝」列表页：按 SN 归档的所有设备与它们的读取记录
class MyPowerBanksPage extends StatelessWidget {
  const MyPowerBanksPage({super.key, required this.controller});

  final MipbController controller;

  @override
  Widget build(BuildContext context) {
    final store = controller.records;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final devices = store.sortedDevices;
        final archiveIssue = _archiveIssue(store);
        return DetailScaffold(
          title: '我的充电宝',
          builder: (context) => devices.isEmpty
              ? EmptyHint(
                  icon: archiveIssue == null ? Icons.bookmark_border : Icons.error_outline,
                  title: archiveIssue == null ? '还没有记录' : '读取记录归档不可用',
                  description: archiveIssue ?? '连接充电宝后点「保存本次记录」，这里会按每台充电宝归档每次读取的变化',
                  action: archiveIssue == null
                      ? null
                      : FilledButton.tonalIcon(
                          onPressed: () => unawaited(store.load()),
                          icon: const Icon(Icons.refresh, size: 18),
                          label: const Text('重试读取'),
                        ),
                )
              : CenteredContent(
                  child: CustomScrollView(
                    slivers: [
                      pageSlivers(context, [
                        if (archiveIssue != null)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: panelMargin,
                              child: _ArchiveIssueBanner(
                                message: archiveIssue,
                                onRetry: store.load,
                              ),
                            ),
                          ),
                        for (final log in devices)
                          CollapsibleCard.sliver(
                            key: ValueKey(log.sn),
                            title: log.name,
                            icon: log.mine ? Icons.star : Icons.devices_other,
                            // 自己的充电宝默认展开，其余折叠
                            initiallyExpanded: log.mine,
                            summary: '${log.model} · SN ${log.sn} · ${log.records.length} 条记录',
                            body: _RecordList(
                              controller: controller,
                              log: log,
                              leading: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: SelectableText(
                                  '${log.model}  ·  SN ${log.sn}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// 复制到剪贴板并提示
Future<void> copyText(BuildContext context, String label, String value) async {
  if (value.isEmpty || value == '--') return;
  await Clipboard.setData(ClipboardData(text: value));
  if (!context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('已复制$label：$value'), duration: const Duration(seconds: 2)));
}

String _stamp(ReadRecord record) {
  final time = record.time;
  if (time == null) return record.at;
  String two(int v) => v.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}
