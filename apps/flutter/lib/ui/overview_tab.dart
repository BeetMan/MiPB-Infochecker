import 'dart:async';

import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import '../services/record_store.dart';
import 'connect_hint.dart';
import 'history_tab.dart';
import 'power_bank_figure.dart';
import 'records_tab.dart';
import 'theme.dart';
import 'widgets.dart';

class OverviewTab extends StatelessWidget {
  const OverviewTab({super.key, required this.controller});

  final MipbController controller;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    if (snapshot == null) return ConnectHint(controller: controller);
    final history = snapshot.history;
    final hasAnomaly = history != null && (history.records.isNotEmpty || history.alerts.isNotEmpty);
    final battery = snapshot.battery;
    final device = snapshot.device;
    final transport = snapshot.transport;
    final temp = snapshot.tempModel;
    final theme = Theme.of(context);
    final error = theme.colorScheme.error;
    final fault = battery.chargeState.faultType;
    final wide = isWide(context);
    final transportItems = [
      if (transport.productName != null) InfoItem('HID 产品名', transport.productName!),
      if (transport.vendorId != null && transport.productId != null)
        InfoItem(
          'VID / PID',
          '0x${transport.vendorId!.toRadixString(16).toUpperCase()} / '
              '0x${transport.productId!.toRadixString(16).toUpperCase()}',
        ),
      if (device.extra.isNotEmpty)
        InfoItem('未解析尾部字节', device.extra.map((e) => e.toRadixString(16).padLeft(2, '0')).join(' ')),
    ];
    final deviceCards = [
      _InfoCard(
        title: '设备信息',
        icon: Icons.info_outline_rounded,
        summary: wide
            ? null
            : '充电状态 ${device.chargingStatus.description} · 型号 ID ${device.modelId}',
        items: [
          InfoItem('充电状态', device.chargingStatus.description),
          InfoItem('型号 ID', '${device.modelId}'),
          InfoItem('英文名称', device.nameEn),
          if (wide) ...transportItems,
        ],
      ),
      if (!wide && transportItems.isNotEmpty)
        _InfoCard(
          title: '传输与原始字段',
          icon: Icons.usb_rounded,
          summary: [
            if (transport.productName != null) transport.productName,
            '${transportItems.length} 项',
          ].join(' · '),
          items: transportItems,
        ),
    ];
    final batteryCards = [
      _InfoCard(
        title: '电池组信息',
        icon: Icons.battery_5_bar_rounded,
        summary: wide
            ? null
            : '读取${battery.status.description} · 故障码 ${_faultName(fault)}'
                  ' · 历史异常 ${battery.historyErrorCount} 条',
        items: [
          InfoItem(
            '读取状态',
            battery.status.description,
            valueColor: battery.status.ok ? null : error,
          ),
          InfoItem('激活状态', battery.activateStatus.description),
          InfoItem('充放电状态', battery.chargeState.stateText),
          InfoItem('故障码', '$fault（${_faultName(fault)}）', valueColor: fault == 0 ? null : error),
          InfoItem('历史异常条数', '${battery.historyErrorCount}'),
          InfoItem('故障数值', '${battery.errorValue}'),
          InfoItem(
            '串并联',
            '${battery.series} 串 ${battery.parallel} 并'
                '（原始字节 0x${battery.batterySeriesParallel.toRadixString(16).toUpperCase()}）',
          ),
          InfoItem('原始电流值', '${battery.batteryCurrent} mA（无符号）'),
        ],
      ),
      if (temp != null)
        _InfoCard(
          title: '电芯温度阈值与型号',
          icon: Icons.device_thermostat,
          summary: wide ? null : '${temp.batteryModel} · ${temp.tempRange}',
          items: [
            InfoItem('查询状态', temp.success ? '成功' : '失败'),
            InfoItem('电芯型号', temp.batteryModel),
            InfoItem('工作温度范围', temp.tempRange),
            InfoItem('高温阈值', '${temp.highTempThreshold} °C'),
            InfoItem('低温阈值', '${temp.lowTempThreshold} °C'),
          ],
        ),
    ];

