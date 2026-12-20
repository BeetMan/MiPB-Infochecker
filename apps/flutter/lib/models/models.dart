// 协议核心返回的 JSON 数据模型。
//
// 字段名与 Rust 侧（serde camelCase）保持一致，解析失败时回退到安全默认值，
// 保证界面不会因为固件差异而崩溃。

int _int(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

String _str(dynamic value, [String fallback = '--']) {
  if (value is String && value.isNotEmpty) return value;
  if (value is num) return value.toString();
  return fallback;
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Map<String, dynamic>> _list(dynamic value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : <Map<String, dynamic>>[];

class StatusCode {
  const StatusCode({required this.code, required this.description});

  factory StatusCode.fromJson(dynamic json) {
    final map = _map(json);
    return StatusCode(code: _int(map['code']), description: _str(map['description']));
  }

  final int code;
  final String description;

  bool get ok => code == 0;
}

class DeviceInfo {
  const DeviceInfo({
    required this.modelId,
    required this.name,
    required this.nameEn,
    required this.model,
    required this.sn,
    required this.chargingStatus,
    required this.extra,
  });

  factory DeviceInfo.fromJson(Map<String, dynamic> json) => DeviceInfo(
        modelId: _int(json['modelId']),
        name: _str(json['name']),
        nameEn: _str(json['nameEn']),
        model: _str(json['model']),
        sn: _str(json['sn']),
        chargingStatus: StatusCode.fromJson(json['chargingStatus']),
        extra: (json['extra'] is List)
            ? (json['extra'] as List).map((e) => _int(e)).toList()
            : const <int>[],
      );

  final int modelId;
  final String name;
  final String nameEn;
  final String model;
  final String sn;
  final StatusCode chargingStatus;
  final List<int> extra;
}

class ChargeState {
  const ChargeState({required this.code, required this.chgState, required this.faultType, required this.description});

  factory ChargeState.fromJson(dynamic json) {
    final map = _map(json);
    return ChargeState(
      code: _int(map['code']),
      chgState: _int(map['chgState']),
      faultType: _int(map['faultType']),
      description: _str(map['description']),
    );
  }

  final int code;
  final int chgState;
  final int faultType;
  final String description;

  String get stateText => switch (chgState) { 0 => '放电', 1 => '充电', 2 => '空闲', _ => '--' };
}

class BatteryInfo {
  const BatteryInfo({
    required this.status,
    required this.activateStatus,
    required this.cycleCount,
    required this.batteryHealth,
    required this.chargeState,
    required this.errorValue,
    required this.historyErrorCount,
    required this.batterySeriesParallel,
    required this.cellCount,
    required this.batteryLevel,
    required this.batteryTemperature,
    required this.batteryVoltage,
    required this.batteryCurrent,
    required this.batteryCurrentSigned,
  });

  factory BatteryInfo.fromJson(Map<String, dynamic> json) => BatteryInfo(
        status: StatusCode.fromJson(json['status']),
        activateStatus: StatusCode.fromJson(json['activateStatus']),
        cycleCount: _int(json['cycleCount']),
        batteryHealth: _int(json['batteryHealth']),
        chargeState: ChargeState.fromJson(json['chargeState']),
        errorValue: _int(json['errorValue']),
        historyErrorCount: _int(json['historyErrorCount']),
        batterySeriesParallel: _int(json['batterySeriesParallel']),
        cellCount: _int(json['cellCount']),
        batteryLevel: _int(json['batteryLevel']),
        batteryTemperature: _int(json['batteryTemperature']),
        batteryVoltage: _int(json['batteryVoltage']),
        batteryCurrent: _int(json['batteryCurrent']),
        batteryCurrentSigned: _int(json['batteryCurrentSigned']),
      );

  final StatusCode status;
  final StatusCode activateStatus;
  final int cycleCount;
  final int batteryHealth;
  final ChargeState chargeState;
  final int errorValue;
  final int historyErrorCount;
  final int batterySeriesParallel;
  final int cellCount;
  final int batteryLevel;
  final int batteryTemperature;
  final int batteryVoltage;
  final int batteryCurrent;
  final int batteryCurrentSigned;

  int get series => (batterySeriesParallel >> 4) & 0x0f;
  int get parallel => batterySeriesParallel & 0x0f;

  double get voltageVolt => batteryVoltage / 1000.0;
  double get currentAmp => batteryCurrentSigned / 1000.0;
  double get powerWatt => voltageVolt * currentAmp;
}

class CellEntry {
  const CellEntry({
    required this.index,
    required this.temperature,
    required this.voltage,
    required this.current,
  });

  factory CellEntry.fromJson(Map<String, dynamic> json) => CellEntry(
        index: _int(json['index']),
        temperature: _int(json['temperature']),
        voltage: _int(json['voltage']),
        current: _int(json['current']),
      );

  final int index;
  final int temperature;
  final int voltage;
  final int current;

  double get voltageVolt => voltage / 1000.0;
  double get currentAmp => current / 1000.0;
}

class CellsInfo {
  const CellsInfo({required this.status, required this.cells});

  factory CellsInfo.fromJson(Map<String, dynamic> json) => CellsInfo(
        status: StatusCode.fromJson(json['status']),
        cells: _list(json['cells']).map(CellEntry.fromJson).toList(),
      );

  final StatusCode status;
  final List<CellEntry> cells;
}

class BatteryCodeFixed {
  const BatteryCodeFixed({
    required this.raw,
    required this.enterpriseCode,
    required this.assemblyFactory,
    required this.assemblyFactoryEn,
    required this.productTypeCode,
    required this.productType,
    required this.batteryTypeCode,
    required this.batteryType,
    required this.dateCode,
    required this.productionDate,
  });

  factory BatteryCodeFixed.fromJson(Map<String, dynamic> json) => BatteryCodeFixed(
        raw: _str(json['raw']),
        enterpriseCode: _str(json['enterpriseCode']),
        assemblyFactory: _str(json['assemblyFactory']),
        assemblyFactoryEn: _str(json['assemblyFactoryEn']),
        productTypeCode: _str(json['productTypeCode']),
        productType: _str(json['productType']),
        batteryTypeCode: _str(json['batteryTypeCode']),
        batteryType: _str(json['batteryType']),
        dateCode: _str(json['dateCode']),
        productionDate: _str(json['productionDate']),
      );

  final String raw;
  final String enterpriseCode;
  final String assemblyFactory;
  final String assemblyFactoryEn;
  final String productTypeCode;
  final String productType;
  final String batteryTypeCode;
  final String batteryType;
  final String dateCode;
  final String productionDate;
}

class MiCodeInfo {
  const MiCodeInfo({required this.project, required this.supplier, required this.cellModel});

  factory MiCodeInfo.fromJson(Map<String, dynamic> json) => MiCodeInfo(
        project: _str(json['project']),
        supplier: _str(json['supplier']),
        cellModel: _str(json['cellModel']),
      );

  final String project;
  final String supplier;
  final String cellModel;
}

class BatteryCodeParsed {
  const BatteryCodeParsed({
    required this.raw,
    required this.fixed,
    required this.ladderCode,
    required this.separator,
    required this.checksum,
    required this.compositeKey,
    required this.miCode,
    required this.miCodeInfo,
    required this.variableRaw,
  });

  factory BatteryCodeParsed.fromJson(Map<String, dynamic> json) => BatteryCodeParsed(
        raw: _str(json['raw']),
        fixed: BatteryCodeFixed.fromJson(_map(json['fixed'])),
        ladderCode: _str(json['ladderCode']),
        separator: _str(json['separator'], ''),
        checksum: _str(json['checksum'], ''),
        compositeKey: _str(json['compositeKey'], ''),
        miCode: _str(json['miCode'], ''),
        miCodeInfo: MiCodeInfo.fromJson(_map(json['miCodeInfo'])),
        variableRaw: _str(_map(json['variable'])['raw'], ''),
      );

  final String raw;
  final BatteryCodeFixed fixed;
  final String ladderCode;
  final String separator;
  final String checksum;
  final String compositeKey;
  final String miCode;
  final MiCodeInfo miCodeInfo;
  final String variableRaw;
}

class CellIdInfo {
  const CellIdInfo({
    required this.status,
    required this.cellIndex,
    required this.batteryId,
    required this.parsed,
  });

  factory CellIdInfo.fromJson(Map<String, dynamic> json) => CellIdInfo(
        status: StatusCode.fromJson(json['status']),
        cellIndex: _int(json['cellIndex']),
        batteryId: _str(json['batteryId'], ''),
        parsed: json['parsed'] == null ? null : BatteryCodeParsed.fromJson(_map(json['parsed'])),
      );

  final StatusCode status;
  final int cellIndex;
  final String batteryId;
  final BatteryCodeParsed? parsed;
}

class HistoryRecord {
  const HistoryRecord({
    required this.timestamp,
    required this.isoTime,
    required this.cellId,
    required this.chargeState,
    required this.errorCode,
    required this.errorDescription,
    required this.nameKey,
    required this.value,
    required this.statusDescription,
  });

  factory HistoryRecord.fromJson(Map<String, dynamic> json) {
    final errorType = _map(json['errorType']);
    return HistoryRecord(
      timestamp: _int(json['timestamp']),
      isoTime: _str(json['isoTime'], ''),
      cellId: _int(json['cellId']),
      chargeState: StatusCode.fromJson(json['chargeState']),
      errorCode: _int(errorType['code']),
      errorDescription: _str(errorType['description']),
      nameKey: errorType['nameKey'] is String ? errorType['nameKey'] as String : null,
      value: _int(json['value']),
      statusDescription:
          json['statusDescription'] is String ? json['statusDescription'] as String : null,
    );
  }

  final int timestamp;
  final String isoTime;
  final int cellId;
  final StatusCode chargeState;
  final int errorCode;
  final String errorDescription;
  final String? nameKey;
  final int value;
  final String? statusDescription;

  /// 本地时间显示（ISO 字符串 → 本地时区）
  String get localTime {
    final parsed = DateTime.tryParse(isoTime);
    if (parsed == null) return isoTime.isEmpty ? '--' : isoTime;
    final local = parsed.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }
}

class HistoryInfo {
  const HistoryInfo({
    required this.status,
    required this.records,
    required this.filtered,
    required this.alerts,
    this.complete = true,
    this.error,
  });

  factory HistoryInfo.fromJson(Map<String, dynamic> json) => HistoryInfo(
        status: StatusCode.fromJson(json['status']),
        records: _list(json['records']).map(HistoryRecord.fromJson).toList(),
        filtered: _list(json['filtered']).map(HistoryRecord.fromJson).toList(),
        alerts: (json['alerts'] is List)
            ? (json['alerts'] as List).map((e) => _str(e, '')).where((e) => e.isNotEmpty).toList()
            : const <String>[],
        // 旧快照没有这两个字段时按「完整读取」处理，保持向后兼容。
        complete: json['complete'] is bool ? json['complete'] as bool : true,
        error: json['error'] is String && (json['error'] as String).isNotEmpty
            ? json['error'] as String
            : null,
      );

  final StatusCode status;
  final List<HistoryRecord> records;
  final List<HistoryRecord> filtered;
  final List<String> alerts;

  /// 是否完整读完全部分页（设备返回非零状态、超时或解析失败时为 false）
  final bool complete;

  /// 读取不完整时的失败原因；完整读取为 null
  final String? error;

  bool get incomplete => !complete || error != null;
}

class TempModelInfo {
  const TempModelInfo({
    required this.success,
    required this.status,
    required this.highTempThreshold,
    required this.lowTempThreshold,
    required this.tempRange,
    required this.batteryModel,
  });

  factory TempModelInfo.fromJson(Map<String, dynamic> json) => TempModelInfo(
        success: json['success'] == true,
        status: _int(json['status']),
        highTempThreshold: _int(json['highTempThreshold']),
        lowTempThreshold: _int(json['lowTempThreshold']),
        tempRange: _str(json['tempRange']),
        batteryModel: _str(json['batteryModel'], ''),
      );

  final bool success;
  final int status;
  final int highTempThreshold;
  final int lowTempThreshold;
  final String tempRange;
  final String batteryModel;
}

class TransportInfo {
  const TransportInfo({this.productName, this.vendorId, this.productId});

  factory TransportInfo.fromJson(Map<String, dynamic> json) => TransportInfo(
        productName: json['productName'] is String ? json['productName'] as String : null,
        vendorId: json['vendorId'] == null ? null : _int(json['vendorId']),
        productId: json['productId'] == null ? null : _int(json['productId']),
      );

  final String? productName;
  final int? vendorId;
  final int? productId;
}

class Snapshot {
  const Snapshot({
    required this.capturedAt,
    required this.transport,
    required this.device,
    required this.battery,
    required this.cells,
    required this.cellIds,
    required this.history,
    required this.tempModel,
    required this.raw,
    required this.json,
  });

  factory Snapshot.fromJson(Map<String, dynamic> json) => Snapshot(
        capturedAt: _str(json['capturedAt']),
        transport: TransportInfo.fromJson(_map(json['transport'])),
        device: DeviceInfo.fromJson(_map(json['device'])),
        battery: BatteryInfo.fromJson(_map(json['battery'])),
        cells: CellsInfo.fromJson(_map(json['cells'])),
        cellIds: _list(json['cellIds']).map(CellIdInfo.fromJson).toList(),
        history: json['history'] == null ? null : HistoryInfo.fromJson(_map(json['history'])),
        tempModel:
            json['tempModel'] == null ? null : TempModelInfo.fromJson(_map(json['tempModel'])),
        raw: _map(json['raw']).map((key, value) => MapEntry(key, _str(value, ''))),
        json: json,
      );

  final String capturedAt;
  final TransportInfo transport;
  final DeviceInfo device;
  final BatteryInfo battery;
  final CellsInfo cells;
  final List<CellIdInfo> cellIds;
  final HistoryInfo? history;
  final TempModelInfo? tempModel;
  final Map<String, String> raw;

  /// 原始 JSON（导出用）
  final Map<String, dynamic> json;
}

/// 会话事件（收发报文 / 日志 / 断开）
class SessionEvent {
  const SessionEvent({
    required this.type,
    required this.at,
    this.direction,
    this.cmd,
    this.crcOk,
    this.hex,
    this.ascii,
    this.message,
  });

  factory SessionEvent.fromJson(Map<String, dynamic> json) {
    final type = _str(json['type'], 'log');
    final event = _map(json['event']);
    return SessionEvent(
      type: type,
      at: _int(json['at'], _int(event['at'])),
      direction: event['direction'] is String ? event['direction'] as String : null,
      cmd: event['cmd'] is String ? event['cmd'] as String : null,
      crcOk: event['crcOk'] is bool ? event['crcOk'] as bool : null,
      hex: event['hex'] is String ? event['hex'] as String : null,
      ascii: event['ascii'] is String ? event['ascii'] as String : null,
      message: json['message'] is String ? json['message'] as String : null,
    );
  }

  final String type;
  final int at;
  final String? direction;
  final String? cmd;
  final bool? crcOk;
  final String? hex;
  final String? ascii;
  final String? message;

  bool get isTx => direction == 'tx';
}

/// 官网支持型号
class PowerBankModel {
  const PowerBankModel({
    required this.id,
    required this.name,
    required this.nameEn,
    required this.model,
    required this.connection,
    required this.isShow,
    required this.tempRange,
    this.supportsQi2,
  });

  factory PowerBankModel.fromJson(Map<String, dynamic> json) => PowerBankModel(
        id: _int(json['id']),
        name: _str(json['name']),
        nameEn: _str(json['nameEn']),
        model: _str(json['model']),
        connection: _str(json['connection'], ''),
        isShow: json['isShow'] == true,
        tempRange: _str(json['tempRange'], ''),
        supportsQi2: json['supportsQI2'] is bool ? json['supportsQI2'] as bool : null,
      );

  final int id;
  final String name;
  final String nameEn;
  final String model;
  final String connection;
  final bool isShow;
  final String tempRange;
  final bool? supportsQi2;
}
