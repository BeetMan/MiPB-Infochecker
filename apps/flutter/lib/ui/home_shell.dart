import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';

import '../services/mipb_controller.dart';
import 'about_page.dart';
import 'cells_tab.dart';
import 'console_tab.dart';
import 'layout_sync.dart';
import 'models_tab.dart';
import 'overview_tab.dart';
import 'page_tabs.dart';
import 'records_tab.dart';
import 'scroll_surface.dart';
import 'theme.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

const String _demoAsset = String.fromEnvironment('MIPB_DEMO_ASSET');

class _HomeShellState extends State<HomeShell> {
  final MipbController controller = MipbController();
  final _consoleDraft = ConsoleDraft();
  final GlobalKey _boundaryKey = GlobalKey();

  /// 手机：三个页签可左右滑动（PageView）；宽屏：左侧导航栏 + IndexedStack
  final PageController _pageController = PageController();
  final _lists = List.generate(_wideDestinations.length, (_) => _TabListController());
  final _consoleLog = _TabListController();
  int _index = 0;
  int? _tapTarget;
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
    for (final list in _lists) {
      list.dispose();
    }
    _consoleLog.dispose();
    _pageController.dispose();
    controller.dispose();
    super.dispose();
  }

  void _stopScrolling() {
    _lists[_index].stopScrolling();
    if (_wide) _consoleLog.stopScrolling();
  }

  void _showTab(int index) {
    if (index == _index) return;
    _stopScrolling();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _index = index);
  }

  Future<void> _select(int index) async {
    if (index == _tapTarget) return;
    _showTab(index);
    if (_wide || !_pageController.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(index);
      return;
    }
    // 跨页点按只选中目标。动画被手势打断时，立即交还给当前可见页。
    _tapTarget = index;
    await _pageController.animateToPage(index, duration: _tabDuration, curve: Curves.easeOutCubic);
    if (mounted && _tapTarget == index) {
      _tapTarget = null;
      if (_pageController.hasClients) _showTab(_pageController.page!.round());
    }
  }

  /// 手机三个页签：概览（含异常记录）/ 电芯 / 调试台
  static const List<_Destination> _phoneDestinations = [
    _Destination('概览', '概览', Icons.space_dashboard_outlined, Icons.space_dashboard_rounded),
    _Destination('电芯', '电芯', Icons.battery_charging_full_rounded, Icons.battery_5_bar_rounded),
    _Destination('调试台', '调试', Icons.terminal_rounded, Icons.terminal_rounded),
  ];

  /// 宽屏多一个「支持型号」：手机端它收在右上角菜单里
  static const List<_Destination> _wideDestinations = [
    ..._phoneDestinations,
    _Destination('支持型号', '型号', Icons.devices_outlined, Icons.devices),
  ];

  Widget _pages() {
    final tabs = [
      OverviewTab(controller: controller),
      CellsTab(controller: controller),
      ConsoleTab(controller: controller, draft: _consoleDraft, logController: _consoleLog),
      if (_wide) ModelsTab(controller: controller),
    ];
    final pages = [
      for (final (i, tab) in tabs.indexed)
        PrimaryScrollController(
          key: _wide ? null : PageStorageKey('main-$i'),
          controller: _lists[i],
          automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
          child: tab,
        ),
    ];
    if (_wide) {
      return IndexedStack(index: _index, children: pages);
    }
    return PageView(
      controller: _pageController,
      physics: const _TabPhysics(),
      onPageChanged: (index) {
        if (_tapTarget == null) _showTab(index);
      },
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
    if (!mounted) return;
    await precacheImage(const AssetImage('assets/icon.png'), context);
    final base = outPath.endsWith('.png') ? outPath.substring(0, outPath.length - 4) : outPath;
    await _capture('$base.png');
    for (final (index, name) in const [(1, 'cells'), (2, 'console'), (3, 'models')]) {
      if (index == 3 && !_wide) break;
      await _select(index);
      await _capture('$base-$name.png');
    }
    exit(0);
  }

  Future<void> _capture(String path) async {
    try {
      // 冷启动时首帧可能很晚，等布局和切页动画实际完成再读取图层。
      final binding = WidgetsBinding.instance;
      do {
        await binding.endOfFrame;
      } while (binding.transientCallbackCount > 0);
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _openMine() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (context) => MyPowerBanksPage(controller: controller)));
  }

  void _openModels() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => DetailScaffold(
          title: '支持的型号',
          builder: (_) => ListenableBuilder(
            listenable: controller,
            builder: (_, _) => ModelsTab(controller: controller),
          ),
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
        scrollable: true,
        title: const Text('让充电宝退出数据传输模式？'),
        content: const Text('将发送断开命令并关闭连接。退出后需要重新进入数据传输模式才能再次读取。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('取消')),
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
        final size = MediaQuery.sizeOf(context);
        final safe = MediaQuery.paddingOf(context);
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        final height = size.height - safe.vertical - keyboard;
        _syncLayout(isWideLayout(size.width));
        final showBar = !_wide && keyboard == 0;
        final compactRail = size.width - safe.horizontal < 1000;
        final editing = keyboard > 0 && height < 192;
        final showHeader = !editing && height >= 156;
        final short = height < 480 || keyboard > 0;
        final theme = Theme.of(context);
        final expanded = !_wide && !short ? _PhoneHeading.expandedHeight(context) : null;
        final demo = controller.demoMode;
        final connected = controller.state == LinkState.connected && !demo;
        final action = connected ? '断开' : '连接';
        final actionIcon = connected ? Icons.link_off_rounded : Icons.usb_rounded;
        final VoidCallback? onAction = controller.busy || demo
            ? null
            : connected
            ? () => controller.disconnect()
            : () => controller.connect();
        final pages = _pages();
        final main = Scaffold(
          extendBody: showBar,
          extendBodyBehindAppBar: true,
          appBar: showHeader
              ? PreferredSize(
                  preferredSize: Size.fromHeight(height),
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    child: SafeArea(
                      bottom: false,
                      child: LayoutBuilder(
                        builder: (_, bounds) => _header(
                          connected,
                          demo,
                          onAction,
                          action,
                          actionIcon,
                          width: bounds.maxWidth,
                          short: short,
                          expanded: expanded,
                        ),
                      ),
                    ),
                  ),
                )
              : null,
          body: ScrollSurface(
            expandedTop: expanded == null ? null : safe.top + expanded,
            child: pages,
          ),
          bottomNavigationBar: showBar
              ? Listener(
                  // 胶囊和连接按钮之间的空隙也属于底栏，避免点到下层命令。
                  behavior: HitTestBehavior.opaque,
                  child: _phoneBar(demo, action, actionIcon, onAction),
                )
              : null,
        );
        return RepaintBoundary(
          key: _boundaryKey,
          child: ColoredBox(
            color: theme.scaffoldBackgroundColor,
            child: SafeArea(
              top: !showHeader,
              bottom: _wide,
              minimum: _wide ? gesturePadding(context) : EdgeInsets.zero,
              child: _wide
                  ? Row(
                      children: [
                        if (!editing)
                          SafeArea(
                            minimum: EdgeInsets.only(bottom: keyboard),
                            child: Listener(
                              onPointerDown: (_) => _stopScrolling(),
                              child: _SidePane(
                                compact: compactRail,
                                height: height,
                                index: _index,
                                destinations: _wideDestinations,
                                onSelect: _select,
                                onMine: _openMine,
                                onAbout: () => _onMenu('about'),
                              ),
                            ),
                          ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: ConstrainedBox(
                              // 收起侧栏后保持输入区宽度，防止表单换列时丢失焦点。
                              constraints: BoxConstraints(
                                maxWidth: editing
                                    ? (size.width - safe.horizontal - _SidePane.width(compactRail))
                                          .clamp(0.0, 1112.0)
                                    : 1112,
                              ),
                              child: main,
                            ),
                          ),
                        ),
                      ],
                    )
                  : main,
            ),
          ),
        );
      },
    );
  }

  Widget _phoneBar(bool demo, String action, IconData icon, VoidCallback? onAction) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      top: false,
      minimum: gesturePadding(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageGutter, vertical: 8),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: demo ? 282 : 352),
            child: PageTabs(
              controller: _pageController,
              items: [
                for (final (i, dest) in _phoneDestinations.indexed)
                  MiuixGlassNavigationItem(
                    icon: Icon(_index == i ? dest.selectedIcon : dest.icon, size: 25),
                    label: dest.shortLabel,
                  ),
              ],
              selectedIndex: _index,
              onInteractionStart: _stopScrolling,
              onSelect: _select,
              trailingAction: demo
                  ? null
                  : MiuixGlassIconButton(
                      surfaceAlpha: PageTabs.surfaceAlpha,
                      inheritTopBarMaterial: false,
                      size: 56,
                      onPressed: onAction,
                      tooltip: action,
                      semanticLabel: action,
                      child: Icon(icon, size: 27, color: scheme.primary),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(
    bool connected,
    bool demo,
    VoidCallback? onAction,
    String action,
    IconData icon, {
    required double width,
    required bool short,
    required double? expanded,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final device = controller.snapshot?.device;
    final scaler = MediaQuery.textScalerOf(context);
    final narrow = width < 360;
    final compactActions = _wide && width < 380 + scaler.scale(14) * 18;
    final showDevice = !short && width > 148 + scaler.scale(13) * 12;
    final state = switch (controller.state) {
      _ when demo => showDevice ? '演示模式 · 未连接设备' : '演示模式',
      LinkState.connected when device != null && showDevice && (_index != 0 || _wide) =>
        '已连接 · ${device.model}',
      LinkState.connected => '已连接',
      LinkState.connecting => '正在连接…',
      LinkState.failed => '连接失败',
      LinkState.disconnected => '未连接',
    };
    final stateColor = switch (controller.state) {
      _ when demo => scheme.primary,
      LinkState.connected => scheme.tertiary,
      LinkState.failed => scheme.error,
      _ => scheme.onSurfaceVariant,
    };
    final label = _wideDestinations[_index].label;
    final title = Text(
      label,
      style: short ? theme.textTheme.titleLarge : theme.textTheme.headlineLarge,
    );
    final statusStyle = theme.textTheme.bodySmall!.copyWith(
      color: scheme.onSurface.withValues(alpha: .78),
    );
    Widget statusText(String value) =>
        Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: statusStyle);

    // 侧栏和操作区会随窗口及字号变化，只显示能放完整的型号和 SN。
    final statusLabel = _wide && connected && showDevice && device != null
        ? LayoutBuilder(
            builder: (context, bounds) {
              for (final value in ['$state · SN ${device.sn}', state]) {
                final width = TextPainter.computeWidth(
                  text: TextSpan(text: value, style: statusStyle),
                  textDirection: Directionality.of(context),
                  textScaler: scaler,
                );
                if (width <= bounds.maxWidth) return statusText(value);
              }
              return statusText('已连接');
            },
          )
        : statusText(state);
    final status = Tooltip(
      message: demo ? '仅查看与导出快照' : _subtitle(connected),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: stateColor),
          const SizedBox(width: 6),
          Flexible(child: statusLabel),
        ],
      ),
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (connected) ...[
          if (_wide) ...[
            MergeSemantics(
              child: Row(
                children: [
                  Text(
                    '实时刷新',
                    style: compactActions ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(width: 8),
                  MiuixSwitch(value: controller.autoRefresh, onChanged: controller.setAutoRefresh),
                ],
              ),
            ),
            const SizedBox(width: 12),
          ],
          IconButton(
            tooltip: '刷新全部信息',
            style: IconButton.styleFrom(
              backgroundColor: scheme.surface,
              minimumSize: const Size.square(44),
            ),
            onPressed: controller.busy ? null : controller.refresh,
            icon: controller.busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
        if (_wide && !demo) ...[
          if (compactActions)
            IconButton(
              tooltip: action,
              style: IconButton.styleFrom(
                backgroundColor: scheme.surface,
                foregroundColor: connected ? scheme.onSurface : scheme.primary,
                minimumSize: const Size.square(44),
              ),
              onPressed: onAction,
              icon: Icon(icon),
            )
          else
            FilledButton.tonalIcon(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                backgroundColor: scheme.surface,
                foregroundColor: connected ? scheme.onSurface : scheme.primary,
              ),
              icon: Icon(icon, size: 20),
              label: Text(action),
            ),
          const SizedBox(width: 8),
        ],
        PopupMenuButton<String>(
          tooltip: '更多',
          icon: const Icon(Icons.more_horiz_rounded, size: 26),
          style: IconButton.styleFrom(
            backgroundColor: scheme.surface,
            minimumSize: const Size.square(44),
          ),
          constraints: BoxConstraints(minWidth: narrow ? 250 : 274, maxWidth: 310),
          offset: const Offset(0, 6),
          onSelected: _onMenu,
          itemBuilder: (_) => _menu(connected, demo),
        ),
      ],
    );
    if (expanded != null) {
      return _PhoneHeading(
        scroll: _lists[_index],
        width: width,
        expanded: expanded,
        title: _switchLabel(context, label, Text(label)),
        status: _switchLabel(context, state, status),
        stateColor: stateColor,
        stateLabel: state,
        actions: buttons,
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(pageGutter, short ? 4 : 20, pageGutter, 4),
      child: Row(
        children: [
          Expanded(
            child: short
                ? FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: _switchLabel(
                      context,
                      label,
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [title, const SizedBox(width: 12), status],
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(fit: BoxFit.scaleDown, child: _switchLabel(context, label, title)),
                      const SizedBox(height: 2),
                      status,
                    ],
                  ),
          ),
          const SizedBox(width: 12),
          buttons,
        ],
      ),
    );
  }

  List<PopupMenuEntry<String>> _menu(bool connected, bool demo) {
    final scheme = Theme.of(context).colorScheme;
    PopupMenuItem<String> item(String key, IconData icon, String label, {bool danger = false}) {
      final color = danger ? scheme.error : scheme.onSurface;
      return PopupMenuItem(
        value: key,
        padding: const EdgeInsets.symmetric(horizontal: panelInset, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 21, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Text(label, style: TextStyle(color: color)),
            ),
          ],
        ),
      );
    }

    return [
      item('mine', Icons.bookmark_outline_rounded, '我的充电宝'),
      if (!_wide) item('models', Icons.devices_other_rounded, '支持的型号'),
      if (controller.snapshot != null) ...[
        const PopupMenuDivider(),
        item('export', Icons.file_download_outlined, '导出完整 JSON'),
        item('redacted', Icons.privacy_tip_outlined, '导出脱敏 JSON（反馈用）'),
        item('copy', Icons.copy_rounded, '复制完整 JSON 到剪贴板'),
      ],
      if (!demo) ...[
        const PopupMenuDivider(),
        if (connected && !_wide)
          item('auto', Icons.autorenew_rounded, controller.autoRefresh ? '关闭实时刷新' : '开启实时刷新'),
        item('interval', Icons.timer_outlined, '刷新间隔  ·  ${controller.refreshSeconds} 秒'),
        if (connected)
          item('exit-data-mode', Icons.power_settings_new_rounded, '让充电宝退出数据传输模式', danger: true),
      ],
      const PopupMenuDivider(),
      item('about', Icons.info_outline_rounded, '关于'),
    ];
  }

  Future<void> _chooseInterval() async {
    final seconds = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('刷新间隔'),
        children: [
          for (final seconds in const [2, 5, 10, 30])
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              title: Text('$seconds 秒'),
              selected: controller.refreshSeconds == seconds,
              trailing: controller.refreshSeconds == seconds
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(context, seconds),
            ),
        ],
      ),
    );
    if (seconds == null || !mounted) return;
    controller.setRefreshSeconds(seconds);
    _toast('刷新间隔已设为 $seconds 秒');
  }

  void _syncLayout(bool wide) {
    if (wide == _wide) return;
    final nextIndex = syncedPageIndex(index: _index, wide: wide);
    _tapTarget = null;
    _wide = wide;
    _index = nextIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _wide) return;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(_index);
      }
    });
  }

  String _subtitle(bool connected) {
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
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => AboutPage(controller: controller)));
      case 'auto':
        controller.setAutoRefresh(!controller.autoRefresh);
      case 'interval':
        _chooseInterval();
    }
  }
}

