import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';

/// 一次读取的记录：只保留「会随时间变化」的字段，原始 JSON 不重复存。
class ReadRecord {
  const ReadRecord({
    required this.at,
    required this.level,
    required this.temperature,
    required this.voltage,
    required this.current,
    required this.health,
    required this.cycles,
    required this.cellCount,
    required this.faultType,
    required this.historyErrors,
    required this.cellVoltages,
    required this.cellTemperatures,
  });

  factory ReadRecord.fromSnapshot(Snapshot snapshot) {
    final battery = snapshot.battery;
    return ReadRecord(
      at: snapshot.capturedAt,
      level: battery.batteryLevel,
      temperature: battery.batteryTemperature,
      voltage: battery.batteryVoltage,
      current: battery.batteryCurrentSigned,
      health: battery.batteryHealth,
      cycles: battery.cycleCount,
      cellCount: battery.cellCount,
      faultType: battery.chargeState.faultType,
      historyErrors: battery.historyErrorCount,
      cellVoltages: [for (final cell in snapshot.cells.cells) cell.voltage],
      cellTemperatures: [
        for (final cell in snapshot.cells.cells) cell.temperature,
      ],
    );
  }

  factory ReadRecord.fromJson(Map<String, dynamic> json) => ReadRecord(
    at: json['at'] is String ? json['at'] as String : '',
    level: _int(json['level']),
    temperature: _int(json['temperature']),
    voltage: _int(json['voltage']),
    current: _int(json['current']),
    health: _int(json['health']),
    cycles: _int(json['cycles']),
    cellCount: _int(json['cellCount']),
    faultType: _int(json['faultType']),
    historyErrors: _int(json['historyErrors']),
    cellVoltages: _ints(json['cellVoltages']),
    cellTemperatures: _ints(json['cellTemperatures']),
  );

  /// 采集时间（本地）
  final String at;

  /// 电量 %
  final int level;

  /// 电池温度 °C
  final int temperature;

  /// 电压 mV
  final int voltage;

  /// 电流 mA（有符号）
  final int current;

  /// 健康度 %
  final int health;

  /// 循环次数
  final int cycles;

  /// 电芯数量
  final int cellCount;

  /// 故障码
  final int faultType;

  /// 历史异常条数
  final int historyErrors;

  /// 分电芯电压 mV
  final List<int> cellVoltages;

  /// 分电芯温度 °C
  final List<int> cellTemperatures;

  double get voltageVolt => voltage / 1000.0;
  double get currentAmp => current / 1000.0;
  double get powerWatt => voltageVolt * currentAmp;

  DateTime? get time => DateTime.tryParse(at)?.toLocal();

  Map<String, dynamic> toJson() => {
    'at': at,
    'level': level,
    'temperature': temperature,
    'voltage': voltage,
    'current': current,
    'health': health,
    'cycles': cycles,
    'cellCount': cellCount,
    'faultType': faultType,
    'historyErrors': historyErrors,
    'cellVoltages': cellVoltages,
    'cellTemperatures': cellTemperatures,
  };
}

/// 两个记录之间的一项变化
class RecordDelta {
  const RecordDelta({
    required this.label,
    required this.before,
    required this.after,
    required this.diff,
    required this.unit,
    this.worse = false,
    this.better = false,
  });

  final String label;
  final String before;
  final String after;
  final double diff;
  final String unit;

  /// 变化方向是否朝坏的方向（循环变多、健康度变低、异常变多）
  final bool worse;
  final bool better;

  bool get changed => diff != 0;

  /// 「+3」「-1.5」这样的带符号文本
  String get diffText {
    final abs = diff.abs();
    // 整数变化不带小数（-4% 而不是 -4.00%），小数变化保留两位
    final text = abs == abs.roundToDouble()
        ? abs.toInt().toString()
        : abs.toStringAsFixed(2);
    final sign = diff > 0 ? '+' : (diff < 0 ? '-' : '');
    return '$sign$text$unit';
  }
}

