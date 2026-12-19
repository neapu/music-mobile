import 'dart:io';

import 'package:flutter/services.dart';

import 'app_config_store.dart';

class LocalNetworkPermission {
  static bool isLocalNetworkUrl(String rawUrl) {
    final normalized = SharedPreferencesConfigStore.normalizeBaseUrl(rawUrl);
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty) return false;

    var host = uri.host.toLowerCase();
    if (host.startsWith('[') && host.endsWith(']')) {
      host = host.substring(1, host.length - 1);
    }
    final zoneIdx = host.indexOf('%');
    if (zoneIdx >= 0) {
      host = host.substring(0, zoneIdx);
    }

    if (host.isEmpty ||
        host == 'localhost' ||
        host == '::1' ||
        host.startsWith('127.')) {
      return false;
    }
    if (host.contains(':')) {
      return _isLocalIpv6(host);
    }
    if (host.endsWith('.local') || host.endsWith('.lan') || !host.contains('.')) {
      return true;
    }
    return _isLocalIpv4(host);
  }

  static bool _isLocalIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return false;
      octets.add(value);
    }
    final a = octets[0];
    final b = octets[1];
    if (a == 10) return true; // 10.0.0.0/8
    if (a == 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12
    if (a == 192 && b == 168) return true; // 192.168.0.0/16
    if (a == 169 && b == 254) return true; // 169.254.0.0/16
    if (a == 100 && b >= 64 && b <= 127) return true; // 100.64.0.0/10 (CGNAT)
    if (a >= 224 && a <= 239) return true; // 224.0.0.0/4 (Multicast)
    if (octets.every((o) => o == 255)) return true; // Broadcast
    return false;
  }

  static bool _isLocalIpv6(String host) {
    if (host.startsWith('::ffff:')) {
      return _isLocalIpv4(host.substring('::ffff:'.length));
    }
    final firstSep = host.indexOf(':');
    final firstPart = firstSep >= 0 ? host.substring(0, firstSep) : host;
    final firstSegment = int.tryParse(firstPart, radix: 16);
    if (firstSegment == null) return false;
    if ((firstSegment & 0xFFC0) == 0xFE80) return true; // fe80::/10
    if ((firstSegment & 0xFE00) == 0xFC00) return true; // fc00::/7
    if ((firstSegment & 0xFF00) == 0xFF00) return true; // ff00::/8
    return false;
  }
}

abstract interface class PlatformPermissions {
  Future<bool> isLocalNetworkPermissionRequired();
  Future<bool> isLocalNetworkPermissionGranted();
  Future<bool> requestLocalNetworkPermission();
  Future<void> ensureNotificationPermission();
  Future<void> openAppSettings();
}

class MethodChannelPlatformPermissions implements PlatformPermissions {
  static const MethodChannel _channel =
      MethodChannel('com.neapu.music/platform_permissions');

  @override
  Future<bool> isLocalNetworkPermissionRequired() async {
    if (!Platform.isAndroid) return false;
    try {
      final result = await _channel
          .invokeMethod<bool>('isLocalNetworkPermissionRequired');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> isLocalNetworkPermissionGranted() async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel
          .invokeMethod<bool>('isLocalNetworkPermissionGranted');
      return result ?? true;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<bool> requestLocalNetworkPermission() async {
    if (!Platform.isAndroid) return true;
    try {
      final result = await _channel
          .invokeMethod<bool>('requestLocalNetworkPermission');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> ensureNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('ensureNotificationPermission');
    } catch (_) {}
  }

  @override
  Future<void> openAppSettings() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await _channel.invokeMethod<bool>('openAppSettings');
    } catch (_) {}
  }
}
