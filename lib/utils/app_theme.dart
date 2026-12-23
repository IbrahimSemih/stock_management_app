import 'package:flutter/material.dart';
import '../widgets/motion.dart';

/// Tasarım sisteminin renk belirteçleri.
///
/// Renkler uygulama ikonundan (petrol yeşili) türetilir. Ekranlarda doğrudan
/// renk kodu yerine `context.c.x` kullanın; böylece açık/koyu tema tek yerden
/// yönetilir.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color canvas;
  final Color surface;
  final Color sunken;
  final Color line;
  final Color ink;
  final Color inkMuted;
  final Color brand;
  final Color onBrand;
  final Color brandSoft;
  final Color stockIn;
  final Color stockInSoft;
  final Color stockOut;
  final Color stockOutSoft;
  final Color danger;
  final Color dangerSoft;

  const AppColors({
    required this.canvas,
    required this.surface,
    required this.sunken,
    required this.line,
    required this.ink,
    required this.inkMuted,
    required this.brand,
    required this.onBrand,
    required this.brandSoft,
    required this.stockIn,
    required this.stockInSoft,
    required this.stockOut,
    required this.stockOutSoft,
    required this.danger,
    required this.dangerSoft,
  });

  static const light = AppColors(
    canvas: Color(0xFFF5F7F6),
    surface: Color(0xFFFFFFFF),
    sunken: Color(0xFFEDF1F0),
    line: Color(0xFFDDE4E2),
    ink: Color(0xFF13201F),
    inkMuted: Color(0xFF55655F),
    brand: Color(0xFF0A5D5A),
    onBrand: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFDDEDEA),
    stockIn: Color(0xFF17703F),
    stockInSoft: Color(0xFFE0F1E7),
    stockOut: Color(0xFF8F4E00),
    stockOutSoft: Color(0xFFFAECD8),
    danger: Color(0xFFB3261E),
    dangerSoft: Color(0xFFFBE7E5),
  );

  static const dark = AppColors(
    canvas: Color(0xFF0D1413),
    surface: Color(0xFF151E1D),
    sunken: Color(0xFF1D2827),
    line: Color(0xFF2A3735),
    ink: Color(0xFFE7EDEC),
    inkMuted: Color(0xFF9CADA9),
    brand: Color(0xFF6CCBC0),
    onBrand: Color(0xFF062A28),
    brandSoft: Color(0xFF17332F),
    stockIn: Color(0xFF6BCB93),
    stockInSoft: Color(0xFF16301F),
    stockOut: Color(0xFFEBB063),
    stockOutSoft: Color(0xFF352713),
    danger: Color(0xFFF2918A),
    dangerSoft: Color(0xFF3A1C1A),
  );

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      canvas: l(canvas, other.canvas),
      surface: l(surface, other.surface),
      sunken: l(sunken, other.sunken),
      line: l(line, other.line),
      ink: l(ink, other.ink),
      inkMuted: l(inkMuted, other.inkMuted),
      brand: l(brand, other.brand),
      onBrand: l(onBrand, other.onBrand),
      brandSoft: l(brandSoft, other.brandSoft),
      stockIn: l(stockIn, other.stockIn),
      stockInSoft: l(stockInSoft, other.stockInSoft),
      stockOut: l(stockOut, other.stockOut),
      stockOutSoft: l(stockOutSoft, other.stockOutSoft),
      danger: l(danger, other.danger),
      dangerSoft: l(dangerSoft, other.dangerSoft),
    );
  }
}

/// 4'ün katlarından oluşan boşluk ölçeği ve köşe yarıçapları.
class Gap {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

class Radii {
  static const double control = 8;
  static const double panel = 12;
  static const double sheet = 16;
}

/// Alt alta gelen rakamların hizalı durması için eşit genişlikli rakamlar.
const tabular = [FontFeature.tabularFigures()];

extension AppThemeContext on BuildContext {
  AppColors get c => Theme.of(this).extension<AppColors>()!;
  TextTheme get t => Theme.of(this).textTheme;
}

class AppTheme {
  static final ThemeData lightTheme = _build(AppColors.light, Brightness.light);
  static final ThemeData darkTheme = _build(AppColors.dark, Brightness.dark);

