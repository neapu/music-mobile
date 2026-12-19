import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

class EditorialPalette extends ThemeExtension<EditorialPalette> {
  const EditorialPalette({
    required this.background,
    required this.card,
    required this.border,
    required this.segmentTrack,
    required this.accent,
    required this.accentSoft,
    required this.onlineGreen,
    required this.offlineAmber,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.progressTrack,
    required this.offlineBannerBg,
    required this.offlineBannerInk,
    required this.nowPlayingGradientTop,
    required this.nowPlayingGradientMid,
    required this.nowPlayingGradientBottom,
    required this.coverPlaceholderBg,
    this.hasBackgroundImage = false,
  });

  final Color background;
  final Color card;
  final Color border;
  final Color segmentTrack;
  final Color accent;
  final Color accentSoft;
  final Color onlineGreen;
  final Color offlineAmber;
  final Color inkPrimary;
  final Color inkSecondary;
  final Color progressTrack;
  final Color offlineBannerBg;
  final Color offlineBannerInk;
  final Color nowPlayingGradientTop;
  final Color nowPlayingGradientMid;
  final Color nowPlayingGradientBottom;
  final Color coverPlaceholderBg;
  final bool hasBackgroundImage;

  Color get scaffoldBackground =>
      hasBackgroundImage ? Colors.transparent : background;

  static const EditorialPalette light = EditorialPalette(
    background: Color(0xFFF5F6FA),
    card: Color(0xFFFFFFFF),
    border: Color(0xFFE7EAF1),
    segmentTrack: Color(0xFFE9ECF3),
    accent: Color(0xFFE11D48),
    accentSoft: Color(0x16E11D48),
    onlineGreen: Color(0xFF10B981),
    offlineAmber: Color(0xFFF59E0B),
    inkPrimary: Color(0xFF111827),
    inkSecondary: Color(0xFF6B7280),
    progressTrack: Color(0xFFE5E7EB),
    offlineBannerBg: Color(0xFFFEF3C7),
    offlineBannerInk: Color(0xFF92400E),
    nowPlayingGradientTop: Color(0xFFFFF3F5),
    nowPlayingGradientMid: Color(0xFFFAFBFD),
    nowPlayingGradientBottom: Color(0xFFFFFFFF),
    coverPlaceholderBg: Color(0xFFE9ECF3),
  );

  static const EditorialPalette dark = EditorialPalette(
    background: Color(0xFF0F1117),
    card: Color(0xFF181B23),
    border: Color(0xFF2B303D),
    segmentTrack: Color(0xFF232734),
    accent: Color(0xFFFB7185),
    accentSoft: Color(0x26FB7185),
    onlineGreen: Color(0xFF34D399),
    offlineAmber: Color(0xFFFBBF24),
    inkPrimary: Color(0xFFF3F4F6),
    inkSecondary: Color(0xFF9CA3AF),
    progressTrack: Color(0xFF2E3444),
    offlineBannerBg: Color(0xFF3B2F13),
    offlineBannerInk: Color(0xFFFDE68A),
    nowPlayingGradientTop: Color(0xFF22131A),
    nowPlayingGradientMid: Color(0xFF141720),
    nowPlayingGradientBottom: Color(0xFF0F1117),
    coverPlaceholderBg: Color(0xFF232734),
  );

  @override
  EditorialPalette copyWith({
    Color? background,
    Color? card,
    Color? border,
    Color? segmentTrack,
    Color? accent,
    Color? accentSoft,
    Color? onlineGreen,
    Color? offlineAmber,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? progressTrack,
    Color? offlineBannerBg,
    Color? offlineBannerInk,
    Color? nowPlayingGradientTop,
    Color? nowPlayingGradientMid,
    Color? nowPlayingGradientBottom,
    Color? coverPlaceholderBg,
    bool? hasBackgroundImage,
  }) {
    return EditorialPalette(
      background: background ?? this.background,
      card: card ?? this.card,
      border: border ?? this.border,
      segmentTrack: segmentTrack ?? this.segmentTrack,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      onlineGreen: onlineGreen ?? this.onlineGreen,
      offlineAmber: offlineAmber ?? this.offlineAmber,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      progressTrack: progressTrack ?? this.progressTrack,
      offlineBannerBg: offlineBannerBg ?? this.offlineBannerBg,
      offlineBannerInk: offlineBannerInk ?? this.offlineBannerInk,
      nowPlayingGradientTop:
          nowPlayingGradientTop ?? this.nowPlayingGradientTop,
      nowPlayingGradientMid:
          nowPlayingGradientMid ?? this.nowPlayingGradientMid,
      nowPlayingGradientBottom:
          nowPlayingGradientBottom ?? this.nowPlayingGradientBottom,
      coverPlaceholderBg: coverPlaceholderBg ?? this.coverPlaceholderBg,
      hasBackgroundImage: hasBackgroundImage ?? this.hasBackgroundImage,
    );
  }

