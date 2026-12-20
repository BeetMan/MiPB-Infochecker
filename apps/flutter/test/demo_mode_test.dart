import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/services/mipb_controller.dart';

void main() {
  test('演示模式接受 FFI 外层与裸快照，并禁用设备命令', () async {
    final raw = File('test/fixtures/readall.json').readAsStringSync();
    final controller = MipbController();
    controller.loadDemoSnapshotJson(raw);

    expect(controller.demoMode, isTrue);
    expect(controller.snapshot?.device.sn, '00000/DEMO0000000001');
    expect(controller.snapshot?.battery.batteryLevel, 100);
    expect(controller.deviceLabel, contains('演示数据'));

    final bare = jsonEncode(controller.snapshot!.json);
    final again = MipbController()..loadDemoSnapshotJson(bare);
    expect(again.snapshot?.device.sn, controller.snapshot?.device.sn);
    expect(again.snapshot?.cells.cells.first.voltage, 4444);

    controller.setAutoRefresh(true);
    expect(controller.autoRefresh, isFalse);
    expect(await controller.exitDataMode(), isFalse);
    final blocked = await controller.sendRaw('A5 01 00 9D');
    expect(blocked['ok'], isFalse);
    expect(controller.snapshotJson(), contains('00000/DEMO0000000001'));
  });
}