/// 一台充电宝的全部记录（按 SN 归档）
class DeviceLog {
  DeviceLog({
    required this.sn,
    required this.model,
    required this.name,
    this.mine = false,
    List<ReadRecord>? records,
  }) : records = records ?? <ReadRecord>[];

  factory DeviceLog.fromJson(Map<String, dynamic> json) => DeviceLog(
    sn: json['sn'] is String ? json['sn'] as String : '',
    model: json['model'] is String ? json['model'] as String : '--',
    name: json['name'] is String ? json['name'] as String : '--',
    mine: json['mine'] == true,
    records: (json['records'] is List)
        ? (json['records'] as List)
              .whereType<Map>()
              .map((e) => ReadRecord.fromJson(Map<String, dynamic>.from(e)))
              .toList()
        : <ReadRecord>[],
  );

  final String sn;
  String model;
  String name;

  /// 「这是我的充电宝」
  bool mine;

  /// 时间正序（最后一条是最新）
  final List<ReadRecord> records;

  ReadRecord? get latest => records.isEmpty ? null : records.last;

  Map<String, dynamic> toJson() => {
    'sn': sn,
    'model': model,
    'name': name,
    'mine': mine,
    'records': [for (final record in records) record.toJson()],
  };
}

/// records.json 当前所处状态。首次使用（文件尚不存在）、读取失败和内容无法解析
/// 必须区分开：后两者都不能再用新数据覆盖原文件。
enum RecordArchiveStatus {
  /// load 尚未完成
  notLoaded,

  /// 文件尚不存在；第一次保存时创建
  firstUse,

  /// 已成功读取（包括文件存在但目前没有设备记录）
  ready,

  /// 文件存在但无法读取（权限、I/O、路径类型等）
  readFailed,

  /// 文件能读取，但不是可识别的 records.json v1 内容
  parseFailed,
}

enum RecordStoreErrorKind { archiveUnavailable, writeFailed }

/// 记录归档操作失败。界面据此避免把失败操作提示为成功，并允许用户重试。
class RecordStoreException implements Exception {
  const RecordStoreException(this.kind, this.message, [this.cause]);

  final RecordStoreErrorKind kind;
  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

class _Mutation<T> {
  const _Mutation(this.value, {this.commit = true});

  final T value;
  final bool commit;
}

/// 读取记录仓库：每个充电宝（SN）一份历史，存到应用数据目录的 records.json。
///
/// 所有修改先在内存副本上完成，再把完整 v1 JSON 写到同目录临时文件，
/// 最后用临时文件替换正式文件；只有替换成功后才提交到内存状态。这样任何
/// 写入失败都不会破坏原文件，也不会让界面显示一个并未落盘的“成功”状态。
/// 操作通过 [_queue] 串行执行，保证快速连续操作时仍按发起顺序落盘。
class RecordStore extends ChangeNotifier {
  RecordStore({@visibleForTesting Directory? directory})
    : _directoryOverride = directory;

  final Directory? _directoryOverride;
  final Map<String, DeviceLog> devices = <String, DeviceLog>{};

  /// 每台设备最多保留的记录条数（防止无限增长）
  static const int maxRecordsPerDevice = 300;

  File? _file;
  bool _loaded = false;
  RecordArchiveStatus _archiveStatus = RecordArchiveStatus.notLoaded;
  RecordStoreException? _lastError;
  Future<void> _queue = Future<void>.value();

  bool get loaded => _loaded;

  RecordArchiveStatus get archiveStatus => _archiveStatus;

  /// 归档可用于保存/修改。读取失败或解析失败时为 false，避免覆盖原文件。
  bool get archiveAvailable =>
      _archiveStatus == RecordArchiveStatus.firstUse ||
      _archiveStatus == RecordArchiveStatus.ready;

  /// 最近一次归档读取/写入失败；成功操作后清除。
  RecordStoreException? get lastError => _lastError;

  DeviceLog? of(String sn) => devices[sn];

