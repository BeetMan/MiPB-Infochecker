import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/mipb_controller.dart';
import 'about_page.dart';
import 'cells_tab.dart';
import 'console_tab.dart';
import 'layout_sync.dart';
import 'models_tab.dart';
import 'overview_tab.dart';
import 'records_tab.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

const String _demoAsset = String.fromEnvironment('MIPB_DEMO_ASSET');

class _HomeShellState extends State<HomeShell> {
  final MipbController controller = MipbController();
  final GlobalKey _boundaryKey = GlobalKey();

  /// 手机：三个页签可左右滑动（PageView）；宽屏：左侧导航栏 + IndexedStack
  final PageController _pageController = PageController();
  int _index = 0;
  bool _wide = false;

  @override
  void initState() {
    super.initState();
    // 自测模式：MIPB_SELFTEST_OUT=/path/shot.png 时自动连接、截图后退出
    final selfTestOut = Platform.environment['MIPB_SELFTEST_OUT'];
    if (selfTestOut == null || selfTestOut.isEmpty) {
      unawaited(_bootstrap());
    } else {
      _runSelfTest(selfTestOut);
    }
  }

  Future<void> _bootstrap() async {
    await controller.init();
    // 初始化完成后再加载演示数据。桌面读 MIPB_DEMO_FIXTURE，移动端保留 MIPB_DEMO_ASSET。
    if (_demoAsset.isNotEmpty) {
      await controller.loadDemoSnapshotAsset(_demoAsset);
      return;
    }
    final demo = Platform.environment['MIPB_DEMO_FIXTURE'];
    if (demo != null && demo.isNotEmpty) {
      await controller.loadDemoSnapshot(demo);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    controller.dispose();
    super.dispose();
  }

  /// 切换页签：手机滑动到目标页，宽屏直接切索引
  Future<void> _select(int index) async {
    if (index == _index) return;
    if (_wide) {
      setState(() => _index = index);
      return;
    }
    setState(() => _index = index);
    if (_pageController.hasClients) {
      await _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// 手机三个页签：概览（含异常记录）/ 电芯 / 调试台
  static const List<_Destination> _phoneDestinations = [
    _Destination('概览', '概览', Icons.dashboard_outlined, Icons.dashboard),
    _Destination('电芯', '电芯', Icons.grid_view_outlined, Icons.grid_view),
    _Destination('调试台', '调试', Icons.terminal, Icons.terminal),
  ];

  /// 宽屏多一个「支持型号」：手机端它收在右上角菜单里
  static const List<_Destination> _wideDestinations = [
    ..._phoneDestinations,
    _Destination('支持型号', '型号', Icons.devices_outlined, Icons.devices),
  ];

  Widget _pages() {
    final pages = [
      OverviewTab(controller: controller),
      CellsTab(controller: controller),
      ConsoleTab(controller: controller),
      if (_wide) ModelsTab(controller: controller),
    ];
    if (_wide) {
      return IndexedStack(index: _index, children: pages);
    }
    return PageView(
      controller: _pageController,
      onPageChanged: (index) => setState(() => _index = index),
      children: pages,
    );
  }

  Future<void> _runSelfTest(String outPath) async {
    await controller.init();
    final demo = Platform.environment['MIPB_DEMO_FIXTURE'];
    if (_demoAsset.isNotEmpty) {
      await controller.loadDemoSnapshotAsset(_demoAsset);
    } else if (demo != null && demo.isNotEmpty) {
      await controller.loadDemoSnapshot(demo);
    } else {
      await controller.connect();
    }
    await Future<void>.delayed(const Duration(seconds: 2));
    final base = outPath.endsWith('.png')
        ? outPath.substring(0, outPath.length - 4)
        : outPath;
    await _capture('$base.png');
    for (final (index, name) in const [
      (1, 'cells'),
      (2, 'console'),
      (3, 'models'),
    ]) {
      if (index == 3 && !_wide) break;
      await _select(index);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      await _capture('$base-$name.png');
    }
    exit(0);
  }

  Future<void> _capture(String path) async {
    try {
      final boundary = _boundaryKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return;
      await File(path).writeAsBytes(data.buffer.asUint8List());
    } catch (error) {
      stderr.writeln('自测截图失败：$error');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _openMine() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => MyPowerBanksPage(controller: controller),
      ),
    );
  }

  void _openModels() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('支持的型号')),
          body: ModelsTab(controller: controller),
        ),
      ),
    );
  }

  Future<void> _export({required bool redacted}) async {
    try {
      final text = controller.snapshotJson(redacted: redacted);
      if (text.isEmpty) {
        _toast('当前没有可导出的数据');
        return;
      }
      final stamp = DateTime.now().toIso8601String().split('.').first.replaceAll(':', '-');
      final kind = redacted ? 'redacted' : 'snapshot';
      final uri = await FilePicker.saveFile(
        fileName: 'mipb-$kind-$stamp.json',
        bytes: utf8.encode(text),
        mimeType: 'application/json',
        dialogTitle: redacted ? '保存脱敏 JSON' : '保存完整 JSON',
      );
      if (uri == null) return;
      _toast(uri.isScheme('file') ? '已保存到 ${uri.toFilePath()}' : 'JSON 文件已保存');
    } catch (error) {
      _toast('导出失败，请检查保存位置和写入权限。$error');
    }
  }

  Future<void> _copyJson() async {
    final text = controller.snapshotJson();
    if (text.isEmpty) {
      _toast('当前没有可复制的数据');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    _toast('已复制完整 JSON 到剪贴板');
  }

  Future<void> _exitDataMode() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('让充电宝退出数据传输模式？'),
        content: const Text('将发送断开命令并关闭连接。退出后需要重新进入数据传输模式才能再次读取。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('发送断开命令'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await controller.exitDataMode();
    _toast(ok ? '已通知充电宝退出数据传输模式' : (controller.message ?? '断开命令发送失败'));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final connected = controller.state == LinkState.connected;
        final demo = controller.demoMode;
        final busy = controller.busy;
        final theme = Theme.of(context);
        // 手机竖屏：标题与连接按钮都放不下完整文字，改为缩放/纯图标
        final wide = isWideLayout(MediaQuery.sizeOf(context).width);
        _syncLayout(wide);

        return RepaintBoundary(
          key: _boundaryKey,
          child: Scaffold(
            appBar: AppBar(
              // 手机上放不下小字，只留标题；宽屏才显示设备 / 连接状态
              title: wide
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('MiPB InfoChecker'),
                        Text(
                          _subtitle(connected, demo),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    )
                  : const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('MiPB InfoChecker'),
                    ),
              actions: [
                IconButton(
                  tooltip: '刷新全部信息',
                  onPressed: connected && !busy && !demo ? controller.refresh : null,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: controller.autoRefresh
                      ? '实时刷新：开（每 ${controller.refreshSeconds} 秒）'
                      : '实时刷新：关',
                  onPressed: connected && !demo
                      ? () {
                          controller.setAutoRefresh(!controller.autoRefresh);
                          _toast(controller.autoRefresh
                              ? '已开启实时刷新（每 ${controller.refreshSeconds} 秒）'
                              : '已关闭实时刷新');
                        }
                      : null,
                  icon: Icon(
                    controller.autoRefresh ? Icons.timer : Icons.timer_outlined,
                    color: controller.autoRefresh ? theme.colorScheme.primary : null,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: '更多',
                  onSelected: _onMenu,
                  itemBuilder: (context) => [
                    const PopupMenuItem(
                      value: 'mine',
                      child: Text('我的充电宝'),
                    ),
                    if (!wide) ...[
                      const PopupMenuItem(
                        value: 'models',
                        child: Text('支持的型号'),
                      ),
                    ],
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'export',
                      child: Text('导出完整 JSON'),
                    ),
                    const PopupMenuItem(
                      value: 'redacted',
                      child: Text('导出脱敏 JSON（反馈用）'),
                    ),
                    const PopupMenuItem(
                      value: 'copy',
                      child: Text('复制完整 JSON 到剪贴板'),
                    ),
                    const PopupMenuDivider(),
                    for (final seconds in const [2, 5, 10, 30])
                      PopupMenuItem(
                        value: 'interval-$seconds',
                        child: Row(
                          children: [
                            Icon(
                              controller.refreshSeconds == seconds
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Text('刷新间隔 $seconds 秒'),
                          ],
                        ),
                      ),
                    if (!demo) ...[
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'exit-data-mode',
                        child: Text('让充电宝退出数据传输模式'),
                      ),
                    ],
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: 'about',
                      child: Text('关于'),
                    ),
                  ],
                ),
                if (wide) ...[
                  const SizedBox(width: 4),
                  if (connected && !demo)
                    TextButton.icon(
                      onPressed: busy ? null : () => controller.disconnect(),
                      icon: const Icon(Icons.link_off),
                      label: const Text('断开'),
                    )
                  else if (!demo)
                    FilledButton.tonalIcon(
                      onPressed: busy ? null : () => controller.connect(),
                      icon: const Icon(Icons.link),
                      label: const Text('连接'),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Text('演示模式'),
                    ),
                ],
                const SizedBox(width: 8),
              ],
            ),
            // 手机：底部导航栏（拇指可达）+ 可左右滑动；宽屏：左侧导航栏 + 内容区
            body: Column(
              children: [
                if (demo)
                  Material(
                    color: theme.colorScheme.secondaryContainer,
                    child: const SizedBox(
                      width: double.infinity,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Text('演示模式：未连接设备，仅查看与导出快照'),
                      ),
                    ),
                  ),
                Expanded(
                  child: wide
                      ? Row(
                          children: [
                            NavigationRail(
                              selectedIndex: _index,
                              onDestinationSelected: _select,
                              labelType: NavigationRailLabelType.all,
                              destinations: [
                                for (final destination in _wideDestinations)
                                  NavigationRailDestination(
                                    icon: Icon(destination.icon),
                                    selectedIcon: Icon(destination.selectedIcon),
                                    label: Text(destination.label),
                                  ),
                              ],
                            ),
                            const VerticalDivider(width: 1, thickness: 1),
                            Expanded(child: _pages()),
                          ],
                        )
                      : _pages(),
                ),
              ],
            ),
            bottomNavigationBar: wide
                ? null
                : NavigationBar(
                    selectedIndex: _index,
                    onDestinationSelected: _select,
                    destinations: [
                      for (final destination in _phoneDestinations)
                        NavigationDestination(
                          icon: Icon(destination.icon),
                          selectedIcon: Icon(destination.selectedIcon),
                          label: destination.shortLabel,
                        ),
                    ],
                  ),
            // 手机：连接 / 断开做成 FAB，放在拇指可达的右下角
            floatingActionButton: wide || demo
                ? null
                : (connected
                    ? FloatingActionButton(
                        tooltip: '断开',
                        backgroundColor: theme.colorScheme.secondaryContainer,
                        foregroundColor: theme.colorScheme.onSecondaryContainer,
                        onPressed: busy ? null : () => controller.disconnect(),
                        child: const Icon(Icons.link_off),
                      )
                    : FloatingActionButton.extended(
                        onPressed: busy ? null : () => controller.connect(),
                        icon: const Icon(Icons.link),
                        label: const Text('连接'),
                      )),
          ),
        );
      },
    );
  }

  void _syncLayout(bool wide) {
    if (wide == _wide) return;
    final nextIndex = syncedPageIndex(index: _index, wide: wide);
    _wide = wide;
    _index = nextIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _wide) return;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(_index);
      }
    });
  }

  String _subtitle(bool connected, bool demo) {
    if (demo) {
      final sn = controller.snapshot?.device.sn;
      return sn == null ? '演示数据（未连接设备）' : '演示数据（未连接设备） · SN $sn';
    }
    if (connected) {
      final device = controller.deviceLabel ?? '已连接';
      final snapshot = controller.snapshot;
      final sn = snapshot?.device.sn;
      return sn == null ? device : '$device · SN $sn';
    }
    return switch (controller.state) {
      LinkState.connecting => '正在连接…',
      LinkState.failed => controller.message ?? '连接失败',
      _ => '未连接 · 协议核心 ${controller.coreVersion}',
    };
  }

  void _onMenu(String value) {
    switch (value) {
      case 'mine':
        _openMine();
      case 'models':
        _openModels();
      case 'export':
        _export(redacted: false);
      case 'redacted':
        _export(redacted: true);
      case 'copy':
        _copyJson();
      case 'exit-data-mode':
        _exitDataMode();
      case 'about':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AboutPage(controller: controller),
          ),
        );
      default:
        if (value.startsWith('interval-')) {
          final seconds = int.tryParse(value.substring('interval-'.length));
          if (seconds != null) {
            controller.setRefreshSeconds(seconds);
            _toast('刷新间隔已设为 $seconds 秒');
          }
        }
    }
  }
}

class _Destination {
  const _Destination(this.label, this.shortLabel, this.icon, this.selectedIcon);

  final String label;
  final String shortLabel;
  final IconData icon;
  final IconData selectedIcon;
}
