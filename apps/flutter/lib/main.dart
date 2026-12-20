import 'package:material_ui/material_ui.dart';

import 'ui/home_shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MipbApp());
}

class MipbApp extends StatelessWidget {
  const MipbApp({super.key});

  static const Color _seed = Color(0xFFFF6900); // 小米橙

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '小米充电宝详情工具',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: _seed)),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _seed, brightness: Brightness.dark),
      ),
      home: const HomeShell(),
    );
  }
}
