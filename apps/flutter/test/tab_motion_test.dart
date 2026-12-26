import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderBackdropFilter;
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/main.dart' as app;
import 'package:mipb_infochecker/models/models.dart';
import 'package:mipb_infochecker/ui/overview_tab.dart';
import 'package:mipb_infochecker/ui/page_tabs.dart';

final _bar = find.byType(MiuixGlassNavigationBar);
final _view = find.byType(PageView);
final _pill = find.byKey(const ValueKey('page-indicator'));
Finder _tab(String label) => find.descendant(of: _bar, matching: find.text(label));
Finder _heading(String label) =>
    find.descendant(of: find.byType(FittedBox), matching: find.text(label));

Future<PageController> _open(WidgetTester tester, {double width = 390}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(const app.MipbApp());
  await tester.pumpAndSettle();
  return tester.widget<PageView>(_view).controller!;
}

// 用实际绘制位置比对进度，选中索引正确时胶囊仍可能停在上一页。
void _expectFrame(WidgetTester tester, int selected) {
  final page = tester.widget<PageView>(_view).controller!.page!;
  final start = tester.getCenter(_tab('概览')).dx;
  final slot = tester.getCenter(_tab('电芯')).dx - start;
  expect(tester.getCenter(_pill).dx, closeTo(start + page * slot, .1));
  expect(tester.widget<MiuixGlassNavigationBar>(_bar).selectedIndex, selected);
  expect(_heading(['概览', '电芯', '调试台'][selected]), findsOneWidget);
}

