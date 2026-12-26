import 'package:material_ui/material_ui.dart';

import '../services/mipb_controller.dart';
import 'power_bank_figure.dart';
import 'theme.dart';
import 'widgets.dart';

class ConnectHint extends StatelessWidget {
  const ConnectHint({super.key, required this.controller, this.logSliver});

  final MipbController controller;
  final Widget? logSliver;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final connecting = controller.state == LinkState.connecting;
    final failed = controller.state == LinkState.failed;
    final devices = controller.candidates;
    final compact = logSliver != null || devices.isNotEmpty;
    final steps = [
      (
        Icons.cable_rounded,
        '连接数据线',
        controller.usbSupported ? '用 OTG 数据线连接手机和充电宝。部分手机需先在设置中开启 OTG。' : '用支持数据传输的 USB 线连接电脑和充电宝。',
      ),
      (Icons.touch_app_outlined, '进入数据传输模式', '部分型号需连续快速按 8 次充电宝按键。连接后会自动读取设备信息。'),
      (
        Icons.usb_rounded,
        '确认连接接口',
        isWide(context)
            ? '在左侧「支持型号」查看指定接口。WPB0525S 使用 C1 口。'
            : '在右上角「更多」的「支持的型号」中查看指定接口。WPB0525S 使用 C1 口。',
      ),
    ];

    final panels = <Widget>[
      Card(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final side = bounds.maxWidth >= 560;
            final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
            final figure = PowerBankFigure(
              size: compact || largeText
                  ? 104
                  : side
                  ? 192
                  : 144,
            );
            final details = Column(
              crossAxisAlignment: side ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                Text(
                  '连接小米充电宝',
                  textAlign: side ? TextAlign.start : TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  controller.message ??
                      (devices.isEmpty
                          ? '连接后即可读取电量、健康度和电芯状态。'
                          : '已发现 ${devices.length} 台设备，可在下方选择要连接的充电宝。'),
                  textAlign: side ? TextAlign.left : TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    height: 1.55,
                    color: failed ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
                if (controller.boundSn != null) ...[
                  const SizedBox(height: 8),
                  Text('上次连接的设备 SN  ${controller.boundSn}', style: theme.textTheme.bodySmall),
                ],
                if (!controller.canConnect && !failed) ...[
                  const SizedBox(height: 8),
                  Text(
                    '当前平台构建未包含 USB 直连能力，请使用桥接方式连接。',
                    style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: side ? WrapAlignment.start : WrapAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: connecting ? null : () => controller.connect(),
                      child: Text(connecting ? '正在连接…' : '连接充电宝'),
                    ),
                    OutlinedButton(
                      onPressed: connecting ? null : controller.scan,
                      child: const Text('重新扫描'),
                    ),
                  ],
                ),
              ],
            );
            return Ink(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: side ? const Alignment(.53, -.04) : const Alignment(0, -.62),
                  radius: .86,
                  colors: [
                    scheme.primary.withValues(
                      alpha: theme.brightness == Brightness.dark ? .2 : .12,
                    ),
                    scheme.primary.withValues(alpha: 0),
                  ],
                ),
              ),
              padding: side
                  ? const EdgeInsets.symmetric(horizontal: 36, vertical: 24)
                  : const EdgeInsets.fromLTRB(panelInset, 12, panelInset, 20),
              child: side
                  ? Row(
                      children: [
                        Expanded(flex: 3, child: details),
                        const SizedBox(width: 20),
                        Expanded(flex: 2, child: Center(child: figure)),
                      ],
                    )
                  : Column(children: [figure, const SizedBox(height: 6), details]),
            );
          },
        ),
      ),
      if (devices.isNotEmpty)
        SectionCard(
          title: '检测到的设备（${devices.length}）',
          children: [
            for (final (i, device) in devices.indexed) ...[
              if (i > 0) const Divider(height: 24),
              _device(context, device, connecting),
            ],
          ],
        ),
      if (logSliver == null)
        SectionCard(
          title: '连接指南',
          trailing: Text('协议核心 ${controller.coreVersion}', style: theme.textTheme.bodySmall),
          children: [
            for (final (icon, title, body) in steps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: scheme.primaryContainer,
                      child: Icon(icon, size: 22, color: scheme.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: theme.textTheme.titleSmall),
                          const SizedBox(height: 4),
                          Text(body, style: theme.textTheme.bodySmall?.copyWith(height: 1.5)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(height: 24),
            Text('退出数据模式时，请在「更多」中选择「让充电宝退出数据传输模式」。', style: theme.textTheme.bodySmall),
          ],
        ),
    ];
    return CenteredContent(
      child: CustomScrollView(
        slivers: [
          pageSlivers(context, [SliverList.list(children: panels), ?logSliver]),
        ],
      ),
    );
  }

  Widget _device(BuildContext context, Map<String, dynamic> device, bool connecting) {
    final theme = Theme.of(context);
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${device['productName'] ?? '未知设备'}', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(_describe(device), style: theme.textTheme.bodySmall),
      ],
    );
    final action = FilledButton.tonal(
      onPressed: connecting ? null : () => controller.connect(path: device['path']?.toString()),
      child: Text(controller.awaitingUserSelection ? '选择并连接' : '连接'),
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final textSize = MediaQuery.textScalerOf(context).scale(14);
        if (bounds.maxWidth < textSize * (controller.awaitingUserSelection ? 25 : 21)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [details, const SizedBox(height: 12), action],
          );
        }
        return Row(
          children: [
            Icon(Icons.battery_charging_full_rounded, color: theme.colorScheme.tertiary),
            const SizedBox(width: 12),
            Expanded(child: details),
            const SizedBox(width: 12),
            action,
          ],
        );
      },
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
