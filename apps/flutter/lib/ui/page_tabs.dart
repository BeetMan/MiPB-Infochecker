import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show Drag, HorizontalDragGestureRecognizer;
import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';

/// 玻璃底栏的高亮直接跟随 PageView，点按和拖动共享同一条运动轨迹。
class PageTabs extends StatefulWidget {
  const PageTabs({
    super.key,
    required this.controller,
    required this.items,
    required this.selectedIndex,
    required this.onInteractionStart,
    required this.onSelect,
    this.trailingAction,
  });

  static const surfaceAlpha = .62;

  final PageController controller;
  final List<MiuixGlassNavigationItem> items;
  final int selectedIndex;
  final VoidCallback onInteractionStart;
  final ValueChanged<int> onSelect;
  final Widget? trailingAction;

  @override
  State<PageTabs> createState() => _PageTabsState();
}

class _PageTabsState extends State<PageTabs> {
  static const _padding = MiuixGlassNavigationBarDefaults.contentPaddingHorizontal;
  static const _extra = MiuixGlassNavigationBarDefaults.indicatorOverhang;
  static const _inset = MiuixGlassNavigationBarDefaults.indicatorPaddingVertical;
  Drag? _drag;

  // 胶囊和按钮互不重叠，共享一次背景模糊，列表滚动时无需生成整页快照。
  static final _blur = ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9, tileMode: TileMode.clamp);

  Widget _glass(Widget child) => Stack(
    children: [
      Positioned.fill(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(1000),
          child: BackdropFilter.grouped(filter: _blur, child: const SizedBox.expand()),
        ),
      ),
      RepaintBoundary(child: child),
    ],
  );

  // 在底栏上横拖时，将手指所在的槽位映射到页面坐标，松手仍由 PageView 吸附。
  void _scrub(Offset local, Offset global, double slot) {
    final page = ((local.dx - _padding) / slot - .5).clamp(0.0, widget.items.length - 1.0);
    final position = widget.controller.position;
    final dx = position.pixels - page * position.viewportDimension;
    _drag?.update(
      DragUpdateDetails(
        globalPosition: global,
        localPosition: local,
        delta: Offset(dx, 0),
        primaryDelta: dx,
      ),
    );
  }

  GestureRecognizerFactory _scrubber(double slot) =>
      GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
        () => HorizontalDragGestureRecognizer()..onlyAcceptDragOnThreshold = true,
        (gesture) {
          // 按下时就停住原页，点按和横拖都不等到松手或跨过半页。
          gesture.onDown = (_) => widget.onInteractionStart();
          gesture.onStart = (details) {
            _drag = widget.controller.position.drag(details, () => _drag = null);
            _scrub(details.localPosition, details.globalPosition, slot);
          };
          gesture.onUpdate = (details) =>
              _scrub(details.localPosition, details.globalPosition, slot);
          gesture.onEnd = (_) => _drag?.end(DragEndDetails(primaryVelocity: 0));
          gesture.onCancel = () => _drag?.cancel();
        },
      );

  Widget _buildTabs(BuildContext context, BoxConstraints bounds) {
    final scheme = Theme.of(context).colorScheme;
    final slot = (bounds.maxWidth - 2 * _padding) / widget.items.length;
    return RawGestureDetector(
      gestures: {HorizontalDragGestureRecognizer: _scrubber(slot)},
      child: Stack(
        children: [
          // Miuix 只接收整数索引。保留它的按压、键盘和读屏交互，关闭内置指示器的弹簧。
          _glass(
            MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: MiuixGlassNavigationBar(
                alpha: PageTabs.surfaceAlpha,
                height: 56,
                items: widget.items,
                selectedIndex: widget.selectedIndex,
                onSelect: widget.onSelect,
                selectedColor: scheme.primary,
                unselectedColor: scheme.onSurface,
                indicatorColor: Colors.transparent,
                indicatorPressedColor: Colors.transparent,
              ),
            ),
          ),
          Positioned(
            top: _inset,
            bottom: _inset,
            left: _padding - _extra,
            width: slot + 2 * _extra,
            child: IgnorePointer(
              child: ListenableBuilder(
                listenable: widget.controller,
                child: DecoratedBox(
                  key: const ValueKey('page-indicator'),
                  decoration: ShapeDecoration(
                    color: scheme.primary.withValues(alpha: .12),
                    shape: const StadiumBorder(),
                  ),
                ),
                builder: (_, child) {
                  final page = widget.controller.hasClients ? widget.controller.page : null;
                  return Transform.translate(
                    offset: Offset(slot * (page ?? widget.selectedIndex.toDouble()), 0),
                    child: child,
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BackdropGroup(
      child: Row(
        children: [
          Expanded(child: LayoutBuilder(builder: _buildTabs)),
          if (widget.trailingAction != null) ...[
            const SizedBox(width: MiuixGlassNavigationBarDefaults.actionSpacing),
            _glass(widget.trailingAction!),
          ],
        ],
      ),
    );
  }
}
