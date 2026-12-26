import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

const _glassTail = 4.0;

LinearGradient _edgeFade(Color color, Alignment clearEdge) => LinearGradient(
  begin: clearEdge,
  end: -clearEdge,
  colors: [
    color.withValues(alpha: 0),
    color.withValues(alpha: .30),
    color.withValues(alpha: .92),
    color,
  ],
  stops: const [0, .32, .68, 1],
);

/// 列表铺满视口，两栏的实际高度由 pageInsets 加在可滚动内容的首尾。
class ScrollSurface extends StatelessWidget {
  const ScrollSurface({super.key, this.expandedTop, required this.child});

  final double? expandedTop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bars = media.padding;
    final color = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        // 列表始终从展开高度起排，收起标题不能再把内容往上推一次。
        MediaQuery(
          data: media.copyWith(padding: bars.copyWith(top: expandedTop)),
          child: child,
        ),
        if (bars.top > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: bars.top + _glassTail,
            child: const _HeaderGlass(),
          ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: bars.bottom > 0 ? bars.bottom : 8,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(gradient: _edgeFade(color, Alignment.topCenter)),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeaderGlass extends StatelessWidget {
  const _HeaderGlass();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = theme.scaffoldBackgroundColor.withValues(
      alpha: theme.brightness == Brightness.dark ? .34 : .24,
    );
    return IgnorePointer(
      child: ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 9, sigmaY: 9, tileMode: TileMode.clamp),
          child: ColoredBox(
            color: tint,
            // 从标题中线向正文渐隐，避免数字透过玻璃与标题重叠。
            child: Align(
              alignment: Alignment.bottomCenter,
              child: SizedBox(
                width: double.infinity,
                height: kToolbarHeight / 2 + _glassTail,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    backgroundBlendMode: BlendMode.dstIn,
                    gradient: _edgeFade(Colors.white, Alignment.bottomCenter),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DetailScaffold extends StatelessWidget {
  const DetailScaffold({super.key, required this.title, required this.builder});

  final String title;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: AppBar(title: Text(title), backgroundColor: Colors.transparent),
    body: SafeArea(
      top: false,
      minimum: gesturePadding(context),
      child: ScrollSurface(child: Builder(builder: builder)),
    ),
  );
}