void main() {
  testWidgets('Android 纵拖起步、停顿和反向时逐帧跟手，抬手或取消后立即响应切页', (tester) async {
    final binding = tester.binding;
    final enabled = binding.resamplingEnabled;
    final offset = binding.samplingOffset;
    addTearDown(() {
      binding.resamplingEnabled = enabled;
      binding.samplingOffset = offset;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 690);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    app.main();
    await tester.pump();
    await tester.pumpAndSettle();
    final list = tester
        .state<ScrollableState>(find.descendant(of: _view, matching: find.byType(Scrollable)).last)
        .position;
    final center = tester.getCenter(_view);
    expect(binding.resamplingEnabled, isTrue);
    final immediate = binding.samplingOffset;
    Duration now() => Duration(microseconds: binding.clock.now().microsecondsSinceEpoch);

    for (final hz in [120, 60]) {
      final frame = Duration(microseconds: (1000000 / hz).round());
      list.jumpTo(32);
      await tester.pumpAndSettle();
      final drag = await tester.createGesture();
      await drag.down(center, timeStamp: now());
      await tester.pump(frame);
      // 与横向 PageView 竞争的纵向手势先越过识别阈值。
      await drag.moveBy(const Offset(0, -28), timeStamp: now());
      await tester.pump(frame);
      expect(list.pixels, closeTo(32, .01));
      expect(binding.samplingOffset, immediate);

      Future<void> move(double dy) async {
        final before = list.pixels;
        final starting = binding.samplingOffset == immediate;
        await drag.moveBy(Offset(0, dy), timeStamp: now());
        if (starting) {
          expect(list.pixels, closeTo(before - dy, .01));
          expect(binding.hasScheduledFrame, isTrue);
        }
        await tester.pump(frame);
        expect(list.pixels, closeTo(before - dy, .01), reason: '$hz Hz, dy=$dy');
        expect(binding.samplingOffset.isNegative, isTrue);
      }

      for (final dy in [-.25, -.25, .25, .25, -48.0, 12.0]) {
        await move(dy);
      }
      await tester.pump(const Duration(milliseconds: 80));
      await drag.moveBy(const Offset(.5, 0), timeStamp: now());
      await tester.pump(frame);
      await move(.25);
      if (hz == 120) {
        await drag.up(timeStamp: now());
      } else {
        await drag.cancel(timeStamp: now());
      }
      await tester.pumpAndSettle();
      expect(binding.samplingOffset, immediate);
    }
    final horizontal = await tester.startGesture(center);
    await horizontal.moveBy(const Offset(-40, 0));
    expect(binding.samplingOffset, immediate);
    await horizontal.cancel();
    await tester.pumpAndSettle();
    await tester.tap(_tab('电芯'));
    await tester.pump();
    _expectFrame(tester, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('型号页慢拖每一步都移动，原路返回时列表没有偏移', (tester) async {
    await _open(tester);
    final controller = tester.widget<OverviewTab>(find.byType(OverviewTab)).controller;
    final models = jsonDecode(File('assets/data/models.json').readAsStringSync()) as List;
    controller.models = models.map((m) => PowerBankModel.fromJson(m)).toList();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('支持的型号'));
    await tester.pumpAndSettle();

    final list = Scrollable.of(tester.element(find.byType(Card).first)).position;
    list.jumpTo(100);
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(ListView));
    final drag = await tester.startGesture(center);
    // 600 dpi 下每次移动 3 个物理像素。
    for (final step in [1, 2, 3, 4, 5, 6, 8, 12, 4, 0]) {
      final distance = step * .8;
      await drag.moveTo(center - Offset(0, distance));
      await tester.pump(const Duration(milliseconds: 20));
      expect(list.pixels, closeTo(100 + distance, .01));
    }
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Android 列表下拉仍可越过顶部，松手后回到原位', (tester) async {
    await _open(tester);
    final list = tester
        .state<ScrollableState>(find.descendant(of: _view, matching: find.byType(Scrollable)).last)
        .position;
    final drag = await tester.startGesture(tester.getCenter(_view));
    await drag.moveBy(const Offset(0, 32));
    await drag.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(list.pixels, lessThan(0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(list.pixels, closeTo(0, .01));
  });

  testWidgets('底栏只在胶囊与连接按钮内共享模糊，不再捕获整个页面', (tester) async {
    await _open(tester);
    expect(find.byType(MiuixLayerBackdropCapture), findsNothing);
    final filters = find.descendant(
      of: find.byType(PageTabs),
      matching: find.byType(BackdropFilter),
    );
    expect(filters, findsNWidgets(2));
    final tabs = tester.renderObject<RenderBackdropFilter>(filters.first);
    final action = tester.renderObject<RenderBackdropFilter>(filters.last);
    expect(tabs.backdropKey, isNotNull);
    expect(action.backdropKey, same(tabs.backdropKey));
    expect(tester.getRect(filters.first), tester.getRect(_bar));
    expect(tester.getSize(filters.last), const Size.square(56));
    expect(tester.getRect(filters.first).overlaps(tester.getRect(filters.last)), isFalse);
  });

  testWidgets('跨页点按时旧标题先淡出，新标题清晰前移除旧字形', (tester) async {
    await _open(tester);
    double opacity(String label) {
      final transition = find.ancestor(of: _heading(label), matching: find.byType(FadeTransition));
      return tester.widget<FadeTransition>(transition.first).opacity.value;
    }

    await tester.tap(_tab('调试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(_heading('电芯'), findsNothing);
    expect(opacity('概览'), inExclusiveRange(0, 1));
    expect(opacity('调试台'), lessThan(opacity('概览')));
    await tester.pump(const Duration(milliseconds: 35));
    expect(_heading('概览'), findsNothing);
    expect(opacity('调试台'), inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 125));
    expect(opacity('调试台'), 1);
    _expectFrame(tester, 2);
  });

  testWidgets('跨页点按时指示器逐帧跟随页面，中间页不闪选，落点无回弹', (tester) async {
    final controller = await _open(tester);
    await tester.tap(_tab('调试'));
    await tester.pump();
    _expectFrame(tester, 2);
    await tester.pump(const Duration(milliseconds: 32));
    expect(controller.page, inExclusiveRange(.5, 1.5));
    _expectFrame(tester, 2);
    await tester.pump(const Duration(milliseconds: 48));
    expect(controller.page, inExclusiveRange(1.5, 2));
    _expectFrame(tester, 2);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.page, 2);
    _expectFrame(tester, 2);
    await tester.pump(const Duration(milliseconds: 140));
    _expectFrame(tester, 2);
  });

  testWidgets('手指不松开也能越过半页选中，反向拖回时标题和底栏一起恢复', (tester) async {
    final controller = await _open(tester);
    final drag = await tester.startGesture(tester.getCenter(_view));
    await drag.moveBy(const Offset(-28, 0));
    await drag.moveBy(const Offset(-120, 0));
    await tester.pump();
    expect(controller.page, inExclusiveRange(0, .5));
    _expectFrame(tester, 0);
    await drag.moveBy(const Offset(-110, 0));
    await tester.pump();
    expect(controller.page, inExclusiveRange(.5, 1));
    _expectFrame(tester, 1);
    await drag.moveBy(const Offset(140, 0));
    await tester.pump();
    _expectFrame(tester, 0);
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    _expectFrame(tester, 0);
    await tester.pump(const Duration(milliseconds: 220));
    expect(controller.page, 0);
    _expectFrame(tester, 0);
  });

  testWidgets('连续改点目标和手势接管时，未完成的动画不会覆盖当前页', (tester) async {
    final controller = await _open(tester);
    await tester.tap(_tab('调试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    _expectFrame(tester, 2);
    await tester.tap(_tab('概览'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    _expectFrame(tester, 0);
    expect(controller.page, inExclusiveRange(.5, 1.5));
    final drag = await tester.startGesture(tester.getCenter(_view));
    await tester.pump();
    _expectFrame(tester, 1);
    await drag.moveBy(const Offset(-28, 0));
    await drag.moveBy(const Offset(-260, 0));
    await tester.pump();
    _expectFrame(tester, 2);
    await drag.up();
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    _expectFrame(tester, 2);
  });

  testWidgets('窄屏直接拖动底栏时页面跟手，松开后吸附到最近一页', (tester) async {
    final controller = await _open(tester, width: 320);
    final start = tester.getCenter(_tab('概览'));
    final slot = tester.getCenter(_tab('电芯')).dx - start.dx;
    final drag = await tester.startGesture(start);
    await drag.moveTo(start + Offset(slot * .7, 0));
    await tester.pump();
    expect(controller.page, closeTo(.7, .01));
    _expectFrame(tester, 1);
    await drag.moveTo(start + Offset(slot * 1.8, 0));
    await tester.pump();
    expect(controller.page, closeTo(1.8, .01));
    _expectFrame(tester, 2);
    await drag.up();
    await tester.pumpAndSettle();
    expect(controller.page, 2);
    _expectFrame(tester, 2);
    expect(find.byTooltip('连接').hitTestable(), findsOneWidget);
  });

  testWidgets('系统关闭动画时一次刷新即可完成切页', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final controller = await _open(tester);
    await tester.tap(_tab('调试'));
    await tester.pump();
    expect(controller.page, 2);
    expect(_heading('概览'), findsNothing);
    _expectFrame(tester, 2);
  });
}
