import 'package:material_ui/material_ui.dart';

import 'layout_sync.dart';
import 'theme.dart';

/// 有副标题或操作的分组，空间不足时将右侧内容移到下一行。
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key, this.icon, this.trailing});

  final String title;
  final IconData? icon;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 20, color: theme.colorScheme.onSurface),
          const SizedBox(width: 8),
        ],
        Flexible(child: Text(title, style: theme.textTheme.titleMedium)),
      ],
    );
    if (trailing == null) return heading;
    if (trailing is IconButton) {
      return Row(
        children: [
          Expanded(child: heading),
          const SizedBox(width: 8),
          trailing!,
        ],
      );
    }
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [heading, trailing!],
      ),
    );
  }
}

/// 带标题的分区卡片
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.trailing,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(panelInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeading(title, icon: icon, trailing: trailing),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// 多个分组共用同一个滚动视口，安全区只加在整页首尾。
Widget pageSlivers(BuildContext context, List<Widget> slivers) => SliverPadding(
  padding: pageInsets(context),
  sliver: SliverMainAxisGroup(slivers: slivers),
);

/// 长列表保留整张卡片的圆角和内边距，行随视口按需布局。
class SliverPanel extends StatelessWidget {
  const SliverPanel({super.key, required this.header, this.body});

  final Widget header;
  final Widget? body;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: panelMargin,
    sliver: DecoratedSliver(
      decoration: ShapeDecoration(color: Theme.of(context).colorScheme.surface, shape: panelShape),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Material(type: MaterialType.transparency, child: header),
          ),
          if (body != null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(panelInset, 0, panelInset, panelInset),
              sliver: body!,
            ),
        ],
      ),
    ),
  );
}

