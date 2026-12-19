// allowed_private end-to-end: user opt-in store + voice/reader fences.
// Push relay/endpoint are server-side fetches and deliberately get no
// phone opt-in. Mutant pins: settings mount, startup load, voice
// store wiring + cache clear, push source, reader live global.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/preview/reader_document.dart';
import 'package:hermes_android/core/services/allowed_private_hosts.dart';
import 'package:hermes_android/core/services/client_direct_voice.dart'
    show VoiceClientConfigStore, secureDirectVoiceBaseUrl;
import 'package:hermes_android/core/services/public_host_guard.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/ui/render_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    allowedPrivateHosts.value = const {};
  });
  tearDown(() => allowedPrivateHosts.value = const {});

  group('AllowedPrivateHostsPreference.normalize', () {
    test('canonicalizes exact hosts, IPv6 RFC 5952', () {
      expect(
        AllowedPrivateHostsPreference.parse(
          '192.168.1.10, NAS.Home.Arpa., [fd00::1]',
        ),
        {'192.168.1.10', 'nas.home.arpa', 'fd00::1'},
      );
      expect(AllowedPrivateHostsPreference.parse(''), isEmpty);
      for (final (raw, canonical) in [
        ('fd00:0:0:0:0:0:0:1', 'fd00::1'),
        ('[FD00:0:0:0::1]', 'fd00::1'),
        ('fd00:0:0:1:0:0:0:1', 'fd00:0:0:1::1'),
        ('0:0:0:0:0:ffff:c0a8:10a', '::ffff:192.168.1.10'),
        ('100.100.0.5', '100.100.0.5'), // Tailscale CGNAT stays allowed
        ('nas', 'nas'),
        ('a-1.home.arpa', 'a-1.home.arpa'),
      ]) {
        expect(
          AllowedPrivateHostsPreference.normalize(raw),
          canonical,
          reason: raw,
        );
      }
    });

    test(
      'refuses [], non-canonical, loopback/linklocal/metadata/localhost',
      () {
        for (final bad in [
          '[]',
          '[192.168.1.10]',
          '[nas.home.arpa]',
          '[fd00::1',
          'fd00::1]',
          'https://192.168.1.10',
          '192.168.1.10:8443',
          '192.168.1.10/path',
          '*.home.arpa',
          'user@nas.home.arpa',
          'a..b',
          '192.168.001.010',
          '192.168.1',
          '192.168.1.999',
          '3232235786',
          '0x7f000001',
          '0177.0.0.1',
          '127.1',
          '192.168.1.10.',
          'nas..',
          'example.123',
          'example.0x7f',
          '127.0.0.1',
          '127.0.0.2',
          '::1',
          '0:0:0:0:0:0:0:1',
          '[::1]',
          '::ffff:127.0.0.1',
          '169.254.1.1',
          '169.254.169.254',
          '169.254.170.2',
          '100.100.100.200',
          'fd00:ec2::254',
          'fe80::1',
          'febf::1',
          'ff02::1',
          '224.0.0.1',
          '0.0.0.0',
          '::',
          'localhost',
          'svc.localhost',
          'metadata.google.internal',
          'metadata.google.com',
          '192.0.2.1',
          '198.18.0.1',
          '240.0.0.1',
          '2001:db8::1',
          'fe80::1%eth0',
        ]) {
          expect(
            AllowedPrivateHostsPreference.normalize(bad),
            isNull,
            reason: bad,
          );
          expect(AllowedPrivateHostsPreference.parse(bad), isNull, reason: bad);
        }
      },
    );

    test('strict DNS labels', () {
      for (final bad in [
        '-nas.home.arpa',
        'nas-.home.arpa',
        'nas_home.home.arpa',
        '_dmarc.example.com',
        '.nas.home.arpa',
        '${'a' * 64}.home.arpa',
        'nas home.arpa',
        'nas!.home.arpa',
      ]) {
        expect(
          AllowedPrivateHostsPreference.normalize(bad),
          isNull,
          reason: bad,
        );
      }
      expect(
        AllowedPrivateHostsPreference.normalize('${'a' * 63}.home.arpa'),
        isNotNull,
      );
    });

    test('set persists sorted canonical and loadFromPrefs restores', () async {
      final prefs = await SharedPreferences.getInstance();
      await AllowedPrivateHostsPreference.set(prefs, {
        'NAS.Home.Arpa.',
        '192.168.1.10',
        'fd00:0:0:0::1',
        '127.0.0.1', // programmatic bypass attempt: dropped on write
        '[]',
      });
      expect(allowedPrivateHosts.value, {
        '192.168.1.10',
        'fd00::1',
        'nas.home.arpa',
      });
      expect(prefs.getStringList(AllowedPrivateHostsPreference.storageKey), [
        '192.168.1.10',
        'fd00::1',
        'nas.home.arpa',
      ]);
      allowedPrivateHosts.value = const {};
      AllowedPrivateHostsPreference.loadFromPrefs(prefs);
      expect(allowedPrivateHosts.value, {
        '192.168.1.10',
        'fd00::1',
        'nas.home.arpa',
      });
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

    test('startup load wires the stored opt-in into the live set', () async {
      // Mutant pin: removing the loadFromPrefs call from
      // NextGenPreferences.load must fail here.
      SharedPreferences.setMockInitialValues({
        AllowedPrivateHostsPreference.storageKey: [
          '192.168.1.10',
          '127.0.0.1',
          'fd00:0:0:0::1',
        ],
      });
      final prefs = await SharedPreferences.getInstance();
      NextGenPreferences.load(prefs);
      expect(allowedPrivateHosts.value, {'192.168.1.10', 'fd00::1'});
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
      expect(
        secureDirectVoiceBaseUrl(
          'https://[fd00:0:0:0::1]:8443/v1',
          allowedPrivateHosts: const {'fd00::1'},
        ),
        isTrue,
      );
      expect(
        secureDirectVoiceBaseUrl(
          'https://169.254.169.254/v1',
          allowedPrivateHosts: const {'169.254.169.254'},
        ),
        isFalse,
      );
    });

    test('push relay+endpoint: phone opt-in does not apply server-side', () {
      allowedPrivateHosts.value = opted;
      expect(isRelayUrlAllowed('https://192.168.1.10:8443/relay'), isFalse);
      expect(isRelayUrlAllowed('https://192.168.1.10/relay'), isFalse);
      expect(isPublicHttpsUrl('https://192.168.1.10:8443/up'), isFalse);
      expect(isRelayUrlAllowed('https://relay.example.com:8443'), isFalse);
      expect(isRelayUrlAllowed('https://relay.example.com'), isTrue);
      expect(isRelayUrlAllowed('http://127.0.0.1:8651'), isTrue);
      // Mutant pin: re-wiring the phone opt-in into connector_push
      // (relay or endpoint) must fail here.
      final push = File(
        'lib/core/services/connector_push.dart',
      ).readAsStringSync();
      expect(push, isNot(contains('allowedPrivateHosts')));
      expect(push, contains('isRelayUrlAllowed(relayUrl)'));
      expect(push, contains('isPublicHttpsUrl(latest.endpoint)'));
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

    test('reader default policy reads the live opt-in set', () {
      // Mutant pin: dropping the live-global fallback in PreviewPolicy
      // must fail here.
      final policy = PreviewPolicy(Uri.parse('https://gateway.example.com'));
      allowedPrivateHosts.value = const {'fd00::1'};
      expect(
        policy.accept('https://[fd00:0:0:0::1]/page').host,
        'fd00:0:0:0::1',
      );
      allowedPrivateHosts.value = const {};
      expect(
        () => policy.accept('https://[fd00::1]/page'),
        throwsA(isA<PreviewError>()),
      );
    });
  });

  group('DNS fence for opted-in hosts', () {
    List<InternetAddress> addrs(List<String> raw) =>
        raw.map(InternetAddress.new).toList();

    test('opted private name: private answers only, never forbidden', () {
      bool ok(List<String> raw) => pinnedDnsAnswersAllowed(
        'nas.home.arpa',
        addrs(raw),
        allowedPrivate: true,
      );
      expect(ok(['192.168.1.10']), isTrue);
      expect(ok(['fd00::1', '10.0.0.5']), isTrue);
      expect(ok(['100.100.0.5']), isTrue);
      for (final raw in [
        ['127.0.0.1'],
        ['127.0.0.2'],
        ['::1'],
        ['169.254.169.254'],
        ['169.254.1.1'],
        ['fe80::1'],
        ['ff02::1'],
        ['224.0.0.1'],
        ['fd00:ec2::254'],
        ['100.100.100.200'],
        ['::ffff:127.0.0.1'],
        ['8.8.8.8'],
        ['192.168.1.10', '127.0.0.1'],
        ['192.0.2.1'],
      ]) {
        expect(ok(raw), isFalse, reason: '$raw');
      }
      expect(ok([]), isFalse);
    });

    test('opted public name gains no private DNS privilege', () {
      bool ok(List<String> raw) => pinnedDnsAnswersAllowed(
        'provider.example.com',
        addrs(raw),
        allowedPrivate: true,
      );
      expect(ok(['93.184.216.34']), isTrue);
      for (final raw in [
        ['192.168.1.10'],
        ['10.0.0.5'],
        ['fd00::1'],
        ['127.0.0.1'],
        ['169.254.169.254'],
        ['93.184.216.34', '192.168.1.10'],
      ]) {
        expect(ok(raw), isFalse, reason: '$raw');
      }
    });

    test('opted IP literal must answer with itself', () {
      expect(
        pinnedDnsAnswersAllowed(
          '192.168.1.10',
          addrs(['192.168.1.10']),
          allowedPrivate: true,
        ),
        isTrue,
      );
      expect(
        pinnedDnsAnswersAllowed(
          '192.168.1.10',
          addrs(['192.168.1.11']),
          allowedPrivate: true,
        ),
        isFalse,
      );
      expect(
        pinnedDnsAnswersAllowed('nas.home.arpa', addrs(['192.168.1.10'])),
        isFalse,
      );
      expect(
        pinnedDnsAnswersAllowed('example.com', addrs(['93.184.216.34'])),
        isTrue,
      );
      // Mutant pin: the pinned factory must actually call the fence.
      final guard = File(
        'lib/core/services/public_host_guard.dart',
      ).readAsStringSync();
      expect(guard, contains('if (!pinnedDnsAnswersAllowed('));
    });
  });

  group('voice store wiring (mutant pins)', () {
    test('opt-in change clears cache and re-parses LAN provider', () async {
      var fetches = 0;
      final store = VoiceClientConfigStore(
        fetchConfig: () async {
          fetches++;
          return {
            'ok': true,
            'stt': {
              'mode': 'direct',
              'wire': 'openai-multipart',
              'base_url': 'https://192.168.1.10:8443/v1',
              'api_key': 'k',
              'model': 'm',
            },
            'tts': {'mode': 'relay'},
          };
        },
      );
      addTearDown(() {
        try {
          store.dispose();
        } on StateError {
          // Rust lib absent locally; dispose fence throws after cleanup.
        }
      });
      expect((await store.configFor('scope'))?.stt, isNull);
      expect((await store.configFor('scope'))?.stt, isNull);
      expect(fetches, 1);
      // Opting in must drop the cached relay verdict (listener pin)
      // and the re-parse must pass the live opt-in through (_load pin).
      allowedPrivateHosts.value = const {'192.168.1.10'};
      expect((await store.configFor('scope'))?.stt, isNotNull);
      expect(fetches, 2);
      allowedPrivateHosts.value = const {};
      expect((await store.configFor('scope'))?.stt, isNull);
      expect(fetches, 3);
    });
  });

  group('settings mount + dialog (mutant pins)', () {
    test('settings page mounts the allowed-private item', () {
      final settings = File(
        'lib/nextgen/ui/settings_page.dart',
      ).readAsStringSync();
      expect(settings, contains("id: 'ng.chat.allowedPrivateHosts'"));
      expect(
        settings,
        contains('NgAllowedPrivateHostsSetting(prefs: scope.prefs)'),
      );
    });

    testWidgets('dialog has labelText, refuses bad, saves canonical', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: NgAllowedPrivateHostsSetting(prefs: prefs),
            ),
          ),
        ),
      );
      final tile = find.byKey(
        const ValueKey('ng-allowed-private-hosts-setting'),
      );
      expect(tile, findsOneWidget);
      expect(find.text('Allowed private hosts'), findsOneWidget);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      final field = find.byKey(
        const ValueKey('ng-allowed-private-hosts-field'),
      );
      expect(field, findsOneWidget);
      expect(
        tester.widget<TextField>(field).decoration?.labelText,
        'Allowed private hosts',
      );

      await tester.enterText(field, '127.0.0.1');
      await tester.tap(
        find.byKey(const ValueKey('ng-allowed-private-hosts-save')),
      );
      await tester.pumpAndSettle();
      expect(field, findsOneWidget); // dialog stays, error shown
      expect(allowedPrivateHosts.value, isEmpty);

      await tester.enterText(field, '192.168.1.10, [fd00:0:0:0::1]');
      await tester.tap(
        find.byKey(const ValueKey('ng-allowed-private-hosts-save')),
      );
      await tester.pumpAndSettle();
      expect(field, findsNothing);
      expect(allowedPrivateHosts.value, {'192.168.1.10', 'fd00::1'});
      expect(prefs.getStringList(AllowedPrivateHostsPreference.storageKey), [
        '192.168.1.10',
        'fd00::1',
      ]);
    });
  });
}
