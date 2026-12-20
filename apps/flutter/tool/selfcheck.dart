// 纯 Dart 自检：
//
//   dart run tool/selfcheck.dart
//
// 检查项：
//   1. 动态库可加载、版本可读；
//   2. 设备枚举接口可用（有设备只做提示，不算失败）；
//   3. 用真机快照 fixture（tool/dump_fixture.dart 生成）验证全部数据模型解析。
import 'dart:convert';
import 'dart:io';

import 'package:mipb_infochecker/ffi/mipb_ffi.dart';
import 'package:mipb_infochecker/models/models.dart';

int _failures = 0;

void check(String name, bool ok, [String? detail]) {
  stdout.writeln('${ok ? "✓" : "✗"} $name${detail == null ? "" : "  → $detail"}');
  if (!ok) _failures++;
}

void main() {
  // 1) 动态库
  Map<String, dynamic> version;
  try {
    version = MipbFfi.version();
  } catch (error) {
    stderr.writeln('✗ 无法加载协议核心动态库：$error');
    exit(2);
  }
  check('协议核心版本', version['ok'] == true, jsonEncode(version['data'] ?? version['error']));

  // 2) 设备枚举
  final devices = MipbFfi.listDevices();
  check('设备枚举接口', devices['ok'] == true, jsonEncode(devices['data'] ?? devices['error']));

  // 3) fixture 解析
  final file = File('test/fixtures/readall.json');
  if (!file.existsSync()) {
    stderr.writeln('✗ 缺少 test/fixtures/readall.json，请先运行：dart run tool/dump_fixture.dart');
    exit(2);
  }
  final decoded = jsonDecode(file.readAsStringSync());
  final payload = decoded is Map && decoded['ok'] == true ? decoded['data'] : decoded;
  final snapshot = Snapshot.fromJson(Map<String, dynamic>.from(payload as Map));

  check('采集时间', snapshot.capturedAt.isNotEmpty, snapshot.capturedAt);
  check('设备型号', snapshot.device.model == 'WPB0525S', snapshot.device.model);
  check('序列号', snapshot.device.sn.isNotEmpty, snapshot.device.sn);
  check('电量范围', snapshot.battery.batteryLevel >= 0 && snapshot.battery.batteryLevel <= 100,
      '${snapshot.battery.batteryLevel}%');
  check('电压', snapshot.battery.voltageVolt > 2.5 && snapshot.battery.voltageVolt < 4.6,
      '${snapshot.battery.voltageVolt} V');
  check('温度', snapshot.battery.batteryTemperature > -20 && snapshot.battery.batteryTemperature < 90,
      '${snapshot.battery.batteryTemperature} °C');
  check('分电芯数量', snapshot.cells.cells.length == snapshot.battery.cellCount,
      '${snapshot.cells.cells.length} / ${snapshot.battery.cellCount}');
  check('电芯编码', snapshot.cellIds.isNotEmpty && snapshot.cellIds.first.batteryId.isNotEmpty,
      snapshot.cellIds.isEmpty ? '无' : snapshot.cellIds.first.batteryId);
  if (snapshot.cellIds.isNotEmpty) {
    final parsed = snapshot.cellIds.first.parsed;
    check('电芯编码解析', parsed != null && parsed.fixed.assemblyFactory.isNotEmpty,
        parsed == null ? 'null' : '${parsed.fixed.assemblyFactory} / ${parsed.fixed.productionDate}');
  }
  final history = snapshot.history;
  final rawHistory = snapshot.json['history'];
  check(
    '历史记录结构',
    history == null
        ? rawHistory == null
        : rawHistory is Map &&
            rawHistory['records'] is List &&
            rawHistory['filtered'] is List &&
            history.records.length == (rawHistory['records'] as List).length &&
            history.filtered.length == (rawHistory['filtered'] as List).length,
    history == null
        ? '未读取'
        : '有效 ${history.records.length} 条，已过滤 ${history.filtered.length} 条',
  );
  check('原始帧', snapshot.raw.isNotEmpty, '${snapshot.raw.length} 个字段');

  if (_failures > 0) {
    stderr.writeln('自检失败：$_failures 项');
    exit(1);
  }
  stdout.writeln('自检通过');
}
