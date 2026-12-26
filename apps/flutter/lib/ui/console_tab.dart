import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import 'connect_hint.dart';
import 'theme.dart';
import 'widgets.dart';

class _Preset {
  const _Preset(this.label, this.cmd, this.payloadHex, {this.waitResponse = true});

  final String label;
  final int cmd;
  final String payloadHex;
  final bool waitResponse;
}

const List<_Preset> _presets = [
  _Preset('握手 Hello', 0x00, ''),
  _Preset('电池组信息', 0x01, ''),
  _Preset('分电芯（全部）', 0x02, '01FF'),
  _Preset('历史异常 1-7', 0x03, '01000700'),
  _Preset('电芯编码（1 号）', 0x04, '01'),
  _Preset('温度阈值与型号', 0x08, ''),
  _Preset('心跳（无响应）', 0x0A, '01', waitResponse: false),
  _Preset('断开数据传输模式', 0x05, '', waitResponse: false),
];

/// 草稿跟随当前窗口，切换到另一种布局时仍可继续编辑。
class ConsoleDraft {
  String command = '0x01';
  String payload = '';
  String raw = '';

  bool get hasEdits => command != '0x01' || payload.isNotEmpty || raw.isNotEmpty;
}

/// 调试台：预设命令、自定义命令、原始帧、收发报文
class ConsoleTab extends StatefulWidget {
  const ConsoleTab({super.key, required this.controller, required this.draft, this.logController});

  final MipbController controller;
  final ConsoleDraft draft;
  final ScrollController? logController;

  @override
  State<ConsoleTab> createState() => _ConsoleTabState();
}

