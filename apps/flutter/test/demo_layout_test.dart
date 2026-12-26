import 'dart:convert';
import 'dart:io';

import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/models/models.dart';
import 'package:mipb_infochecker/services/mipb_controller.dart';
import 'package:mipb_infochecker/services/record_store.dart';
import 'package:mipb_infochecker/ui/cells_tab.dart';
import 'package:mipb_infochecker/ui/console_tab.dart';
import 'package:mipb_infochecker/ui/models_tab.dart';
import 'package:mipb_infochecker/ui/theme.dart';
import 'package:mipb_infochecker/ui/overview_tab.dart';

void main() {
  testWidgets('演示快照与已有设备同 SN 时归档只读', (tester) async {
    final controller = MipbController()
      ..loadDemoSnapshotJson(File('test/fixtures/readall.json').readAsStringSync());
    final snapshot = controller.snapshot!;
    final sn = snapshot.device.sn;
    final record = ReadRecord.fromSnapshot(snapshot);
    controller.records.devices[sn] = DeviceLog(
      sn: sn,
      model: snapshot.device.model,
      name: snapshot.device.name,
      records: [record],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OverviewTab(controller: controller)),
      ),
    );
    expect(find.text('保存本次记录'), findsNothing);
    expect(find.text('这是我的充电宝'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('读取记录（1 条）'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byTooltip('清空记录'), findsNothing);
    expect(await controller.saveRecord(), isNull);
    await controller.setMine(true);
    await controller.deleteRecord(0);
    await controller.deleteMatchingRecord(sn, record);
    await controller.clearRecords();
    expect(controller.isMine, isFalse);
    expect(controller.deviceLog!.records.single, same(record));
  });

  testWidgets('800dp 窗口不必横向滚动即可读完型号表五列', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final models = jsonDecode(File('assets/data/models.json').readAsStringSync()) as List;
    final controller = MipbController()
      ..models = models.map((m) => PowerBankModel.fromJson(m)).toList();
    await tester.pumpWidget(
      MaterialApp(
        theme: mipbTheme(Brightness.light),
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox(width: 84),
              Expanded(child: ModelsTab(controller: controller)),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(DataTable), findsOneWidget);
    for (final label in ['型号', '名称', '接口', '温度范围', 'Qi2']) {
      final column = tester.getRect(find.text(label));
      expect(column.left, greaterThanOrEqualTo(84 + 32));
      expect(column.right, lessThanOrEqualTo(800 - 32));
    }
    expect(find.byType(SingleChildScrollView), findsNothing);
  });

  testWidgets('手机型号搜索支持小写、空结果和清除', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final models = jsonDecode(File('assets/data/models.json').readAsStringSync()) as List;
    final controller = MipbController()
      ..models = models.map((m) => PowerBankModel.fromJson(m)).toList();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ModelsTab(controller: controller)),
      ),
    );
    await tester.enterText(find.byType(TextField), 'wpb0525s');
    await tester.pumpAndSettle();
    expect(find.text('WPB0525S'), findsOneWidget);
    expect(find.textContaining('C1 口'), findsOneWidget);
    expect(find.text('WPB1025S'), findsNothing);
    await tester.enterText(find.byType(TextField), 'TEST-MISSING');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的型号'), findsOneWidget);
    await tester.tap(find.byTooltip('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.text('WPB1025S'), findsOneWidget);
  });

  testWidgets('320dp 深色大字号下，演示读数和电芯编码仍然可读', (tester) async {
    tester.view.physicalSize = const Size(320, 690);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final controller = MipbController()
      ..loadDemoSnapshotJson(File('test/fixtures/readall.json').readAsStringSync());
    Future<void> display(Widget tab) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: mipbTheme(Brightness.dark),
          home: Scaffold(body: tab),
        ),
      );
      await tester.pumpAndSettle();
    }

    await display(OverviewTab(controller: controller));
    expect(find.text(controller.snapshot!.device.sn), findsOneWidget);
    expect(find.text('保存本次记录'), findsNothing);
    await display(CellsTab(controller: controller));
    expect(find.text(controller.snapshot!.cellIds.first.batteryId), findsOneWidget);
    expect(find.text('电压'), findsOneWidget);
    expect(find.text('电流'), findsOneWidget);
  });

  testWidgets('手机概览开关控制实时刷新，演示快照不显示开关', (tester) async {
    tester.view.physicalSize = const Size(390, 890);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final raw = File('test/fixtures/readall.json').readAsStringSync();
    final controller = MipbController()
      ..loadDemoSnapshotJson(raw)
      ..demoMode = false;
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: mipbTheme(Brightness.light),
        home: Scaffold(
          body: MiuixSystemTheme(
            child: ListenableBuilder(
              listenable: controller,
              builder: (_, _) => OverviewTab(controller: controller),
            ),
          ),
        ),
      ),
    );
    final toggle = find.byType(MiuixSwitch);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(controller.autoRefresh, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(controller.autoRefresh, isFalse);
    controller.loadDemoSnapshotJson(raw);
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
  });

  testWidgets('演示模式展开调试表单后，预设命令和全部发送按钮均禁用', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = MipbController()
      ..loadDemoSnapshotJson(File('test/fixtures/readall.json').readAsStringSync());
    await tester.pumpWidget(
      MaterialApp(
        theme: mipbTheme(Brightness.light),
        home: Scaffold(
          body: ConsoleTab(controller: controller, draft: ConsoleDraft()),
        ),
      ),
    );
    await tester.tap(find.text('自定义命令'));
    await tester.pumpAndSettle();
    for (final label in ['握手 Hello', '断开数据传输模式', '发送并等待响应', '仅发送', '预览帧', '发送原始帧']) {
      final button = find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      );
      expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
    }
  });
}
