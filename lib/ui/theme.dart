import 'package:material_ui/material_ui.dart';

/// 拾音听书 · Material Design 3 设计系统。
///
/// 设计令牌（颜色 / 字体 / 圆角 / 组件默认样式）只在这里定义一次，
/// 页面统一通过 `Theme.of(context)` 取值，不再出现散落的硬编码色值。
class AppTheme {
  const AppTheme._();

  /// 默认品牌种子色：松石绿。沉稳、耐看，适合长时间闭眼收听。
  static const Color seed = Color(0xFF2F6B5C);

  static const List<Color> seedPalette = <Color>[
    seed,
    Color(0xFF3567A8),
    Color(0xFF7357A6),
    Color(0xFF8A5A16),
    Color(0xFFA3475C),
    Color(0xFF166B75),
    Color(0xFF50555F),
  ];

  static Color seedAt(int index) =>
      seedPalette[index.clamp(0, seedPalette.length - 1)];

  /// 圆角令牌，对应 MD3 的 shape scale。
  static const double rXs = 8;
  static const double rSm = 12;
  static const double rMd = 16;
  static const double rLg = 24;
  static const double rXl = 28;

  /// [fontFamily] 一般留空（跟随系统字体），截图 / 走查时可指定一个中文字体，
  /// 保证所有组件主题里的文字样式用的是同一个字族。
  static ThemeData light({String? fontFamily, int seedIndex = 0}) =>
      _build(Brightness.light, fontFamily, seedIndex);

  static ThemeData dark({String? fontFamily, int seedIndex = 0}) =>
      _build(Brightness.dark, fontFamily, seedIndex);

  /// 页面排版用的左右留白。
  static const double gutter = 20;

  static ThemeData _build(
    Brightness brightness,
    String? fontFamily,
    int seedIndex,
  ) {
    final bool isDark = brightness == Brightness.dark;
    final Color seedColor = seedAt(seedIndex);
    final ColorScheme base = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );
    final ColorScheme scheme = base.copyWith(
      surface: Color.alphaBlend(
        seedColor.withValues(alpha: isDark ? 0.05 : 0.03),
        base.surface,
      ),
    );

    final TextTheme textTheme = _textTheme(
      scheme,
    ).apply(fontFamily: fontFamily);
    final Color containerLow = containerLowOf(scheme);
    final Color container = containerOf(scheme);
    final Color containerHigh = containerHighOf(scheme);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      textTheme: textTheme,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: scheme.surface,
        elevation: 0,
        indicatorColor: scheme.secondaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? textTheme.labelMedium!.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                )
              : textTheme.labelMedium!.copyWith(color: scheme.onSurfaceVariant),
        ),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData>(
          (Set<WidgetState> states) => IconThemeData(
            size: 24,
            color: states.contains(WidgetState.selected)
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
      cardTheme: CardThemeData(
        color: containerLow,
        shadowColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(rLg),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: scheme.secondaryContainer,
        checkmarkColor: scheme.onSecondaryContainer,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rSm)),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        labelStyle: textTheme.labelLarge!.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        secondaryLabelStyle: textTheme.labelLarge!.copyWith(
          color: scheme.onSecondaryContainer,
        ),
        showCheckmark: false,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 48),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          textStyle: textTheme.labelLarge,
          shape: const StadiumBorder(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          textStyle: textTheme.labelLarge,
          side: BorderSide(color: scheme.outlineVariant),
          shape: const StadiumBorder(),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          textStyle: textTheme.labelLarge,
          shape: const StadiumBorder(),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: container,
        isDense: true,
        hintStyle: textTheme.bodyMedium!.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        labelStyle: textTheme.bodyMedium!.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        floatingLabelStyle: textTheme.bodySmall!.copyWith(
          color: scheme.primary,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(rMd),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(rMd),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(rMd),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith<Color>(
          (Set<WidgetState> states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHighest,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.6),
        thickness: 1,
        space: 1,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rMd)),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: scheme.primary, width: 3),
        ),
        indicatorSize: TabBarIndicatorSize.label,
        labelStyle: textTheme.titleSmall!.copyWith(fontWeight: FontWeight.w600),
        unselectedLabelStyle: textTheme.titleSmall,
        labelPadding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: containerHigh,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rXl)),
        titleTextStyle: textTheme.headlineSmall,
        contentTextStyle: textTheme.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: containerHigh,
        modalBackgroundColor: containerHigh,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(rXl)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium!.copyWith(
          color: scheme.onInverseSurface,
        ),
        actionTextColor: scheme.inversePrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(rSm)),
        elevation: 2,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(rXs),
        ),
        textStyle: textTheme.bodySmall!.copyWith(
          color: scheme.onInverseSurface,
        ),
      ),
    );
  }

  /// MD3 的 surface container 层级：用 surfaceTint 叠加出 3 个中性层。
  static Color containerLowOf(ColorScheme scheme) => Color.alphaBlend(
    scheme.surfaceTint.withValues(alpha: 0.05),
    scheme.surface,
  );

  static Color containerOf(ColorScheme scheme) => Color.alphaBlend(
    scheme.surfaceTint.withValues(alpha: 0.09),
    scheme.surface,
  );

  static Color containerHighOf(ColorScheme scheme) => Color.alphaBlend(
    scheme.surfaceTint.withValues(alpha: 0.13),
    scheme.surface,
  );

  /// 以正文可读性为优先的 MD3 字阶，针对中文做了行高与字距微调。
  static TextTheme _textTheme(ColorScheme scheme) {
    return const TextTheme(
      displayLarge: TextStyle(
        fontSize: 52,
        height: 1.15,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
      ),
      displayMedium: TextStyle(
        fontSize: 42,
        height: 1.18,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
      ),
      displaySmall: TextStyle(
        fontSize: 34,
        height: 1.22,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      headlineLarge: TextStyle(
        fontSize: 30,
        height: 1.25,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      headlineMedium: TextStyle(
        fontSize: 26,
        height: 1.28,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        height: 1.32,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        height: 1.35,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.45,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      bodyLarge: TextStyle(
        fontSize: 16,
        height: 1.55,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
      ),
      bodyMedium: TextStyle(
        fontSize: 14,
        height: 1.55,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.45,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
      ),
      labelLarge: TextStyle(
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        height: 1.35,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        height: 1.35,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
      ),
    ).apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  }
}

/// Flutter 3.0 的 [ColorScheme] 还没有 `outlineVariant` 角色，
/// 这里按 MD3 的规则（outline 与 surface 之间的一档浅色）补一个，
/// 用于分隔线与卡片描边，保证在所有页面里取到的是同一个值。
extension Md3ColorScheme on ColorScheme {
  Color get outlineVariant =>
      Color.alphaBlend(outline.withValues(alpha: 0.42), surface);
}
