import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/services/outbound_link.dart';

void main() {
  const writeError = '发送失败：短写：期望 32 字节，实际 8 字节';
  final disconnectedStatus = <String, dynamic>{
    'ok': true,
    'data': {'connected': false, 'disconnectReason': writeError},
  };

  test('status 查询不被残留出站错误覆盖', () {
    final merged = mergeOutboundCallResult(
      method: 'status',
      rustResult: disconnectedStatus,
      outboundError: writeError,
    );
    expect(merged['ok'], isTrue);
    expect(rustSessionDisconnected(merged), isTrue);
    expect(disconnectReasonFromStatus(merged), writeError);
  });

  test('出站错误仍会让发送类调用失败', () {
    final merged = mergeOutboundCallResult(
      method: 'sendCommand',
      rustResult: {'ok': true, 'data': {'sent': true}},
      outboundError: writeError,
    );
    expect(merged['ok'], isFalse);
    expect(merged['error'], writeError);
  });

  test('写入失败后已连接会话进入断开处理', () {
    expect(
      shouldEnterDeviceLostAfterWriteFailure(connected: true, writeError: writeError),
      isTrue,
    );
    expect(
      shouldEnterDeviceLostAfterWriteFailure(connected: false, writeError: writeError),
      isFalse,
    );

    final overlaid = mergeOutboundCallResult(
      method: 'readAll',
      rustResult: disconnectedStatus,
      outboundError: writeError,
    );
    // 旧问题：若 status 也被覆盖，ok!=true，断开检测会提前返回
    expect(overlaid['ok'], isFalse);
    expect(rustSessionDisconnected(disconnectedStatus), isTrue);
  });
}
