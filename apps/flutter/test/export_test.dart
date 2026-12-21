import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/main.dart';
import 'package:mipb_infochecker/services/mipb_controller.dart';
import 'package:mipb_infochecker/ui/overview_tab.dart';

class _Picker extends FilePickerPlatform {
  bool fail = false;
  String? saved;
  Uri? result;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    Function(FilePickerStatus)? onFileSaving,
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (fail) throw FileSystemException('没有权限');
    saved = utf8.decode(bytes);
    return result;
  }
}

void main() {
  final fixture = File('test/fixtures/readall.json').readAsStringSync();
  test('脱敏快照去除身份、编码、传输路径和原始帧，保留诊断值且不改动原快照', () {
    final data = jsonDecode(fixture)['data'];
    data['transport']['path'] = 'private-path';
    data['device']['extra'] = [42];
    final controller = MipbController()..loadDemoSnapshotJson(jsonEncode(data));
    final text = controller.snapshotJson(redacted: true);
    final safe = jsonDecode(text);
    expect(text, isNot(contains(data['device']['sn'])));
    expect(text, isNot(contains(data['cellIds'][0]['batteryId'])));
    expect(text, isNot(contains('private-path')));
    expect(safe['device'], isNot(contains('extra')));
    expect(safe, isNot(contains('raw')));
    expect(safe['cellIds'][0], isNot(contains('parsed')));
    for (final field in ['battery', 'cells', 'history', 'capturedAt']) {
      expect(safe[field], data[field]);
    }
    expect(jsonDecode(controller.snapshotJson()), data);
    controller.loadDemoSnapshotJson(text);
    expect(controller.snapshot!.device.model, data['device']['model']);
    controller.dispose();
  });

  testWidgets('系统保存对话框取消、失败和成功提示互不混淆', (tester) async {
    final old = FilePickerPlatform.instance;
    final picker = _Picker();
    FilePickerPlatform.instance = picker;
    addTearDown(() => FilePickerPlatform.instance = old);
    await tester.pumpWidget(const MipbApp());
    tester
        .widget<OverviewTab>(find.byType(OverviewTab))
        .controller
        .loadDemoSnapshotJson(fixture);
    await tester.pump();
    Future<void> export(String label) async {
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await export('导出脱敏 JSON（反馈用）');
    expect(jsonDecode(picker.saved!)['redacted'], true);
    expect(find.byType(SnackBar), findsNothing);
    picker.fail = true;
    await export('导出完整 JSON');
    expect(find.textContaining('导出失败'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    picker.fail = false;
    picker.result = Uri.parse('content://documents/export');
    await export('导出完整 JSON');
    expect(jsonDecode(picker.saved!), jsonDecode(fixture)['data']);
    expect(find.text('JSON 文件已保存'), findsOneWidget);
  });
}
