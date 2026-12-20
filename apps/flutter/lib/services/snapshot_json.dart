/// 演示与导出共用的快照 JSON 解析。
///
/// 同时接受：
/// - 导出的裸快照：`{ device, battery, cells, ... }`
/// - FFI 外层格式：`{ ok: true, data: { ... } }`
library;

Map<String, dynamic> unwrapSnapshotJson(Object? decoded) {
  if (decoded is! Map) {
    throw const FormatException('快照不是 JSON 对象');
  }
  final map = Map<String, dynamic>.from(decoded);
  if (map['device'] is Map && map['battery'] is Map) {
    return map;
  }
  final data = map['data'];
  if (data is Map) {
    return Map<String, dynamic>.from(data);
  }
  throw const FormatException('无法识别的快照格式：需要裸快照或 FFI data 外层');
}
