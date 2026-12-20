import 'package:material_ui/material_ui.dart';

import '../services/mipb_controller.dart';
import 'widgets.dart';

/// 未连接时的提示卡片（含连接按钮与候选设备列表）
class ConnectHint extends StatelessWidget {
  const ConnectHint({super.key, required this.controller, this.compact = false});

  final MipbController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final connecting = controller.state == LinkState.connecting;

    return CenteredContent(
      maxWidth: 720,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 24),
        children: [
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.usb, size: 28, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('连接小米充电宝', style: theme.textTheme.titleLarge),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    controller.usbSupported
                        ? '用 OTG 数据线把充电宝接到手机，并让它进入「数据传输模式」'
                            '（部分型号需要连按 8 次按键）。连接后会自动握手并读取全部信息。'
                        : '用数据线把充电宝接到电脑，并让它进入「数据传输模式」'
                            '（部分型号需要连按 8 次按键）。连接后会自动握手并读取全部信息。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (controller.boundSn != null &&
                      controller.state != LinkState.connected) ...[
                    const SizedBox(height: 12),
                    Text(
                      '上次连接的设备 SN：${controller.boundSn}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (controller.message != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline, size: 18, color: theme.colorScheme.error),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              controller.message!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onErrorContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: connecting ? null : () => controller.connect(),
                        icon: connecting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.link),
                        label: Text(connecting ? '正在连接…' : '连接充电宝'),
                      ),
                      OutlinedButton.icon(
                        onPressed: connecting ? null : () => controller.scan(),
                        icon: const Icon(Icons.search),
                        label: const Text('重新扫描'),
                      ),
                    ],
                  ),
                  if (!controller.canConnect) ...[
                    const SizedBox(height: 12),
                    Text(
                      '当前平台构建未包含 USB 直连能力（桌面端需要 hidapi，'
                      'Android 需要 UsbManager 插件），请使用桥接方式连接。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (controller.candidates.isNotEmpty)
            SectionCard(
              title: '检测到的设备（${controller.candidates.length}）',
              icon: Icons.devices,
              children: [
                for (final device in controller.candidates)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.battery_charging_full),
                    title: Text('${device['productName'] ?? '未知设备'}'),
                    subtitle: Text(_describe(device)),
                    trailing: FilledButton.tonal(
                      onPressed: connecting
                          ? null
                          : () => controller.connect(path: device['path']?.toString()),
                      child: Text(controller.awaitingUserSelection ? '选择并连接' : '连接'),
                    ),
                  ),
              ],
            ),
          if (!compact)
            SectionCard(
              title: '使用提示',
              icon: Icons.help_outline,
              children: [
                KeyValueRow(
                  label: '支持型号',
                  value: isWide(context)
                      ? '见左侧导航栏「支持型号」（含 WPB0525S 等）'
                      : '见右上角菜单「支持的型号」（含 WPB0525S 等）',
                ),
                const KeyValueRow(label: '数据模式', value: '充电宝进入数据传输模式后才会出现在设备列表'),
                const KeyValueRow(label: '退出数据模式', value: '连接后可点击右上角菜单「让充电宝退出数据传输模式」'),
                KeyValueRow(label: '协议核心', value: 'Rust mipb-core ${controller.coreVersion}'),
              ],
            ),
        ],
      ),
    );
  }

  String _describe(Map<String, dynamic> device) {
    final vendorId = device['vendorId'];
    final productId = device['productId'];
    final usagePage = device['usagePage'];
    final parts = <String>[
      if (device['path'] != null) device['path'].toString(),
      if (vendorId is num && productId is num)
        'VID 0x${vendorId.toInt().toRadixString(16).toUpperCase()} / '
            'PID 0x${productId.toInt().toRadixString(16).toUpperCase()}',
      if (usagePage is num) 'usagePage 0x${usagePage.toInt().toRadixString(16).toUpperCase()}',
      if (device['permission'] == false) '未授权',
      if (device['permission'] == true) '已授权',
    ];
    return parts.join(' · ');
  }
}