class _ConsoleTabState extends State<ConsoleTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String? _result;
  bool _sending = false;

  MipbController get controller => widget.controller;
  ConsoleDraft get draft => widget.draft;

  int? _parseCmd() {
    final text = draft.command.trim();
    final value = text.startsWith('0x') || text.startsWith('0X')
        ? int.tryParse(text.substring(2), radix: 16)
        : int.tryParse(text, radix: 16) ?? int.tryParse(text);
    if (value == null || value < 0 || value > 0xff) return null;
    return value;
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() action) async {
    setState(() {
      _sending = true;
      _result = null;
    });
    try {
      final result = await action();
      if (!mounted) return;
      setState(() {
        _result = result['ok'] == true
            ? '成功：${_summarize(result['data'])}'
            : '失败：${result['error']}';
      });
    } catch (error) {
      if (mounted) setState(() => _result = '异常：$error');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _summarize(dynamic data) {
    if (data is Map) {
      if (data['preview'] == true) {
        return '预览 ${data['paddedHex'] ?? data['hex']}';
      }
      if (data['exited'] == true) return '已通知充电宝退出数据传输模式';
      if (data['hex'] is String) return '已发送 ${data['hex']}';
      if (data['rawHex'] is String) {
        return '响应 ${data['cmd']}（CRC ${data['crcOk'] == true ? '通过' : '错误'}）'
            '\n${data['rawHex']}';
      }
      return data.toString();
    }
    return '$data';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final connected = controller.state == LinkState.connected;
    if (!connected) {
      return ConnectHint(
        controller: controller,
        logSliver: _EventList(controller: controller),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // 桌面/平板：左命令区、右报文日志，各自独立滚动；手机：单列
        final wide =
            constraints.maxWidth >= 900 &&
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(14) * 50;
        final commands = <Widget>[_presetCard(), _resultCard(), _customCard(wide)];
        if (!wide) {
          return CenteredContent(
            child: CustomScrollView(
              key: const PageStorageKey('console'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                pageSlivers(context, [
                  SliverList.list(children: commands),
                  _EventList(controller: controller),
                ]),
              ],
            ),
          );
        }
        return CenteredContent(
          maxWidth: 1112,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: pageInsets(context).copyWith(right: 0),
                  child: Column(children: commands),
                ),
              ),
              const SizedBox(width: panelGap),
              Expanded(
                child: CustomScrollView(
                  controller: widget.logController,
                  slivers: [
                    SliverPadding(
                      padding: pageInsets(context).copyWith(left: 0),
                      sliver: _EventList(controller: controller),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _presetCard() {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SectionCard(
      title: '预设命令',
      icon: Icons.bolt_rounded,
      children: [
        LayoutBuilder(
          builder: (context, bounds) {
            final unit = MediaQuery.textScalerOf(context).scale(13) * 9 + 12;
            final count = bounds.maxWidth >= 2 * unit + 8 ? 2 : 1;
            final width = (bounds.maxWidth - (count - 1) * 8) / count;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in _presets)
                  SizedBox(
                    width: width,
                    child: FilledButton.tonal(
                      onPressed: _disabled
                          ? null
                          : () => _run(
                              () => preset.waitResponse
                                  ? controller.request(preset.cmd, preset.payloadHex)
                                  : controller.sendCommand(preset.cmd, preset.payloadHex),
                            ),
                      style: FilledButton.styleFrom(
                        textStyle: theme.textTheme.labelMedium,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                        disabledForegroundColor: scheme.onSurfaceVariant,
                        disabledBackgroundColor: scheme.surfaceContainerHighest,
                        foregroundColor: preset.cmd == 0x05 ? scheme.error : scheme.onSurface,
                        backgroundColor: preset.cmd == 0x05
                            ? scheme.errorContainer
                            : scheme.surfaceContainerHighest,
                      ),
                      child: Text(preset.label, textAlign: TextAlign.center),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        Text(
          controller.demoMode ? '演示模式下只能查看快照，无法向设备发送命令。' : '心跳和断开命令仅发送，其余命令会等待响应并显示结果。',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  /// 命令结果单独成卡：手机上自定义命令折叠时也要能立刻看到结果
  Widget _resultCard() {
    if (_result == null) return const SizedBox.shrink();
    return SectionCard(
      title: '执行结果',
      icon: Icons.check_circle_outline,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(_result!, style: monoStyle(context)),
        ),
      ],
    );
  }

  bool get _disabled => _sending || controller.demoMode;

  void _submit(Future<Map<String, dynamic>> Function(int, String) action) {
    final cmd = _parseCmd();
    if (cmd == null) {
      setState(() => _result = '命令字节格式错误（示例：0x01）');
      return;
    }
    _run(() => action(cmd, draft.payload.trim()));
  }

  Widget _customCard(bool wide) {
    final cmd = TextFormField(
      initialValue: draft.command,
      onChanged: (value) => draft.command = value,
      decoration: const InputDecoration(labelText: '命令字节', helperText: '如 0x01'),
    );
    final payload = TextFormField(
      initialValue: draft.payload,
      onChanged: (value) => draft.payload = value,
      decoration: const InputDecoration(
        labelText: '十六进制载荷',
        helperText: '如 01FF，可留空',
        helperMaxLines: 2,
      ),
    );
    final fields = [
      const SizedBox(height: 6),
      LayoutBuilder(
        builder: (context, bounds) {
          final fontSize = MediaQuery.textScalerOf(context).scale(14);
          if (bounds.maxWidth < fontSize * 19) {
            return Column(children: [cmd, const SizedBox(height: 12), payload]);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: fontSize * 7.5, child: cmd),
              const SizedBox(width: 10),
              Expanded(child: payload),
            ],
          );
        },
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(
            onPressed: _disabled ? null : () => _submit(controller.request),
            child: const Text('发送并等待响应'),
          ),
          OutlinedButton(
            onPressed: _disabled ? null : () => _submit(controller.sendCommand),
            child: const Text('仅发送'),
          ),
          TextButton(
            onPressed: _disabled ? null : () => _submit(controller.buildFrame),
            child: const Text('预览帧'),
          ),
        ],
      ),
      const Divider(height: 32),
      TextFormField(
        initialValue: draft.raw,
        onChanged: (value) => draft.raw = value,
        decoration: const InputDecoration(
          labelText: '完整原始帧',
          helperText: '十六进制，含 CRC，如 A5 0A 01 01 24',
          helperMaxLines: 2,
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: _disabled ? null : () => _run(() => controller.sendRaw(draft.raw.trim())),
        child: const Text('发送原始帧'),
      ),
    ];
    return wide
        ? SectionCard(title: '自定义命令', icon: Icons.terminal_rounded, children: fields)
        : CollapsibleCard(
            title: '自定义命令',
            icon: Icons.terminal_rounded,
            initiallyExpanded: draft.hasEdits,
            summary: '命令字节、载荷和完整原始帧',
            children: fields,
          );
  }
}

class _EventList extends StatelessWidget {
  const _EventList({required this.controller});

  final MipbController controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller.events,
    builder: (context, events, _) => SliverPanel(
      header: Padding(
        padding: const EdgeInsets.fromLTRB(panelInset, panelInset, panelInset, 12),
        child: SectionHeading(
          '收发报文（${events.length}）',
          icon: Icons.swap_vert,
          trailing: IconButton(
            tooltip: '清空报文',
            onPressed: events.isEmpty ? null : controller.clearEvents,
            icon: const Icon(Icons.clear_all_rounded, size: 22),
          ),
        ),
      ),
      body: events.isEmpty
          ? SliverToBoxAdapter(child: _empty(context))
          : SliverList.builder(
              itemCount: events.length.clamp(0, 120),
              itemBuilder: (context, index) => _EventRow(event: events[events.length - 1 - index]),
            ),
    ),
  );

  Widget _empty(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      child: Column(
        children: [
          Icon(
            Icons.swap_vert_circle_outlined,
            size: 42,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          Text('暂无报文', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            controller.demoMode ? '演示快照不包含收发日志' : '发送命令或刷新后，这里会显示原始帧',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
}

class _EventRow extends StatelessWidget {
  const _EventRow({required this.event});

  final SessionEvent event;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (event.type == 'log' || event.type == 'disconnect') {
      final isDisconnect = event.type == 'disconnect';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isDisconnect ? Icons.link_off : Icons.info_outline,
              size: 16,
              color: isDisconnect ? theme.colorScheme.error : theme.colorScheme.outline,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SelectableText(
                event.message ?? '',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: isDisconnect
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final isTx = event.isTx;
    final color = isTx ? theme.colorScheme.primary : theme.colorScheme.tertiary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        isTx ? 'TX' : 'RX',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (event.cmd != null)
                      Text(
                        event.cmd!,
                        style: monoStyle(context, color: theme.colorScheme.onSurface),
                      ),
                    if (event.crcOk == false)
                      Text(
                        'CRC 错误',
                        style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.error),
                      ),
                  ],
                ),
                Text(
                  _time(event.at),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(event.hex ?? '', style: monoStyle(context)),
          if (event.ascii != null && event.ascii!.trim().isNotEmpty)
            SelectableText(
              event.ascii!,
              style: monoStyle(context, color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }

  String _time(int millis) {
    if (millis <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    String two(int v) => v.toString().padLeft(2, '0');
    String three(int v) => v.toString().padLeft(3, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}.${three(time.millisecond)}';
  }
}
