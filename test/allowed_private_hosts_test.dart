// allowed_private end-to-end: user opt-in store + voice/push/reader fences.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/preview/reader_document.dart';
import 'package:hermes_android/core/services/allowed_private_hosts.dart';
import 'package:hermes_android/core/services/client_direct_voice.dart'
    show secureDirectVoiceBaseUrl;
import 'package:hermes_android/core/services/public_host_guard.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() => allowedPrivateHosts.value = const {});

  group('AllowedPrivateHostsPreference', () {
    test('parse normalizes exact hosts and rejects non-hosts', () {
      expect(
        AllowedPrivateHostsPreference.parse(
          '192.168.1.10, NAS.Home.Arpa., [fd00::1]',
        ),
        {'192.168.1.10', 'nas.home.arpa', 'fd00::1'},
      );
      expect(AllowedPrivateHostsPreference.parse(''), isEmpty);
      for (final bad in [
        'https://192.168.1.10',
        '192.168.1.10:8443',
        '192.168.1.10/path',
        '*.home.arpa',
        'user@nas.home.arpa',
        'a..b',
      ]) {
        expect(AllowedPrivateHostsPreference.parse(bad), isNull, reason: bad);
      }
    });

    test('set persists sorted and loadFromPrefs restores', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await AllowedPrivateHostsPreference.set(prefs, {
        'nas.home.arpa',
        '192.168.1.10',
      });
      expect(allowedPrivateHosts.value, {'192.168.1.10', 'nas.home.arpa'});
      allowedPrivateHosts.value = const {};
      AllowedPrivateHostsPreference.loadFromPrefs(prefs);
      expect(allowedPrivateHosts.value, {'192.168.1.10', 'nas.home.arpa'});
    });

    test('parse refuses more than the host cap', () {
      final many = List.generate(33, (i) => 'host$i.home.arpa').join(',');
      expect(AllowedPrivateHostsPreference.parse(many), isNull);
    });

    test('corrupt stored values fail closed to empty', () async {
      SharedPreferences.setMockInitialValues({
        AllowedPrivateHostsPreference.storageKey: 'not-a-list',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(AllowedPrivateHostsPreference.read(prefs), isEmpty);
    });
  });

  group('fences honor exact opt-in only', () {
    const opted = {'192.168.1.10'};

    test('voice: private https only for opted host, http never', () {
      expect(secureDirectVoiceBaseUrl('https://192.168.1.10:8443/v1'), isFalse);
      expect(
        secureDirectVoiceBaseUrl(
          'https://192.168.1.10:8443/v1',
          allowedPrivateHosts: opted,
        ),
        isTrue,
      );
      expect(
        secureDirectVoiceBaseUrl(
          'http://192.168.1.10:8443/v1',
          allowedPrivateHosts: opted,
        ),
        isFalse,
      );
      expect(
        secureDirectVoiceBaseUrl(
          'https://192.168.1.11/v1',
          allowedPrivateHosts: opted,
        ),
        isFalse,
      );
    });

    test('push relay: opted LAN https any port, public stays 443', () {
      expect(isRelayUrlAllowed('https://192.168.1.10:8443/relay'), isFalse);
      expect(
        isRelayUrlAllowed(
          'https://192.168.1.10:8443/relay',
          allowedPrivateHosts: opted,
        ),
        isTrue,
      );
      expect(
        isRelayUrlAllowed(
          'http://192.168.1.10:8443/relay',
          allowedPrivateHosts: opted,
        ),
        isFalse,
      );
      expect(isRelayUrlAllowed('https://relay.example.com:8443'), isFalse);
      expect(isRelayUrlAllowed('https://relay.example.com'), isTrue);
      expect(isRelayUrlAllowed('http://127.0.0.1:8651'), isTrue);
    });

    test('push endpoint: opted distributor host passes', () {
      expect(isPublicHttpsUrl('https://192.168.1.10:8443/up'), isFalse);
      expect(
        isPublicHttpsUrl(
          'https://192.168.1.10:8443/up',
          allowedPrivateHosts: opted,
        ),
        isTrue,
      );
    });

    test('reader: opted intranet https accepted, http/other refused', () {
      final policy = PreviewPolicy(
        Uri.parse('https://gateway.example.com'),
        allowedPrivate: opted,
      );
      expect(
        policy.accept('https://192.168.1.10:8443/page').host,
        '192.168.1.10',
      );
      expect(
        () => policy.accept('http://192.168.1.10/page'),
        throwsA(isA<PreviewError>()),
      );
      expect(
        () => policy.accept('https://192.168.1.11/page'),
        throwsA(isA<PreviewError>()),
      );
      final closed = PreviewPolicy(Uri.parse('https://gateway.example.com'));
      expect(
        () => closed.accept('https://192.168.1.10/page'),
        throwsA(isA<PreviewError>()),
      );
    });
  });
}
