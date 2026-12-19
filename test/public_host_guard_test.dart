// SSRF guard: private hosts refused for embeds/reader/relay fetches,
// direct-voice base URLs https-only (exact loopback exception).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/preview/reader_document.dart';
import 'package:hermes_android/core/services/client_direct_voice.dart';
import 'package:hermes_android/core/services/public_host_guard.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('isPrivateHost', () {
    test('refuses private, loopback, link-local and numeric forms', () {
      for (final host in [
        '127.0.0.1',
        '10.0.0.5',
        '172.16.0.1',
        '192.168.1.10',
        '169.254.169.254',
        '100.64.0.1',
        '::1',
        'fe80::1',
        'fd00::1',
        'localhost',
        'x.localhost',
        'printer.local',
        'svc.internal',
        'host.ts.net',
        'nas.lan',
        'box.home.arpa',
        'singlelabel',
        '2130706433',
        '0x7f000001',
        '127.1',
        '0177.0.0.1',
        '0x7f.0.0.1',
        '::ffff:0:7f00:1',
        '2001:10::1',
        '2001:1f::ffff',
        '2606:4700::5efe:7f00:1',
        '192.88.99.1',
        '::ffff:192.88.99.1',
        '64:ff9b::c058:6301',
      ]) {
        expect(isPrivateHost(host), isTrue, reason: host);
      }
    });

    test('allows public hosts', () {
      for (final host in ['example.com', '8.8.8.8', 'api.openai.com']) {
        expect(isPrivateHost(host), isFalse, reason: host);
      }
    });
  });

  group('isPublicHttpsUrl (push relay fence)', () {
    test('only public https passes', () {
      expect(isPublicHttpsUrl('https://relay.example.com'), isTrue);
      // Non-443 public https is upstream-normal, not refused.
      expect(isPublicHttpsUrl('https://relay.example.com:8443'), isTrue);
      // Server-side fence: no phone opt-in exists here at all, so a
      // LAN host is refused however the phone user listed it.
      expect(isPublicHttpsUrl('https://192.168.1.10/relay'), isFalse);
      expect(isPublicHttpsUrl('https://192.168.1.11/relay'), isFalse);
      for (final url in [
        'http://relay.example.com',
        'https://192.168.1.10/relay',
        'https://127.0.0.1/relay',
        'https://169.254.169.254/latest/meta-data',
        'https://user@relay.example.com',
        '//relay.example.com',
        null,
        '',
      ]) {
        expect(isPublicHttpsUrl(url), isFalse, reason: '$url');
      }
    });
  });

  group('reader PreviewPolicy private host', () {
    final policy = PreviewPolicy(Uri.parse('https://gateway.example.com'));
    test('https private host refused, public allowed', () {
      expect(
        () => policy.accept('https://192.168.1.10/admin'),
        throwsA(isA<PreviewError>()),
      );
      expect(
        () => policy.accept('https://169.254.169.254/'),
        throwsA(isA<PreviewError>()),
      );
      expect(policy.accept('https://example.com/page').host, 'example.com');
    });
  });

  group('secureDirectVoiceBaseUrl', () {
    test('https and exact loopback http pass', () {
      for (final url in [
        'https://api.openai.com/v1',
        'https://provider.example.com:8443/v1',
        'http://127.0.0.1:11434/v1',
        'http://localhost:8000/v1',
        'http://[::1]:8000/v1',
      ]) {
        expect(secureDirectVoiceBaseUrl(url), isTrue, reason: url);
      }
    });

    test('loopback arbitrary port/path passes as upstream', () {
      for (final url in [
        'http://127.0.0.1:2375/v1',
        'http://127.0.0.1:5000/api/v1',
        'http://localhost:22/v1',
        'http://127.0.0.1/v1',
      ]) {
        expect(secureDirectVoiceBaseUrl(url), isTrue, reason: url);
      }
      // Private https only via exact allowed_private opt-in.
      expect(secureDirectVoiceBaseUrl('https://192.168.1.10/v1'), isFalse);
      expect(
        secureDirectVoiceBaseUrl(
          'https://192.168.1.10/v1',
          allowedPrivateHosts: {'192.168.1.10'},
        ),
        isTrue,
      );
    });

    test('plaintext non-loopback and tricks refused', () {
      for (final url in [
        'http://api.example.com/v1',
        'http://192.168.1.10:8000/v1',
        'http://127.0.0.2/v1',
        'http://2130706433/v1',
        'http://sub.localhost/v1',
        'https://192.168.1.10/v1',
        'https://169.254.169.254/v1',
        'ftp://api.example.com/v1',
        '//api.example.com/v1',
        'https://user@api.example.com/v1',
        'https://api.example.com/v1?api_key=x',
        'https://api.example.com/v1#frag',
        '',
      ]) {
        expect(secureDirectVoiceBaseUrl(url), isFalse, reason: url);
      }
    });
  });

  group('direct voice wire guard (no Rust lib)', () {
    test('insecure STT/TTS never send', () async {
      var sends = 0;
      final store = VoiceClientConfigStore(
        fetchConfig: () async => null,
        httpClient: MockClient((_) async {
          sends++;
          return http.Response('', 307);
        }),
      );
      const stt = DirectSttConfig(
        wire: 'openai-multipart',
        provider: 'x',
        baseUrl: 'http://192.168.1.10:8000/v1',
        apiKey: 'k',
        model: 'm',
        language: null,
        timeoutSeconds: 5,
        hallucinationPhrases: [],
        repeatPattern: null,
      );
      const tts = DirectTtsConfig(
        wire: 'openai-speech',
        provider: 'x',
        baseUrl: 'http://192.168.1.10:8000/v1',
        apiKey: 'k',
        model: 'm',
        voice: null,
        speed: null,
        extraBody: {},
      );
      await expectLater(
        store.transcribe(
          'tidak-ada.m4a',
          fileName: 'tidak-ada.m4a',
          mimeType: 'audio/mp4',
          config: const VoiceClientConfig(stt: stt, tts: null),
        ),
        throwsA(isA<ClientDirectVoiceException>()),
      );
      await expectLater(
        store.synthesize(
          'hello',
          config: const VoiceClientConfig(stt: null, tts: tts),
        ),
        throwsA(isA<ClientDirectVoiceException>()),
      );
      expect(sends, 0);
      try {
        store.dispose();
      } on StateError {
        // Rust lib absent locally; dispose fence throws after cleanup.
      }
    });
  });

  group('isRelayUrlAllowed', () {
    test('server loopback and public https pass, private refused', () {
      expect(isRelayUrlAllowed('http://127.0.0.1:8651'), isTrue);
      expect(isRelayUrlAllowed('https://relay.example.com'), isTrue);
      expect(isRelayUrlAllowed('https://relay.example.com:8443'), isFalse);
      for (final url in [
        'http://192.168.1.10:8651',
        'https://169.254.169.254/',
        'http://relay.example.com',
        'https://10.0.0.1/',
        'https://192.168.1.10:8443/relay',
        'https://nas.home.arpa/relay',
        'http://127.0.0.1:2375/v1.24/containers/create',
        'http://localhost:8651',
        'http://[::1]:8651',
        'https://127.0.0.1:8651',
        'http://127.0.0.1:8651/notify',
        'http://127.0.0.1:8651?x=1',
        'http://127.0.0.1',
        'http://127.0.0.1:8652',
      ]) {
        expect(isRelayUrlAllowed(url), isFalse, reason: url);
      }
    });
  });

  group('pinnedPublicConnectionFactory reject paths', () {
    test('proxy, http and private literal refused without network', () async {
      await expectLater(
        pinnedPublicConnectionFactory(
          Uri.parse('https://example.com/'),
          'proxy.example',
          8080,
        ),
        throwsA(isA<SocketException>()),
      );
      await expectLater(
        pinnedPublicConnectionFactory(
          Uri.parse('http://example.com/'),
          null,
          null,
        ),
        throwsA(isA<SocketException>()),
      );
      await expectLater(
        pinnedPublicConnectionFactory(
          Uri.parse('https://192.168.1.10/'),
          null,
          null,
        ),
        throwsA(isA<SocketException>()),
      );
      // Opted-in loopback/link-local/metadata literals still refused
      // before any DNS: the opt-in can never name them.
      for (final url in [
        'https://127.0.0.1/',
        'https://[::1]/',
        'https://169.254.169.254/',
        'https://[fd00:ec2::254]/',
      ]) {
        await expectLater(
          pinnedPublicConnectionFactory(
            Uri.parse(url),
            null,
            null,
            allowedPrivateHosts: {'127.0.0.1', '::1', '169.254.169.254'},
          ),
          throwsA(isA<SocketException>()),
          reason: url,
        );
      }
    });
  });
}
