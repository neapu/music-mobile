import 'package:flutter_test/flutter_test.dart';
import 'package:neapu_music/data/config/app_config_store.dart';
import 'package:neapu_music/data/config/local_network_permission.dart';

void main() {
  group('LocalNetworkPermission', () {
    test('private IPv4 addresses are local network', () {
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://192.168.2.11:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('192.168.2.11:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://10.0.0.5:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://172.16.0.1:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://172.31.255.254:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://169.254.1.10:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://100.64.0.1:6782'), isTrue);
    });

    test('local hostnames and IPv6 are local network', () {
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://nas.local:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://music.lan:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://musicserver:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://[fe80::1]:6782'), isTrue);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://[fd12:3456:789a::1]:6782'), isTrue);
    });

    test('loopback and public addresses are not local network', () {
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://127.0.0.1:6782'), isFalse);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://localhost:6782'), isFalse);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://[::1]:6782'), isFalse);
      expect(LocalNetworkPermission.isLocalNetworkUrl('https://music.example.com'), isFalse);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://172.32.0.1:6782'), isFalse);
      expect(LocalNetworkPermission.isLocalNetworkUrl('http://8.8.8.8:6782'), isFalse);
    });

    test('normalizeBaseUrl adds http prefix and strips trailing slash', () {
      expect(
        SharedPreferencesConfigStore.normalizeBaseUrl('192.168.1.2:6782/'),
        'http://192.168.1.2:6782',
      );
      expect(
        SharedPreferencesConfigStore.normalizeBaseUrl('  '),
        SharedPreferencesConfigStore.defaultServerUrl,
      );
      expect(
        SharedPreferencesConfigStore.normalizeBaseUrl('https://a.com///'),
        'https://a.com',
      );
    });
  });
}
