import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/models/models.dart';
import 'package:mipb_infochecker/services/mipb_controller.dart';
import 'package:mipb_infochecker/services/record_store.dart';
import 'package:mipb_infochecker/ui/models_tab.dart';
import 'package:mipb_infochecker/ui/overview_tab.dart';

void main() {
  testWidgets('演示快照与已有设备同 SN 时归档只读', (tester) async {
    final controller = MipbController()
      ..loadDemoSnapshotJson(
        File('test/fixtures/readall.json').readAsStringSync(),
      );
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

  testWidgets('800dp 窗口的型号表能横向滚到 QI2 列', (tester) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final models =
        jsonDecode(File('assets/data/models.json').readAsStringSync()) as List;
    final controller = MipbController()
      ..models = models.map((m) => PowerBankModel.fromJson(m)).toList();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              const SizedBox(width: 80),
              Expanded(child: ModelsTab(controller: controller)),
            ],
          ),
        ),
      ),
    );
    final header = find.text('QI2');
    expect(tester.getTopRight(header).dx, greaterThan(800));
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopRight(header).dx, lessThan(800));
    expect(tester.getTopLeft(header).dx, greaterThan(80));
  });
}
