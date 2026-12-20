import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/main.dart';

void main() {
  testWidgets('应用启动后显示标题与当前页签', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MipbApp());
    await tester.pump();

    expect(find.text('小米充电宝详情工具'), findsOneWidget);
    expect(find.text('概览'), findsWidgets);
    expect(find.text('电芯'), findsWidgets);
    expect(find.text('调试台'), findsWidgets);
    expect(find.text('支持型号'), findsWidgets);
  });

  testWidgets('未连接时显示连接提示', (tester) async {
    await tester.pumpWidget(const MipbApp());
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('连接小米充电宝'), findsOneWidget);
  });
}