const _tabDuration = Duration(milliseconds: 180);

class _TabPhysics extends ScrollPhysics {
  const _TabPhysics({super.parent});

  @override
  _TabPhysics applyTo(ScrollPhysics? ancestor) => _TabPhysics(parent: buildParent(ancestor));

  @override
  SpringDescription get spring => SpringDescription.withDurationAndBounce(duration: _tabDuration);
}

class _Destination {
  const _Destination(this.label, this.shortLabel, this.icon, this.selectedIcon);

  final String label;
  final String shortLabel;
  final IconData icon;
  final IconData selectedIcon;
}

/// PageView 回收远端页签时，标题仍能使用该页 PageStorage 会恢复的位置。
class _TabListController extends ScrollController {
  double _savedOffset = 0;
  double get headingOffset => hasClients ? offset : _savedOffset;

  void stopScrolling() {
    if (!hasClients) return;
    final list = position;
    if (!list.isScrollingNotifier.value) return;
    // 结束惯性时 Flutter 会把当前位置写入 PageStorage。回弹中的列表只保存到边界。
    list.jumpTo(list.pixels.clamp(list.minScrollExtent, list.maxScrollExtent));
  }

  @override
  void attach(ScrollPosition position) {
    final previous = headingOffset;
    super.attach(position);
    // 连接引导和数据列表共用页签，但各自恢复滚动位置。
    if (position.pixels != previous) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (positions.contains(position)) notifyListeners();
      });
    }
  }

  @override
  void detach(ScrollPosition position) {
    _savedOffset = position.pixels;
    super.detach(position);
  }
}

