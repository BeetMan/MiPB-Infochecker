import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/services/frame_limits.dart';

void main() {
  test('普通命令载荷 28 字节可通过，29 字节拒绝', () {
    expect(validateCommandPayload('11' * 28), isNull);
    expect(validateCommandPayload('11' * 29), contains('28'));
  });

  test('原始帧 32 字节可通过，33 字节拒绝', () {
    expect(validateRawFrame('A5${'00' * 31}'), isNull);
    expect(validateRawFrame('A5${'00' * 32}'), contains('32'));
  });
}
