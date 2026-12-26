import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import 'theme.dart';
import 'widgets.dart';

/// 支持型号来自应用内的 models.json，可按机身型号或名称查找连接接口。
class ModelsTab extends StatefulWidget {
  const ModelsTab({super.key, required this.controller});

  final MipbController controller;

  @override
  State<ModelsTab> createState() => _ModelsTabState();
}

class _ModelsTabState extends State<ModelsTab> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final models = widget.controller.models.where((m) => m.isShow);
    if (models.isEmpty) {
      return const EmptyHint(
        icon: Icons.devices_other,
        title: '未加载到型号数据',
        description: '请确认 assets/data/models.json 已随应用打包',
      );
    }
    final query = _search.text.trim().toLowerCase();
    final results = models
        .where((m) => m.model.toLowerCase().contains(query) || m.name.toLowerCase().contains(query))
        .toList();
    final theme = Theme.of(context);
    final current = widget.controller.snapshot?.device.model;
    const searchShape = OutlineInputBorder(
      borderSide: BorderSide.none,
      borderRadius: BorderRadius.all(Radius.circular(30)),
    );

    return CenteredContent(
      child: ListView(
        key: const PageStorageKey('models'),
        padding: pageInsets(context),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Padding(
            padding: panelMargin,
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                fillColor: theme.colorScheme.surface,
                hintText: '型号或名称',
                prefixIcon: const Icon(Icons.search_rounded),
                border: searchShape,
                enabledBorder: searchShape,
                focusedBorder: searchShape.copyWith(
                  borderSide: BorderSide(color: theme.colorScheme.primary),
                ),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清除搜索',
                        icon: const Icon(Icons.cancel_rounded, size: 20),
                        onPressed: () => setState(_search.clear),
                      ),
              ),
            ),
          ),
          if (results.isEmpty)
            const EmptyHint(
              icon: Icons.search_off_rounded,
              title: '没有匹配的型号',
              description: '可输入机身上的字母或数字，例如 WPB0525S',
            )
          else
            SectionCard(
              title: '支持的设备型号（${results.length}）',
              children: [_ModelResults(models: results, current: current)],
            ),
        ],
      ),
    );
  }
}

class _ModelResults extends StatelessWidget {
  const _ModelResults({required this.models, required this.current});

  final List<PowerBankModel> models;
  final String? current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(14) / 14);
    return LayoutBuilder(
      builder: (context, bounds) {
        if (!isWide(context) || bounds.maxWidth < 600 * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, model) in models.indexed) ...[
                if (i > 0) const Divider(height: 28),
                _ModelRow(model: model, selected: current == model.model),
              ],
            ],
          );
        }
        return DataTable(
          columnSpacing: bounds.maxWidth < 790 * scale ? 16 : 32,
          dataRowMaxHeight: 54 * scale,
          headingRowHeight: 46 * scale,
          columns: const [
            DataColumn(label: Text('型号')),
            DataColumn(columnWidth: FlexColumnWidth(), label: Text('名称')),
            DataColumn(label: Text('接口')),
            DataColumn(label: Text('温度范围')),
            DataColumn(label: Text('Qi2')),
          ],
          rows: [
            for (final model in models)
              DataRow(
                color: model.model == current
                    ? WidgetStatePropertyAll(scheme.primaryContainer)
                    : null,
                cells: [
                  DataCell(Text(model.model, style: TextStyle(color: scheme.primary))),
                  DataCell(Text(model.name)),
                  DataCell(Text(model.connection.isEmpty ? '--' : model.connection)),
                  DataCell(Text(model.tempRange.isEmpty ? '--' : model.tempRange)),
                  DataCell(Text(model.supportsQi2 == true ? '支持' : '--')),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow({required this.model, required this.selected});

  final PowerBankModel model;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(model.model, style: theme.textTheme.titleMedium?.copyWith(color: scheme.primary)),
            if (selected) Icon(Icons.check_circle_rounded, size: 19, color: scheme.primary),
            if (model.supportsQi2 == true)
              Text('Qi2', style: theme.textTheme.labelMedium?.copyWith(color: scheme.tertiary)),
          ],
        ),
        const SizedBox(height: 4),
        Text(model.name, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            if (model.connection.isNotEmpty)
              Text('连接 ${model.connection} 口', style: theme.textTheme.bodySmall),
            if (model.tempRange.isNotEmpty) Text(model.tempRange, style: theme.textTheme.bodySmall),
          ],
        ),
      ],
    );
  }
}
