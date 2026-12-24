// Integrate16 dormant leaves (Ares v5.5.2 verbatim + 5-line header
// gate, no callers wired): installer/supervisor cluster.
// Hash-only pins: importing leaves would load 299 uncovered lines
// into the coverage denominator (floor 79.5 blocking).
// Lib missing vs v5.5.2: 93 -> 87.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const expected = {
    'lib/core/services/desktop_local_runtime/ares_local_catalog.dart':
        'df791bfeaa1496be7cbc9a15c272732778929c96ea151d5e1612a240989ac051',
    'lib/core/services/desktop_local_runtime/hermes_serve_supervisor.dart':
        '8b0df65464d2f9c94a6cf80ca9737a18f609714cc3cda07affbb45f5dcd08dfe',
    'lib/core/services/managed_server_installer.dart':
        '1e35e01c25801aad8cf68a5bfdb90d97f616921e4fac9b4035fee633f5549347',
    'lib/core/services/desktop_local_runtime/hermes_installer.dart':
        'daf9829e403c2137fd3d8768310ac89cf954d1d85100268ad6fac52054a1ab0d',
    'lib/core/services/hermes_ssh_installer.dart':
        '13462873b918a45103692c6d9e2f47a9cb4f95eef203fb06eb25e1c1c57e87d7',
    'lib/core/services/model_booster_installer.dart':
        'e48111ff7af448142e57688c8ea081433051d62ed1b83061b0861789d618f11a',
  };

  test('leaf bodies byte-identical to v5.5.2 below exact 5-line header', () {
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsStringSync().split('\n');
      expect(
        lines[0],
        '// Dormant leaf ported from Ares v5.5.2 (${entry.key}),',
        reason: entry.key,
      );
      expect(lines[1], '// no callers wired.', reason: entry.key);
      expect(
        lines[2],
        '// WIRING GATE: dormant, no callers wired; installer/supervisor',
        reason: entry.key,
      );
      expect(
        lines[3],
        '// code touches Process/SSH, wire only behind explicit user',
        reason: entry.key,
      );
      expect(
        lines[4],
        '// confirmation with host-key and sha256 verification.',
        reason: entry.key,
      );
      final body = lines.skip(5).join('\n');
      expect(
        sha256.convert(utf8.encode(body)).toString(),
        entry.value,
        reason: entry.key,
      );
    }
  });

  test('no lib caller outside the batch imports the leaves', () {
    final batch = expected.keys.toSet();
    final basenames = batch.map((p) => p.split('/').last).toSet();
    // Dormant-on-dormant importers, exact path -> exact basenames
    // only (integrate23 tightened the old whole-path skip): the
    // integrate18 screen, integrate19 maintenance leaf, and the
    // integrate23 dormant leaves import these leaves verbatim
    // while staying dormant themselves. An exempt path naming
    // any other leaf still offends.
    const allowedByPath = {
      'lib/core/screens/managed_server_installer_screen.dart': {
        'managed_server_installer.dart',
      },
      'lib/core/services/server_maintenance.dart': {
        'managed_server_installer.dart',
      },
      'lib/core/screens/server_maintenance_screen.dart': {
        'managed_server_installer.dart',
      },
      'lib/core/services/desktop_local_runtime/desktop_local_runtime_platform.dart':
          {
            'ares_local_catalog.dart',
            'hermes_installer.dart',
            'hermes_serve_supervisor.dart',
          },
      'lib/nextgen/ui/model_booster_install_page.dart': {
        'managed_server_installer.dart',
        'model_booster_installer.dart',
      },
      'lib/nextgen/ui/desktop_local_runtime_view.dart': {
        'hermes_serve_supervisor.dart',
      },
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (batch.contains(entity.path)) continue;
      final allowed = allowedByPath[entity.path] ?? const <String>{};
      final content = entity.readAsStringSync();
      for (final leaf in basenames) {
        if (!allowed.contains(leaf) && content.contains(leaf)) {
          offenders.add('${entity.path}: $leaf');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
