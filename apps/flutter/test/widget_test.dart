import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/main.dart';
import 'package:mipb_infochecker/ui/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  testWidgets('应用启动后显示标题与当前页签', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MipbApp());
    await tester.pump();

    expect(find.text('MiPB InfoChecker'), findsOneWidget);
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

  testWidgets('全平台界面使用 MiSans，报文等宽样式保留等宽字体', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MipbApp());
    await tester.pump();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    for (final theme in [app.theme, app.darkTheme]) {
      expect(theme?.textTheme.bodyMedium?.fontFamily, 'MiSans');
      expect(theme?.textTheme.titleMedium?.fontFamily, 'MiSans');
      expect(theme?.textTheme.labelLarge?.fontFamily, 'MiSans');
    }

    final context = tester.element(find.byType(Scaffold).first);
    final mono = monoStyle(context);
    expect(mono.fontFamily, 'Menlo');
    expect(mono.fontFamilyFallback, contains('MiSans'));
  });

  testWidgets('从手机菜单查看应用版本、反馈与许可入口', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PackageInfo.setMockInitialValues(
      appName: 'MiPB InfoChecker',
      packageName: 'net.mieco.mipb_infochecker',
      version: '1.2.3',
      buildNumber: '42',
      buildSignature: '',
    );
    await tester.pumpWidget(const MipbApp());
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关于'));
    await tester.pumpAndSettle();
    expect(find.text('v1.2.3  ·  构建 42'), findsOneWidget);
    expect(find.text('协议核心'), findsOneWidget);
    expect(find.text('反馈问题'), findsOneWidget);
    expect(find.text('字体与开源许可'), findsOneWidget);
  });
}