/// 键值行
class KeyValueRow extends StatelessWidget {
  const KeyValueRow({super.key, required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = isWide(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final stacked = bounds.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 16;
        final name = Text(
          label,
          style: theme.textTheme.bodyLarge?.copyWith(fontSize: wide ? 15 : 16),
        );
        final content = SelectableText(
          value.isEmpty ? '--' : value,
          textAlign: stacked ? TextAlign.start : TextAlign.end,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: valueColor ?? theme.colorScheme.onSurfaceVariant,
          ),
        );
        return ConstrainedBox(
          constraints: BoxConstraints(minHeight: wide ? 44 : 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [name, const SizedBox(height: 4), content],
                  )
                : Row(
                    children: [
                      Expanded(flex: 4, child: name),
                      const SizedBox(width: 8),
                      Expanded(flex: 7, child: content),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// 将一行指标等分，单位和数值一起缩放，保留负号和小数位。
class MetricTile extends StatelessWidget {
  const MetricTile({super.key, required this.label, required this.value, required this.unit});

  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
        child: Column(
          children: [
            SizedBox(
              height: MediaQuery.textScalerOf(context).scale(24) * 1.38,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: value,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                      fontWeight: FontWeight.w500,
                    ),
                    children: [TextSpan(text: ' $unit', style: theme.textTheme.bodySmall)],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(label, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// 空状态 / 未连接提示
class EmptyHint extends StatelessWidget {
  const EmptyHint({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 38,
              backgroundColor: theme.colorScheme.surface,
              child: Icon(icon, size: 34, color: theme.colorScheme.primary),
            ),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (description != null) ...[
              const SizedBox(height: 8),
              Text(
                description!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// 等宽字体（十六进制报文用）
TextStyle monoStyle(BuildContext context, {double? size, Color? color}) {
  final theme = Theme.of(context);
  return TextStyle(
    fontFamily: 'Menlo',
    fontFamilyFallback: const ['SF Mono', 'Consolas', 'monospace', 'MiSans'],
    fontSize: size ?? 12,
    color: color ?? theme.colorScheme.onSurface,
    height: 1.35,
  );
}

/// 宽屏（平板横屏 / 桌面）判定：窄屏走单列卡片，宽屏走多列与表格
bool isWide(BuildContext context) => isWideLayout(MediaQuery.sizeOf(context).width);

bool canSplitPanels(BuildContext context, double width) =>
    isWide(context) && width >= 656 && MediaQuery.textScalerOf(context).scale(14) * 46 <= width;

/// 一条键值信息（供 [InfoGrid] 使用）
class InfoItem {
  const InfoItem(this.label, this.value, {this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;
}

/// 读取记录中的多列指标，窄屏和大字号下减少列数。
class InfoGrid extends StatelessWidget {
  const InfoGrid({super.key, required this.items, this.columns = 2, this.spacing = 12});

  final List<InfoItem> items;
  final int columns;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = MediaQuery.textScalerOf(context).scale(14) * 7.5;
        final count = ((constraints.maxWidth + spacing) / (minWidth + spacing)).floor().clamp(
          1,
          constraints.maxWidth >= 520 ? columns + 1 : columns,
        );
        final itemWidth = (constraints.maxWidth - spacing * (count - 1)) / count;
        return Wrap(
          spacing: spacing,
          runSpacing: 16,
          children: [
            for (final item in items)
              SizedBox(
                width: itemWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 5),
                    SelectableText(
                      item.value.isEmpty ? '--' : item.value,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        color: item.valueColor,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 可折叠的分区卡片：手机上默认收起，标题右侧给一句摘要。
///
/// 低频信息（原始字段、传输细节、完整电芯编码）不该占掉首屏。
/// 展开 / 收起带高度与箭头旋转动画。
class CollapsibleCard extends StatefulWidget {
  const CollapsibleCard({
    super.key,
    required this.title,
    required this.children,
    this.icon,
    this.summary,
    this.initiallyExpanded = false,
    this.highlight = false,
    this.margin,
    this.trailing,
  }) : bodySliver = null;

  const CollapsibleCard.sliver({
    super.key,
    required this.title,
    required Widget body,
    this.icon,
    this.summary,
    this.initiallyExpanded = false,
    this.trailing,
  }) : bodySliver = body,
       children = const [],
       highlight = false,
       margin = null;

  final String title;
  final IconData? icon;
  final String? summary;
  final bool initiallyExpanded;
  final List<Widget> children;

  /// 强调色（异常记录置顶时用 errorContainer 底色）
  final bool highlight;
  final Widget? bodySliver;
  final EdgeInsets? margin;
  final Widget? trailing;

  @override
  State<CollapsibleCard> createState() => _CollapsibleCardState();
}

class _CollapsibleCardState extends State<CollapsibleCard> with AutomaticKeepAliveClientMixin {
  late bool _expanded = widget.initiallyExpanded;

  @override
  bool get wantKeepAlive => _expanded != widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final accent = widget.highlight ? theme.colorScheme.error : theme.colorScheme.onSurface;
    final header = Semantics(
      button: true,
      expanded: _expanded,
      child: InkWell(
        customBorder: widget.bodySliver == null ? null : panelShape,
        onTap: () {
          setState(() => _expanded = !_expanded);
          updateKeepAlive();
        },
        child: Padding(
          padding: const EdgeInsets.all(panelInset),
          child: Row(
            crossAxisAlignment: widget.trailing == null
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              if (widget.icon != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(widget.icon, size: 20, color: accent),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title, style: theme.textTheme.titleMedium?.copyWith(color: accent)),
                    if (widget.summary != null && !_expanded) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.summary!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ?widget.trailing,
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (widget.bodySliver != null) {
      return SliverPanel(
        header: AnimatedSize(
          alignment: Alignment.topCenter,
          duration: const Duration(milliseconds: 220),
          child: header,
        ),
        body: _expanded ? widget.bodySliver : null,
      );
    }
    return Card(
      margin: widget.margin,
      clipBehavior: Clip.antiAlias,
      color: widget.highlight ? theme.colorScheme.errorContainer : null,
      // 摘要和详情一起改变高度，避免列表到底时先因摘要消失而触发回弹。
      child: AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            header,
            if (_expanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(panelInset, 0, panelInset, panelInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: widget.children,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 内容区最大宽度约束（桌面端不铺满整屏）
class CenteredContent extends StatelessWidget {
  const CenteredContent({super.key, required this.child, this.maxWidth = 1112});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}