  static ThemeData _build(AppColors c, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.light.brand,
      brightness: brightness,
    ).copyWith(
      primary: c.brand,
      onPrimary: c.onBrand,
      primaryContainer: c.brandSoft,
      onPrimaryContainer: c.ink,
      secondaryContainer: c.brandSoft,
      onSecondaryContainer: c.ink,
      surface: c.surface,
      onSurface: c.ink,
      onSurfaceVariant: c.inkMuted,
      surfaceContainerLowest: c.surface,
      surfaceContainerLow: c.surface,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.surface,
      surfaceContainerHighest: c.sunken,
      surfaceTint: Colors.transparent,
      outline: c.inkMuted,
      outlineVariant: c.line,
      error: c.danger,
      onError: brightness == Brightness.light ? Colors.white : c.canvas,
    );

    TextStyle s(double size, FontWeight w, double lh, {Color? color, double ls = 0}) =>
        TextStyle(
          fontSize: size,
          fontWeight: w,
          height: lh / size,
          letterSpacing: ls,
          color: color ?? c.ink,
        );

    final text = TextTheme(
      displaySmall: s(32, FontWeight.w600, 38, ls: -0.8),
      headlineMedium: s(24, FontWeight.w600, 30, ls: -0.4),
      headlineSmall: s(20, FontWeight.w600, 26, ls: -0.2),
      titleLarge: s(18, FontWeight.w600, 24, ls: -0.1),
      titleMedium: s(16, FontWeight.w500, 22),
      titleSmall: s(14, FontWeight.w600, 20),
      bodyLarge: s(16, FontWeight.w400, 24),
      bodyMedium: s(14, FontWeight.w400, 20),
      bodySmall: s(13, FontWeight.w400, 18, color: c.inkMuted),
      labelLarge: s(15, FontWeight.w600, 20),
      labelMedium: s(13, FontWeight.w500, 18),
      labelSmall: s(12, FontWeight.w500, 16, color: c.inkMuted),
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.control),
    );
    OutlineInputBorder field(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      extensions: [c],
      scaffoldBackgroundColor: c.canvas,
      canvasColor: c.surface,
      textTheme: text,
      dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
      iconTheme: IconThemeData(color: c.ink, size: 24),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: c.canvas,
        foregroundColor: c.ink,
        titleTextStyle: text.headlineSmall,
      ),
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: c.ink.withValues(alpha: .06),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(backgroundBuilder: PressScale.layer),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: controlShape,
          foregroundColor: c.brand,
          textStyle: text.titleSmall,
          backgroundBuilder: PressScale.layer,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: field(c.line),
        enabledBorder: field(c.line),
        focusedBorder: field(c.brand, 2),
        errorBorder: field(c.danger),
        focusedErrorBorder: field(c.danger, 2),
        hintStyle: text.bodyLarge!.copyWith(color: c.inkMuted),
        labelStyle: text.bodyLarge!.copyWith(color: c.inkMuted),
        errorMaxLines: 2,
        prefixIconColor: c.inkMuted,
        suffixIconColor: c.inkMuted,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        elevation: 0,
        backgroundColor: c.surface,
        indicatorColor: c.brandSoft,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (st) => text.labelSmall!.copyWith(
            color: st.contains(WidgetState.selected) ? c.ink : c.inkMuted,
            fontWeight: st.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (st) => IconThemeData(
            size: 24,
            color: st.contains(WidgetState.selected) ? c.brand : c.inkMuted,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: c.brandSoft,
        side: BorderSide(color: c.line),
        shape: controlShape,
        showCheckmark: false,
        labelStyle: text.labelMedium,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(controlShape),
          side: WidgetStatePropertyAll(BorderSide(color: c.line)),
          textStyle: WidgetStatePropertyAll(text.labelMedium),
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          foregroundColor: WidgetStatePropertyAll(c.ink),
          backgroundColor: WidgetStateProperty.resolveWith(
            (st) =>
                st.contains(WidgetState.selected) ? c.brandSoft : c.surface,
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.sheet),
        ),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        showDragHandle: true,
        dragHandleColor: c.line,
        shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.light.ink,
        contentTextStyle: text.bodyMedium!.copyWith(color: Colors.white),
        shape: controlShape,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: c.surface,
        elevation: 3,
        textStyle: text.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          side: BorderSide(color: c.line),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: c.inkMuted,
        titleTextStyle: text.titleMedium,
        subtitleTextStyle: text.bodySmall,
        minTileHeight: 52,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: c.ink,
        unselectedLabelColor: c.inkMuted,
        labelStyle: text.titleSmall,
        unselectedLabelStyle: text.titleSmall,
        indicatorColor: c.brand,
        dividerColor: c.line,
      ),
    );
  }
}
