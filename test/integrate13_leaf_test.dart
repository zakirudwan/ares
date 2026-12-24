// Integrate13 dormant leaves (Ares v5.5.2 verbatim + header gate,
// no callers wired): hermes_install_paths, ares_catalog_patch,
// server_plugins. Lib missing vs v5.5.2: 103 -> 100. Unit cases
// pilah from upstream desktop_local_runtime_services_test /
// server_plugins_test (pure parts only; installer/supervisor/page
// stay deferred with their wiring).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/desktop_local_runtime/ares_catalog_patch.dart';
import 'package:hermes_android/core/services/desktop_local_runtime/hermes_install_paths.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/server_plugins.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('leaf bodies are byte-identical to v5.5.2 below the header', () {
    const expected = {
      'lib/core/services/desktop_local_runtime/hermes_install_paths.dart': (
        7,
        '9930699f99e7bf42e9ccb485c4516287de880be719c54c03c9d005bfe5386190',
      ),
      'lib/core/services/desktop_local_runtime/ares_catalog_patch.dart': (
        6,
        '73b013e13e70adb09748b64027fb1a0f068c016aa7176fc4d4ec4f04afa21b81',
      ),
      'lib/nextgen/data/server_plugins.dart': (
        9,
        '65596eb21054c93bb09e4011e4d345a32f192ea66a0b822aa844af8ddb8eec21',
      ),
    };
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsBytesSync();
      final text = utf8.decode(lines);
      final body = text.split('\n').skip(entry.value.$1).join('\n');
      expect(
        sha256.convert(utf8.encode(body)).toString(),
        entry.value.$2,
        reason: entry.key,
      );
      expect(
        text.split('\n').first,
        startsWith('// Dormant leaf ported from Ares v5.5.2'),
      );
      expect(text, contains('WIRING GATE'), reason: entry.key);
    }
  });

  test('no lib caller imports the new leaves', () {
    const leaves = {
      'hermes_install_paths.dart',
      'ares_catalog_patch.dart',
      'server_plugins.dart',
    };
    // Dormant-on-dormant importers, exact path -> exact basenames
    // only: the integrate16 dormant cluster imports these leaves
    // transitively while staying dormant itself (hash-pinned in
    // integrate16_leaf_test, no wired caller), and the integrate22
    // dormant host-browser page leaf imports server_plugins
    // verbatim (hash-pinned in integrate22_test, no wired caller).
    // No whole-path skip: an exempt path importing any other leaf
    // still offends, as does any other importer.
    const allowedByPath = {
      'lib/core/services/desktop_local_runtime/ares_local_catalog.dart': {
        'ares_catalog_patch.dart',
        'hermes_install_paths.dart',
      },
      'lib/core/services/desktop_local_runtime/hermes_installer.dart': {
        'hermes_install_paths.dart',
      },
      'lib/core/services/desktop_local_runtime/hermes_serve_supervisor.dart': {
        'hermes_install_paths.dart',
      },
      'lib/nextgen/ui/host_browser_page.dart': {'server_plugins.dart'},
      // Integrate23 dormant leaves, same exact allowance shape.
      'lib/core/services/desktop_local_runtime/desktop_local_runtime_platform.dart':
          {'hermes_install_paths.dart'},
      'lib/nextgen/ui/server_plugins_page.dart': {'server_plugins.dart'},
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (leaves.contains(entity.path.split('/').last)) continue;
      final allowed = allowedByPath[entity.path] ?? const <String>{};
      for (final line in entity.readAsLinesSync()) {
        if (!line.startsWith('import')) continue;
        for (final leaf in leaves) {
          if (!allowed.contains(leaf) && line.contains(leaf)) {
            offenders.add('${entity.path}: $line');
          }
        }
      }
    }
    expect(offenders, isEmpty);
  });

  group('hermes_install_paths (upstream pure cases)', () {
    test('posix paths and installer argv', () {
      final paths = DesktopHermesPaths(
        root: '/support/local-hermes/',
        os: HermesHostOs.linux,
      );
      expect(paths.root, '/support/local-hermes');
      expect(paths.agentDir, '/support/local-hermes/agent');
      expect(paths.homeDir, '/support/local-hermes/home');
      expect(paths.binaryCandidates, [
        '/support/local-hermes/agent/.hermes/bin/hermes',
        '/support/local-hermes/agent/venv/bin/hermes',
      ]);
      final command = paths.installCommand('/tmp/hermes-install.sh');
      expect(command.executable, '/bin/bash');
      expect(command.arguments, containsAllInOrder(['--non-interactive']));
      expect(command.arguments, contains('--no-gateway-service'));
      expect(paths.serveArguments(9123), [
        'serve',
        '--host',
        '127.0.0.1',
        '--port',
        '9123',
        '--isolated',
      ]);
      expect(paths.baseEnvironment()['HERMES_HOME'], paths.homeDir);
    });

    test('windows paths, argv, cmd launcher wrap', () {
      final paths = DesktopHermesPaths(
        root: r'C:\Users\x\AppData\local-hermes\\',
        os: HermesHostOs.windows,
      );
      expect(paths.agentDir, r'C:\Users\x\AppData\local-hermes\agent');
      expect(paths.installerFileName, 'hermes-install.ps1');
      final command = paths.installCommand(r'C:\tmp\hermes-install.ps1');
      expect(command.executable, 'powershell.exe');
      expect(command.arguments, contains('-NoGatewayService'));
      expect(
        paths.binaryCommand(r'C:\bin\hermes.cmd', ['serve']).executable,
        'cmd.exe',
      );
      expect(
        paths.binaryCommand(r'C:\bin\hermes.exe', ['serve']).executable,
        r'C:\bin\hermes.exe',
      );
    });

    test('version parse and compare', () {
      expect(parseHermesVersion('Hermes Agent v0.12.3 (abc)'), '0.12.3');
      expect(parseHermesVersion('no version here'), isNull);
      expect(compareHermesVersions('1.0.8', '1.0.6'), greaterThan(0));
      expect(compareHermesVersions('1.0', '1.0.0'), 0);
      expect(compareHermesVersions('0.9.9', '1.0.0'), lessThan(0));
    });
  });

  test('ares_catalog_patch markers and fail-open shape', () {
    expect(aresCatalogPatch, contains('# >>> ares-local-catalog v2 >>>'));
    expect(aresCatalogPatch, contains('ARES_LOCAL_CATALOG'));
    expect(aresCatalogPatch, contains('Ares local catalog skipped'));
  });

  group('server_plugins (upstream pure cases)', () {
    test('specs: unique, pinned refs, catalog xor identifier', () {
      expect(serverPlugins, hasLength(6));
      expect(serverPlugins.map((s) => s.id).toSet(), hasLength(6));
      expect(serverPlugins.map((s) => s.name).toSet(), hasLength(6));
      for (final spec in serverPlugins) {
        expect(
          (spec.catalogName == null) != (spec.identifier == null),
          isTrue,
          reason: spec.name,
        );
        if (spec.ref != null) {
          expect(spec.ref, matches(RegExp(r'^[0-9a-f]{40}$')));
        }
        expect(spec.installParams['action'], 'install');
        expect(spec.installParams['enable'], isTrue);
      }
    });

    test('group completion support is fail-closed', () {
      expect(
        groupCompletionSupport({
          'ok': true,
          'driver': true,
          'features': [groupCompletionHandoffFeature],
        }),
        GroupCompletionSupport.supported,
      );
      expect(
        groupCompletionSupport({
          'ok': true,
          'driver': true,
          'features': <String>[],
        }),
        GroupCompletionSupport.coreUpdateRequired,
      );
      for (final bad in [
        {'ok': false, 'driver': true, 'features': <String>[]},
        {'driver': 'yes', 'features': <String>[]},
        {
          'driver': true,
          'features': [42],
        },
        <String, dynamic>{},
      ]) {
        expect(
          groupCompletionSupport(bad),
          GroupCompletionSupport.unknown,
          reason: '$bad',
        );
      }
    });

    test('stale owner host refuses before any network', () async {
      final gateway = NextGenGateway(
        SavedConnection(
          id: 'c1',
          label: 'Home',
          host: '10.0.0.5',
          port: 9119,
          apiKey: 'test',
          desktopGatewayUrl: 'http://10.0.0.5:9119',
          singleLogin: true,
          signInMethod: 'none',
          dashboardProxied: true,
        ),
      );
      addTearDown(gateway.dispose);
      final host = GatewayServerPluginHost(gateway, mayUse: () => false);
      expect(host.isCurrent, isFalse);
      await expectLater(host.list(), throwsStateError);
      await expectLater(host.install(serverPlugins.first), throwsStateError);
    });
  });
}
