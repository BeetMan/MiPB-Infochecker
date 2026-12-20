import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../ffi/mipb_ffi.dart';
import '../models/models.dart';
import 'connection_director.dart';
import 'frame_limits.dart';
import 'outbound_link.dart';
import 'record_store.dart';
import 'snapshot_json.dart';
import 'usb_bridge.dart';

enum LinkState { disconnected, connecting, connected, failed }

/// 界面状态与协议核心之间的唯一桥梁。
///
/// 所有会阻塞的 FFI 调用都放进 `Isolate.run`，界面线程不会被 HID 读写卡住。
class MipbController extends ChangeNotifier {
  // ---- 连接状态 ----
  LinkState state = LinkState.disconnected;
  String? message;
  int? handle;
  String? devicePath;
  String? deviceLabel;
  String coreVersion = '--';
  bool hidSupported = false;

  /// 演示快照模式：只查看 / 导出，不向真实设备发命令
  bool demoMode = false;

  /// Android 走 UsbManager 桥接（hidapi 不可用）
  bool get usbSupported => UsbBridge.supported;

  /// 桌面 hidapi 与 Android USB 桥接至少有一个可用
  bool get canConnect => hidSupported || usbSupported;

  // ---- 数据 ----
  Snapshot? snapshot;

  /// 「我的充电宝」与每次读取的记录（按 SN 归档，持久化到应用数据目录）
  final RecordStore records = RecordStore();
  List<SessionEvent> events = <SessionEvent>[];
  List<PowerBankModel> models = <PowerBankModel>[];
  List<Map<String, dynamic>> candidates = <Map<String, dynamic>>[];

  // ---- 选项 ----
  bool busy = false;
  bool autoRefresh = false;
  int refreshSeconds = 5;
  bool autoReconnect = true;

  Timer? _refreshTimer;
  Timer? _pollTimer;
  Timer? _reconnectTimer;
  Timer? _outboundTimer;
  StreamSubscription<UsbEvent>? _usbSubscription;
  final ConnectionDirector _director = ConnectionDirector();
  bool _refreshing = false;
  bool _pumping = false;
  bool _outboundExclusive = false;
  String? _outboundError;
  Future<void> _pumpChain = Future<void>.value();
  int _connectEpoch = 0;

  /// 最近一次成功握手的 SN，供界面提示当前绑定设备
  String? get boundSn => _director.bound?.sn;

  /// 重连时身份不明确，需要用户重新选择设备
  bool get awaitingUserSelection => _director.awaitingUserSelection;

  /// 用户拒绝 USB 授权后，自动重连不再弹窗
  bool get permissionDenied => _director.permissionDenied;

  static const int _maxEvents = 500;

  // ---------------------------------------------------------------------------
  // 初始化
  // ---------------------------------------------------------------------------

  /// 演示模式：直接载入一份真机快照 JSON（不连接设备），仅用于布局预览与截图。
  Future<void> loadDemoSnapshot(String path) async =>
      loadDemoSnapshotJson(await File(path).readAsString());

  /// 同上，但从打包资源读取（`--dart-define=MIPB_DEMO_ASSET=assets/...`）。
  Future<void> loadDemoSnapshotAsset(String assetPath) async =>
      loadDemoSnapshotJson(await rootBundle.loadString(assetPath));

  void loadDemoSnapshotJson(String raw) {
    final data = unwrapSnapshotJson(jsonDecode(raw));
    snapshot = Snapshot.fromJson(data);
    demoMode = true;
    autoRefresh = false;
    state = LinkState.connected;
    deviceLabel = '演示数据（未连接设备）';
    message = '演示模式：仅查看与导出快照，不会向真实设备发送命令';
    notifyListeners();
  }

  Map<String, dynamic> _demoBlocked([String action = '该操作']) => {
        'ok': false,
        'error': '演示模式下不能$action',
      };

