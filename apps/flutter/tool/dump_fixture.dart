// 真机快照导出：连接充电宝 → readAll → 写入 test/fixtures/readall.json。
//
// 用法（需先 `cargo build --release -p mipb-ffi`）：
//   dart run tool/dump_fixture.dart [输出路径]
//
// 不会发送「断开」命令，设备保持数据传输模式。
import 'dart:convert';
import 'dart:io';

import 'package:mipb_infochecker/ffi/mipb_ffi.dart';

void main(List<String> args) {
  final outPath = args.isNotEmpty ? args.first : 'test/fixtures/readall.json';

  final version = MipbFfi.version();
  if (version['ok'] != true) {
    stderr.writeln('协议核心不可用：${version['error']}');
    exit(2);
  }
  stdout.writeln('协议核心 ${jsonEncode(version['data'])}');

  final opened = MipbFfi.open();
  if (opened['ok'] != true) {
    stderr.writeln('打开设备失败：${opened['error']}');
    exit(3);
  }
  final handle = opened['data']['handle'] as int;
  stdout.writeln('已连接 ${jsonEncode(opened['data'])}');

  final snapshot = MipbFfi.call(handle, 'readAll');
  if (snapshot['ok'] != true) {
    stderr.writeln('读取失败：${snapshot['error']}');
    MipbFfi.close(handle, sendDisconnect: false);
    exit(4);
  }

  final file = File(outPath);
  file.parent.createSync(recursive: true);
  const encoder = JsonEncoder.withIndent('  ');
  file.writeAsStringSync('${encoder.convert(snapshot)}\n');
  stdout.writeln('已写入 $outPath');

  MipbFfi.close(handle, sendDisconnect: false);
}
