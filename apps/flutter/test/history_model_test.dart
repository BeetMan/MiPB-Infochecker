import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/models/models.dart';

void main() {
  test('HistoryInfo 解析 complete/error，旧快照缺字段按完整读取', () {
    final partial = HistoryInfo.fromJson({
      'status': {'code': 0, 'description': '成功'},
      'records': <dynamic>[],
      'filtered': <dynamic>[],
      'alerts': <dynamic>[],
      'complete': false,
      'error': '第 2 批读取失败：请求超时 (2000ms)',
    });
    expect(partial.complete, isFalse);
    expect(partial.incomplete, isTrue);
    expect(partial.error, contains('超时'));

    // 旧快照 / 旧 fixture 没有 complete、error：保持向后兼容，视为完整读取。
    final legacy = HistoryInfo.fromJson({
      'status': {'code': 0, 'description': '成功'},
    });
    expect(legacy.complete, isTrue);
    expect(legacy.error, isNull);
    expect(legacy.incomplete, isFalse);

    final complete = HistoryInfo.fromJson({
      'status': {'code': 0, 'description': '成功'},
      'complete': true,
      'error': null,
    });
    expect(complete.incomplete, isFalse);
  });

  test('Snapshot 能带着读取不完整字段解析历史记录', () {
    final snapshot = Snapshot.fromJson({
      'capturedAt': '2026-12-20T00:00:00.000Z',
      'battery': {'historyErrorCount': 8},
      'history': {
        'status': {'code': 0, 'description': '成功'},
        'records': [
          {
            'timestamp': 1800000000,
            'isoTime': '2027-01-15T08:00:00.000Z',
            'cellId': 2,
            'chargeState': {'code': 0, 'description': '放电'},
            'errorType': {'code': 1, 'description': '电池2过压', 'nameKey': null},
            'value': 4500,
            'statusDescription': '电池2过压',
          },
        ],
        'filtered': <dynamic>[],
        'alerts': ['电池2过压'],
        'complete': false,
        'error': '第 2 批读取失败：请求超时 (2000ms)',
      },
    });
    final history = snapshot.history!;
    expect(history.records, hasLength(1));
    expect(history.complete, isFalse);
    expect(history.error, contains('超时'));
  });
}