  Future<void> init() async {
    try {
      final version = await Isolate.run(MipbFfi.version);
      if (version['ok'] == true) {
        final data = Map<String, dynamic>.from(version['data'] as Map);
        coreVersion = '${data['version']}';
        hidSupported = data['hid'] == true;
      } else {
        message = version['error']?.toString();
      }
    } catch (error) {
      message = '协议核心加载失败：$error';
      state = LinkState.failed;
    }

    try {
      final text = await rootBundle.loadString('assets/data/models.json');
      final decoded = jsonDecode(text);
      if (decoded is List) {
        models = decoded
            .whereType<Map>()
            .map((e) => PowerBankModel.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {
      // 型号表缺失不影响主要功能
    }

    // 读取记录仓库（失败不影响主流程）
    await records.load();

    if (hidSupported) await scan();
    if (usbSupported) await scan();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 我的充电宝 / 读取记录
  // ---------------------------------------------------------------------------

  /// 当前设备是否被标记为「我的充电宝」
  bool get isMine {
    final sn = snapshot?.device.sn;
    return sn == null ? false : records.isMine(sn);
  }

  /// 当前设备的记录（按时间正序）
  DeviceLog? get deviceLog {
    final sn = snapshot?.device.sn;
    return sn == null ? null : records.of(sn);
  }

  Future<void> setMine(bool mine, {Snapshot? target}) async {
    if (demoMode) return;
    final current = target ?? snapshot;
    if (current == null) return;
    await records.setMine(current, mine);
    notifyListeners();
  }

  /// 保存读取记录，返回相对上一条的变化（没有上一条时 previous 为空）。
  ///
  /// [target] 允许界面把失败重试绑定到首次操作的快照；未传入时使用当前快照。
  Future<RecordChange?> saveRecord({Snapshot? target}) async {
    if (demoMode) return null;
    final current = target ?? snapshot;
    if (current == null) return null;
    final change = await records.addRecord(current);
    notifyListeners();
    return change;
  }

  Future<void> deleteRecord(int index) async {
    if (demoMode) return;
    final sn = snapshot?.device.sn;
    if (sn == null) return;
    await records.deleteRecord(sn, index);
    notifyListeners();
  }

  /// 按选中的记录对象删除，重试时沿用原设备和记录。
  Future<void> deleteMatchingRecord(String sn, ReadRecord record) async {
    if (demoMode) return;
    await records.deleteMatchingRecord(sn, record);
    notifyListeners();
  }

  Future<void> clearRecords({String? deviceSn}) async {
    if (demoMode) return;
    final sn = deviceSn ?? snapshot?.device.sn;
    if (sn == null) return;
    await records.clearRecords(sn);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 连接
  // ---------------------------------------------------------------------------

  /// 扫描候选设备
  Future<void> scan() async {
    if (usbSupported) {
      await _scanUsb();
      return;
    }
    if (!hidSupported) {
      candidates = <Map<String, dynamic>>[];
      message = '当前平台没有可用的 USB 访问方式';
      notifyListeners();
      return;
    }
    try {
      final result = await Isolate.run(MipbFfi.listDevices);
      if (result['ok'] == true) {
        final data = Map<String, dynamic>.from(result['data'] as Map);
        final list = (data['devices'] as List?) ?? const [];
        candidates = list
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (candidates.isEmpty) {
          message = '未找到小米充电宝：请确认充电宝已进入数据传输模式，并使用数据线连接';
        } else {
          message = null;
        }
      } else {
        candidates = <Map<String, dynamic>>[];
        message = result['error']?.toString();
      }
    } catch (error) {
      message = '扫描设备失败：$error';
    }
    notifyListeners();
  }

  /// Android：经 UsbManager 枚举（需要手机支持 OTG，且系统已识别到充电宝的 HID 接口）
  Future<void> _scanUsb() async {
    try {
      final devices = await _listUsbWithRetry();
      candidates = devices.map((device) => device.toCandidate()).toList();
      if (candidates.isEmpty) {
        message =
            '未找到小米充电宝：请确认充电宝已进入数据传输模式，'
            '并用 OTG 数据线接到手机（部分机型需在系统设置里打开「OTG 连接」）';
      } else {
        message = null;
      }
    } catch (error) {
      candidates = <Map<String, dynamic>>[];
      message = '扫描 USB 设备失败：$error';
    }
    notifyListeners();
  }

  /// 刚插上 / 刚退出数据模式时，系统可能要过一会儿才把设备放进 deviceList
  static Future<List<UsbDeviceInfo>> _listUsbWithRetry() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      final devices = await UsbBridge.listDevices();
      if (devices.isNotEmpty || attempt == 2) return devices;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return const <UsbDeviceInfo>[];
  }

  /// 打开设备并读取全部信息。
  ///
  /// 手动连接会取消旧的重连任务。自动重连传入 [reconnect] 与原路径，
  /// 握手后必须核对 SN，确认前不发布快照。
  Future<void> connect({String? path, bool reconnect = false}) async {
    if (demoMode) {
      message = '演示模式下不能连接真实设备';
      notifyListeners();
      return;
    }
    if (!reconnect) {
      _cancelReconnect();
      if (busy) return;
      _director.beginManualConnect();
    } else if (busy) {
      return;
    } else {
      _director.beginReconnect();
    }
    busy = true;
    final epoch = ++_connectEpoch;
    state = LinkState.connecting;
    message = reconnect ? '正在恢复原设备连接…' : null;
    notifyListeners();

    String? openedPath = path;
    try {
      if (!reconnect) await scan();
      if (usbSupported) {
        openedPath = await _connectUsb(path, reconnect: reconnect);
      } else {
        openedPath = await _connectHid(path, reconnect: reconnect);
      }
      if (epoch != _connectEpoch) return;

      final hello = await _call('hello');
      if (hello['ok'] != true) {
        throw StateError(hello['error']?.toString() ?? '握手失败');
      }
      final helloData = Map<String, dynamic>.from(
        (hello['data'] as Map?) ?? const {},
      );
      final sn = helloData['sn']?.toString() ?? '';
      final expectedSn = _director.bound?.sn;
      if (reconnect && expectedSn != null && !serialMatches(expectedSn, sn)) {
        throw DeviceIdentityMismatch(expectedSn: expectedSn, actualSn: sn);
      }

      await _call('keepalive', {'start': true});

      final full = await _call('readAll', {
        'history': true,
        'tempModel': 'auto',
        'delayMs': 30,
      });
      if (full['ok'] != true) {
        throw StateError(full['error']?.toString() ?? '读取信息失败');
      }
      if (epoch != _connectEpoch) return;
      snapshot = Snapshot.fromJson(
        Map<String, dynamic>.from(full['data'] as Map),
      );

      final boundPath = openedPath ?? devicePath ?? path ?? '';
      _director.onSessionReady(
        path: boundPath,
        sn: sn.isNotEmpty ? sn : (snapshot?.device.sn ?? ''),
        candidatePaths: candidates.map(
          (device) => device['path']?.toString() ?? '',
        ),
      );
      if (boundPath.isNotEmpty) devicePath = boundPath;

      state = LinkState.connected;
      _startPolling();
      _applyAutoRefresh();
      message = null;
    } catch (error, stack) {
      debugPrint('连接失败：$error\n$stack');
      await _releaseSession(closeHandle: true);
      if (epoch != _connectEpoch) return;
      final kind = classifyConnectFailure(error, reconnect: reconnect);
      _director.onFailure(kind, path: openedPath ?? path);
      state = LinkState.failed;
      message = _failureMessage(error, kind);
      if (kind == ConnectFailureKind.permissionDenied ||
          kind == ConnectFailureKind.identityMismatch) {
        _cancelReconnect();
        if (kind == ConnectFailureKind.identityMismatch &&
            autoReconnect &&
            _director.sessionEstablished &&
            !_director.userClosed) {
          _scheduleReconnect();
        }
      } else if (autoReconnect && _director.shouldAutoReconnect) {
        _scheduleReconnect();
      }
    } finally {
      if (epoch == _connectEpoch) {
        busy = false;
        notifyListeners();
      }
    }
  }

  String _failureMessage(Object error, ConnectFailureKind kind) {
    switch (kind) {
      case ConnectFailureKind.permissionDenied:
        return '未获得 USB 访问权限。请再次手动连接并在系统弹窗中授权';
      case ConnectFailureKind.identityMismatch:
        return '$error。已关闭本地连接，请重新选择原设备';
      case ConnectFailureKind.firstConnectFailed:
      case ConnectFailureKind.recoverableLost:
        return '$error';
    }
  }

  /// 桌面端：hidapi 直连。重连必须带原路径，避免误开第一台候选设备。
  Future<String?> _connectHid(String? path, {required bool reconnect}) async {
    if (reconnect && (path == null || path.isEmpty)) {
      throw StateError('重连缺少原设备路径');
    }
    final opened = await _openHidInIsolate(path);
    if (opened['ok'] != true) {
      throw StateError(opened['error']?.toString() ?? '打开设备失败');
    }
    final data = Map<String, dynamic>.from(opened['data'] as Map);
    handle = (data['handle'] as num).toInt();
    final device = Map<String, dynamic>.from(
      (data['device'] as Map?) ?? const {},
    );
    devicePath = device['path']?.toString() ?? path;
    deviceLabel = _deviceLabel(device);
    return devicePath;
  }

  /// Android：UsbManager 打开接口 + 推送式会话
  Future<String> _connectUsb(String? path, {required bool reconnect}) async {
    final devices = await _listUsbWithRetry();
    candidates = devices.map((device) => device.toCandidate()).toList();
    if (devices.isEmpty) {
      throw StateError('未找到小米充电宝：请确认充电宝已进入数据传输模式，并用 OTG 数据线接到手机');
    }
    if (reconnect && (path == null || path.isEmpty)) {
      throw StateError('重连缺少原设备路径');
    }
    final target = path == null
        ? devices.first
        : devices.where((device) => device.name == path).firstOrNull;
    if (target == null) throw StateError('未找到指定设备：$path');

    final granted = await UsbBridge.requestPermission(
      target.name,
      prompt: _director.allowPermissionPrompt(manual: !reconnect),
    );
    if (!granted) throw const UsbPermissionDenied();

    final info = await UsbBridge.open(target.name);
    final opened = await _openPushInIsolate(info);
    if (opened['ok'] != true) {
      await UsbBridge.close();
      throw StateError(opened['error']?.toString() ?? '建立会话失败');
    }
    final data = Map<String, dynamic>.from(opened['data'] as Map);
    handle = (data['handle'] as num).toInt();
    devicePath = target.name;
    deviceLabel = _deviceLabel(<String, dynamic>{
      'productName': info['productName'],
      'vendorId': info['vendorId'],
      'productId': info['productId'],
    });

    // 宿主送来的输入报告 → 喂给协议核心；出错 / 拔出 → 让读线程立刻失败
    _usbSubscription = UsbBridge.events().listen((event) {
      final currentHandle = handle;
      if (currentHandle == null) return;
      switch (event.type) {
        case 'report':
          final hex = event.hex;
          if (hex != null && hex.isNotEmpty) {
            unawaited(_feedInIsolate(currentHandle, hex));
          }
        case 'error':
        case 'detached':
          final reason = event.message ?? 'USB 连接中断';
          unawaited(_failInIsolate(currentHandle, reason));
      }
    });

    // 协议核心写出的帧 → 交给 Kotlin 发送（保活线程也会写，所以用定时器兜底）
    _outboundExclusive = false;
    _outboundError = null;
    _outboundTimer?.cancel();
    _outboundTimer = Timer.periodic(const Duration(milliseconds: 30), (_) {
      if (_outboundExclusive) return;
      unawaited(_pumpOutbound());
    });
    return target.name;
  }

  Future<void> _waitForPumpIdle() async {
    await _pumpChain;
    while (_pumping) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// 把协议核心出站队列里的帧交给 Kotlin 发送。成功以宿主实际写完为准。
  Future<String?> _pumpOutbound() {
    final previous = _pumpChain;
    final gate = Completer<void>();
    _pumpChain = gate.future;
    return previous.then((_) => _pumpOutboundLocked()).whenComplete(() {
      if (!gate.isCompleted) gate.complete();
    });
  }

  Future<String?> _pumpOutboundLocked() async {
    final currentHandle = handle;
    if (currentHandle == null) return _outboundError;
    _pumping = true;
    try {
      final result = await _takeOutboundInIsolate(currentHandle);
      if (result['ok'] != true) {
        final error = result['error']?.toString() ?? '读取出站帧失败';
        _outboundError = error;
        return error;
      }
      final data = Map<String, dynamic>.from(result['data'] as Map);
      final frames = (data['frames'] as List?) ?? const [];
      for (final frame in frames.whereType<String>()) {
        try {
          await UsbBridge.write(frame);
        } catch (error) {
          final message = '发送失败：$error';
          _outboundError = message;
          await _failInIsolate(currentHandle, message);
          if (shouldEnterDeviceLostAfterWriteFailure(
            connected: state == LinkState.connected,
            writeError: message,
          )) {
            _onDeviceLost(message);
          }
          return message;
        }
      }
      return null;
    } catch (error) {
      final message = '发送失败：$error';
      _outboundError = message;
      return message;
    } finally {
      _pumping = false;
    }
  }

  Future<void> _teardownUsb() async {
    _outboundExclusive = false;
    _outboundTimer?.cancel();
    _outboundTimer = null;
    final subscription = _usbSubscription;
    _usbSubscription = null;
    if (subscription != null) await subscription.cancel();
    if (usbSupported) await UsbBridge.close();
  }

  /// 关闭连接。普通断开不发送 0x05；退出数据模式请走 [exitDataMode]。
  Future<void> disconnect({bool exitDataMode = false}) async {
    if (demoMode) return;
    if (exitDataMode) {
      await this.exitDataMode();
      return;
    }
    _director.onManualDisconnect();
    _connectEpoch++;
    _cancelReconnect();
    _stopTimers();
    await _releaseSession(closeHandle: true, sendDisconnect: false);
    state = LinkState.disconnected;
    snapshot = null;
    busy = false;
    message = null;
    notifyListeners();
  }

  /// 释放句柄、USB 订阅和出站定时器。身份不匹配时只关本地连接，不发送 0x05。
  Future<void> _releaseSession({
    required bool closeHandle,
    bool sendDisconnect = false,
  }) async {
    _stopPollingAndRefresh();
    final currentHandle = handle;
    handle = null;
    if (closeHandle && currentHandle != null) {
      try {
        await _closeInIsolate(currentHandle, sendDisconnect);
      } catch (_) {
        // 设备可能已拔出
      }
    }
    await _teardownUsb();
    _outboundError = null;
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _stopPollingAndRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  /// 让充电宝退出数据传输模式（连按 8 次按键也可退出）。
  ///
  /// 推送式会话必须两步关闭：停止保活、发送 0x05、等宿主写完，再 close(false)。
  /// 成功依据是传输写入完成，不是出站队列收下帧。
  Future<bool> exitDataMode() async {
    if (demoMode) {
      message = '演示模式下不能让设备退出数据传输模式';
      notifyListeners();
      return false;
    }
    final currentHandle = handle;
    if (currentHandle == null) return false;
    busy = true;
    notifyListeners();
    try {
      if (usbSupported) {
        _outboundExclusive = true;
        _outboundTimer?.cancel();
        _outboundTimer = null;
        await _waitForPumpIdle();
        if (_outboundError != null) {
          message = _outboundError;
          return false;
        }
      }
      final stopped = await _call('keepalive', {'start': false});
      if (stopped['ok'] != true) {
        message = stopped['error']?.toString() ?? '停止保活失败';
        return false;
      }
      final sent = await _call('sendCommand', {'cmd': '0x05'});
      if (sent['ok'] != true || _outboundError != null) {
        message = sent['error']?.toString() ?? _outboundError ?? '断开命令发送失败';
        return false;
      }
      if (usbSupported) {
        final pumpError = await _pumpOutbound();
        if (pumpError != null || _outboundError != null) {
          message = pumpError ?? _outboundError;
          return false;
        }
      }
      await disconnect();
      message = '已通知充电宝退出数据传输模式';
      notifyListeners();
      return true;
    } finally {
      if (usbSupported &&
          handle != null &&
          _outboundTimer == null &&
          state == LinkState.connected) {
        _outboundExclusive = false;
        _outboundTimer = Timer.periodic(const Duration(milliseconds: 30), (_) {
          if (_outboundExclusive) return;
          unawaited(_pumpOutbound());
        });
      }
      busy = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // 读取
  // ---------------------------------------------------------------------------

  /// 重新读取全部信息
  Future<void> refresh() async {
    if (demoMode || handle == null || _refreshing) return;
    _refreshing = true;
    busy = true;
    notifyListeners();
    try {
      final result = await _call('readAll', {
        'history': true,
        'tempModel': 'auto',
        'delayMs': 30,
      });
      if (result['ok'] == true) {
        snapshot = Snapshot.fromJson(
          Map<String, dynamic>.from(result['data'] as Map),
        );
        message = null;
      } else {
        message = result['error']?.toString();
        _handleCallFailure(result);
      }
    } finally {
      _refreshing = false;
      busy = false;
      notifyListeners();
    }
  }

  void setAutoRefresh(bool enabled) {
    if (demoMode) {
      autoRefresh = false;
      notifyListeners();
      return;
    }
    autoRefresh = enabled;
    _applyAutoRefresh();
    notifyListeners();
  }

  void setRefreshSeconds(int seconds) {
    refreshSeconds = seconds.clamp(2, 60);
    _applyAutoRefresh();
    notifyListeners();
  }

  void _applyAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    if (autoRefresh && state == LinkState.connected) {
      _refreshTimer = Timer.periodic(
        Duration(seconds: refreshSeconds),
        (_) => refresh(),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // 调试台
  // ---------------------------------------------------------------------------

  /// 发送命令并等待响应
  Future<Map<String, dynamic>> request(
    int cmd,
    String payloadHex, {
    int? timeoutMs,
    int? retries,
  }) async {
    if (demoMode) return _demoBlocked('向设备发送命令');
    if (cmd == 0x05) {
      final ok = await exitDataMode();
      return ok
          ? {
              'ok': true,
              'data': {'sent': true, 'exited': true},
            }
          : {'ok': false, 'error': message ?? '断开命令发送失败'};
    }
    final invalid = validateCommandPayload(payloadHex);
    if (invalid != null) return {'ok': false, 'error': invalid};
    final args = <String, dynamic>{'cmd': cmd, 'payloadHex': payloadHex};
    if (timeoutMs != null) args['timeoutMs'] = timeoutMs;
    if (retries != null) args['retries'] = retries;
    final result = await _call('request', args);
    _handleCallFailure(result);
    await _drainEvents();
    notifyListeners();
    return result;
  }

  /// 只发送不等待响应（心跳、断开命令）
  Future<Map<String, dynamic>> sendCommand(int cmd, String payloadHex) async {
    if (demoMode) return _demoBlocked('向设备发送命令');
    if (cmd == 0x05) {
      final ok = await exitDataMode();
      return ok
          ? {
              'ok': true,
              'data': {'sent': true, 'exited': true},
            }
          : {'ok': false, 'error': message ?? '断开命令发送失败'};
    }
    final invalid = validateCommandPayload(payloadHex);
    if (invalid != null) return {'ok': false, 'error': invalid};
    final result = await _call('sendCommand', {
      'cmd': cmd,
      'payloadHex': payloadHex,
    });
    _handleCallFailure(result);
    await _drainEvents();
    notifyListeners();
    return result;
  }

  /// 发送完整原始帧（十六进制）
  Future<Map<String, dynamic>> sendRaw(String hex) async {
    if (demoMode) return _demoBlocked('向设备发送命令');
    final invalid = validateRawFrame(hex);
    if (invalid != null) return {'ok': false, 'error': invalid};
    final result = await _call('sendRaw', {'hex': hex});
    _handleCallFailure(result);
    await _drainEvents();
    notifyListeners();
    return result;
  }

  /// 预览某个命令的帧内容（不发送）
  Future<Map<String, dynamic>> buildFrame(int cmd, String payloadHex) {
    if (demoMode) return Future.value(_demoBlocked('预览真实设备帧'));
    final invalid = cmd == 0x00 ? null : validateCommandPayload(payloadHex);
    if (invalid != null) return Future.value({'ok': false, 'error': invalid});
    return _call('buildFrame', {'cmd': cmd, 'payloadHex': payloadHex});
  }

  void clearEvents() {
    events = <SessionEvent>[];
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // 导出
  // ---------------------------------------------------------------------------

  /// 导出当前快照为 JSON 文件，返回保存路径
  Future<String?> exportSnapshot() async {
    final current = snapshot;
    if (current == null) return null;
    final directory = _exportDirectory();
    if (directory == null) return null;
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final file = File('${directory.path}/mipb-snapshot-$stamp.json');
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(current.json),
    );
    return file.path;
  }

  String snapshotJson() {
    final current = snapshot;
    if (current == null) return '';
    return const JsonEncoder.withIndent('  ').convert(current.json);
  }

  Directory? _exportDirectory() {
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final candidates = <Directory>[
      if (home != null) Directory('$home/Desktop'),
      if (home != null) Directory('$home/Documents'),
      Directory.systemTemp,
    ];
    for (final directory in candidates) {
      if (directory.existsSync()) return directory;
    }
    return Directory.current;
  }

  // ---------------------------------------------------------------------------
  // 后台 Isolate 调用
  //
  // 每个 `Isolate.run` 都单独放在一个方法里：Dart 的闭包共享外层函数的上下文，
  // 如果同一方法里还有捕获 `this` 的闭包（定时器、事件监听），`this` 会被一起打包，
  // 而控制器持有 Timer，属于不可发送对象，Isolate 会直接抛
  // “Illegal argument in isolate message: object is unsendable - Class: _Timer”。
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> _callInIsolate(
    int handle,
    String method,
    Map<String, dynamic>? args,
  ) => Isolate.run(() => MipbFfi.call(handle, method, args));

  static Future<Map<String, dynamic>> _openHidInIsolate(String? path) =>
      Isolate.run(() => MipbFfi.open(path: path));

  static Future<Map<String, dynamic>> _openPushInIsolate(
    Map<String, dynamic> info,
  ) => Isolate.run(
    () => MipbFfi.openPush(
      productName: info['productName']?.toString(),
      vendorId: (info['vendorId'] as num?)?.toInt(),
      productId: (info['productId'] as num?)?.toInt(),
    ),
  );

  static Future<Map<String, dynamic>> _feedInIsolate(int handle, String hex) =>
      Isolate.run(() => MipbFfi.feedReport(handle, hex));

  static Future<Map<String, dynamic>> _takeOutboundInIsolate(int handle) =>
      Isolate.run(() => MipbFfi.takeOutbound(handle, max: 16));

  static Future<Map<String, dynamic>> _failInIsolate(
    int handle,
    String reason,
  ) => Isolate.run(() => MipbFfi.failTransport(handle, reason));

  static Future<Map<String, dynamic>> _drainInIsolate(int handle) =>
      Isolate.run(() => MipbFfi.drainEvents(handle, max: 200));

  static Future<Map<String, dynamic>> _closeInIsolate(
    int handle,
    bool sendDisconnect,
  ) => Isolate.run(() => MipbFfi.close(handle, sendDisconnect: sendDisconnect));

  // ---------------------------------------------------------------------------
  // 内部：轮询、事件、失败处理
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> _call(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    final currentHandle = handle;
    if (currentHandle == null) return {'ok': false, 'error': '尚未连接设备'};
    final result = await _callInIsolate(currentHandle, method, args);
    // Android：调用里排队的帧要立刻交给宿主发出去（只发不等的命令尤其重要）
    String? pumpError;
    if (usbSupported && method != 'status') {
      pumpError = await _pumpOutbound();
    }
    return mergeOutboundCallResult(
      method: method,
      rustResult: result,
      pumpError: pumpError,
      outboundError: _outboundError,
    );
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 400), (_) async {
      await _drainEvents();
      if (handle != null) await _checkStatus();
    });
  }

  void _stopTimers() {
    _stopPollingAndRefresh();
    _cancelReconnect();
  }

  Future<void> _drainEvents() async {
    final currentHandle = handle;
    if (currentHandle == null) return;
    try {
      final result = await _drainInIsolate(currentHandle);
      if (result['ok'] != true) return;
      final data = Map<String, dynamic>.from(result['data'] as Map);
      final list = (data['events'] as List?) ?? const [];
      if (list.isEmpty) return;
      final parsed = list
          .whereType<Map>()
          .map((e) => SessionEvent.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      events = <SessionEvent>[...events, ...parsed];
      if (events.length > _maxEvents) {
        events = events.sublist(events.length - _maxEvents);
      }
      notifyListeners();
    } catch (_) {
      // 事件读取失败不影响主流程
    }
  }

  Future<void> _checkStatus() async {
    final result = await _call('status');
    if (!rustSessionDisconnected(result)) return;
    final reason = _outboundError ?? disconnectReasonFromStatus(result);
    _onDeviceLost(reason);
  }

  void _handleCallFailure(Map<String, dynamic> result) {
    if (result['ok'] == true) return;
    if (result['aborted'] == true) {
      _onDeviceLost(result['error']?.toString() ?? '设备已断开');
    }
  }

  void _onDeviceLost(String reason) {
    if (state != LinkState.connected) return;
    _director.onUnexpectedLoss();
    state = LinkState.disconnected;
    snapshot = null;
    message = '$reason（充电宝可能已拔出或退出数据传输模式）';
    notifyListeners();
    unawaited(_finishDeviceLost());
  }

  Future<void> _finishDeviceLost() async {
    await _releaseSession(closeHandle: true);
    if (autoReconnect && _director.shouldAutoReconnect) _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_reconnectTimer != null) return;
    _reconnectTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_tryReconnect());
    });
  }

  Future<void> _tryReconnect() async {
    if (state == LinkState.connected || !_director.shouldAutoReconnect) {
      _cancelReconnect();
      return;
    }
    if (busy) return;
    final bound = _director.bound;
    if (bound == null) {
      _cancelReconnect();
      return;
    }

    await scan();
    final decision = chooseReconnectTarget(
      bound: bound,
      candidates: [
        for (final device in candidates)
          DeviceCandidate(
            path: device['path']?.toString() ?? '',
            permission: device['permission'] != false,
          ),
      ],
      rejectedPaths: _director.rejectedPaths,
    );

    switch (decision.action) {
      case ReconnectAction.waitForDevice:
        _director.onWaitForDevice();
        message = '原设备已断开，正在等待其重新出现。其他充电宝不会接管当前会话';
        notifyListeners();
        return;
      case ReconnectAction.waitForUser:
        _director.onWaitForUser();
        message = '原设备路径已变化且身份不明确，请手动选择要连接的充电宝';
        notifyListeners();
        return;
      case ReconnectAction.connect:
        final path = decision.path;
        if (path == null || path.isEmpty) return;
        await connect(path: path, reconnect: true);
        if (state == LinkState.connected) _cancelReconnect();
    }
  }

  String _deviceLabel(Map<String, dynamic> device) {
    final name = device['productName']?.toString();
    final vendorId = device['vendorId'];
    final productId = device['productId'];
    final ids = (vendorId is num && productId is num)
        ? 'VID 0x${vendorId.toInt().toRadixString(16).padLeft(4, '0').toUpperCase()}'
              ' / PID 0x${productId.toInt().toRadixString(16).padLeft(4, '0').toUpperCase()}'
        : '';
    return [
      if (name != null && name.isNotEmpty) name,
      if (ids.isNotEmpty) ids,
    ].join(' · ');
  }

  @override
  void dispose() {
    _director.onManualDisconnect();
    _connectEpoch++;
    _stopTimers();
    final currentHandle = handle;
    handle = null;
    if (currentHandle != null) {
      unawaited(_closeInIsolate(currentHandle, false));
    }
    unawaited(_teardownUsb());
    super.dispose();
  }
}
