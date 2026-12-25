// Integrate29: parse tier15 malformed-input hardening + a11y tile labels.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/client_certificate.dart';
import 'package:hermes_android/core/models/connection.dart';
import 'package:hermes_android/core/models/session_timeline.dart';
import 'package:hermes_android/core/services/config_backup.dart';
import 'package:hermes_android/core/services/hermes_sign_in.dart';
import 'package:hermes_android/core/widgets/a11y_controls.dart';

void main() {
  group('tier15 saved connection', () {
    Map<String, dynamic> base() => {
      'id': 'a',
      'label': 'A',
      'host': 'example.com',
    };

    test('non-bool use_https is FormatException, not plan error', () {
      expect(
        () => SavedConnection.fromMap({...base(), 'use_https': 'yes'}),
        throwsA(isA<FormatException>()),
      );
    });

    test('non-string identity is FormatException', () {
      expect(
        () => SavedConnection.fromMap({...base(), 'id': 7}),
        throwsA(isA<FormatException>()),
      );
    });

    test('malformed client certificate never silently dropped', () {
      expect(
        () => SavedConnection.fromMap({...base(), 'client_certificate': 'x'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => SavedConnection.fromMap({
          ...base(),
          'client_certificate': {'label': 1},
        }),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('tier15 client certificate metadata typed error', () {
    expect(
      () => ClientCertificateConfig.fromJson({
        'label': 'x',
        'certificate_pem_path': 3,
        'private_key_pem_path': 'k',
      }),
      throwsA(isA<FormatException>()),
    );
  });

  group('tier15 config backup', () {
    Map<String, dynamic> backup(Map<String, dynamic> conn) => {
      'format': ConfigBackup.format,
      'version': ConfigBackup.currentVersion,
      'connections': [conn],
    };
    Map<String, dynamic> conn() => {
      'id': 'a',
      'label': 'A',
      'host': 'example.com',
    };

    test('non-bool mTLS marker fails closed', () {
      expect(
        () => ConfigBackup.fromJson(
          backup({...conn(), 'requires_client_certificate': 'yes'}),
        ),
        throwsA(isA<ConfigBackupException>()),
      );
    });

    test('non-string custom header value rejected', () {
      expect(
        () => ConfigBackup.fromJson(
          backup({
            ...conn(),
            'custom_headers': {'X-Test': 5},
          }),
        ),
        throwsA(isA<ConfigBackupException>()),
      );
    });
  });

  test('tier15 timeline preview never stringified', () {
    final e = SessionTimelineEntry.fromJson({'row_id': 1, 'preview': 42});
    expect(e.preview, '');
  });

  test('tier15 gateway status name null falls back to id, int skipped', () {
    final s = GatewayStatus.fromJson({
      'auth_providers': [
        {'name': null, 'id': 'basic'},
        {'name': 9, 'id': 'spoof'},
      ],
    });
    expect(s.authProviders, ['basic']);
  });

  testWidgets('a11y switch tile label carries title and subtitle', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A11ySwitchTile(
            child: SwitchListTile(
              title: const Text('Tray'),
              subtitle: const Text('Close to tray'),
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Tray · Close to tray'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a11y checkbox semanticSubtitle distinguishes entries', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A11yCheckboxTile(
            semanticSubtitle: 'config.json',
            child: CheckboxListTile(
              title: const Text('File'),
              value: false,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('File · config.json'), findsOneWidget);
    handle.dispose();
  });
}
