/// 出站写入失败后的调用结果与连接状态决策。
///
/// status 必须直接反映 Rust 会话状态，不能被残留的出站错误覆盖，
/// 否则写入失败后界面会一直停在已连接。
library;

const Set<String> statusPassthroughMethods = {'status', 'buildFrame'};

Map<String, dynamic> mergeOutboundCallResult({
  required String method,
  required Map<String, dynamic> rustResult,
  String? pumpError,
  String? outboundError,
}) {
  if (statusPassthroughMethods.contains(method)) return rustResult;
  final error = pumpError ?? outboundError;
  if (error == null) return rustResult;
  return {'ok': false, 'error': error};
}

bool rustSessionDisconnected(Map<String, dynamic> statusResult) {
  if (statusResult['ok'] != true) return false;
  final data = statusResult['data'];
  if (data is! Map) return false;
  return data['connected'] != true;
}

String disconnectReasonFromStatus(Map<String, dynamic> statusResult, [String fallback = '设备已断开']) {
  final data = statusResult['data'];
  if (data is Map && data['disconnectReason'] != null) {
    return data['disconnectReason'].toString();
  }
  return fallback;
}

/// 写入失败后，已连接会话应立即进入断开处理。
bool shouldEnterDeviceLostAfterWriteFailure({
  required bool connected,
  required String? writeError,
}) {
  return connected && writeError != null && writeError.isNotEmpty;
}