  @override
  EditorialPalette lerp(ThemeExtension<EditorialPalette>? other, double t) {
    if (other is! EditorialPalette) return this;
    return EditorialPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      border: Color.lerp(border, other.border, t)!,
      segmentTrack: Color.lerp(segmentTrack, other.segmentTrack, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      onlineGreen: Color.lerp(onlineGreen, other.onlineGreen, t)!,
      offlineAmber: Color.lerp(offlineAmber, other.offlineAmber, t)!,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t)!,
      inkSecondary: Color.lerp(inkSecondary, other.inkSecondary, t)!,
      progressTrack: Color.lerp(progressTrack, other.progressTrack, t)!,
      offlineBannerBg: Color.lerp(offlineBannerBg, other.offlineBannerBg, t)!,
      offlineBannerInk:
          Color.lerp(offlineBannerInk, other.offlineBannerInk, t)!,
      nowPlayingGradientTop:
          Color.lerp(nowPlayingGradientTop, other.nowPlayingGradientTop, t)!,
      nowPlayingGradientMid:
          Color.lerp(nowPlayingGradientMid, other.nowPlayingGradientMid, t)!,
      nowPlayingGradientBottom: Color.lerp(
        nowPlayingGradientBottom,
        other.nowPlayingGradientBottom,
        t,
      )!,
      coverPlaceholderBg:
          Color.lerp(coverPlaceholderBg, other.coverPlaceholderBg, t)!,
      hasBackgroundImage:
          t < 0.5 ? hasBackgroundImage : other.hasBackgroundImage,
    );
  }
}

extension EditorialPaletteContext on BuildContext {
  EditorialPalette get palette =>
      Theme.of(this).extension<EditorialPalette>() ?? EditorialPalette.light;
}

class NeapuMusicTheme {
  static ThemeData light({bool hasBackgroundImage = false}) {
    const p = EditorialPalette.light;
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFFE11D48),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFFFE4E6),
      onPrimaryContainer: Color(0xFF881337),
      secondary: Color(0xFF475569),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFEEF2F7),
      onSecondaryContainer: Color(0xFF111827),
      error: Color(0xFFDC2626),
      onError: Colors.white,
      surface: Color(0xFFFFFFFF),
      onSurface: Color(0xFF111827),
      onSurfaceVariant: Color(0xFF6B7280),
      outline: Color(0xFFE7EAF1),
      outlineVariant: Color(0xFFE7EAF1),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFFAFBFD),
      surfaceContainer: Color(0xFFFFFFFF),
      surfaceContainerHigh: Color(0xFFF1F3F8),
      surfaceContainerHighest: Color(0xFFE9ECF3),
    );

    return _buildTheme(
      colorScheme,
      p,
      hasBackgroundImage: hasBackgroundImage,
    );
  }

  static ThemeData dark({bool hasBackgroundImage = false}) {
    const p = EditorialPalette.dark;
    const colorScheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFFFB7185),
      onPrimary: Color(0xFF4C0519),
      primaryContainer: Color(0xFF500724),
      onPrimaryContainer: Color(0xFFFFE4E6),
      secondary: Color(0xFF94A3B8),
      onSecondary: Color(0xFF0F172A),
      secondaryContainer: Color(0xFF232734),
      onSecondaryContainer: Color(0xFFF3F4F6),
      error: Color(0xFFF87171),
      onError: Color(0xFF450A0A),
      surface: Color(0xFF181B23),
      onSurface: Color(0xFFF3F4F6),
      onSurfaceVariant: Color(0xFF9CA3AF),
      outline: Color(0xFF2B303D),
      outlineVariant: Color(0xFF2B303D),
      surfaceContainerLowest: Color(0xFF0B0D12),
      surfaceContainerLow: Color(0xFF13161D),
      surfaceContainer: Color(0xFF181B23),
      surfaceContainerHigh: Color(0xFF202430),
      surfaceContainerHighest: Color(0xFF232734),
    );

    return _buildTheme(
      colorScheme,
      p,
      hasBackgroundImage: hasBackgroundImage,
    );
  }

  static ThemeData _buildTheme(
    ColorScheme colorScheme,
    EditorialPalette basePalette, {
    required bool hasBackgroundImage,
  }) {
    final isDark = colorScheme.brightness == Brightness.dark;
    final p = hasBackgroundImage
        ? basePalette.copyWith(
            hasBackgroundImage: true,
            card: basePalette.card.withValues(alpha: isDark ? 0.78 : 0.80),
            segmentTrack:
                basePalette.segmentTrack.withValues(alpha: isDark ? 0.72 : 0.74),
            nowPlayingGradientTop: basePalette.nowPlayingGradientTop
                .withValues(alpha: isDark ? 0.80 : 0.78),
            nowPlayingGradientMid: basePalette.nowPlayingGradientMid
                .withValues(alpha: isDark ? 0.74 : 0.72),
            nowPlayingGradientBottom: basePalette.nowPlayingGradientBottom
                .withValues(alpha: isDark ? 0.84 : 0.82),
          )
        : basePalette;
    return ThemeData(
      useMaterial3: true,
      brightness: colorScheme.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.scaffoldBackground,
      extensions: [p],
      dividerTheme: DividerThemeData(
        color: p.border,
        thickness: 0.7,
        space: 1,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: basePalette.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: basePalette.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2A2F3D) : const Color(0xFF1F2937),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.accent,
          foregroundColor: colorScheme.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.inkPrimary,
          side: BorderSide(color: p.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: p.accent, width: 1.5),
        ),
      ),
    );
  }

  static SystemUiOverlayStyle overlayStyleFor(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    );
  }
}
