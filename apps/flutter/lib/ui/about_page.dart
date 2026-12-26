import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/mipb_controller.dart';
import 'scroll_surface.dart';
import 'theme.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.controller});

  final MipbController controller;
  static const _repo = 'https://github.com/BeetMan/MiPB-Infochecker';

  Future<void> _open(BuildContext context, String url) async {
    try {
      if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // 无默认浏览器时仍可复制地址。
    }
    if (context.mounted) {
      showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          scrollable: true,
          title: const Text('请复制到浏览器打开'),
          content: SelectableText(url),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DetailScaffold(
      title: '关于',
      builder: (context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: pageInsets(context, top: 20),
            children: [
              Image.asset('assets/icon.png', height: 84),
              const SizedBox(height: 12),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'MiPB InfoChecker',
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 4),
              FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (_, result) => Text(
                  result.hasData
                      ? 'v${result.data!.version}  ·  构建 ${result.data!.buildNumber}'
                      : '',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  '独立开发的小米充电宝详情工具，非小米官方应用。',
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 20),
              Card(
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (_, _) => Column(
                    children: [
                      ListTile(title: const Text('协议核心'), trailing: Text(controller.coreVersion)),
                      ListTile(
                        title: const Text('型号列表'),
                        trailing: Text('${controller.models.where((m) => m.isShow).length} 款'),
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('GitHub 项目'),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 20),
                      onTap: () => _open(context, _repo),
                    ),
                    ListTile(
                      title: const Text('反馈问题'),
                      subtitle: const Text('请使用脱敏 JSON，并遮盖截图中的设备编号。'),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 20),
                      onTap: () => _open(context, '$_repo/issues/new'),
                    ),
                    ListTile(
                      title: const Text('字体与开源许可'),
                      subtitle: const Text('MiPB InfoChecker · MiSans · 第三方组件'),
                      trailing: const Icon(Icons.chevron_right_rounded, size: 24),
                      onTap: () => showLicensePage(
                        context: context,
                        applicationName: 'MiPB InfoChecker',
                        applicationLegalese: '界面字体：MiSans\nCopyright © 2020-2025 Beijing Xiaomi Mobile Software Co.,Ltd. All Rights Reserved.',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
