// Integrate11 dormant server maintenance payload+release (Ares
// v5.5.2 verbatim + dormant header, no callers wired; controller/
// screen/diagnostics deferred). Pins: runner hash, release pins
// inside the payload, licence assets byte-exact, and that the
// payload file body is the upstream raw string (never formatted).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/server_maintenance_payload.dart';
import 'package:hermes_android/core/services/server_maintenance_release.dart';

void main() {
  test('runner bytes hash to the release pin', () {
    final bytes = utf8.encode(maintenanceRunnerPython);
    expect(sha256.convert(bytes).toString(), maintenanceRunnerSha256);
    expect(
      maintenanceRunnerSha256,
      '54f60fd2c7f3e58c92f63966746321f916b581d5f7840b443be91c4b3f3061e0',
    );
    expect(
      maintenancePayloadSha256,
      'b6ecd3bf7daaa6e6be92c014b9f49b7be60a7b89e0d027e97ab76587ce8555f6',
    );
    expect(maintenanceBase, maintenancePriorSource);
  });

  test('payload embeds the release pins it must authenticate', () {
    for (final pin in [
      maintenanceCheckoutBase,
      maintenancePriorSource,
      maintenancePriorPayloadSha256,
      maintenanceSource,
      maintenancePayloadSha256,
    ]) {
      expect(maintenanceRunnerPython, contains(pin), reason: pin);
    }
    expect(maintenanceRunnerPython, startsWith('#!/usr/bin/env python3'));
  });

  test('licence assets are present and name the MIT terms', () {
    final license = File('assets/ares-maintenance-LICENSE.txt');
    final notice = File('assets/ares-maintenance-NOTICE.txt');
    expect(license.existsSync(), isTrue);
    expect(notice.existsSync(), isTrue);
    final licenseText = license.readAsStringSync();
    expect(licenseText, contains('MIT'));
    expect(licenseText, contains('Nous Research'));
    expect(notice.readAsStringSync(), contains('MIT'));
    // Byte pins: verbatim upstream assets, no header added.
    expect(
      sha256.convert(license.readAsBytesSync()).toString(),
      '15557f5853f3906298ffc1da1b977def39b65bd7f7c63d6cc3d5161ea5c505e3',
    );
    expect(
      sha256.convert(notice.readAsBytesSync()).toString(),
      'f380e68ac28fc7c3138a6ed3712374818d3035d989d66768529f0ce5191268d7',
    );
  });

  test('payload/release carry dormant header, body unformatted', () {
    for (final path in [
      'lib/core/services/server_maintenance_payload.dart',
      'lib/core/services/server_maintenance_release.dart',
    ]) {
      final lines = File(path).readAsLinesSync();
      expect(
        lines.first,
        startsWith('// Dormant leaf ported from Ares v5.5.2'),
        reason: path,
      );
    }
    // The raw-string payload must not be dart-formatted: its
    // closing marker stays exactly as upstream generated it.
    final payload = File(
      'lib/core/services/server_maintenance_payload.dart',
    ).readAsStringSync();
    expect(payload, contains("const maintenanceRunnerPython = r'''"));
    expect(payload.trimRight(), endsWith("''';"));
  });
}
