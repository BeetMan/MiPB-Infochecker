import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'ui/home_shell.dart';

const String _fontFamily = 'MiSans';
const List<String> _fontFallback = [
  'Microsoft YaHei UI',
  'Microsoft YaHei',
  'PingFang SC',
  'Noto Sans CJK SC',
  'Noto Sans SC',
  'sans-serif',
];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/licenses/MIT.txt');
    yield LicenseEntryWithLineBreaks(const ['MiPB InfoChecker'], license);
    final text = await rootBundle.loadString('assets/licenses/MiSans-LICENSE.txt');
    yield LicenseEntryWithLineBreaks(const ['MiSans'], text);
  });
  runApp(const MipbApp());
}

class MipbApp extends StatelessWidget {
  const MipbApp({super.key});

  static const Color _seed = Color(0xFFFF6900); // 小米橙

  static ThemeData _theme(Brightness brightness) {
    return ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: brightness),
      fontFamily: _fontFamily,
      fontFamilyFallback: _fontFallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MiPB InfoChecker',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: const HomeShell(),
    );
  }
}