Widget _switchLabel(BuildContext context, String label, Widget child) {
  if (MediaQuery.disableAnimationsOf(context)) return child;
  return AnimatedSwitcher(
    duration: const Duration(milliseconds: 110),
    reverseDuration: const Duration(milliseconds: 40),
    switchOutCurve: Curves.easeIn,
    switchInCurve: const Interval(.16, 1, curve: Curves.easeOut),
    layoutBuilder: (current, previous) => Stack(
      alignment: Alignment.topLeft,
      children: [
        if (previous.isNotEmpty) IgnorePointer(child: ExcludeSemantics(child: previous.last)),
        ?current,
      ],
    ),
    child: KeyedSubtree(key: ValueKey(label), child: child),
  );
}

class _PhoneHeading extends StatelessWidget {
  const _PhoneHeading({
    required this.scroll,
    required this.width,
    required this.expanded,
    required this.title,
    required this.status,
    required this.stateColor,
    required this.stateLabel,
    required this.actions,
  });

  final _TabListController scroll;
  final double width;
  final double expanded;
  final Widget title;
  final Widget status;
  final Color stateColor;
  final String stateLabel;
  final Widget actions;

  static double expandedHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final type = Theme.of(context).textTheme;
    double line(TextStyle style) => scaler.scale(style.fontSize!) * style.height!;
    return math.max(80, 18 + line(type.headlineLarge!) + line(type.bodySmall!));
  }

  Widget _largeTitle(BuildContext context, double available) => FittedBox(
    alignment: Alignment.topLeft,
    fit: BoxFit.scaleDown,
    child: SizedBox(
      width: available,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.headlineLarge!,
              child: title,
            ),
          ),
          const SizedBox(height: 2),
          status,
        ],
      ),
    ),
  );

  Widget _smallTitle(BuildContext context, double available) {
    // 给标题左边留出与右侧按钮对称的宽度，窄屏大字号优先保证文字空间。
    final minWidth = MediaQuery.textScalerOf(context).scale(18) * 3 + 14;
    final inset = (width - 2 * pageGutter - available - 14).clamp(
      0.0,
      math.max(0.0, available - minWidth),
    );
    return SizedBox(
      height: kToolbarHeight,
      child: Padding(
        padding: EdgeInsets.only(left: inset.toDouble()),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: stateLabel,
                  child: Icon(Icons.circle, size: 8, color: stateColor),
                ),
                const SizedBox(width: 6),
                DefaultTextStyle(
                  style: Theme.of(context).textTheme.headlineLarge!.copyWith(fontSize: 18),
                  child: title,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final distance = math.max(48.0, expanded - kToolbarHeight);
    Widget header(double t) => SizedBox(
      height: ui.lerpDouble(expanded, kToolbarHeight, t),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: pageGutter),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, slot) => t < .4
                    ? _switchLabel(context, 'large', _largeTitle(context, slot.maxWidth))
                    : _switchLabel(context, 'small', _smallTitle(context, slot.maxWidth)),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(height: kToolbarHeight, child: actions),
          ],
        ),
      ),
    );
    return ListenableBuilder(
      listenable: scroll,
      child: header(1),
      builder: (_, collapsed) {
        final offset = scroll.headingOffset;
        return offset >= distance ? collapsed! : header(math.max(0, offset) / distance);
      },
    );
  }
}