    return LayoutBuilder(
      builder: (context, bounds) {
        final contentWidth = bounds.maxWidth - 2 * pageGutter;
        final split = canSplitPanels(context, contentWidth);
        final panelWidth = split ? (contentWidth - panelGap) / 2 : contentWidth;
        final innerWidth = panelWidth - 2 * panelInset;
        final header = _DeviceHeader(
          controller: controller,
          snapshot: snapshot,
          split: split,
          width: innerWidth,
        );
        final metrics = _BatteryMetrics(
          controller: controller,
          snapshot: snapshot,
          width: innerWidth,
        );
        final records = RecordSection(controller: controller);
        final historySection = HistorySection(controller: controller, pinned: hasAnomaly);
        return CustomScrollView(
          key: const PageStorageKey('overview'),
          slivers: [
            pageSlivers(context, [
              if (hasAnomaly) SliverToBoxAdapter(child: historySection),
              if (split) ...[
                SliverToBoxAdapter(
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: header),
                        const SizedBox(width: panelGap),
                        Expanded(child: metrics),
                      ],
                    ),
                  ),
                ),
                SliverCrossAxisGroup(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.only(right: panelGap / 2),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverList.list(children: deviceCards),
                          records,
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.only(left: panelGap / 2),
                      sliver: SliverList.list(
                        children: [...batteryCards, if (!hasAnomaly) historySection],
                      ),
                    ),
                  ],
                ),
              ] else ...[
                SliverList.list(children: [header, metrics, ...deviceCards, ...batteryCards]),
                records,
                if (!hasAnomaly) SliverToBoxAdapter(child: historySection),
              ],
            ]),
          ],
        );
      },
    );
  }

  String _faultName(int code) => switch (code) {
    0 => '正常',
    1 => '电池过压',
    2 => '电池欠压',
    3 => '过温',
    4 => '低温',
    5 => '过流',
    6 => '短路',
    7 => '电芯压差异常',
    _ => '--',
  };
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.icon, required this.items, this.summary});

  final String title;
  final IconData icon;
  final List<InfoItem> items;
  final String? summary;

  @override
  Widget build(BuildContext context) {
    final rows = [
      for (final item in items)
        KeyValueRow(label: item.label, value: item.value, valueColor: item.valueColor),
    ];
    return summary == null
        ? SectionCard(title: title, icon: icon, children: rows)
        : CollapsibleCard(title: title, icon: icon, summary: summary, children: rows);
  }
}

class _DeviceHeader extends StatelessWidget {
  const _DeviceHeader({
    required this.controller,
    required this.snapshot,
    required this.split,
    required this.width,
  });

  final MipbController controller;
  final Snapshot snapshot;
  final bool split;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final battery = snapshot.battery;
    final device = snapshot.device;
    final mine = controller.isMine;
    final showActions = !controller.demoMode;
    final level = battery.batteryLevel;
    final scaler = MediaQuery.textScalerOf(context);
    final narrow = width < 300;
    final stacked = scaler.scale(13) * 14 + 76 > width;
    final large = split && width >= 370;
    final figureSize = (width * .42).clamp(88.0, large ? 164.0 : 136.0);
    final color = level <= 15
        ? scheme.error
        : level <= 35
        ? const Color(0xffe89c17)
        : scheme.tertiary;

