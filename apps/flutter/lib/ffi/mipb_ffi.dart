import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart';

/// 小米充电宝协议核心（Rust）的 FFI 绑定。
///
/// 所有接口都返回 JSON 字符串，这里统一解码成 `Map<String, dynamic>`：
/// 成功为 `{"ok": true, "data": ...}`，失败为 `{"ok": false, "error": "..."}`。
/// 字符串由 Rust 侧分配，读取后必须调用 `mipb_free_string` 释放。
class MipbFfi {
  MipbFfi._();

  static ffi.DynamicLibrary? _cached;

  static ffi.DynamicLibrary get _lib => _cached ??= _open();

  static ffi.DynamicLibrary _open() {
    if (Platform.isAndroid) return ffi.DynamicLibrary.open('libmipb_ffi.so');
    if (Platform.isIOS) return ffi.DynamicLibrary.process();
    if (Platform.isWindows) return _openWindows();
    if (Platform.isMacOS) return _openMacOS();
    return _openLinux();
  }

  /// macOS：优先环境变量/编译期指定的目录，其次 App 包内 Frameworks，
  /// 最后从可执行文件向上查找仓库里的 `target/{release,debug}`（开发期）。
  static ffi.DynamicLibrary _openMacOS() {
    const name = 'libmipb_ffi.dylib';
    final candidates = <String>[];

    final envDir = Platform.environment['MIPB_LIB_DIR'] ??
        const String.fromEnvironment('MIPB_LIB_DIR', defaultValue: '');
    if (envDir.isNotEmpty) candidates.add('$envDir/$name');

    candidates.add(name);
    final exe = Platform.resolvedExecutable;
    candidates.add('$exe/../$name');
    candidates.add('$exe/../../Frameworks/$name');
    candidates.add('$exe/../../../Frameworks/$name');

    var dir = File(exe).parent;
    for (var i = 0; i < 12; i++) {
      candidates.add('${dir.path}/target/release/$name');
      candidates.add('${dir.path}/target/debug/$name');
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }

    candidates.add('../../target/release/$name');
    candidates.add('../../target/debug/$name');
    return _openWithCandidates(candidates);
  }

  static ffi.DynamicLibrary _openLinux() {
    const name = 'libmipb_ffi.so';
    final candidates = <String>[];
    final envDir = Platform.environment['MIPB_LIB_DIR'] ??
        const String.fromEnvironment('MIPB_LIB_DIR', defaultValue: '');
    if (envDir.isNotEmpty) candidates.add('$envDir/$name');

    final exeDir = File(Platform.resolvedExecutable).parent;
    candidates.add(name);
    candidates.add('${exeDir.path}/lib/$name');
    candidates.add('${exeDir.path}/$name');

    var dir = exeDir;
    for (var i = 0; i < 12; i++) {
      candidates.add('${dir.path}/target/release/$name');
      candidates.add('${dir.path}/target/debug/$name');
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }

    candidates.add('../../target/release/$name');
    candidates.add('../../target/debug/$name');
    return _openWithCandidates(candidates);
  }