  bool isMine(String sn) => devices[sn]?.mine ?? false;

  List<DeviceLog> get mineDevices =>
      devices.values.where((device) => device.mine).toList();

  /// 已记录过的设备，按最近一次读取时间倒序
  List<DeviceLog> get sortedDevices {
    final list = devices.values.toList();
    list.sort((a, b) {
      final at = a.latest?.time;
      final bt = b.latest?.time;
      if (at == null && bt == null) return 0;
      if (at == null) return 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });
    return list;
  }

  /// 读取归档。读取/解析失败不会改变现有内存数据，也不会触碰原文件；
  /// 重新调用本方法即可在用户修复权限或文件内容后重试。
  Future<void> load() => _enqueue(_load);

  Future<void> _load() async {
    try {
      final directory =
          _directoryOverride ?? await getApplicationSupportDirectory();
      final file = File('${directory.path}/records.json');
      _file = file;

      FileSystemEntityType? type;
      Object? typeError;
      try {
        type = await FileSystemEntity.type(file.path);
      } catch (error) {
        typeError = error;
      }

      if (typeError != null) {
        _archiveStatus = RecordArchiveStatus.readFailed;
        _lastError = RecordStoreException(
          RecordStoreErrorKind.archiveUnavailable,
          '无法检查 records.json，读取记录归档不可用',
          typeError,
        );
      } else if (type == FileSystemEntityType.notFound) {
        // 首次使用/文件被用户移走都是一种明确的空归档，而不是失败。
        devices.clear();
        _archiveStatus = RecordArchiveStatus.firstUse;
        _lastError = null;
      } else if (type != FileSystemEntityType.file) {
        _archiveStatus = RecordArchiveStatus.readFailed;
        _lastError = const RecordStoreException(
          RecordStoreErrorKind.archiveUnavailable,
          'records.json 不是可读取的文件，读取记录归档不可用',
        );
      } else {
        List<int>? bytes;
        Object? readError;
        try {
          bytes = await file.readAsBytes();
        } catch (error) {
          readError = error;
        }

        if (readError != null) {
          _archiveStatus = RecordArchiveStatus.readFailed;
          _lastError = RecordStoreException(
            RecordStoreErrorKind.archiveUnavailable,
            '无法读取 records.json，读取记录归档不可用',
            readError,
          );
        } else {
          try {
            // UTF-8 解码失败也属于内容无法解析，而不是设备/文件系统读取失败。
            final parsed = _parseArchive(utf8.decode(bytes!));
            devices
              ..clear()
              ..addAll(parsed);
            _archiveStatus = RecordArchiveStatus.ready;
            _lastError = null;
          } catch (error) {
            _archiveStatus = RecordArchiveStatus.parseFailed;
            _lastError = RecordStoreException(
              RecordStoreErrorKind.archiveUnavailable,
              'records.json 内容无法解析，已保留原文件，读取记录归档暂不可用',
              error,
            );
          }
        }
      }
    } catch (error) {
      _file = null;
      _archiveStatus = RecordArchiveStatus.readFailed;
      _lastError = RecordStoreException(
        RecordStoreErrorKind.archiveUnavailable,
        '无法定位应用数据目录，读取记录归档不可用',
        error,
      );
    }

    _loaded = true;
    notifyListeners();
  }

