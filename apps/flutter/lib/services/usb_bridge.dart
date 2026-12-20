import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'usb_write.dart';

/// Android 侧 USB HID 桥接（Kotlin 插件 `net.mieco.mipb/usb`）。
///
/// 桌面端不需要它（Rust + hidapi 直连）。Android 上 hidapi 用不了，
/// 由 Kotlin 用 `UsbManager` 打开充电宝的 HID 接口、读中断端点、写输出报告；
/// Dart 侧把收到的报告喂给协议核心，把待发送的帧交给 Kotlin。
class UsbDeviceInfo {
  const UsbDeviceInfo({
    required this.name,
    required this.vendorId,
    required this.productId,
    required this.productName,
    this.permission = false,
  });

  factory UsbDeviceInfo.fromMap(Map<dynamic, dynamic> map) => UsbDeviceInfo(
        name: map['name']?.toString() ?? '',
        vendorId: (map['vendorId'] as num?)?.toInt() ?? 0,
        productId: (map['productId'] as num?)?.toInt() ?? 0,
        productName: map['productName']?.toString() ?? 'USB 设备',
        permission: map['permission'] == true,
      );

  /// `UsbDevice.getDeviceName()`，例如 `/dev/bus/usb/001/002`
  final String name;
  final int vendorId;
  final int productId;
  final String productName;
  final bool permission;

  Map<String, dynamic> toCandidate() => <String, dynamic>{
        'path': name,
        'productName': productName,
        'vendorId': vendorId,
        'productId': productId,
        'permission': permission,
      };
}

/// 宿主事件：输入报告 / 读写失败 / 设备拔出
class UsbEvent {
  const UsbEvent({required this.type, this.hex, this.message});

  factory UsbEvent.fromMap(Map<dynamic, dynamic> map) => UsbEvent(
        type: map['type']?.toString() ?? 'error',
        hex: map['hex']?.toString(),
        message: map['message']?.toString(),
      );

  final String type;
  final String? hex;
  final String? message;
}

class UsbBridge {
  UsbBridge._();

  static const MethodChannel _method = MethodChannel('net.mieco.mipb/usb');
  static const EventChannel _events = EventChannel('net.mieco.mipb/usb/events');

  /// 只有 Android 走这条路径
  static bool get supported => Platform.isAndroid;

  static Future<List<UsbDeviceInfo>> listDevices() async {
    if (!supported) return const <UsbDeviceInfo>[];
    final raw = await _method.invokeMethod<List<dynamic>>('listDevices');
    return (raw ?? const [])
        .whereType<Map>()
        .map((e) => UsbDeviceInfo.fromMap(e))
        .where((device) => device.name.isNotEmpty)
        .toList();
  }

  /// 当前是否已获得该设备的 USB 权限（不会弹窗）
  static Future<bool> hasPermission(String name) async {
    if (!supported) return false;
    final devices = await listDevices();
    return devices.any((device) => device.name == name && device.permission);
  }

  /// 申请 USB 权限。 [prompt] 为 false 时只查询现有授权，不弹出系统对话框。
  static Future<bool> requestPermission(String name, {bool prompt = true}) async {
    if (!supported) return false;
    if (!prompt) return hasPermission(name);
    return await _method.invokeMethod<bool>('requestPermission', {
          'name': name,
          'prompt': true,
        }) ??
        false;
  }

  /// 打开设备、声明 HID 接口并启动读线程
  static Future<Map<String, dynamic>> open(String name) async {
    final raw = await _method.invokeMethod<Map<dynamic, dynamic>>('open', {'name': name});
    return Map<String, dynamic>.from(raw ?? const {});
  }

  /// 发送一个输出报告（十六进制，已补零到 32 字节）。短写视为失败。
  static Future<Map<String, dynamic>> write(String hex) async {
    final raw = await _method.invokeMethod<Map<dynamic, dynamic>>('write', {'hex': hex});
    final result = Map<String, dynamic>.from(raw ?? const {});
    final invalid = validateUsbWriteResult(result, hex);
    if (invalid != null) {
      throw StateError(invalid);
    }
    return result;
  }

  static Future<void> close() async {
    if (!supported) return;
    try {
      await _method.invokeMethod<bool>('close');
    } catch (_) {
      // 设备可能已拔出
    }
  }

  static Stream<UsbEvent> events() {
    if (!supported) return const Stream<UsbEvent>.empty();
    return _events.receiveBroadcastStream().map((raw) {
      if (raw is Map) return UsbEvent.fromMap(raw);
      return const UsbEvent(type: 'error', message: '无法识别的 USB 事件');
    });
  }
}
