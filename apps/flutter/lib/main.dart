import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry, defaultTargetPlatform;
import 'package:flutter/services.dart' show SystemUiOverlayStyle, rootBundle;
import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';

import 'ui/home_shell.dart';
import 'ui/theme.dart';

// Flutter 按 16.67 ms 推进空闲时的采样时钟。覆盖整个间隔，让点按和横拖立即分发。
const _immediateInput = Duration(milliseconds: 17);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (defaultTargetPlatform == TargetPlatform.android) {
    WidgetsBinding.instance
      ..samplingOffset = _immediateInput
      ..resamplingEnabled = true;
  }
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

  Widget _androidInput(Widget child) {
    void release(PointerEvent event) {
      if (event.kind == PointerDeviceKind.touch) {
        WidgetsBinding.instance.samplingOffset = _immediateInput;
      }
    }

    return Listener(
      onPointerUp: release,
      onPointerCancel: release,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (update) {
          // 首段位移直接驱动列表，后续纵拖在每个显示帧之间插值。
          if (update.metrics.axis == Axis.vertical &&
              update.dragDetails?.kind == PointerDeviceKind.touch) {
            WidgetsBinding.instance.samplingOffset = const Duration(milliseconds: -8);
          }
          return false;
        },
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final android = defaultTargetPlatform == TargetPlatform.android;
    return MaterialApp(
      title: 'MiPB InfoChecker',
      debugShowCheckedModeBanner: false,
      scrollBehavior: android
          ? const MaterialScrollBehavior().copyWith(
              overscroll: false,
              physics: const _AndroidDragPhysics(
                parent: BouncingScrollPhysics(parent: RangeMaintainingScrollPhysics()),
              ),
            )
          : const MaterialScrollBehavior(),
      theme: mipbTheme(Brightness.light),
      darkTheme: mipbTheme(Brightness.dark),
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).appBarTheme.systemOverlayStyle!,
        child: MiuixSystemTheme(child: android ? _androidInput(child!) : child!),
      ),
      home: const HomeShell(),
    );
  }
}

class _AndroidDragPhysics extends ScrollPhysics {
  const _AndroidDragPhysics({super.parent});

  @override
  _AndroidDragPhysics applyTo(ScrollPhysics? ancestor) =>
      _AndroidDragPhysics(parent: buildParent(ancestor));

  // 手势识别已处理触摸阈值。保留边缘回弹，起步和停顿后继续拖动时直接传递位移。
  @override
  double? get dragStartDistanceMotionThreshold => null;
}
