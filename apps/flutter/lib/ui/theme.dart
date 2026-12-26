import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:material_ui/material_ui.dart';

const panelShape = MiuixSquircleBorder(cornerRadius: 24);
const pageGutter = 16.0;
const panelGap = 12.0;
const panelInset = 16.0;
const panelMargin = EdgeInsets.symmetric(vertical: panelGap / 2);

/// 上下栏占用的空间随列表一起滚动，首尾卡片仍能完整停在两栏之间。
EdgeInsets pageInsets(BuildContext context, {double top = panelGap / 2}) {
  final bars = MediaQuery.paddingOf(context);
  return EdgeInsets.fromLTRB(
    pageGutter,
    bars.top + top,
    pageGutter,
    bars.bottom + pageGutter - panelGap / 2,
  );
}

/// 部分手势导航的响应区域比系统栏更高。键盘弹出时由 Scaffold 让出输入区。
EdgeInsets gesturePadding(BuildContext context) => EdgeInsets.only(
  bottom: MediaQuery.viewInsetsOf(context).bottom > 0
      ? 0
      : MediaQuery.systemGestureInsetsOf(context).bottom,
);

ThemeData mipbTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final background = dark ? Colors.black : const Color(0xfff3f3f3);
  final surface = dark ? const Color(0xff1c1c1e) : Colors.white;
  final ink = dark ? const Color(0xfff7f7f8) : const Color(0xff171719);
  final muted = dark ? const Color(0xffababb0) : const Color(0xff68686e);
  final quiet = dark ? const Color(0xff303033) : const Color(0xfff2f2f5);
  final line = dark ? const Color(0xff353538) : const Color(0xffe9e9ec);
  final blue = dark ? const Color(0xff75abff) : const Color(0xff2468df);
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xff3482ff),
    brightness: brightness,
    primary: blue,
    onPrimary: dark ? const Color(0xff052041) : Colors.white,
    primaryContainer: dark ? const Color(0xff152b4c) : const Color(0xffe9f1ff),
    onPrimaryContainer: blue,
    secondary: muted,
    onSecondary: surface,
    secondaryContainer: quiet,
    onSecondaryContainer: ink,
    tertiary: dark ? const Color(0xff52dfaa) : const Color(0xff009763),
    surface: surface,
    onSurface: ink,
    onSurfaceVariant: muted,
    surfaceContainerLow: surface,
    surfaceContainer: surface,
    surfaceContainerHigh: quiet,
    surfaceContainerHighest: quiet,
    surfaceTint: Colors.transparent,
    outline: muted,
    outlineVariant: line,
    error: dark ? const Color(0xffff827c) : const Color(0xffcf3636),
    errorContainer: dark ? const Color(0xff3c1e21) : const Color(0xffffeded),
    onErrorContainer: dark ? const Color(0xffffb9b4) : const Color(0xffa72826),
  );

  final base = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    fontFamily: 'MiSans',
    fontFamilyFallback: const [
      'Microsoft YaHei UI',
      'Microsoft YaHei',
      'PingFang SC',
      'Noto Sans CJK SC',
      'Noto Sans SC',
      'sans-serif',
    ],
    splashFactory: NoSplash.splashFactory,
    highlightColor: ink.withValues(alpha: .065),
    hoverColor: ink.withValues(alpha: .045),
  );
  final type = base.textTheme;
  TextStyle text(double size, FontWeight weight) =>
      type.bodyMedium!.copyWith(fontSize: size, height: 1.38, fontWeight: weight, letterSpacing: 0);
  final heading = text(17, FontWeight.w500);
  final title = text(22, FontWeight.w500);
  final button = text(15, FontWeight.w500);
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(16),
    borderSide: BorderSide.none,
  );
  return base.copyWith(
    textTheme: type.copyWith(
      headlineLarge: text(32, FontWeight.w500),
      headlineMedium: text(28, FontWeight.w500),
      headlineSmall: text(24, FontWeight.w500),
      titleLarge: title,
      titleMedium: heading,
      titleSmall: text(15, FontWeight.w500),
      bodyLarge: text(17, FontWeight.w400),
      bodyMedium: text(14, FontWeight.w400),
      bodySmall: text(13, FontWeight.w400).copyWith(color: muted),
      labelLarge: button,
      labelMedium: text(13, FontWeight.w500),
      labelSmall: text(12, FontWeight.w500).copyWith(color: muted),
    ),
    appBarTheme: AppBarThemeData(
      centerTitle: false,
      titleSpacing: 8,
      titleTextStyle: title,
      foregroundColor: ink,
      backgroundColor: background,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      ),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      shape: panelShape,
      clipBehavior: Clip.antiAlias,
      margin: panelMargin,
    ),
    dividerTheme: DividerThemeData(color: line, thickness: .7, space: 1),
    listTileTheme: ListTileThemeData(
      titleTextStyle: text(16, FontWeight.w500),
      subtitleTextStyle: text(13, FontWeight.w400).copyWith(color: muted),
      minTileHeight: 56,
      iconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: panelInset, vertical: 6),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 46),
        textStyle: button,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        shape: const StadiumBorder(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 46),
        backgroundColor: quiet,
        foregroundColor: ink,
        side: BorderSide.none,
        textStyle: button,
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: button)),
    popupMenuTheme: PopupMenuThemeData(
      color: surface,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.black.withValues(alpha: .26),
      elevation: 6,
      shape: const MiuixSquircleBorder(cornerRadius: 28),
      position: PopupMenuPosition.under,
      textStyle: text(15, FontWeight.w500),
      menuPadding: const EdgeInsets.symmetric(vertical: 8),
    ),
    dialogTheme: DialogThemeData(
      insetPadding: const EdgeInsets.symmetric(horizontal: pageGutter, vertical: panelGap),
      shape: const MiuixSquircleBorder(cornerRadius: 30),
      backgroundColor: surface,
      titleTextStyle: text(20, FontWeight.w500),
      contentTextStyle: text(15, FontWeight.w400).copyWith(color: muted),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      backgroundColor: ink,
      actionTextColor: dark ? blue : const Color(0xffadceff),
      contentTextStyle: text(14, FontWeight.w500).copyWith(color: surface),
      shape: const MiuixSquircleBorder(cornerRadius: 20),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: quiet,
      border: field,
      enabledBorder: field,
      focusedBorder: field.copyWith(borderSide: BorderSide(color: blue, width: 1.5)),
      labelStyle: text(14, FontWeight.w400).copyWith(color: muted),
      helperStyle: text(12, FontWeight.w400).copyWith(color: muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    dataTableTheme: DataTableThemeData(
      headingTextStyle: text(13, FontWeight.w500).copyWith(color: muted),
      dataTextStyle: text(14, FontWeight.w500),
      headingRowHeight: 44,
      dataRowMinHeight: 52,
      dataRowMaxHeight: 68,
      dividerThickness: .6,
      horizontalMargin: 8,
      columnSpacing: 32,
    ),
  );
}
