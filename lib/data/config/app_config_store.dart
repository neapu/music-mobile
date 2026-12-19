import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class AppConfigStore {
  String getServerUrl();
  Future<String> setServerUrl(String url);

  ThemeMode getThemeMode();
  Future<void> setThemeMode(ThemeMode mode);
}

class SharedPreferencesConfigStore implements AppConfigStore {
  SharedPreferencesConfigStore(this._prefs);

  static const String defaultServerUrl = 'http://127.0.0.1:6782';
  static const String _keyServerUrl = 'server_url';
  static const String _keyThemeMode = 'theme_mode';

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
