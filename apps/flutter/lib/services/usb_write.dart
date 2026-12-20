/// Android 输出报告写入长度：普通报告 32 字节，前置 reportId 时 33 字节。
const int usbOutputReportSize = 32;

int hexReportBytes(String hex) {
  final cleaned = hex.replaceAll(RegExp(r'[\s,:-]'), '');
  if (cleaned.length.isOdd) {
    throw const FormatException('十六进制长度必须是偶数');
  }
  return cleaned.length ~/ 2;
}

int expectedUsbWriteLength({required String? mode, required int reportBytes}) {
  if (mode == 'controlWithReportId') return reportBytes + 1;
  return reportBytes;
}

bool isCompleteUsbWrite({
  required int written,
  required String? mode,
  required int reportBytes,
}) {
  if (reportBytes <= 0) return false;
  return written == expectedUsbWriteLength(mode: mode, reportBytes: reportBytes);
}

String? validateUsbWriteResult(Map<String, dynamic> result, String hex) {
  final reportBytes = hexReportBytes(hex);
  final written = (result['written'] as num?)?.toInt();
  final mode = result['mode']?.toString();
  if (written == null) return '宿主未返回写入字节数';
  if (!isCompleteUsbWrite(written: written, mode: mode, reportBytes: reportBytes)) {
    final expected = expectedUsbWriteLength(mode: mode, reportBytes: reportBytes);
    return '短写：期望 $expected 字节，实际 $written 字节';
  }
  return null;
}
