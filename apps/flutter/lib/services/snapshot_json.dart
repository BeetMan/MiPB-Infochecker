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

/// 反馈用快照只保留诊断字段。原始帧、握手扩展和解析后的编码均可能包含设备标识。
Map<String, dynamic> feedbackSnapshot(Map<String, dynamic> source) {
  final device = source['device'] as Map;
  final transport = source['transport'] as Map?;
  return {
    'redacted': true,
    for (final key in [
      'capturedAt',
      'battery',
      'cells',
      'history',
      'tempModel',
    ])
      if (source.containsKey(key)) key: source[key],
    'device': {
      for (final key in [
        'modelId',
        'model',
        'name',
        'nameEn',
        'chargingStatus',
      ])
        if (device.containsKey(key)) key: device[key],
    },
    'transport': {
      for (final key in ['vendorId', 'productId'])
        if (transport?.containsKey(key) == true) key: transport![key],
    },
    'cellIds': [
      for (final cell
          in (source['cellIds'] as List? ?? const []).whereType<Map>())
        {'cellIndex': cell['cellIndex'], 'status': cell['status']},
    ],
  };
}
