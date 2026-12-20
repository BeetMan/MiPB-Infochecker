import 'package:flutter_test/flutter_test.dart';
import 'package:mipb_infochecker/services/usb_write.dart';

void main() {
  test('普通报告必须写满 32 字节，短写失败', () {
    expect(isCompleteUsbWrite(written: 32, mode: 'bulk', reportBytes: 32), isTrue);
    expect(isCompleteUsbWrite(written: 32, mode: 'control', reportBytes: 32), isTrue);
    expect(isCompleteUsbWrite(written: 0, mode: 'bulk', reportBytes: 32), isFalse);
    expect(isCompleteUsbWrite(written: 16, mode: 'control', reportBytes: 32), isFalse);
  });

  test('前置 reportId 时必须写满 33 字节', () {
    expect(
      isCompleteUsbWrite(written: 33, mode: 'controlWithReportId', reportBytes: 32),
      isTrue,
    );
    expect(
      isCompleteUsbWrite(written: 32, mode: 'controlWithReportId', reportBytes: 32),
      isFalse,
    );
  });

  test('宿主返回短写时给出失败原因', () {
    final hex = 'A5${'00' * 31}';
    expect(validateUsbWriteResult({'written': 32, 'mode': 'bulk'}, hex), isNull);
    expect(
      validateUsbWriteResult({'written': 8, 'mode': 'bulk'}, hex),
      contains('短写'),
    );
    expect(
      validateUsbWriteResult({'written': 32, 'mode': 'controlWithReportId'}, hex),
      contains('33'),
    );
  });
}