  Map<String, DeviceLog> _parseArchive(String text) {
    final decoded = jsonDecode(text);
    if (decoded is! Map) throw const FormatException('records.json 根节点不是对象');
    final map = Map<String, dynamic>.from(decoded);
    if (map['version'] != 1) {
      throw const FormatException('records.json 版本不是 v1');
    }
    final list = map['devices'];
    if (list is! List) {
      throw const FormatException('records.json 缺少 devices 列表');
    }

    final parsed = <String, DeviceLog>{};
    for (final item in list) {
      if (item is! Map) throw const FormatException('设备归档项不是对象');
      final raw = Map<String, dynamic>.from(item);
      final sn = raw['sn'];
      if (sn is! String || sn.isEmpty) throw const FormatException('设备归档缺少 SN');
      if (parsed.containsKey(sn)) throw const FormatException('设备归档 SN 重复');
      final records = raw['records'];
      if (records is! List) throw const FormatException('设备归档缺少 records 列表');
      for (final record in records) {
        if (record is! Map) throw const FormatException('读取记录项不是对象');
      }
      parsed[sn] = DeviceLog.fromJson(raw);
    }
    return parsed;
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  void _ensureWritable() {
    if (!archiveAvailable || _file == null) {
      throw _lastError ??
          const RecordStoreException(
            RecordStoreErrorKind.archiveUnavailable,
            '读取记录归档不可用，无法保存修改',
          );
    }
  }

  Map<String, DeviceLog> _cloneDevices() => <String, DeviceLog>{
    for (final entry in devices.entries)
      entry.key: DeviceLog(
        sn: entry.value.sn,
        model: entry.value.model,
        name: entry.value.name,
        mine: entry.value.mine,
        // 写操作只增删列表项，保留每次保存的记录对象供删除重试定位。
        records: List.of(entry.value.records),
      ),
  };

  Future<T> _mutate<T>(
    _Mutation<T> Function(Map<String, DeviceLog>) mutate,
  ) async {
    // 正常应用启动时 init 会先 await load；这里兜底，避免测试或未来调用方漏掉初始化。
    if (!_loaded) await load();
    return _enqueue(() async {
      _ensureWritable();
      final working = _cloneDevices();
      final outcome = mutate(working);
      if (!outcome.commit) return outcome.value;

      try {
        await _persist(working);
      } catch (error) {
        final failure = error is RecordStoreException
            ? error
            : RecordStoreException(
                RecordStoreErrorKind.writeFailed,
                '写入 records.json 失败，请检查存储空间或权限后重试',
                error,
              );
        _lastError = failure;
        notifyListeners();
        throw failure;
      }

      devices
        ..clear()
        ..addAll(working);
      _lastError = null;
      notifyListeners();
      return outcome.value;
    });
  }

  /// 在同一目录写临时文件，完成后替换原文件。正式文件不会在写入中途被截断。
  Future<void> _persist(Map<String, DeviceLog> state) async {
    final file = _file;
    if (file == null) {
      throw const RecordStoreException(
        RecordStoreErrorKind.archiveUnavailable,
        '读取记录归档不可用，无法保存修改',
      );
    }
    final temp = File('${file.path}.tmp');
    try {
      await file.parent.create(recursive: true);
      await temp.writeAsString(
        jsonEncode({
          'version': 1,
          'devices': [for (final device in state.values) device.toJson()],
        }),
        flush: true,
      );
      await temp.rename(file.path);
    } catch (error) {
      // 清理我们自己写出的半成品；正式文件绝不能因为失败而被删除或覆盖。
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
      throw RecordStoreException(
        RecordStoreErrorKind.writeFailed,
        '写入 records.json 失败，请检查存储空间或权限后重试',
        error,
      );
    }
  }

  DeviceLog _ensureIn(Map<String, DeviceLog> target, Snapshot snapshot) {
    final device = snapshot.device;
    final sn = device.sn;
    return target.putIfAbsent(
        sn,
        () => DeviceLog(sn: sn, model: device.model, name: device.name),
      )
      ..model = device.model
      ..name = device.name;
  }

  /// 标记 / 取消「这是我的充电宝」
  Future<void> setMine(Snapshot snapshot, bool mine) async {
    await _mutate<bool>((working) {
      _ensureIn(working, snapshot).mine = mine;
      return const _Mutation(true);
    });
  }

  /// 保存本次读取；返回这条记录（以及它相对上一条的变化）。
  ///
  /// 写入失败会抛出 [RecordStoreException]，内存和磁盘都保持上次成功状态。
  Future<RecordChange?> addRecord(Snapshot snapshot) async {
    return _mutate<RecordChange?>((working) {
      final log = _ensureIn(working, snapshot);
      final record = ReadRecord.fromSnapshot(snapshot);
      final previous = log.latest;
      log.records.add(record);
      if (log.records.length > maxRecordsPerDevice) {
        log.records.removeRange(0, log.records.length - maxRecordsPerDevice);
      }
      return _Mutation(RecordChange(record: record, previous: previous));
    });
  }

  Future<void> deleteRecord(String sn, int index) async {
    await _mutate<bool>((working) {
      final log = working[sn];
      if (log == null || index < 0 || index >= log.records.length) {
        return const _Mutation(false, commit: false);
      }
      log.records.removeAt(index);
      return const _Mutation(true);
    });
  }

  /// 仅删除用户选中的记录。目标已删除或归档已重新加载时，旧操作失效。
  Future<void> deleteMatchingRecord(String sn, ReadRecord target) async {
    await _mutate<bool>((working) {
      final records = working[sn]?.records;
      if (records == null) return const _Mutation(false, commit: false);
      final index = records.indexWhere((record) => identical(record, target));
      if (index < 0) return const _Mutation(false, commit: false);
      records.removeAt(index);
      return const _Mutation(true);
    });
  }

  Future<void> clearRecords(String sn) async {
    await _mutate<bool>((working) {
      final log = working[sn];
      if (log == null || log.records.isEmpty) {
        return const _Mutation(false, commit: false);
      }
      log.records.clear();
      return const _Mutation(true);
    });
  }
}

/// 新增一条记录的结果：这条记录 + 相对上一条的变化
class RecordChange {
  const RecordChange({required this.record, this.previous});