  /// Windows：与 macOS / Linux 一样支持 MIPB_LIB_DIR、可执行文件旁（含 lib 子目录）
  /// 以及从可执行文件向上查找仓库里的 `target/{release,debug}`（开发期）。
  static ffi.DynamicLibrary _openWindows() {
    const name = 'mipb_ffi.dll';
    final candidates = <String>[];

    final envDir = Platform.environment['MIPB_LIB_DIR'] ??
        const String.fromEnvironment('MIPB_LIB_DIR', defaultValue: '');
    if (envDir.isNotEmpty) candidates.add('$envDir\\$name');

    final exeDir = File(Platform.resolvedExecutable).parent;
    // 构建产物会在 exe 同目录放一份 DLL；放在前面，打包版不依赖仓库目录。
    candidates.add('${exeDir.path}\\$name');
    candidates.add('${exeDir.path}\\lib\\$name');
    candidates.add(name);

    var dir = exeDir;
    for (var i = 0; i < 12; i++) {
      candidates.add('${dir.path}\\target\\release\\$name');
      candidates.add('${dir.path}\\target\\debug\\$name');
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    return _openWithCandidates(candidates);
  }

  static ffi.DynamicLibrary _openWithCandidates(List<String> candidates) {
    Object? lastError;
    for (final path in candidates) {
      try {
        return ffi.DynamicLibrary.open(path);
      } catch (error) {
        lastError = error;
      }
    }
    throw StateError(
      '无法加载协议核心动态库（已尝试 ${candidates.length} 个路径）。'
      '最后错误：$lastError\n'
      '请先执行 `cargo build --release -p mipb-ffi`，'
      '或用环境变量 MIPB_LIB_DIR 指定动态库所在目录。',
    );
  }

  // ---------------------------------------------------------------------------
  // 符号绑定
  // ---------------------------------------------------------------------------

  static final _version = _lib.lookupFunction<ffi.Pointer<Utf8> Function(),
      ffi.Pointer<Utf8> Function()>('mipb_version');

  static final _listDevices = _lib.lookupFunction<ffi.Pointer<Utf8> Function(),
      ffi.Pointer<Utf8> Function()>('mipb_list_devices');

  static final _openDevice = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>),
      ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>)>('mipb_open');

  static final _call = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Int64, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>),
      ffi.Pointer<Utf8> Function(int, ffi.Pointer<Utf8>, ffi.Pointer<Utf8>)>('mipb_call');

  static final _drainEvents = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Int64, ffi.Uint32),
      ffi.Pointer<Utf8> Function(int, int)>('mipb_drain_events');

  static final _close = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Int64, ffi.Bool),
      ffi.Pointer<Utf8> Function(int, bool)>('mipb_close');

  static final _openPush = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, ffi.Uint32, ffi.Uint32),
      ffi.Pointer<Utf8> Function(ffi.Pointer<Utf8>, int, int)>('mipb_open_push');

  static final _feedReport = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Int64, ffi.Pointer<Utf8>),
      ffi.Pointer<Utf8> Function(int, ffi.Pointer<Utf8>)>('mipb_feed_report');

  static final _takeOutbound = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Int64, ffi.Uint32),
      ffi.Pointer<Utf8> Function(int, int)>('mipb_take_outbound');

  static final _failTransport = _lib.lookupFunction<
      ffi.Pointer<Utf8> Function(ffi.Int64, ffi.Pointer<Utf8>),
      ffi.Pointer<Utf8> Function(int, ffi.Pointer<Utf8>)>('mipb_fail_transport');

  static final _freeString = _lib.lookupFunction<ffi.Void Function(ffi.Pointer<Utf8>),
      void Function(ffi.Pointer<Utf8>)>('mipb_free_string');

  static Map<String, dynamic> _decode(ffi.Pointer<Utf8> pointer) {
    if (pointer == ffi.nullptr) {
      return {'ok': false, 'error': '协议核心返回了空结果'};
    }
    try {
      final decoded = jsonDecode(pointer.toDartString());
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return {'ok': false, 'error': '协议核心返回了非对象结果'};
    } catch (error) {
      return {'ok': false, 'error': '解析协议核心结果失败：$error'};
    } finally {
      _freeString(pointer);
    }
  }

  // ---------------------------------------------------------------------------
  // 对外接口（均为同步阻塞调用，界面层通过 Isolate.run 放到后台）
  // ---------------------------------------------------------------------------

  /// 库版本与构建特性
  static Map<String, dynamic> version() => _decode(_version());

  /// 列出候选设备
  static Map<String, dynamic> listDevices() => _decode(_listDevices());

  /// 打开设备；[path] 为空时自动选择第一个候选设备
  static Map<String, dynamic> open({String? path}) {
    final pathPtr = path == null ? ffi.nullptr : path.toNativeUtf8();
    try {
      return _decode(_openDevice(pathPtr));
    } finally {
      if (pathPtr != ffi.nullptr) malloc.free(pathPtr);
    }
  }

  /// 调用会话方法（hello / battery / cells / cellId / tempModel / history /
  /// readAll / sendRaw / request / keepalive / abort / status / models）
  static Map<String, dynamic> call(int handle, String method, [Map<String, dynamic>? args]) {
    final methodPtr = method.toNativeUtf8();
    final argsPtr = args == null ? ffi.nullptr : jsonEncode(args).toNativeUtf8();
    try {
      return _decode(_call(handle, methodPtr, argsPtr));
    } finally {
      malloc.free(methodPtr);
      if (argsPtr != ffi.nullptr) malloc.free(argsPtr);
    }
  }

  /// 取走会话事件（收发报文 / 日志 / 断开）
  static Map<String, dynamic> drainEvents(int handle, {int max = 200}) =>
      _decode(_drainEvents(handle, max));

  /// 关闭会话。桌面直连可用 [sendDisconnect] 发送 0x05；
  /// 推送式会话必须先发送 0x05 并等宿主写完，再以 sendDisconnect=false 关闭。
  static Map<String, dynamic> close(int handle, {bool sendDisconnect = false}) =>
      _decode(_close(handle, sendDisconnect));

  // ---------------------------------------------------------------------------
  // 推送式传输（Android UsbManager / iOS 桥接层）
  // ---------------------------------------------------------------------------

  /// 建立推送式会话：宿主负责实际 USB 读写，协议核心只维护收发队列。
  static Map<String, dynamic> openPush({String? productName, int? vendorId, int? productId}) {
    final namePtr = productName == null ? ffi.nullptr : productName.toNativeUtf8();
    try {
      return _decode(_openPush(namePtr, vendorId ?? 0, productId ?? 0));
    } finally {
      if (namePtr != ffi.nullptr) malloc.free(namePtr);
    }
  }

  /// 宿主送入一个输入报告（十六进制字符串，可含 reportId）
  static Map<String, dynamic> feedReport(int handle, String hex) {
    final hexPtr = hex.toNativeUtf8();
    try {
      return _decode(_feedReport(handle, hexPtr));
    } finally {
      malloc.free(hexPtr);
    }
  }

  /// 取走待发送的帧：`{"ok":true,"data":{"frames":["A501009D..."],"remaining":n}}`
  static Map<String, dynamic> takeOutbound(int handle, {int max = 32}) =>
      _decode(_takeOutbound(handle, max));

  /// 宿主侧出错（设备拔出 / 端点读写失败）：让读线程立刻失败并触发断开事件
  static Map<String, dynamic> failTransport(int handle, String message) {
    final messagePtr = message.toNativeUtf8();
    try {
      return _decode(_failTransport(handle, messagePtr));
    } finally {
      malloc.free(messagePtr);
    }
  }
}
