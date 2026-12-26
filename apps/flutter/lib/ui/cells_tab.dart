import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import 'connect_hint.dart';
import 'records_tab.dart';
import 'theme.dart';
import 'widgets.dart';

/// 分电芯信息 + 电芯编码解析
class CellsTab extends StatelessWidget {
  const CellsTab({super.key, required this.controller});

  final MipbController controller;

  @override
  Widget build(BuildContext context) {
    final snapshot = controller.snapshot;
    if (snapshot == null) return ConnectHint(controller: controller);

    final cells = snapshot.cells;
    return CenteredContent(
      child: ListView(
        key: const PageStorageKey('cells'),
        padding: pageInsets(context),
        children: [
          SectionCard(
            title: '分电芯状态',
            icon: Icons.battery_5_bar_rounded,
            trailing: Text(
              '${cells.cells.length} 颗 · 读取${cells.status.description}',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: cells.status.ok
                    ? Theme.of(context).colorScheme.onSurfaceVariant
                    : Theme.of(context).colorScheme.error,
              ),
            ),
            children: [
              if (cells.cells.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('设备未返回分电芯数据'),
                )
              else
                LayoutBuilder(
                  builder: (context, bounds) {
                    final font = MediaQuery.textScalerOf(context).scale(14);
                    if (isWide(context) && bounds.maxWidth >= font * 26) {
                      return DataTable(
                        columnSpacing: 14,
                        columns: const [
                          DataColumn(columnWidth: FlexColumnWidth(.52), label: Text('序号')),
                          DataColumn(
                            columnWidth: FlexColumnWidth(),
                            label: Text('温度'),
                            numeric: true,
                          ),
                          DataColumn(
                            columnWidth: FlexColumnWidth(),
                            label: Text('电压'),
                            numeric: true,
                          ),
                          DataColumn(
                            columnWidth: FlexColumnWidth(),
                            label: Text('电流'),
                            numeric: true,
                          ),
                        ],
                        rows: [
                          for (final cell in cells.cells)
                            DataRow(
                              cells: [
                                DataCell(Text('${cell.index}')),
                                DataCell(Text('${cell.temperature} °C')),
                                DataCell(Text('${cell.voltageVolt.toStringAsFixed(3)} V')),
                                DataCell(Text('${cell.currentAmp.toStringAsFixed(3)} A')),
                              ],
                            ),
                        ],
                      );
                    }
                    final stacked = bounds.maxWidth < font * 20;
                    return Column(
                      children: [
                        for (final (i, cell) in cells.cells.indexed) ...[
                          if (i != 0) const Divider(height: 24),
                          _CellMetrics(cell: cell, stacked: stacked),
                        ],
                      ],
                    );
                  },
                ),
            ],
          ),
          for (final cellId in snapshot.cellIds) _CellIdCard(cellId: cellId),
        ],
      ),
    );
  }
}

class _CellMetrics extends StatelessWidget {
  const _CellMetrics({required this.cell, required this.stacked});

  final CellEntry cell;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final readings = [
      ('温度', '${cell.temperature}', '°C'),
      ('电压', cell.voltageVolt.toStringAsFixed(3), 'V'),
      ('电流', cell.currentAmp.toStringAsFixed(3), 'A'),
    ];
    final indexStyle = theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary);
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('电芯 ${cell.index}', style: indexStyle),
          for (final (label, value, unit) in readings)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text('$value $unit', style: theme.textTheme.titleMedium),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    return Row(
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 32, minHeight: 36),
          padding: const EdgeInsets.all(4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text('${cell.index}', style: indexStyle),
        ),
        const SizedBox(width: 8),
        for (final (label, value, unit) in readings)
          MetricTile(label: label, value: value, unit: unit),
      ],
    );
  }
}

class _CellIdCard extends StatelessWidget {
  const _CellIdCard({required this.cellId});

  final CellIdInfo cellId;

  @override
  Widget build(BuildContext context) {
    final parsed = cellId.parsed;
    final wide = isWide(context);

    final core = <InfoItem>[
      if (parsed != null) ...[
        InfoItem('组装厂', parsed.fixed.assemblyFactory),
        InfoItem('电池类型', '${parsed.fixed.batteryType}（${parsed.fixed.batteryTypeCode}）'),
        InfoItem('生产日期', '${parsed.fixed.dateCode} → ${parsed.fixed.productionDate}'),
        InfoItem('小米码', parsed.miCode),
        InfoItem('电芯型号', parsed.miCodeInfo.cellModel),
      ],
    ];

    final details = <InfoItem>[
      if (parsed != null) ...[
        InfoItem('组装厂（英文）', parsed.fixed.assemblyFactoryEn),
        InfoItem('产品类型', '${parsed.fixed.productType}（${parsed.fixed.productTypeCode}）'),
        InfoItem('项目', parsed.miCodeInfo.project),
        InfoItem('供应商', parsed.miCodeInfo.supplier),
        InfoItem('梯次利用', parsed.ladderCode),
        InfoItem(
          '分隔符 / 校验位',
          '${parsed.separator.isEmpty ? "--" : parsed.separator} / '
              '${parsed.checksum.isEmpty ? "--" : parsed.checksum}',
        ),
        InfoItem('流水号', parsed.variableRaw),
        InfoItem('复合键', parsed.compositeKey),
      ],
    ];

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final raw = cellId.batteryId;
    return LayoutBuilder(
      builder: (context, bounds) {
        final split = canSplitPanels(context, bounds.maxWidth) && details.isNotEmpty;
        final main = SectionCard(
          title: '电芯 ${cellId.cellIndex} 编码',
          icon: Icons.qr_code_rounded,
          trailing: Text(
            cellId.status.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: cellId.status.ok ? scheme.onSurfaceVariant : scheme.error,
            ),
          ),
          children: [
            Material(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: raw.isEmpty ? null : () => copyText(context, '原始编码', raw),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('原始编码', style: theme.textTheme.bodySmall),
                            const SizedBox(height: 4),
                            Text(
                              raw.isEmpty ? '--' : raw,
                              style: theme.textTheme.titleSmall?.copyWith(letterSpacing: .45),
                            ),
                          ],
                        ),
                      ),
                      if (raw.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Icon(Icons.copy_rounded, size: 17, color: scheme.onSurfaceVariant),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            if (parsed == null)
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('编码长度不足或无法解析'))
            else
              for (final item in core) KeyValueRow(label: item.label, value: item.value),
          ],
        );
        if (parsed == null) return main;
        final fields = [
          for (final item in details) KeyValueRow(label: item.label, value: item.value),
        ];
        final secondary = wide
            ? SectionCard(title: '编码详情', icon: Icons.list_alt_rounded, children: fields)
            : CollapsibleCard(
                title: '编码详情',
                icon: Icons.list_alt_rounded,
                summary:
                    '${details.length} 项 · ${parsed.miCodeInfo.supplier} · ${parsed.fixed.assemblyFactoryEn}',
                children: fields,
              );
        if (!split) return Column(children: [main, secondary]);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: main),
            const SizedBox(width: panelGap),
            Expanded(child: secondary),
          ],
        );
      },
    );
  }
}
