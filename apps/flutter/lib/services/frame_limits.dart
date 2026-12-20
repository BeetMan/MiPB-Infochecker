/// 输出报告与普通命令载荷上限，与协议核心保持一致。
const int outputReportSize = 32;
const int maxCommandPayload = 28;

int hexByteLength(String hex) {
  final cleaned = hex.replaceAll(RegExp(r'[\s,:-]'), '');
  if (cleaned.isEmpty) return 0;
  if (cleaned.length.isOdd) {
    throw const FormatException('十六进制长度必须是偶数');
  }
  return cleaned.length ~/ 2;
}

String? validateCommandPayload(String payloadHex) {
  try {
    final length = hexByteLength(payloadHex);
    if (length > maxCommandPayload) {
      return '命令载荷最多 $maxCommandPayload 字节，当前 $length 字节';
    }
    return null;
  } on FormatException catch (error) {
    return error.message;
  }
}

String? validateRawFrame(String hex) {
  try {
    final length = hexByteLength(hex);
    if (length == 0) return '帧内容为空';
    if (length > outputReportSize) {
      return '输出报告最多 $outputReportSize 字节，当前 $length 字节';
    }
    return null;
  } on FormatException catch (error) {
    return error.message;
  }
}
