import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/models/models.dart';
import 'package:mipb_infochecker/services/mipb_controller.dart';
import 'package:mipb_infochecker/ui/history_tab.dart';

Map<String, dynamic> _record({
  int timestamp = 1800000000,
  String isoTime = '2027-01-15T08:00:00.000Z',
  int cellId = 2,
  int errorCode = 1,
  String description = '电池2过压',
  int value = 4500,
}) =>
    {
      'timestamp': timestamp,
      'isoTime': isoTime,
      'cellId': cellId,
      'chargeState': {'code': 0, 'description': '放电'},
      'errorType': {'code': errorCode, 'description': description, 'nameKey': null},
      'value': value,
      'statusDescription': description,
    };

Snapshot _snapshot(Map<String, dynamic>? history, {int reported = 0}) => Snapshot.fromJson({
      'capturedAt': '2026-12-20T00:00:00.000Z',
      'transport': <String, dynamic>{},
      'device': <String, dynamic>{},
      'battery': {'historyErrorCount': reported},
      'cells': {'status': {'code': 0, 'description': '成功'}, 'cells': <dynamic>[]},
      'cellIds': <dynamic>[],
      'history': history,
      'tempModel': null,
      'raw': <String, dynamic>{},
    });

Future<void> _pump(WidgetTester tester, Snapshot snapshot) async {
  final controller = MipbController();
  controller.snapshot = snapshot;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: HistorySection(controller: controller)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('零条历史不宣称当前电芯正常', (tester) async {
    await _pump(tester, _snapshot(null, reported: 0));
    expect(find.textContaining('不代表当前电芯正常'), findsOneWidget);
    expect(find.textContaining('电芯工作正常'), findsNothing);
  });

  testWidgets('部分失败：显示读取不完整和原因，仍展示已保留的有效记录', (tester) async {
    await _pump(
      tester,
      _snapshot(
        {
          'status': {'code': 0, 'description': '成功'},
          'records': [_record()],
          'filtered': <dynamic>[],
          'alerts': ['电池2过压'],
          'complete': false,
          'error': '第 2 批读取失败：请求超时 (2000ms)',
        },
        reported: 8,
      ),
    );
    expect(find.text('异常记录（1 条）'), findsOneWidget);
    expect(find.textContaining('读取不完整'), findsOneWidget);
    expect(find.textContaining('请求超时'), findsWidgets);

    await tester.tap(find.text('异常记录（1 条）'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已保留 1 条有效记录'), findsOneWidget);
    expect(find.text('电池2过压'), findsWidgets);
  });

  testWidgets('全部被过滤：仅有 filtered 数据时仍可展开查看', (tester) async {
    await _pump(
      tester,
      _snapshot(
        {
          'status': {'code': 0, 'description': '成功'},
          'records': <dynamic>[],
          'filtered': [
            _record(timestamp: 0, isoTime: '1970-01-01T00:00:00.000Z'),
          ],
          'alerts': <dynamic>[],
          'complete': true,
          'error': null,
        },
        reported: 1,
      ),
    );
    expect(find.text('异常记录（已过滤 1 条）'), findsOneWidget);
    expect(find.textContaining('有效异常 0 条'), findsOneWidget);

    await tester.tap(find.text('异常记录（已过滤 1 条）'));
    await tester.pumpAndSettle();
    expect(find.text('已过滤的脏数据（1 条）'), findsOneWidget);
    expect(find.textContaining('值 4500'), findsOneWidget);
  });

  testWidgets('完整读取：摘要按有效记录展示', (tester) async {
    await _pump(
      tester,
      _snapshot(
        {
          'status': {'code': 0, 'description': '成功'},
          'records': [_record()],
          'filtered': <dynamic>[],
          'alerts': ['电池2过压'],
          'complete': true,
          'error': null,
        },
        reported: 1,
      ),
    );
    expect(find.text('异常记录（1 条）'), findsOneWidget);
    expect(find.textContaining('最近：电池2过压'), findsOneWidget);
    expect(find.textContaining('读取不完整'), findsNothing);
  });
}