  final ReadRecord record;
  final ReadRecord? previous;

  List<RecordDelta> get deltas => computeDeltas(previous, record);

  bool get hasChange => deltas.any((delta) => delta.changed);
}

/// 计算两条记录之间的变化（只列出有变化的项，异常类永远列出）
List<RecordDelta> computeDeltas(ReadRecord? before, ReadRecord after) {
  if (before == null) return const <RecordDelta>[];
  final deltas = <RecordDelta>[];

  void add(
    String label,
    num oldValue,
    num newValue,
    String unit, {
    String Function(num value)? format,
    bool lowerIsBetter = false,
    bool higherIsBetter = false,
    bool always = false,
  }) {
    final diff = newValue - oldValue;
    if (diff == 0 && !always) return;
    final text = format ?? (num value) => value.toString();
    deltas.add(
      RecordDelta(
        label: label,
        before: text(oldValue),
        after: text(newValue),
        diff: diff.toDouble(),
        unit: unit,
        worse:
            diff != 0 &&
            ((lowerIsBetter && diff > 0) || (higherIsBetter && diff < 0)),
        better:
            diff != 0 &&
            ((lowerIsBetter && diff < 0) || (higherIsBetter && diff > 0)),
      ),
    );
  }

  add('电量', before.level, after.level, '%');
  add('健康度', before.health, after.health, '%', higherIsBetter: true);
  add('循环次数', before.cycles, after.cycles, ' 次', lowerIsBetter: true);
  add('温度', before.temperature, after.temperature, ' °C');
  add('电压', before.voltage, after.voltage, ' mV', format: (v) => v.toString());
  add('电流', before.current, after.current, ' mA');
  add(
    '历史异常',
    before.historyErrors,
    after.historyErrors,
    ' 条',
    lowerIsBetter: true,
    always: true,
  );
  if (before.faultType != after.faultType) {
    deltas.add(
      RecordDelta(
        label: '故障码',
        before: '${before.faultType}',
        after: '${after.faultType}',
        diff: (after.faultType - before.faultType).toDouble(),
        unit: '',
        worse: after.faultType != 0,
        better: after.faultType == 0,
      ),
    );
  }
  return deltas;
}

int _int(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

List<int> _ints(dynamic value) =>
    value is List ? value.map((e) => _int(e)).toList() : const <int>[];
