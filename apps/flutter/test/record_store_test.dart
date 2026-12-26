import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/models/models.dart';
import 'package:mipb_infochecker/services/mipb_controller.dart';
import 'package:mipb_infochecker/services/record_store.dart';
import 'package:mipb_infochecker/ui/overview_tab.dart';
import 'package:mipb_infochecker/ui/records_tab.dart';

void main() {
  group('RecordStore 持久化', () {
    test('首次使用后可以保存并重新加载 v1 归档', () async {
      final dir = await _tempDir();
      final store = RecordStore(directory: dir);

      await store.load();
      expect(store.archiveStatus, RecordArchiveStatus.firstUse);
      expect(store.archiveAvailable, isTrue);
      expect(store.devices, isEmpty);

      final change = await store.addRecord(
        _snapshot(
          sn: 'SN-A',
          health: 91,
          capturedAt: '2025-12-01T02:03:04.000Z',
        ),
      );
      expect(change, isNotNull);
      expect(change!.previous, isNull);
      expect(change.record.at, '2025-12-01T02:03:04.000Z');

      final file = File('${dir.path}/records.json');
      expect(await file.exists(), isTrue);
      expect(await File('${file.path}.tmp').exists(), isFalse);
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      expect(decoded['version'], 1);
      expect(decoded['devices'], hasLength(1));

      final reloaded = RecordStore(directory: dir);
      await reloaded.load();
      expect(reloaded.archiveStatus, RecordArchiveStatus.ready);
      final log = reloaded.of('SN-A');
      expect(log, isNotNull);
      expect(log!.records, hasLength(1));
      expect(log.records.single.health, 91);
      expect(log.records.single.at, '2025-12-01T02:03:04.000Z');
      expect(
        log.records.single.time,
        DateTime.utc(2025, 12, 1, 2, 3, 4).toLocal(),
      );
    });

    test('损坏 JSON 标记为解析失败，保存失败且原文件不被覆盖', () async {
      final dir = await _tempDir();
      final file = File('${dir.path}/records.json');
      const broken = '{ not valid json';
      await file.writeAsString(broken);

      final store = RecordStore(directory: dir);
      await store.load();
      expect(store.archiveStatus, RecordArchiveStatus.parseFailed);
      expect(store.archiveAvailable, isFalse);
      expect(store.devices, isEmpty);

      await expectLater(
        store.addRecord(_snapshot(sn: 'SN-A')),
        throwsA(
          isA<RecordStoreException>().having(
            (error) => error.kind,
            'kind',
            RecordStoreErrorKind.archiveUnavailable,
          ),
        ),
      );
      expect(await file.readAsString(), broken);
      expect(store.devices, isEmpty);
    });

    test('非 UTF-8 内容按解析失败处理且保留原文件', () async {
      final dir = await _tempDir();
      final file = File('${dir.path}/records.json');
      final bytes = <int>[0xff, 0xfe, 0x00, 0x01];
      await file.writeAsBytes(bytes);

      final store = RecordStore(directory: dir);
      await store.load();
      expect(store.archiveStatus, RecordArchiveStatus.parseFailed);
      expect(store.archiveAvailable, isFalse);
      expect(await file.readAsBytes(), bytes);
    });

    test('路径存在但无法按文件读取时标记为读取失败', () async {
      final dir = await _tempDir();
      await Directory('${dir.path}/records.json').create();

      final store = RecordStore(directory: dir);
      await store.load();
      expect(store.archiveStatus, RecordArchiveStatus.readFailed);
      expect(store.archiveAvailable, isFalse);
      expect(store.lastError?.kind, RecordStoreErrorKind.archiveUnavailable);
    });

    test('写入失败保留上次成功的内存与文件状态，解除故障后可重试', () async {
      final dir = await _tempDir();
      final file = File('${dir.path}/records.json');
      final store = RecordStore(directory: dir);
      await store.load();
      await store.addRecord(_snapshot(sn: 'SN-A', level: 80, health: 90));
      final before = await file.readAsString();

      final blocker = Directory('${file.path}.tmp');
      await blocker.create();
      await expectLater(
        store.addRecord(_snapshot(sn: 'SN-A', level: 81, health: 89)),
        throwsA(
          isA<RecordStoreException>().having(
            (error) => error.kind,
            'kind',
            RecordStoreErrorKind.writeFailed,
          ),
        ),
      );

      expect(store.of('SN-A')!.records, hasLength(1));
      expect(store.of('SN-A')!.records.single.level, 80);
      expect(await file.readAsString(), before);
      expect(store.lastError?.kind, RecordStoreErrorKind.writeFailed);

      await blocker.delete(recursive: true);
      await store.addRecord(_snapshot(sn: 'SN-A', level: 81, health: 89));
      expect(store.of('SN-A')!.records, hasLength(2));
      expect(store.lastError, isNull);

      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final devices = decoded['devices'] as List<dynamic>;
      final records =
          (devices.single as Map<String, dynamic>)['records'] as List<dynamic>;
      expect(records, hasLength(2));
      expect((records.last as Map<String, dynamic>)['level'], 81);
    });

    test('连续操作按发起顺序落盘，最终内存与文件一致', () async {
      final dir = await _tempDir();
      final store = RecordStore(directory: dir);
      await store.load();

      final addFirst = store.addRecord(_snapshot(sn: 'SN-A', level: 10));
      final clear = store.clearRecords('SN-A');
      final addSecond = store.addRecord(_snapshot(sn: 'SN-A', level: 20));
      await addFirst;
      await clear;
      await addSecond;

      final records = store.of('SN-A')!.records;
      expect(records, hasLength(1));
      expect(records.single.level, 20);

      final reloaded = RecordStore(directory: dir);
      await reloaded.load();
      expect(reloaded.of('SN-A')!.records, hasLength(1));
      expect(reloaded.of('SN-A')!.records.single.level, 20);
    });

    test('标记、删除、清空共用事务写入路径，失败时均不提交', () async {
      final dir = await _tempDir();
      final file = File('${dir.path}/records.json');
      final store = RecordStore(directory: dir);
      await store.load();
      final device = _snapshot(sn: 'SN-A', level: 80);
      await store.addRecord(device);
      await store.setMine(device, true);
      final before = await file.readAsString();

      final blocker = Directory('${file.path}.tmp');
      await blocker.create();
      for (final operation in <Future<void> Function()>[
        () => store.setMine(device, false),
        () => store.deleteRecord('SN-A', 0),
        () => store.clearRecords('SN-A'),
      ]) {
        await expectLater(
          operation(),
          throwsA(
            isA<RecordStoreException>().having(
              (error) => error.kind,
              'kind',
              RecordStoreErrorKind.writeFailed,
            ),
          ),
        );
      }

      expect(store.of('SN-A')!.mine, isTrue);
      expect(store.of('SN-A')!.records, hasLength(1));
      expect(await file.readAsString(), before);
      await blocker.delete(recursive: true);
    });

    test('修复损坏文件后重新 load 可恢复，失败期间保留上次成功内存状态', () async {
      final dir = await _tempDir();
      final file = File('${dir.path}/records.json');
      final store = RecordStore(directory: dir);
      await store.load();
      await store.addRecord(_snapshot(sn: 'SN-A', health: 88));
      expect(store.of('SN-A')!.records, hasLength(1));

      await file.writeAsString('{broken');
      await store.load();
      expect(store.archiveStatus, RecordArchiveStatus.parseFailed);
      // 归档被标记为不可用，但已经加载成功的数据仍可查看，避免界面突然清空。
      expect(store.of('SN-A')!.records, hasLength(1));

      await file.writeAsString(
        jsonEncode({
          'version': 1,
          'devices': [
            {
              'sn': 'SN-B',
              'model': 'TEST1000',
              'name': '测试充电宝',
              'mine': false,
              'records': <Map<String, dynamic>>[],
            },
          ],
        }),
      );
      await store.load();
      expect(store.archiveStatus, RecordArchiveStatus.ready);
      expect(store.archiveAvailable, isTrue);
      expect(store.of('SN-A'), isNull);
      expect(store.of('SN-B'), isNotNull);
    });

    test('删除重试按原记录匹配，位置变化后不会误删其他记录', () async {
      final dir = await _tempDir();
      final file = File('${dir.path}/records.json');
      final store = RecordStore(directory: dir);
      await store.load();
      for (final level in <int>[10, 20, 30]) {
        await store.addRecord(_snapshot(sn: 'SN-A', level: level));
      }
      final target = store.of('SN-A')!.records[1];
      expect(target.level, 20);

      Future<void> retryDelete() => store.deleteMatchingRecord('SN-A', target);

      final blocker = Directory('${file.path}.tmp');
      await blocker.create();
      await expectLater(
        retryDelete(),
        throwsA(
          isA<RecordStoreException>().having(
            (error) => error.kind,
            'kind',
            RecordStoreErrorKind.writeFailed,
          ),
        ),
      );
      await blocker.delete(recursive: true);

      // 先删除最前面的 10%。原目标 20% 的索引从 1 移动到 0；
      // 如果重试仍按旧索引 1 删除，会误删 30%。
      await store.deleteRecord('SN-A', 0);
      await retryDelete();
      expect(store.of('SN-A')!.records.map((record) => record.level), <int>[
        30,
      ]);
    });

    test('删除目标已不存在时再次重试是空操作', () async {
      final dir = await _tempDir();
      final store = RecordStore(directory: dir);
      await store.load();
      for (final level in <int>[10, 20, 30]) {
        await store.addRecord(_snapshot(sn: 'SN-A', level: level));
      }
      final target = store.of('SN-A')!.records[1];

      await store.deleteMatchingRecord('SN-A', target);
      expect(store.of('SN-A')!.records.map((record) => record.level), <int>[
        10,
        30,
      ]);

      await store.deleteMatchingRecord('SN-A', target);
      expect(store.of('SN-A')!.records.map((record) => record.level), <int>[
        10,
        30,
      ]);
    });

    test('同一快照保存两次，重复删除第二条不会删掉第一条', () async {
      final store = RecordStore(directory: await _tempDir());
      await store.load();
      final snapshot = _snapshot(sn: 'SN-A');
      final first = (await store.addRecord(snapshot))!.record;
      final second = (await store.addRecord(snapshot))!.record;
      await store.deleteMatchingRecord('SN-A', second);
      await store.deleteMatchingRecord('SN-A', second);
      expect(store.of('SN-A')!.records.single, same(first));

      await store.load();
      await store.deleteMatchingRecord('SN-A', first);
      expect(store.of('SN-A')!.records, hasLength(1));
    });

    test('第 301 条只淘汰本机最早一条，其他设备不受影响', () async {
      final dir = await _tempDir();
      final store = RecordStore(directory: dir);
      await store.load();

      await store.addRecord(_snapshot(sn: 'SN-OTHER', level: 99));
      for (var level = 0; level <= 300; level++) {
        await store.addRecord(_snapshot(sn: 'SN-A', level: level));
      }

      final log = store.of('SN-A')!;
      expect(log.records, hasLength(RecordStore.maxRecordsPerDevice));
      expect(log.records.first.level, 1);
      expect(log.records.last.level, 300);
      expect(store.of('SN-OTHER')!.records, hasLength(1));
      expect(store.of('SN-OTHER')!.records.single.level, 99);

      final reloaded = RecordStore(directory: dir);
      await reloaded.load();
      expect(
        reloaded.of('SN-A')!.records,
        hasLength(RecordStore.maxRecordsPerDevice),
      );
      expect(reloaded.of('SN-OTHER')!.records, hasLength(1));
    });
  });

  group('保存提示', () {
    testWidgets('写入失败不显示成功提示，重试成功后才提示已保存', (tester) async {
      final controller = _FakeSaveController()
        ..snapshot = _snapshot(sn: 'SN-A');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OverviewTab(controller: controller)),
        ),
      );
      await tester.pump();

      final saveButton = find.text('保存本次记录');
      await tester.ensureVisible(saveButton);
      await tester.pumpAndSettle();
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(find.textContaining('记录保存失败'), findsOneWidget);
      expect(find.textContaining('已保存第 1 条记录'), findsNothing);

      // 模拟实时刷新已经把当前快照推进到 79%；重试仍必须保存首次点击时的 80%。
      controller.snapshot = _snapshot(sn: 'SN-A', level: 79);
      controller.fail = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(find.textContaining('已保存第 1 条记录'), findsOneWidget);
      expect(controller.attempts, 2);
      expect(controller.attemptedSnapshots, hasLength(2));
      expect(controller.attemptedSnapshots[0].battery.batteryLevel, 80);
      expect(controller.attemptedSnapshots[1].battery.batteryLevel, 80);
    });
  });

  testWidgets('标记重试仍绑定首次操作时的设备快照', (tester) async {
    final controller = _FakeSaveController()..snapshot = _snapshot(sn: 'SN-A');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OverviewTab(controller: controller)),
      ),
    );
    await tester.pump();

    final markChip = find.text('这是我的充电宝');
    await tester.ensureVisible(markChip);
    await tester.pumpAndSettle();
    await tester.tap(markChip);
    await tester.pumpAndSettle();
    expect(find.textContaining('标记保存失败'), findsOneWidget);

    controller.snapshot = _snapshot(sn: 'SN-B');
    controller.fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(controller.mineAttempts, hasLength(2));
    expect(controller.mineAttempts[0].device.sn, 'SN-A');
    expect(controller.mineAttempts[1].device.sn, 'SN-A');
  });

  testWidgets('清空重试仍绑定发起清空时的设备 SN', (tester) async {
    final controller = _FakeSaveController()..snapshot = _snapshot(sn: 'SN-A');
    controller.records.devices['SN-A'] = DeviceLog(
      sn: 'SN-A',
      model: 'TEST1000',
      name: '测试充电宝',
      records: <ReadRecord>[_record()],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [RecordSection(controller: controller)],
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byTooltip('清空记录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(find.textContaining('清空记录失败'), findsOneWidget);

    controller.snapshot = _snapshot(sn: 'SN-B');
    controller.fail = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();

    expect(controller.clearAttempts, <String>['SN-A', 'SN-A']);
  });

  testWidgets('长记录列表按需布局，滚回时保留展开状态和删除目标', (tester) async {
    final controller = _FakeSaveController()..snapshot = _snapshot(sn: 'SN-A');
    addTearDown(controller.dispose);
    final rows = List.generate(300, (i) => _record(cycles: i));
    controller.records.devices['SN-A'] = DeviceLog(
      sn: 'SN-A',
      model: 'TEST1000',
      name: '测试充电宝',
      records: rows,
    );
    Widget archive() => MaterialApp(
      home: Scaffold(
        body: CustomScrollView(
          slivers: [RecordSection(controller: controller)],
        ),
      ),
    );
    final target = rows.last;
    await tester.pumpWidget(archive());
    expect(find.text('#300'), findsOneWidget);
    expect(find.text('#1', skipOffstage: false), findsNothing);
    await tester.tap(find.text('#300'));
    await tester.pumpAndSettle();
    final list = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    list.jumpTo(4000);
    await tester.pumpAndSettle();
    expect(find.text('#300'), findsNothing);
    list.jumpTo(0);
    await tester.pumpAndSettle();
    // 达到上限后保存新记录，原来展开的记录从 #300 变成 #299。
    rows
      ..removeAt(0)
      ..add(_record(cycles: 300));
    await tester.pumpWidget(archive());
    await tester.pumpAndSettle();
    final delete = find.text('删除这条');
    await tester.ensureVisible(delete);
    await tester.pumpAndSettle();
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(controller.deleteAttempt, ('SN-A', target));
  });

  group('computeDeltas', () {
    test('健康度上升标绿、下降标红、不变不列入变化', () {
      final base = _record(health: 90);
      final up = computeDeltas(
        base,
        _record(health: 92),
      ).firstWhere((delta) => delta.label == '健康度');
      expect(up.better, isTrue);
      expect(up.worse, isFalse);

      final down = computeDeltas(
        base,
        _record(health: 88),
      ).firstWhere((delta) => delta.label == '健康度');
      expect(down.worse, isTrue);
      expect(down.better, isFalse);

      final unchanged = computeDeltas(base, _record(health: 90));
      expect(unchanged.where((delta) => delta.label == '健康度'), isEmpty);
    });

    test('历史异常始终列出，普通测量值变化保持中性', () {
      final deltas = computeDeltas(
        _record(level: 80, historyErrors: 2),
        _record(level: 70, historyErrors: 2),
      );

      final history = deltas.firstWhere((delta) => delta.label == '历史异常');
      expect(history.changed, isFalse);
      expect(history.worse, isFalse);
      expect(history.better, isFalse);

      final level = deltas.firstWhere((delta) => delta.label == '电量');
      expect(level.changed, isTrue);
      expect(level.worse, isFalse);
      expect(level.better, isFalse);
    });
  });
}

class _FakeSaveController extends MipbController {
  bool fail = true;
  int attempts = 0;
  final List<Snapshot> attemptedSnapshots = <Snapshot>[];
  final List<Snapshot> mineAttempts = <Snapshot>[];
  final List<String> clearAttempts = <String>[];
  (String, ReadRecord)? deleteAttempt;

  @override
  Future<void> deleteMatchingRecord(String sn, ReadRecord record) async {
    deleteAttempt = (sn, record);
  }

  @override
  Future<void> setMine(bool mine, {Snapshot? target}) async {
    final bound = target ?? snapshot;
    if (bound != null) mineAttempts.add(bound);
    if (fail) {
      throw const RecordStoreException(
        RecordStoreErrorKind.writeFailed,
        '测试写入失败',
      );
    }
  }

  @override
  Future<void> clearRecords({String? deviceSn}) async {
    final bound = deviceSn ?? snapshot?.device.sn;
    if (bound != null) clearAttempts.add(bound);
    if (fail) {
      throw const RecordStoreException(
        RecordStoreErrorKind.writeFailed,
        '测试写入失败',
      );
    }
  }

  @override
  Future<RecordChange?> saveRecord({Snapshot? target}) async {
    attempts++;
    final bound = target ?? snapshot;
    if (bound != null) attemptedSnapshots.add(bound);
    if (fail) {
      throw const RecordStoreException(
        RecordStoreErrorKind.writeFailed,
        '测试写入失败',
      );
    }
    return RecordChange(
      record: ReadRecord.fromSnapshot(bound!),
      previous: null,
    );
  }
}

Future<Directory> _tempDir() async {
  final dir = await Directory.systemTemp.createTemp('mipb-record-store-test');
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

Snapshot _snapshot({
  required String sn,
  int level = 80,
  int health = 90,
  int cycles = 10,
  int historyErrors = 0,
  String capturedAt = '2026-01-01T00:00:00.000Z',
}) {
  const ok = StatusCode(code: 0, description: '成功');
  return Snapshot(
    capturedAt: capturedAt,
    transport: const TransportInfo(),
    device: DeviceInfo(
      modelId: 1,
      name: '测试充电宝',
      nameEn: 'Test Power Bank',
      model: 'TEST1000',
      sn: sn,
      chargingStatus: ok,
      extra: const <int>[],
    ),
    battery: BatteryInfo(
      status: ok,
      activateStatus: ok,
      cycleCount: cycles,
      batteryHealth: health,
      chargeState: const ChargeState(
        code: 0,
        chgState: 2,
        faultType: 0,
        description: '正常',
      ),
      errorValue: 0,
      historyErrorCount: historyErrors,
      batterySeriesParallel: 0x21,
      cellCount: 2,
      batteryLevel: level,
      batteryTemperature: 25,
      batteryVoltage: 7400,
      batteryCurrent: 1000,
      batteryCurrentSigned: 1000,
    ),
    cells: CellsInfo(
      status: ok,
      cells: const [
        CellEntry(index: 1, temperature: 25, voltage: 3700, current: 500),
        CellEntry(index: 2, temperature: 26, voltage: 3701, current: 500),
      ],
    ),
    cellIds: const <CellIdInfo>[],
    history: null,
    tempModel: null,
    raw: const <String, String>{},
    json: const <String, dynamic>{},
  );
}

ReadRecord _record({
  int level = 80,
  int health = 90,
  int cycles = 10,
  int historyErrors = 2,
}) {
  return ReadRecord(
    at: '2026-01-01T00:00:00.000',
    level: level,
    temperature: 25,
    voltage: 7400,
    current: 1000,
    health: health,
    cycles: cycles,
    cellCount: 2,
    faultType: 0,
    historyErrors: historyErrors,
    cellVoltages: const <int>[3700, 3701],
    cellTemperatures: const <int>[25, 26],
  );
}