    return Card(
      child: Ink(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(.82, -.45),
            radius: .78,
            colors: [
              color.withValues(alpha: theme.brightness == Brightness.dark ? .17 : .10),
              color.withValues(alpha: 0),
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(panelInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                device.name,
                style: theme.textTheme.titleMedium?.copyWith(fontSize: large ? 18 : 16),
              ),
              const SizedBox(height: 8),
              if (split) const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('剩余电量', style: theme.textTheme.bodySmall),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text.rich(
                            TextSpan(
                              text: '$level',
                              style: theme.textTheme.headlineLarge?.copyWith(
                                fontSize: large ? 66 : 56,
                                height: 1.15,
                                letterSpacing: -2,
                                fontWeight: FontWeight.w500,
                              ),
                              children: [
                                TextSpan(text: ' %', style: theme.textTheme.headlineSmall),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          battery.status.ok
                              ? '${device.chargingStatus.description}${stacked ? '\n' : ' · '}电池组${battery.chargeState.stateText}'
                              : '读取${battery.status.description}',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: battery.status.ok ? scheme.onSurfaceVariant : scheme.error,
                          ),
                        ),
                        if (battery.historyErrorCount > 0)
                          Text(
                            '历史异常 ${battery.historyErrorCount} 条',
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  PowerBankFigure(level: level, size: figureSize),
                ],
              ),
              if (split) const Spacer(),
              const SizedBox(height: 8),
              _CopyLine(label: '型号', value: device.model),
              _CopyLine(label: 'SN', value: device.sn),
              if (showActions) ...[
                const Divider(height: 18),
                Flex(
                  direction: stacked ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: stacked
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      flex: stacked ? 0 : 1,
                      fit: FlexFit.tight,
                      child: TextButton.icon(
                        onPressed: () => _setMine(context, !mine),
                        style: TextButton.styleFrom(
                          foregroundColor: mine ? const Color(0xffdc8612) : scheme.onSurface,
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          textStyle: theme.textTheme.labelMedium,
                        ),
                        icon: Icon(mine ? Icons.star_rounded : Icons.star_border_rounded, size: 21),
                        label: Text(
                          mine
                              ? '我的充电宝'
                              : narrow
                              ? '标记为我的'
                              : '这是我的充电宝',
                        ),
                      ),
                    ),
                    SizedBox(width: 8, height: stacked ? 8 : 0),
                    Flexible(
                      flex: stacked ? 0 : 1,
                      fit: FlexFit.tight,
                      child: FilledButton.tonalIcon(
                        onPressed: () => _saveRecord(context),
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.primaryContainer,
                          foregroundColor: scheme.primary,
                          minimumSize: const Size(60, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          textStyle: theme.textTheme.labelMedium,
                        ),
                        icon: const Icon(Icons.bookmark_add_outlined, size: 19),
                        label: const Text('保存本次记录'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _setMine(BuildContext context, bool mine, {Snapshot? target}) async {
    final boundSnapshot = target ?? controller.snapshot;
    if (boundSnapshot == null) return;
    try {
      await controller.setMine(mine, target: boundSnapshot);
    } catch (_) {
      if (!context.mounted) return;
      _showStoreFailure(context, '标记保存', () => _setMine(context, mine, target: boundSnapshot));
    }
  }

  Future<void> _saveRecord(BuildContext context, {Snapshot? target}) async {
    final boundSnapshot = target ?? controller.snapshot;
    if (boundSnapshot == null) return;

    final RecordChange? change;
    try {
      change = await controller.saveRecord(target: boundSnapshot);
    } catch (_) {
      if (!context.mounted) return;
      _showStoreFailure(context, '记录保存', () => _saveRecord(context, target: boundSnapshot));
      return;
    }

    if (!context.mounted || change == null) return;
    final count = controller.records.of(boundSnapshot.device.sn)?.records.length ?? 0;
    final message = change.previous == null
        ? '已保存第 1 条记录（这台充电宝的基准值）'
        : change.hasChange
        ? '已保存第 $count 条记录：${change.deltas.where((d) => d.changed).map((d) => '${d.label} ${d.diffText}').join('、')}'
        : '已保存第 $count 条记录：与上一条相比没有变化';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 3)));
  }

  void _showStoreFailure(BuildContext context, String action, Future<void> Function() retry) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$action失败：修改未写入记录归档，请检查存储后重试'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(label: '重试', onPressed: () => unawaited(retry())),
      ),
    );
  }
}

/// 一行可点击复制的键值（型号 / SN）
class _CopyLine extends StatelessWidget {
  const _CopyLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: '复制$label',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => copyText(context, label, value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              SizedBox(
                width: MediaQuery.textScalerOf(context).scale(13) * 2 + 16,
                child: Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.copy_rounded, size: 16, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _BatteryMetrics extends StatelessWidget {
  const _BatteryMetrics({required this.controller, required this.snapshot, required this.width});

  final MipbController controller;
  final Snapshot snapshot;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final battery = snapshot.battery;
    final health = battery.batteryHealth;
    final showRefresh = !controller.demoMode && !isWide(context);
    final tiles = [
      MetricTile(label: '电池电压', value: battery.voltageVolt.toStringAsFixed(2), unit: 'V'),
      MetricTile(label: '电池电流', value: battery.currentAmp.toStringAsFixed(2), unit: 'A'),
      MetricTile(label: '功率', value: battery.powerWatt.toStringAsFixed(2), unit: 'W'),
      MetricTile(label: '电池温度', value: '${battery.batteryTemperature}', unit: '°C'),
      MetricTile(label: '循环次数', value: '${battery.cycleCount}', unit: '次'),
      MetricTile(label: '电芯数量', value: '${battery.cellCount}', unit: '颗'),
    ];
    final scaler = MediaQuery.textScalerOf(context);
    final columns = width < scaler.scale(14) * 19 ? 2 : 3;
    final compact = width < scaler.scale(14) * 14;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(panelInset),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            SectionHeading(
              '电池状态',
              trailing: Text(_captureTime(snapshot.capturedAt), style: theme.textTheme.bodySmall),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Row(
                children: [
                  Icon(Icons.favorite_rounded, color: scheme.tertiary, size: 18),
                  const SizedBox(width: 6),
                  Text('健康度', style: theme.textTheme.bodyMedium),
                  SizedBox(width: compact ? 8 : 16),
                  Expanded(
                    child: LinearProgressIndicator(
                      semanticsLabel: '健康度',
                      value: (health / 100).clamp(0.0, 1.0),
                      minHeight: 7,
                      borderRadius: BorderRadius.circular(8),
                      color: scheme.tertiary,
                      backgroundColor: scheme.surfaceContainerHighest,
                      stopIndicatorRadius: 0,
                      trackGap: 0,
                    ),
                  ),
                  SizedBox(width: compact ? 8 : 16),
                  Text('$health%', style: theme.textTheme.titleSmall),
                ],
              ),
            ),
            for (int i = 0; i < tiles.length; i += columns) ...[
              const Divider(height: 10),
              Row(children: tiles.sublist(i, i + columns)),
            ],
            if (showRefresh) ...[
              const Divider(height: 18),
              MergeSemantics(
                child: Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        children: [
                          Text('实时刷新', style: theme.textTheme.titleSmall),
                          Text(
                            '每 ${controller.refreshSeconds} 秒',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    MiuixSwitch(
                      value: controller.autoRefresh,
                      onChanged: controller.setAutoRefresh,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _captureTime(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    final local = parsed.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '采集于 ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }
}
