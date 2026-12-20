import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import 'connect_hint.dart';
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
    final wide = isWide(context);
    return CenteredContent(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SectionCard(
            title: '分电芯状态（${cells.cells.length} 颗）',
            icon: Icons.grid_view,
            trailing: Text(
              cells.status.description,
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
              else if (wide)
                DataTable(
                  columnSpacing: 24,
                  columns: const [
                    DataColumn(label: Text('序号')),
                    DataColumn(label: Text('温度'), numeric: true),
                    DataColumn(label: Text('电压'), numeric: true),
                    DataColumn(label: Text('电流'), numeric: true),
                  ],
                  rows: [
                    for (final cell in cells.cells)
                      DataRow(cells: [
                        DataCell(Text('${cell.index}')),
                        DataCell(Text('${cell.temperature} °C')),
                        DataCell(Text('${cell.voltageVolt.toStringAsFixed(3)} V')),
                        DataCell(Text('${cell.currentAmp.toStringAsFixed(3)} A')),
                      ]),
                  ],
                )
              else
                // 手机：每颗电芯一张小卡，三项指标一行看完
                for (final cell in cells.cells)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${cell.index}',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                  color: Theme.of(context).colorScheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: InfoGrid(
                            columns: 3,
                            items: [
                              InfoItem('温度', '${cell.temperature} °C'),
                              InfoItem('电压', '${cell.voltageVolt.toStringAsFixed(3)} V'),
                              InfoItem('电流', '${cell.currentAmp.toStringAsFixed(3)} A'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
          for (final cellId in snapshot.cellIds) _CellIdCard(cellId: cellId),
          const SizedBox(height: 96),
        ],
      ),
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

    return Column(
      children: [
        SectionCard(
          title: '电芯 ${cellId.cellIndex} 编码',
          icon: Icons.qr_code_2,
          trailing: Text(
            cellId.status.description,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          children: [
            KeyValueRow(label: '原始编码', value: cellId.batteryId.isEmpty ? '--' : cellId.batteryId),
            if (parsed == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('编码长度不足或无法解析'),
              )
            else if (wide) ...[
              const Divider(height: 20),
              for (final item in [...core, ...details])
                KeyValueRow(label: item.label, value: item.value),
            ] else ...[
              const Divider(height: 20),
              InfoGrid(items: core),
            ],
          ],
        ),
        // 手机上把「英文名 / 项目 / 供应商 / 校验位」这类低频字段收起来
        if (!wide && details.isNotEmpty)
          CollapsibleCard(
            title: '编码详情',
            icon: Icons.more_horiz,
            summary: '${details.length} 项 · ${parsed!.miCodeInfo.supplier} · ${parsed.fixed.assemblyFactoryEn}',
            children: [InfoGrid(items: details)],
          ),
      ],
    );
  }
}
