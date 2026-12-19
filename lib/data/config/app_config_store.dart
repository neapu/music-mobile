import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BackgroundSettings {
  const BackgroundSettings({
    this.imageFilename = '',
    this.blur = defaultBlur,
    this.opacity = defaultOpacity,
  });

  static const int defaultBlur = 12;
  static const int minBlur = 0;
  static const int maxBlur = 40;

  static const int defaultOpacity = 35;
  static const int minOpacity = 0;
  static const int maxOpacity = 100;

  final String imageFilename;
  final int blur;
  final int opacity;

  bool get hasImage => imageFilename.trim().isNotEmpty;

  BackgroundSettings copyWith({
    String? imageFilename,
    int? blur,
    int? opacity,
  }) {
    return BackgroundSettings(
      imageFilename: imageFilename ?? this.imageFilename,
      blur: (blur ?? this.blur).clamp(minBlur, maxBlur),
      opacity: (opacity ?? this.opacity).clamp(minOpacity, maxOpacity),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BackgroundSettings &&
        other.imageFilename == imageFilename &&
        other.blur == blur &&
        other.opacity == opacity;
  }

  @override
  int get hashCode => Object.hash(imageFilename, blur, opacity);
}

abstract interface class AppConfigStore {
  String getServerUrl();
  Future<String> setServerUrl(String url);

  ThemeMode getThemeMode();
  Future<void> setThemeMode(ThemeMode mode);

  BackgroundSettings getBackgroundSettings();
  Future<void> setBackgroundSettings(BackgroundSettings settings);
}

class SharedPreferencesConfigStore implements AppConfigStore {
  SharedPreferencesConfigStore(this._prefs);

  static const String defaultServerUrl = 'http://127.0.0.1:6782';
  static const String _keyServerUrl = 'server_url';
  static const String _keyThemeMode = 'theme_mode';
  static const String _keyBackgroundImage = 'background_image';
  static const String _keyBackgroundBlur = 'background_blur';
  static const String _keyBackgroundOpacity = 'background_opacity';

  final SharedPreferences _prefs;

  @override
  String getServerUrl() {
    return _prefs.getString(_keyServerUrl) ?? defaultServerUrl;
  }

  @override
  Future<String> setServerUrl(String url) async {
    final normalized = normalizeBaseUrl(url);
    await _prefs.setString(_keyServerUrl, normalized);
    return normalized;
  }

  @override
  ThemeMode getThemeMode() {
    final raw = _prefs.getString(_keyThemeMode);
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  @override
  Future<void> setThemeMode(ThemeMode mode) async {
    final value = switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
    await _prefs.setString(_keyThemeMode, value);
  }

  @override
  BackgroundSettings getBackgroundSettings() {
    final image = (_prefs.getString(_keyBackgroundImage) ?? '').trim();
    final blur = (_prefs.getInt(_keyBackgroundBlur) ??
            BackgroundSettings.defaultBlur)
        .clamp(BackgroundSettings.minBlur, BackgroundSettings.maxBlur);
    final opacity = (_prefs.getInt(_keyBackgroundOpacity) ??
            BackgroundSettings.defaultOpacity)
        .clamp(BackgroundSettings.minOpacity, BackgroundSettings.maxOpacity);
    return BackgroundSettings(
      imageFilename: image,
      blur: blur,
      opacity: opacity,
    );
  }

  @override
  Future<void> setBackgroundSettings(BackgroundSettings settings) async {
    await _prefs.setString(_keyBackgroundImage, settings.imageFilename.trim());
    await _prefs.setInt(
      _keyBackgroundBlur,
      settings.blur.clamp(
        BackgroundSettings.minBlur,
        BackgroundSettings.maxBlur,
      ),
    );
    await _prefs.setInt(
      _keyBackgroundOpacity,
      settings.opacity.clamp(
        BackgroundSettings.minOpacity,
        BackgroundSettings.maxOpacity,
      ),
    );
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.isEmpty) return defaultServerUrl;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'http://$trimmed';
  }
}
