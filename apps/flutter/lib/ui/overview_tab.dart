import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import '../services/record_store.dart';
import 'connect_hint.dart';
import 'history_tab.dart';
import 'records_tab.dart';
import 'widgets.dart';

/// 概览：设备信息 + 关键指标 + 电池组详情
class OverviewTab extends StatelessWidget {
  const OverviewTab({super.key, required this.controller});

  final MipbController controller;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    if (snapshot == null) return ConnectHint(controller: controller);

    final battery = snapshot.battery;
    final device = snapshot.device;
    final wide = isWide(context);

    // 有异常记录时把异常卡片顶到最上面，先看问题再看指标
    final history = snapshot.history;
    final hasAnomaly =
        history != null &&
        (history.records.isNotEmpty || history.alerts.isNotEmpty);

    return CenteredContent(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          if (hasAnomaly) HistorySection(controller: controller, pinned: true),
          _DeviceHeader(snapshot: snapshot, controller: controller),
          SectionCard(
            title: '关键指标',
            icon: Icons.speed,
            trailing: Text(
              _captureTime(snapshot.capturedAt),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            children: [
              // 手机上两列、宽屏四列，避免单列把页面撑得很长
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 900
                      ? 4
                      : (constraints.maxWidth >= 520 ? 3 : 2);
                  final tileWidth =
                      (constraints.maxWidth - 12 * (columns - 1)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      MetricTile(
                        width: tileWidth,
                        label: '剩余电量',
                        value: '${battery.batteryLevel}',
                        unit: '%',
                        icon: Icons.battery_full,
                        accent: _levelColor(context, battery.batteryLevel),
                      ),
                      MetricTile(
                        width: tileWidth,
                        label: '电池温度',
                        value: '${battery.batteryTemperature}',
                        unit: '°C',
                        icon: Icons.thermostat,
                      ),
                      MetricTile(
                        width: tileWidth,
                        label: '电池电压',
                        value: battery.voltageVolt.toStringAsFixed(2),
                        unit: 'V',
                        icon: Icons.bolt,
                      ),
                      MetricTile(
                        width: tileWidth,
                        label: '电池电流',
                        value: battery.currentAmp.toStringAsFixed(2),
                        unit: 'A',
                        icon: Icons.electric_meter,
                      ),
                      MetricTile(
                        width: tileWidth,
                        label: '功率',
                        value: battery.powerWatt.toStringAsFixed(2),
                        unit: 'W',
                        icon: Icons.flash_on,
                      ),
                      MetricTile(
                        width: tileWidth,
                        label: '健康度',
                        value: '${battery.batteryHealth}',
                        unit: '%',
                        icon: Icons.favorite_outline,
                      ),
                      MetricTile(
                        width: tileWidth,
                        label: '循环次数',
                        value: '${battery.cycleCount}',
                        unit: '次',
                        icon: Icons.loop,
                      ),
                      MetricTile(
                        width: tileWidth,
                        label: '电芯数量',
                        value: '${battery.cellCount}',
                        unit: '颗',
                        icon: Icons.grid_view,
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
          // 设备信息：手机只留「认设备」要用的几项，传输细节折叠起来
          _infoCard(
            context,
            title: '设备信息',
            icon: Icons.info_outline,
            items: [
              InfoItem('产品名称', device.name),
              InfoItem('机身型号', device.model),
              InfoItem('序列号 SN', device.sn),
              InfoItem(
                '充电状态',
                device.chargingStatus.description,
                valueColor: Theme.of(context).colorScheme.primary,
              ),
              if (wide) InfoItem('英文名称', device.nameEn),
              if (wide) InfoItem('型号 ID', '${device.modelId}'),
            ],
            extraItems: [
              InfoItem('型号 ID', '${device.modelId}'),
              InfoItem('英文名称', device.nameEn),
              if (snapshot.transport.productName != null)
                InfoItem('HID 产品名', snapshot.transport.productName!),
              if (snapshot.transport.vendorId != null &&
                  snapshot.transport.productId != null)
                InfoItem(
                  'VID / PID',
                  '0x${snapshot.transport.vendorId!.toRadixString(16).toUpperCase()} / '
                      '0x${snapshot.transport.productId!.toRadixString(16).toUpperCase()}',
                ),
              if (device.extra.isNotEmpty)
                InfoItem(
                  '未解析尾部字节',
                  device.extra
                      .map((e) => e.toRadixString(16).padLeft(2, '0'))
                      .join(' '),
                ),
            ],
            extraTitle: '传输与原始字段',
            extraIcon: Icons.usb,
          ),
          // 电池组信息：状态类字段手机上一律折叠，摘要里给结论
          _infoCard(
            context,
            title: '电池组信息',
            icon: Icons.battery_5_bar,
            summary:
                '读取${battery.status.description} · 故障码 ${_faultName(battery.chargeState.faultType)}'
                ' · 历史异常 ${battery.historyErrorCount} 条',
            items: [
              InfoItem(
                '读取状态',
                battery.status.description,
                valueColor: battery.status.ok
                    ? null
                    : Theme.of(context).colorScheme.error,
              ),
              InfoItem('激活状态', battery.activateStatus.description),
              InfoItem('充放电状态', battery.chargeState.stateText),
              InfoItem(
                '故障码',
                '${battery.chargeState.faultType}（${_faultName(battery.chargeState.faultType)}）',
                valueColor: battery.chargeState.faultType == 0
                    ? null
                    : Theme.of(context).colorScheme.error,
              ),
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
          if (snapshot.tempModel != null)
            _infoCard(
              context,
              title: '电芯温度阈值与型号',
              icon: Icons.device_thermostat,
              summary:
                  '${snapshot.tempModel!.batteryModel} · ${snapshot.tempModel!.tempRange}',
              items: [
                InfoItem('查询状态', snapshot.tempModel!.success ? '成功' : '失败'),
                InfoItem('电芯型号', snapshot.tempModel!.batteryModel),
                InfoItem('工作温度范围', snapshot.tempModel!.tempRange),
                InfoItem('高温阈值', '${snapshot.tempModel!.highTempThreshold} °C'),
                InfoItem('低温阈值', '${snapshot.tempModel!.lowTempThreshold} °C'),
              ],
            ),
          // 读取记录：按充电宝归档每次读取的变化
          RecordSection(controller: controller),
          // 没有异常时异常卡片放在最后，不抢首屏
          if (!hasAnomaly) HistorySection(controller: controller),
          const SizedBox(height: 96),
        ],
      ),
    );
  }

  /// 信息卡片：宽屏一行一条（KeyValueRow），手机两列网格 + 低频字段折叠。
  Widget _infoCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required List<InfoItem> items,
    String? summary,
    List<InfoItem> extraItems = const [],
    String? extraTitle,
    IconData? extraIcon,
  }) {
    final wide = isWide(context);
    if (wide) {
      return SectionCard(
        title: title,
        icon: icon,
        children: [
          for (final item in [...items, ...extraItems])
            KeyValueRow(
              label: item.label,
              value: item.value,
              valueColor: item.valueColor,
            ),
        ],
      );
    }
    return Column(
      children: [
        // 给了摘要就说明是低频信息，手机上默认折叠
        if (summary == null)
          SectionCard(
            title: title,
            icon: icon,
            children: [InfoGrid(items: items)],
          )
        else
          CollapsibleCard(
            title: title,
            icon: icon,
            summary: summary,
            children: [InfoGrid(items: items)],
          ),
        if (extraItems.isNotEmpty)
          CollapsibleCard(
            title: extraTitle ?? '更多字段',
            icon: extraIcon,
            summary: '${extraItems.length} 项',
            children: [InfoGrid(items: extraItems)],
          ),
      ],
    );
  }

  Color? _levelColor(BuildContext context, int level) {
    final scheme = Theme.of(context).colorScheme;
    if (level <= 15) return scheme.error;
    if (level <= 35) return Colors.orange;
    return Colors.green;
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

  String _captureTime(String iso) {
    final parsed = DateTime.tryParse(iso);
    if (parsed == null) return iso;
    final local = parsed.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '采集于 ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }
}

class _DeviceHeader extends StatelessWidget {
  const _DeviceHeader({required this.snapshot, required this.controller});

  final Snapshot snapshot;
  final MipbController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final battery = snapshot.battery;
    final device = snapshot.device;
    final mine = controller.isMine;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 72,
                  height: 72,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: 72,
                        height: 72,
                        child: CircularProgressIndicator(
                          value: (battery.batteryLevel / 100).clamp(0.0, 1.0),
                          strokeWidth: 8,
                          backgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                      Text(
                        '${battery.batteryLevel}%',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(device.name, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 6),
                      // 型号、SN 各占一行，点击复制
                      _CopyLine(label: '型号', value: device.model),
                      const SizedBox(height: 2),
                      _CopyLine(label: 'SN', value: device.sn),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _Chip(label: device.chargingStatus.description),
                _Chip(label: battery.chargeState.stateText),
                _Chip(label: '健康度 ${battery.batteryHealth}%'),
                if (battery.historyErrorCount > 0)
                  _Chip(
                    label: '历史异常 ${battery.historyErrorCount} 条',
                    warn: true,
                  ),
              ],
            ),
            if (!controller.demoMode) ...[
              const Divider(height: 22),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    selected: mine,
                    onSelected: (value) => _setMine(context, value),
                    avatar: Icon(
                      mine ? Icons.star : Icons.star_border,
                      size: 18,
                    ),
                    label: Text(mine ? '我的充电宝' : '这是我的充电宝'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _saveRecord(context),
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text('保存本次记录'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _setMine(
    BuildContext context,
    bool mine, {
    Snapshot? target,
  }) async {
    final boundSnapshot = target ?? controller.snapshot;
    if (boundSnapshot == null) return;
    try {
      await controller.setMine(mine, target: boundSnapshot);
    } catch (_) {
      if (!context.mounted) return;
      _showStoreFailure(
        context,
        '标记保存',
        () => _setMine(context, mine, target: boundSnapshot),
      );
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
      _showStoreFailure(
        context,
        '记录保存',
        () => _saveRecord(context, target: boundSnapshot),
      );
      return;
    }

    if (!context.mounted || change == null) return;
    final count =
        controller.records.of(boundSnapshot.device.sn)?.records.length ?? 0;
    final message = change.previous == null
        ? '已保存第 1 条记录（这台充电宝的基准值）'
        : change.hasChange
        ? '已保存第 $count 条记录：${change.deltas.where((d) => d.changed).map((d) => '${d.label} ${d.diffText}').join('、')}'
        : '已保存第 $count 条记录：与上一条相比没有变化';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  void _showStoreFailure(
    BuildContext context,
    String action,
    Future<void> Function() retry,
  ) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$action失败：修改未写入记录归档，请检查存储后重试'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '重试',
          onPressed: () => unawaited(retry()),
        ),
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
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => copyText(context, label, value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(
              '$label ',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.copy_rounded,
              size: 14,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, this.warn = false});

  final String label;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = warn
        ? theme.colorScheme.errorContainer
        : theme.colorScheme.secondaryContainer;
    final foreground = warn
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onSecondaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(color: foreground),
      ),
    );
  }
}
