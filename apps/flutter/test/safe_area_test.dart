import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/main.dart';
import 'package:mipb_infochecker/models/models.dart';
import 'package:mipb_infochecker/services/mipb_controller.dart';
import 'package:mipb_infochecker/services/record_store.dart';
import 'package:mipb_infochecker/ui/cells_tab.dart';
import 'package:mipb_infochecker/ui/console_tab.dart';
import 'package:mipb_infochecker/ui/overview_tab.dart';

Future<MipbController> _open(
  WidgetTester tester,
  Size size, {
  required FakeViewPadding insets,
  double scale = 1,
  double gesture = 0,
}) async {
  final view = tester.view;
  view.devicePixelRatio = 1;
  view.physicalSize = size;
  view.viewPadding = insets;
  view.padding = insets;
  view.systemGestureInsets = FakeViewPadding(bottom: gesture);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    view.resetDevicePixelRatio();
    view.resetPhysicalSize();
    view.resetViewPadding();
    view.resetPadding();
    view.resetViewInsets();
    view.resetSystemGestureInsets();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
  await tester.pumpWidget(const MipbApp());
  await tester.pumpAndSettle();
  return tester.widget<OverviewTab>(find.byType(OverviewTab)).controller;
}

Future<void> _load(WidgetTester tester, MipbController controller) async {
  controller.loadDemoSnapshotJson(File('test/fixtures/readall.json').readAsStringSync());
  controller.demoMode = false;
  await tester.pumpAndSettle();
}

List<PowerBankModel> _models() =>
    (jsonDecode(File('assets/data/models.json').readAsStringSync()) as List)
        .map((m) => PowerBankModel.fromJson(m))
        .toList();

Finder _tab(String label) =>
    find.descendant(of: find.byType(MiuixGlassNavigationBar), matching: find.text(label));

Future<void> _select(WidgetTester tester, String label) async {
  await tester.tap(_tab(label));
  await tester.pumpAndSettle();
}

Rect _panel(WidgetTester tester, int index) => tester.getRect(
  find.descendant(of: find.byType(Card).at(index), matching: find.byType(Material)).first,
);

