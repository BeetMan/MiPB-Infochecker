import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/mipb_controller.dart';
import 'connect_hint.dart';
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

/// 调试台：预设命令、自定义命令、原始帧、收发报文
class ConsoleTab extends StatefulWidget {
  const ConsoleTab({super.key, required this.controller});

  final MipbController controller;

  @override
  State<ConsoleTab> createState() => _ConsoleTabState();
}

class _ConsoleTabState extends State<ConsoleTab> {
  final TextEditingController _cmdController = TextEditingController(text: '0x01');
  final TextEditingController _payloadController = TextEditingController();
  final TextEditingController _rawController = TextEditingController();
  String? _result;
  bool _sending = false;

  MipbController get controller => widget.controller;

  @override
  void dispose() {
    _cmdController.dispose();
    _payloadController.dispose();
    _rawController.dispose();
    super.dispose();
  }

  int? _parseCmd() {
    final text = _cmdController.text.trim();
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
    final connected = controller.state == LinkState.connected;
    if (!connected) {
      return Column(
        children: [
          Expanded(child: ConnectHint(controller: controller, compact: true)),
          _EventList(controller: controller, maxHeight: 220),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // 桌面/平板：左命令区、右报文日志，各自独立滚动；手机：单列
        final wide = constraints.maxWidth >= 900;
        final commands = <Widget>[
          _presetCard(),
          _resultCard(),
          _customCard(wide),
        ];
        if (!wide) {
          return CenteredContent(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                ...commands,
                _EventList(controller: controller),
                const SizedBox(height: 96),
              ],
            ),
          );
        }
        return CenteredContent(
          maxWidth: 1400,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(children: commands),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: _EventList(controller: controller),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _presetCard() {
    return SectionCard(
            title: '预设命令',
            icon: Icons.bolt,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in _presets)
                    // 手机上用紧凑 chip，8 个预设命令不占满首屏
                    isWide(context)
                        ? FilledButton.tonal(
                            onPressed: _sending || controller.demoMode
                                ? null
                                : () => _run(() => preset.waitResponse
                                    ? controller.request(preset.cmd, preset.payloadHex)
                                    : controller.sendCommand(preset.cmd, preset.payloadHex)),
                            child: Text(preset.label),
                          )
                        : ActionChip(
                            onPressed: _sending || controller.demoMode
                                ? null
                                : () => _run(() => preset.waitResponse
                                    ? controller.request(preset.cmd, preset.payloadHex)
                                    : controller.sendCommand(preset.cmd, preset.payloadHex)),
                            label: Text(preset.label),
                          ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                controller.demoMode
                    ? '演示模式已禁用真实设备命令，仍可查看当前快照。'
                    : '「心跳」「断开」只发送不等待响应；其余命令会等待对应响应帧并显示结果。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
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

  Widget _customCard(bool wide) {
    return wide ? SectionCard(
            title: '自定义命令',
            icon: Icons.terminal,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _cmdController,
                      decoration: const InputDecoration(
                        labelText: '命令字节',
                        helperText: '如 0x01',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _payloadController,
                      decoration: const InputDecoration(
                        labelText: '载荷（十六进制）',
                        helperText: '如 01FF，可留空',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () {
                            final cmd = _parseCmd();
                            if (cmd == null) {
                              setState(() => _result = '命令字节格式错误（示例：0x01）');
                              return;
                            }
                            _run(() => controller.request(cmd, _payloadController.text.trim()));
                          },
                    child: const Text('发送并等待响应'),
                  ),
                  OutlinedButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () {
                            final cmd = _parseCmd();
                            if (cmd == null) {
                              setState(() => _result = '命令字节格式错误（示例：0x01）');
                              return;
                            }
                            _run(() => controller.sendCommand(cmd, _payloadController.text.trim()));
                          },
                    child: const Text('仅发送'),
                  ),
                  TextButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () {
                            final cmd = _parseCmd();
                            if (cmd == null) {
                              setState(() => _result = '命令字节格式错误（示例：0x01）');
                              return;
                            }
                            _run(() => controller.buildFrame(cmd, _payloadController.text.trim()));
                          },
                    child: const Text('预览帧'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _rawController,
                      decoration: const InputDecoration(
                        labelText: '完整原始帧（十六进制，含 CRC）',
                        helperText: '如 A5 0A 01 01 24',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () => _run(() => controller.sendRaw(_rawController.text.trim())),
                    child: const Text('发送原始帧'),
                  ),
                ],
              ),

            ],
          ) : CollapsibleCard(
            title: '自定义命令',
            icon: Icons.terminal,
            summary: '命令字节 / 载荷 / 完整原始帧，默认收起',
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _cmdController,
                      decoration: const InputDecoration(
                        labelText: '命令字节',
                        helperText: '如 0x01',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _payloadController,
                      decoration: const InputDecoration(
                        labelText: '载荷（十六进制）',
                        helperText: '如 01FF，可留空',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () {
                            final cmd = _parseCmd();
                            if (cmd == null) {
                              setState(() => _result = '命令字节格式错误（示例：0x01）');
                              return;
                            }
                            _run(() => controller.request(cmd, _payloadController.text.trim()));
                          },
                    child: const Text('发送并等待响应'),
                  ),
                  OutlinedButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () {
                            final cmd = _parseCmd();
                            if (cmd == null) {
                              setState(() => _result = '命令字节格式错误（示例：0x01）');
                              return;
                            }
                            _run(() => controller.sendCommand(cmd, _payloadController.text.trim()));
                          },
                    child: const Text('仅发送'),
                  ),
                  TextButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () {
                            final cmd = _parseCmd();
                            if (cmd == null) {
                              setState(() => _result = '命令字节格式错误（示例：0x01）');
                              return;
                            }
                            _run(() => controller.buildFrame(cmd, _payloadController.text.trim()));
                          },
                    child: const Text('预览帧'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _rawController,
                      decoration: const InputDecoration(
                        labelText: '完整原始帧（十六进制，含 CRC）',
                        helperText: '如 A5 0A 01 01 24',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: _sending || controller.demoMode
                        ? null
                        : () => _run(() => controller.sendRaw(_rawController.text.trim())),
                    child: const Text('发送原始帧'),
                  ),
                ],
              ),

            ],
          );
  }
}

class _EventList extends StatelessWidget {
  const _EventList({required this.controller, this.maxHeight});

  final MipbController controller;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final events = controller.events.reversed.take(120).toList();
    final content = SectionCard(
      title: '收发报文（${controller.events.length}）',
      icon: Icons.swap_vert,
      trailing: TextButton.icon(
        onPressed: controller.events.isEmpty ? null : controller.clearEvents,
        icon: const Icon(Icons.clear_all, size: 18),
        label: const Text('清空'),
      ),
      children: [
        if (events.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('暂无报文，发送命令或刷新后这里会显示原始帧'),
          )
        else
          for (final event in events) _EventRow(event: event),
      ],
    );

    if (maxHeight == null) return content;
    return SizedBox(height: maxHeight, child: SingleChildScrollView(child: content));
  }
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
                  color: isDisconnect ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant,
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
          Row(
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
              const SizedBox(width: 8),
              if (event.cmd != null)
                Text(event.cmd!, style: monoStyle(context, color: theme.colorScheme.onSurface)),
              const SizedBox(width: 8),
              if (event.crcOk == false)
                Text('CRC 错误', style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.error,
                )),
              const Spacer(),
              Text(_time(event.at), style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              )),
            ],
          ),
          const SizedBox(height: 4),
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
