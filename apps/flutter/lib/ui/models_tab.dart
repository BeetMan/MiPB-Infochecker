import 'package:material_ui/material_ui.dart';

import '../services/mipb_controller.dart';
import 'widgets.dart';

/// 官网支持型号列表（离线数据，来自 assets/data/models.json）
class ModelsTab extends StatelessWidget {
  const ModelsTab({super.key, required this.controller});

  final MipbController controller;

  @override
  Widget build(BuildContext context) {
    final models = controller.models.where((m) => m.isShow).toList();
    if (models.isEmpty) {
      return const EmptyHint(
        icon: Icons.devices_other,
        title: '未加载到型号数据',
        description: '请确认 assets/data/models.json 已随应用打包',
      );
    }

    final wide = isWide(context);
    return CenteredContent(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SectionCard(
            title: '支持的设备型号（${models.length}）',
            icon: Icons.devices,
            children: [
              if (wide)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    columns: const [
                      DataColumn(label: Text('型号')),
                      DataColumn(label: Text('名称')),
                      DataColumn(label: Text('接口要求')),
                      DataColumn(label: Text('温度范围')),
                      DataColumn(label: Text('QI2')),
                    ],
                    rows: [
                      for (final model in models)
                        DataRow(cells: [
                          DataCell(Text(model.model)),
                          DataCell(
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 280),
                              child: Text(model.name, overflow: TextOverflow.ellipsis),
                            ),
                          ),
                          DataCell(Text(model.connection.isEmpty ? '--' : model.connection)),
                          DataCell(Text(model.tempRange.isEmpty ? '--' : model.tempRange)),
                          DataCell(Text(model.supportsQi2 == true ? '支持' : '--')),
                        ]),
                    ],
                  ),
                )
              else
                // 手机：五列表格读不动，改成「名称 + 型号 + 三个标签」的卡片行
                for (final model in models)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                model.name,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                            ),
                            if (model.supportsQi2 == true)
                              const Chip(
                                label: Text('QI2'),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          model.model,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (model.connection.isNotEmpty)
                              _Tag(icon: Icons.cable, text: model.connection),
                            if (model.tempRange.isNotEmpty)
                              _Tag(icon: Icons.device_thermostat, text: model.tempRange),
                          ],
                        ),
                        const Divider(height: 20),
                      ],
                    ),
                  ),
            ],
          ),
          const SizedBox(height: 96),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Text(text, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}