void main() {
  testWidgets('刘海与手势区各留一次，标题、首卡、末卡均在可操作范围内', (tester) async {
    final controller = await _open(
      tester,
      const Size(390, 844),
      insets: const FakeViewPadding(top: 44, bottom: 16),
      gesture: 34,
    );
    final heading = tester.getRect(find.text('概览').first);
    expect(heading.top, greaterThanOrEqualTo(44));
    final first = _panel(tester, 0);
    expect(first.left, 16);
    expect(first.right, 374);
    expect(heading.left, first.left);
    expect(_panel(tester, 1).top - first.bottom, 12);
    final bar = tester.getRect(find.byType(MiuixGlassNavigationBar));
    expect(bar.bottom, 844 - 34 - 8);
    final viewport = tester.getRect(find.byType(PageView));
    final header = tester.getRect(
      find.byWidget(tester.widget<Scaffold>(find.byType(Scaffold)).appBar!),
    );
    expect(viewport.top, 0);
    expect(viewport.bottom, 844);
    expect(first.top - header.bottom, closeTo(12, .1));
    final guide = tester
        .state<ScrollableState>(
          find.descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(_panel(tester, 1).bottom, greaterThan(bar.top));
    guide.jumpTo(guide.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(bar.top - _panel(tester, 1).bottom, closeTo(24, .1));
    await _load(tester, controller);
    final list = find
        .descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable))
        .first;
    expect(tester.state<ScrollableState>(list).position.pixels, 0);
    expect(find.text('已连接'), findsOneWidget);
    expect(tester.getRect(find.text('概览').first), heading);
    final note = find.textContaining('设备未报告历史异常');
    await tester.scrollUntilVisible(note, 200, scrollable: list);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(note).dy, lessThan(bar.top));
  });

  testWidgets('整块顶栏采样滚动内容，滑到标题背后的操作不能被误触', (tester) async {
    final controller = await _open(
      tester,
      const Size(390, 844),
      insets: const FakeViewPadding(top: 44, bottom: 24),
    );
    await _load(tester, controller);
    final heading = find.text('概览').first;
    final headingRect = tester.getRect(heading);
    final action = find.text('保存本次记录');
    expect(action.hitTestable(), findsOneWidget);
    final scroll = Scrollable.of(tester.element(action)).position;
    scroll.jumpTo(tester.getCenter(action).dy - headingRect.center.dy);
    await tester.pumpAndSettle();
    expect(tester.getCenter(action).dy, closeTo(headingRect.center.dy, .1));
    expect(tester.getCenter(heading), const Offset(195, 72));
    expect(tester.getRect(heading).height, lessThan(headingRect.height));
    expect(action.hitTestable(), findsNothing);
    expect(find.byTooltip('更多').hitTestable(), findsOneWidget);
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.getRect(heading), headingRect);
    expect(action.hitTestable(), findsOneWidget);
  });

  testWidgets('上滑等距移动首卡，紧凑标题和列表位置按页签分别恢复', (tester) async {
    final controller = await _open(
      tester,
      const Size(390, 844),
      insets: const FakeViewPadding(top: 44, bottom: 24),
    );
    await _load(tester, controller);
    final scroll = Scrollable.of(tester.element(find.text('保存本次记录'))).position;
    double glassBottom() => tester.getBottomLeft(find.byType(BackdropFilter).first).dy;
    final initialTop = _panel(tester, 0).top;
    final buttons = tester.getRect(find.byTooltip('更多'));
    final expanded = glassBottom();
    scroll.jumpTo(24);
    await tester.pumpAndSettle();
    expect(_panel(tester, 0).top, closeTo(initialTop - 24, .1));
    expect(tester.getCenter(find.text('概览').first), const Offset(195, 72));
    expect(tester.getRect(find.byTooltip('更多')), buttons);
    expect(glassBottom(), inExclusiveRange(104, expanded));
    scroll.jumpTo(120);
    await tester.pumpAndSettle();
    expect(glassBottom(), 104);
    expect(tester.getRect(find.byTooltip('更多')), buttons);
    expect(_panel(tester, 0).top, closeTo(initialTop - 120, .1));
    expect(find.text('已连接'), findsNothing);
    await _select(tester, '调试');
    expect(glassBottom(), expanded);
    await _select(tester, '概览');
    expect(glassBottom(), 104);
    expect(_panel(tester, 0).top, closeTo(initialTop - 120, .1));
  });

  testWidgets('窄屏双倍字号收起标题时，状态、刷新和菜单不挤占正文', (tester) async {
    final controller = await _open(
      tester,
      const Size(320, 690),
      scale: 2,
      insets: const FakeViewPadding(top: 36, bottom: 48),
    );
    await _load(tester, controller);
    await _select(tester, '调试');
    final list = find.descendant(of: find.byType(ConsoleTab), matching: find.byType(Scrollable));
    final scroll = tester.state<ScrollableState>(list.first).position;
    final heading = find.text('调试台');
    final refresh = find.byTooltip('刷新全部信息');
    final initialRefresh = tester.getRect(refresh);
    for (final offset in [18.0, 41.0, 72.0, 110.0, 0.0]) {
      scroll.jumpTo(offset);
      await tester.pumpAndSettle();
      expect(tester.getRect(refresh), initialRefresh);
      expect(tester.getRect(heading).top, greaterThanOrEqualTo(36));
      expect(tester.getRect(heading).right, lessThan(tester.getRect(refresh).left));
      expect(refresh.hitTestable(), findsOneWidget);
      expect(find.byTooltip('更多').hitTestable(), findsOneWidget);
      if (offset == 110) {
        expect(tester.getBottomLeft(find.byType(BackdropFilter).first).dy, 96);
        expect(find.byTooltip('已连接'), findsOneWidget);
      }
    }
    expect(find.text('已连接'), findsOneWidget);
  });

  testWidgets('切到电芯页时型号随标题淡入，状态行保持原位', (tester) async {
    final controller = await _open(
      tester,
      const Size(390, 844),
      insets: const FakeViewPadding(top: 44, bottom: 24),
    );
    await _load(tester, controller);
    final state = find.text('已连接');
    final before = tester.getTopLeft(state);
    await tester.tap(
      find.descendant(of: find.byType(MiuixGlassNavigationBar), matching: find.text('电芯')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 55));
    final model = find.text('已连接 · WPB0525S');
    expect(state, findsNothing);
    expect(tester.getTopLeft(model), before);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(model), before);
  });

  for (final (title, scale) in [('电池组信息', 1.0), ('读取记录', 1.0), ('编码详情', 1.0), ('编码详情', 2.0)]) {
    testWidgets('字号 $scale 的列表到底后展开和收起$title，卡片上沿与滚动位置逐帧不变', (tester) async {
      final controller = await _open(
        tester,
        scale == 1 ? const Size(384, 845) : const Size(320, 690),
        scale: scale,
        insets: const FakeViewPadding(top: 42, bottom: 24),
      );
      await _load(tester, controller);
      if (title == '编码详情') await _select(tester, '电芯');
      final view = title == '编码详情' ? find.byType(CellsTab) : find.byType(OverviewTab);
      final list = find.descendant(of: view, matching: find.byType(Scrollable)).first;
      final scroll = tester.state<ScrollableState>(list).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      final label = find.text(title);
      final card = find.ancestor(of: label, matching: find.byType(Card)).first;
      final top = tester.getTopLeft(card).dy;
      final titleTop = tester.getTopLeft(label).dy;
      final offset = scroll.pixels;
      expect(offset, greaterThan(0));
      expect(scroll.extentAfter, closeTo(0, .1));
      for (final opening in [true, false]) {
        await tester.tap(label);
        await tester.pump();
        for (var frame = 0; frame < 20; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(scroll.pixels, closeTo(offset, .1), reason: 'opening=$opening frame=$frame');
          expect(tester.getTopLeft(card).dy, closeTo(top, .1));
          expect(tester.getTopLeft(label).dy, closeTo(titleTop, .1));
        }
        await tester.pumpAndSettle();
        expect(scroll.pixels, closeTo(offset, .1));
        expect(scroll.extentAfter > .1, opening);
      }
    });
  }

  testWidgets('展开后滚到新的底端，收起时只退到缩短后的列表边界', (tester) async {
    final controller = await _open(
      tester,
      const Size(384, 845),
      insets: const FakeViewPadding(top: 42, bottom: 24),
    );
    await _load(tester, controller);
    await _select(tester, '电芯');
    final title = find.text('编码详情');
    final scroll = Scrollable.of(tester.element(title)).position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    final end = scroll.pixels;
    await tester.tap(title);
    await tester.pumpAndSettle();
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(scroll.pixels, greaterThan(end));
    await tester.tap(title);
    await tester.pump();
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(scroll.pixels, closeTo(scroll.maxScrollExtent, .1), reason: 'frame=$frame');
    }
    await tester.pumpAndSettle();
    expect(scroll.pixels, closeTo(end, .1));
  });

  testWidgets('切换页签后保留展开的电池组和对应滚动位置', (tester) async {
    final controller = await _open(
      tester,
      const Size(384, 845),
      insets: const FakeViewPadding(top: 42, bottom: 24),
    );
    await _load(tester, controller);
    final list = find.descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable));
    final scroll = tester.state<ScrollableState>(list.first).position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.text('电池组信息'));
    await tester.pumpAndSettle();
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(find.text('故障数值')).dy;
    await _select(tester, '电芯');
    await _select(tester, '概览');
    expect(find.text('故障数值'), findsOneWidget);
    expect(tester.getTopLeft(find.text('故障数值')).dy, closeTo(y, .1));
  });

  for (final (expanded, target) in [(false, '电芯'), (true, '电芯'), (false, '调试')]) {
    final state = expanded ? '展开' : '收起';
    testWidgets('卡片$state时从概览惯性滚动中切到$target，返回的第一帧保留原位置', (tester) async {
      final controller = await _open(
        tester,
        const Size(384, 845),
        insets: const FakeViewPadding(top: 42, bottom: 24),
      );
      await _load(tester, controller);
      final list = find
          .descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable))
          .first;
      ScrollPosition position() => tester.state<ScrollableState>(list).position;
      position().jumpTo(position().maxScrollExtent);
      await tester.pumpAndSettle();
      if (expanded) {
        await tester.tap(find.text('电池组信息'));
        await tester.pumpAndSettle();
      }
      final start = position().pixels;
      await tester.flingFrom(const Offset(172, 300), const Offset(0, 130), 680);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 64));
      expect(position().isScrollingNotifier.value, isTrue);
      final leaving = position().pixels;
      expect(leaving, inExclusiveRange(0, start));
      if (target == '调试') {
        // 读屏操作可以直接选中目标页，不会先按下底栏。
        tester.semantics.tap(find.semantics.byLabel(target));
        await tester.pumpAndSettle();
      } else {
        await _select(tester, target);
      }
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        target == '调试' ? 2 : 1,
      );
      await tester.tap(_tab('概览'));
      await tester.pump();
      final viewport = tester.getRect(find.byType(PageView));
      // 跨过中间页时，概览在切换中途才进入视口。
      var visible = false;
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(microseconds: 8333));
        if (find.byType(OverviewTab).evaluate().isNotEmpty &&
            tester.getRect(list).overlaps(viewport)) {
          visible = true;
          expect(position().pixels, closeTo(leaving, .01));
        }
      }
      expect(visible, isTrue);
      await tester.pumpAndSettle();
      expect(position().pixels, closeTo(leaving, .01));
      expect(position().isScrollingNotifier.value, isFalse);
    });
  }

  testWidgets('按下底栏就停住电芯列表，横拖切页时不再继续惯性滚动', (tester) async {
    final controller = await _open(
      tester,
      const Size(384, 845),
      insets: const FakeViewPadding(top: 42, bottom: 24),
    );
    await _load(tester, controller);
    await _select(tester, '电芯');
    final title = find.text('编码详情');
    final scroll = Scrollable.of(tester.element(title)).position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(title);
    await tester.pumpAndSettle();
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.flingFrom(const Offset(42, 300), const Offset(0, 130), 680);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(scroll.isScrollingNotifier.value, isTrue);
    final leaving = scroll.pixels;
    final drag = await tester.startGesture(tester.getCenter(_tab('电芯')));
    await tester.pump(const Duration(milliseconds: 80));
    expect(scroll.isScrollingNotifier.value, isFalse);
    expect(scroll.pixels, closeTo(leaving, .01));
    await drag.moveTo(tester.getCenter(_tab('概览')));
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      tester.widget<MiuixGlassNavigationBar>(find.byType(MiuixGlassNavigationBar)).selectedIndex,
      0,
    );
    await _select(tester, '电芯');
    expect(Scrollable.of(tester.element(title)).position.pixels, closeTo(leaving, .01));
  });

  testWidgets('回弹途中切页，返回后列表停在边界', (tester) async {
    await _open(tester, const Size(390, 700), insets: const FakeViewPadding(top: 38, bottom: 20));
    final list = find
        .descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable))
        .first;
    ScrollPosition position() => tester.state<ScrollableState>(list).position;
    final drag = await tester.startGesture(const Offset(180, 300));
    await drag.moveBy(const Offset(0, 34));
    await drag.moveBy(const Offset(0, 68));
    await drag.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(position().pixels, lessThan(0));
    await tester.tap(_tab('电芯'));
    expect(position().pixels, 0);
    await tester.pumpAndSettle();
    await _select(tester, '概览');
    expect(position().pixels, 0);
  });

  testWidgets('底栏与连接按钮之间的空隙不会误触下层卡片', (tester) async {
    final controller = await _open(
      tester,
      const Size(390, 844),
      insets: const FakeViewPadding(top: 44, bottom: 24),
    );
    await _load(tester, controller);
    final bar = tester.getRect(find.byType(MiuixGlassNavigationBar));
    final action = tester.getRect(find.byTooltip('断开'));
    final gap = Offset((bar.right + action.left) / 2, bar.center.dy);
    final field = find.text('传输与原始字段');
    await tester.scrollUntilVisible(
      field,
      200,
      scrollable: find
          .descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable))
          .first,
    );
    await tester.pumpAndSettle();
    final scroll = Scrollable.of(tester.element(field)).position;
    scroll.jumpTo(scroll.pixels + tester.getCenter(field).dy - gap.dy);
    await tester.pumpAndSettle();
    expect(tester.getCenter(field).dy, closeTo(gap.dy, .1));
    await tester.tapAt(gap);
    await tester.pumpAndSettle();
    expect(find.text('HID 产品名'), findsNothing);
    scroll.jumpTo(scroll.pixels + 120);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(find.text('HID 产品名'), findsOneWidget);
  });

  testWidgets('横屏侧面挖孔下，菜单打开的型号、归档和关于页都避开系统栏', (tester) async {
    final controller = await _open(
      tester,
      const Size(660, 360),
      insets: const FakeViewPadding(top: 24, left: 44, right: 26, bottom: 22),
      gesture: 30,
    );
    await _load(tester, controller);
    final snap = controller.snapshot!;
    controller.records.devices[snap.device.sn] = DeviceLog(
      sn: snap.device.sn,
      model: snap.device.model,
      name: snap.device.name,
      records: [ReadRecord.fromSnapshot(snap)],
    );
    controller.models = _models();
    for (final label in ['支持的型号', '我的充电宝', '关于']) {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final list = tester.getRect(find.byType(Scrollable).first);
      final header = tester.getRect(find.byType(AppBar));
      expect(list.top, 0);
      expect(list.left, greaterThanOrEqualTo(44));
      expect(list.right, lessThanOrEqualTo(660 - 26));
      expect(list.bottom, lessThanOrEqualTo(360 - 30));
      if (label == '支持的型号') {
        expect(tester.getRect(find.byType(TextField)).top, greaterThan(header.bottom));
        expect(tester.getRect(find.byType(TextField)).left, _panel(tester, 0).left);
        expect(tester.getRect(find.byType(TextField)).right, _panel(tester, 0).right);
        final scroll = Scrollable.of(tester.element(find.byType(Card).first)).position;
        final field = find.byType(TextField);
        scroll.jumpTo(tester.getCenter(field).dy - tester.getCenter(find.text(label)).dy);
        await tester.pumpAndSettle();
        expect(field.hitTestable(), findsNothing);
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(list.bottom - _panel(tester, 0).bottom, closeTo(16, .1));
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('横屏从侧栏切页后，概览的惯性滚动不会在后台继续', (tester) async {
    final controller = await _open(
      tester,
      const Size(845, 384),
      insets: const FakeViewPadding(left: 42, bottom: 24),
    );
    await _load(tester, controller);
    final list = find.descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable));
    final scroll = tester.state<ScrollableState>(list.first).position;
    await tester.flingFrom(const Offset(330, 265), const Offset(0, -120), 720);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(scroll.isScrollingNotifier.value, isTrue);
    final leaving = scroll.pixels;
    await tester.tap(find.byIcon(Icons.battery_charging_full_rounded));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 1);
    await tester.tap(find.byIcon(Icons.space_dashboard_outlined));
    await tester.pumpAndSettle();
    expect(scroll.pixels, closeTo(leaving, .01));
  });

  testWidgets('宽屏调试台切页时命令区和报文区分别保留位置', (tester) async {
    final controller = await _open(
      tester,
      const Size(1280, 420),
      insets: const FakeViewPadding(top: 24),
    );
    await _load(tester, controller);
    controller.events.value = List.generate(
      40,
      (i) => SessionEvent(type: 'frame', at: 1800000000301 + i, hex: 'frame-$i'),
    );
    await tester.tap(find.byIcon(Icons.terminal_rounded));
    await tester.pumpAndSettle();
    final commands = Scrollable.of(tester.element(find.text('握手 Hello'))).position;
    final log = Scrollable.of(tester.element(find.byTooltip('清空报文'))).position;
    expect(commands.maxScrollExtent, greaterThan(0));
    commands.jumpTo(commands.maxScrollExtent / 2);
    await tester.pumpAndSettle();
    final commandOffset = commands.pixels;
    await tester.flingFrom(const Offset(1020, 310), const Offset(0, -144), 900);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(log.isScrollingNotifier.value, isTrue);
    final leaving = log.pixels;
    await tester.tap(find.byIcon(Icons.space_dashboard_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.terminal_rounded));
    await tester.pumpAndSettle();
    expect(log.pixels, closeTo(leaving, .01));
    expect(commands.pixels, closeTo(commandOffset, .01));
  });

  testWidgets('桌面加载演示快照时，状态和读数在同一帧显示', (tester) async {
    final controller = await _open(tester, const Size(1280, 720), insets: const FakeViewPadding());
    expect(find.text('未连接'), findsOneWidget);
    controller.loadDemoSnapshotJson(File('test/fixtures/readall.json').readAsStringSync());
    await tester.pump();
    expect(find.text('WPB0525S'), findsOneWidget);
    expect(find.text('演示模式 · 未连接设备'), findsOneWidget);
    expect(find.text('未连接'), findsNothing);
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('桌面缩小窗口和放大字号时，顶栏只显示放得下的完整信息', (tester) async {
    final controller = await _open(tester, const Size(1280, 720), insets: const FakeViewPadding());
    await _load(tester, controller);
    final device = controller.snapshot!.device;
    final model = '已连接 · ${device.model}';
    expect(find.text('$model · SN ${device.sn}'), findsOneWidget);
    tester.view.physicalSize = const Size(1024, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.pumpAndSettle();
    expect(find.text(model), findsOneWidget);
    tester.view.physicalSize = const Size(720, 540);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpAndSettle();
    expect(find.text('已连接'), findsOneWidget);
    expect(find.text(device.model), findsOneWidget);
    expect(find.byTooltip('断开').hitTestable(), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('720dp 横屏大字号时保留刷新、断开、菜单和全部导航入口', (tester) async {
    final controller = await _open(
      tester,
      const Size(720, 320),
      scale: 2,
      insets: const FakeViewPadding(top: 24, left: 44, right: 48),
    );
    await _load(tester, controller);
    expect(tester.renderObject<RenderParagraph>(find.text('已连接')).didExceedMaxLines, isFalse);
    final viewport = find.descendant(
      of: find.byType(OverviewTab),
      matching: find.byType(Scrollable),
    );
    expect(tester.getTopLeft(viewport.first).dy, 0);
    expect(tester.getTopLeft(find.byType(NavigationRail)).dy, greaterThanOrEqualTo(24));
    for (final action in ['刷新全部信息', '断开', '更多']) {
      expect(find.byTooltip(action).hitTestable(), findsOneWidget);
    }
    expect(find.byType(MiuixSwitch).hitTestable(), findsOneWidget);
    for (final icon in [
      Icons.battery_charging_full_rounded,
      Icons.terminal_rounded,
      Icons.devices_outlined,
    ]) {
      final target = find.descendant(of: find.byType(NavigationRail), matching: find.byIcon(icon));
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 3);
  });

  testWidgets('横屏大字号型号搜索不必横滑，短屏输入时保持焦点和筛选结果', (tester) async {
    final controller = await _open(
      tester,
      const Size(720, 360),
      scale: 2,
      insets: const FakeViewPadding(top: 28, left: 41, right: 48),
    );
    controller.models = _models();
    await tester.tap(find.byIcon(Icons.devices_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(DataTable), findsNothing);
    final field = find.byType(TextField);
    await tester.tap(field);
    await tester.enterText(field, 'wpb');
    tester.view.viewInsets = const FakeViewPadding(bottom: 192);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsNothing);
    expect(tester.getBottomRight(field).dy, lessThanOrEqualTo(360 - 192));
    expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    tester.testTextInput.enterText('wpb0525s');
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 3);
    expect(find.text('WPB0525S'), findsOneWidget);
    expect(find.textContaining('C1 口'), findsOneWidget);
    expect(find.text('WPB1025S'), findsNothing);
  });

  testWidgets('手机调试输入框避开键盘，收起键盘后底栏回到手势区域上方', (tester) async {
    const insets = FakeViewPadding(top: 36, bottom: 24);
    final controller = await _open(tester, const Size(390, 844), insets: insets);
    await _load(tester, controller);
    await _select(tester, '调试');
    await tester.tap(find.text('自定义命令'));
    await tester.pumpAndSettle();
    final field = find.byType(TextField).at(1);
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.enterText(field, '01FF');
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    tester.view.padding = const FakeViewPadding(top: 36);
    await tester.pumpAndSettle();
    expect(find.byType(MiuixGlassNavigationBar), findsNothing);
    expect(tester.getBottomRight(field).dy, lessThanOrEqualTo(844 - 320));
    tester.view.viewInsets = const FakeViewPadding();
    tester.view.padding = insets;
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(find.byType(MiuixGlassNavigationBar)).dy,
      lessThanOrEqualTo(844 - 24),
    );
    expect(tester.widget<TextField>(field).controller!.text, '01FF');
  });

  testWidgets('320dp 双倍字号仍可读分电芯数值、设备和带错误提示的报文', (tester) async {
    final controller = await _open(
      tester,
      const Size(320, 690),
      scale: 2,
      insets: const FakeViewPadding(top: 30, bottom: 48),
    );
    controller.candidates = [
      {'productName': 'XiaomiPowerBank', 'path': '/dev/bus/usb/002/005', 'permission': true},
    ];
    tester.element(find.byType(OverviewTab)).markNeedsBuild();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('XiaomiPowerBank'),
      180,
      scrollable: find
          .descendant(of: find.byType(OverviewTab), matching: find.byType(Scrollable))
          .first,
    );
    await _load(tester, controller);
    await _select(tester, '电芯');
    expect(find.text('4.444 V'), findsOneWidget);
    expect(find.text('0.000 A'), findsOneWidget);
    final cells = find.byType(CellsTab);
    final scroll = tester
        .state<ScrollableState>(find.descendant(of: cells, matching: find.byType(Scrollable)).first)
        .position;
    expect(scroll.maxScrollExtent, greaterThan(0));
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    final last = find.descendant(of: cells, matching: find.byType(Card)).last;
    final panel = find.descendant(of: last, matching: find.byType(Material)).first;
    final bar = tester.getRect(find.byType(MiuixGlassNavigationBar));
    expect(bar.bottom, 690 - 48 - 8);
    expect(bar.top - tester.getBottomRight(panel).dy, closeTo(24, .1));
    controller.events.value = [
      const SessionEvent(type: 'frame', at: 1800000000301, cmd: '0x08', crcOk: false, hex: 'A5 08'),
    ];
    await _select(tester, '调试');
    final error = find.text('CRC 错误');
    await tester.scrollUntilVisible(
      error,
      180,
      scrollable: find
          .descendant(of: find.byType(ConsoleTab), matching: find.byType(Scrollable))
          .first,
    );
    expect(error, findsOneWidget);
    expect(find.text('0x08'), findsOneWidget);
  });

  testWidgets('报文独立刷新，只按需显示最近 120 条，滚动后仍能清空', (tester) async {
    final controller = await _open(
      tester,
      const Size(390, 844),
      insets: const FakeViewPadding(top: 44, bottom: 24),
    );
    await _load(tester, controller);
    await _select(tester, '调试');
    var shellChanges = 0;
    controller.addListener(() => shellChanges++);
    controller.events.value = List.generate(
      125,
      (i) => SessionEvent(type: 'frame', at: 1800000000301 + i, hex: 'frame-$i'),
    );
    await tester.pumpAndSettle();
    final list = find
        .descendant(of: find.byType(ConsoleTab), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(find.text('frame-124'), 240, scrollable: list);
    expect(find.text('frame-5', skipOffstage: false), findsNothing);
    await tester.scrollUntilVisible(find.text('frame-5'), 440, scrollable: list);
    await tester.pumpAndSettle();
    expect(find.text('frame-4', skipOffstage: false), findsNothing);
    expect(find.text('frame-124'), findsNothing);
    tester.state<ScrollableState>(list).position.jumpTo(0);
    await tester.pumpAndSettle();
    final clear = find.byTooltip('清空报文');
    await Scrollable.ensureVisible(tester.element(clear), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(find.text('暂无报文'), findsOneWidget);
    expect(shellChanges, 0);
  });

  testWidgets('横屏双倍字号的退出确认框可读，取消操作不受底部系统栏遮挡', (tester) async {
    final controller = await _open(
      tester,
      const Size(690, 320),
      scale: 2,
      insets: const FakeViewPadding(top: 24, left: 42, right: 48, bottom: 16),
    );
    await _load(tester, controller);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    final exit = find.text('让充电宝退出数据传输模式');
    await tester.ensureVisible(exit);
    await tester.pumpAndSettle();
    await tester.tap(exit);
    await tester.pumpAndSettle();
    final dialog = tester.getRect(find.byType(AlertDialog));
    expect(dialog.left, greaterThanOrEqualTo(42));
    expect(dialog.right, lessThanOrEqualTo(690 - 48));
    expect(find.text('发送断开命令').hitTestable(), findsOneWidget);
    final cancel = find.text('取消');
    expect(tester.getBottomRight(cancel).dy, lessThan(320 - 16));
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(controller.state, LinkState.connected);
  });
}
