import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/models/models.dart';
import 'package:mipb_infochecker/services/snapshot_json.dart';
import 'package:mipb_infochecker/ui/layout_sync.dart';

void main() {
  late Map<String, dynamic> fixture;

  setUpAll(() {
    fixture = jsonDecode(File('test/fixtures/readall.json').readAsStringSync()) as Map<String, dynamic>;
  });

  test('FFI 外层与裸快照都能解析，导出后再载入字段一致', () {
    final wrapped = Snapshot.fromJson(unwrapSnapshotJson(fixture));
    final bare = Snapshot.fromJson(unwrapSnapshotJson(wrapped.json));
    final encoded = jsonDecode(jsonEncode(wrapped.json));
    final reloaded = Snapshot.fromJson(unwrapSnapshotJson(encoded));

    for (final snapshot in [wrapped, bare, reloaded]) {
      expect(snapshot.device.sn, '00000/DEMO0000000001');
      expect(snapshot.battery.batteryLevel, 100);
      expect(snapshot.cells.cells, isNotEmpty);
      expect(snapshot.cells.cells.first.voltage, 4444);
      expect(snapshot.history, isNull);
    }
  });

  test('宽屏型号页缩到 720dp 以下回到概览，其他页保持选择', () {
    expect(syncedPageIndex(index: 3, wide: false), 0);
    expect(syncedPageIndex(index: 1, wide: false), 1);
    expect(syncedPageIndex(index: 2, wide: false), 2);
    expect(syncedPageIndex(index: 0, wide: true), 0);
    expect(isWideLayout(719), isFalse);
    expect(isWideLayout(720), isTrue);
  });
}