class _SidePane extends StatelessWidget {
  static double width(bool compact) => compact ? 84 : 212;

  const _SidePane({
    required this.compact,
    required this.height,
    required this.index,
    required this.destinations,
    required this.onSelect,
    required this.onMine,
    required this.onAbout,
  });

  final bool compact;
  final double height;
  final int index;
  final List<_Destination> destinations;
  final ValueChanged<int> onSelect;
  final VoidCallback onMine;
  final VoidCallback onAbout;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (compact) {
      final showLabels = height >= 4 * (60 + MediaQuery.textScalerOf(context).scale(13));
      return NavigationRail(
        scrollable: true,
        leading: height < 460
            ? null
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Image.asset('assets/icon.png', width: 38),
              ),
        selectedIndex: index,
        onDestinationSelected: onSelect,
        labelType: showLabels ? NavigationRailLabelType.all : NavigationRailLabelType.none,
        minWidth: width(compact),
        selectedIconTheme: IconThemeData(color: scheme.primary),
        selectedLabelTextStyle: theme.textTheme.labelMedium?.copyWith(color: scheme.primary),
        unselectedLabelTextStyle: theme.textTheme.labelMedium,
        indicatorColor: scheme.primaryContainer,
        destinations: [
          for (final dest in destinations)
            NavigationRailDestination(
              icon: Icon(dest.icon),
              selectedIcon: Icon(dest.selectedIcon),
              label: Text(dest.label),
            ),
        ],
      );
    }
    Widget row(IconData icon, String label, VoidCallback onTap, {bool selected = false}) {
      final color = selected ? scheme.primary : scheme.onSurface;
      return Semantics(
        selected: selected,
        button: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            shape: const MiuixSquircleBorder(cornerRadius: 16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    Icon(icon, size: 23, color: color),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(label, style: theme.textTheme.titleSmall?.copyWith(color: color)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: scheme.surface,
      child: SizedBox(
        width: width(compact),
        child: LayoutBuilder(
          builder: (context, bounds) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: bounds.maxHeight),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 28, 12, 16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 0, 6, 34),
                          child: Row(
                            children: [
                              Image.asset('assets/icon.png', width: 34),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'MiPB InfoChecker',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final (i, dest) in destinations.indexed)
                          row(
                            index == i ? dest.selectedIcon : dest.icon,
                            dest.label,
                            () => onSelect(i),
                            selected: index == i,
                          ),
                      ],
                    ),
                    Column(
                      children: [
                        const Divider(height: 28, indent: 10, endIndent: 10),
                        row(Icons.bookmark_border_rounded, '我的充电宝', onMine),
                        row(Icons.info_outline_rounded, '关于', onAbout),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
