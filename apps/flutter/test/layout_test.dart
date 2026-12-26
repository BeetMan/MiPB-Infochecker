import 'dart:io';

import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/main.dart';
import 'package:mipb_infochecker/ui/overview_tab.dart';

Future<void> _resize(WidgetTester tester, double width) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('宽屏型号页缩到 719dp 回到概览，720dp 切回后导航一致', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MipbApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('支持型号').first);
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex, 3);

    await _resize(tester, 719);
    expect(find.byType(MiuixGlassNavigationBar), findsOneWidget);
    final bar = tester.widget<MiuixGlassNavigationBar>(find.byType(MiuixGlassNavigationBar));
    expect(bar.selectedIndex, 0);
    expect(find.text('连接小米充电宝'), findsOneWidget);

    await _resize(tester, 720);
    expect(find.byType(NavigationRail), findsOneWidget);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.selectedIndex, 0);
  });

  testWidgets('从电芯页跨越 719/720 边界后仍停在电芯', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MipbApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('电芯').first);
    await tester.pumpAndSettle();

    await _resize(tester, 719);
    final bar = tester.widget<MiuixGlassNavigationBar>(find.byType(MiuixGlassNavigationBar));
    expect(bar.selectedIndex, 1);

    await _resize(tester, 720);
    final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
    expect(rail.selectedIndex, 1);
  });

  testWidgets('手机底栏与横向滑动保持同步，连接按钮独立可用', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MipbApp());
    await tester.pumpAndSettle();

    final bar = find.byType(MiuixGlassNavigationBar);
    int selectedIndex() => tester.widget<MiuixGlassNavigationBar>(bar).selectedIndex;
    expect(selectedIndex(), 0);
    await tester.tap(find.descendant(of: bar, matching: find.text('调试')));
    await tester.pumpAndSettle();
    expect(selectedIndex(), 2);
    expect(find.text('收发报文（0）'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(selectedIndex(), 1);
    expect(find.byTooltip('连接').hitTestable(), findsOneWidget);
  });

  testWidgets('切换页签和宽窄布局后，调试台保留未发送的命令、载荷与原始帧', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MipbApp());
    await tester.pumpAndSettle();
    tester
        .widget<OverviewTab>(find.byType(OverviewTab))
        .controller
        .loadDemoSnapshotJson(File('test/fixtures/readall.json').readAsStringSync());
    await tester.pumpAndSettle();

    Future<void> select(String title) async {
      await tester.tap(
        find.descendant(of: find.byType(MiuixGlassNavigationBar), matching: find.text(title)),
      );
      await tester.pumpAndSettle();
    }

    await select('调试');
    await tester.tap(find.text('自定义命令'));
    await tester.pumpAndSettle();
    final inputs = find.byType(TextField);
    const draft = ['0x02', '01FF', 'A5 0A 01 01 24'];
    for (final (index, text) in draft.indexed) {
      await tester.enterText(inputs.at(index), text);
    }
    void expectDraft() {
      expect(tester.widgetList<TextField>(inputs).map((field) => field.controller!.text), draft);
    }

    await select('概览');
    expect(find.text('剩余电量'), findsOneWidget);
    await select('调试');
    expectDraft();
    await _resize(tester, 1200);
    expectDraft();
    await _resize(tester, 390);
    expectDraft();
  });
}
