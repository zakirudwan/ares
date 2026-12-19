import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/ssh_host_key_trust.dart';
import 'package:shared_preferences/shared_preferences.dart';

// A real ed25519 host public key and the fingerprint `ssh-keygen -lf` prints.
const _edLine =
    'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOqKeBsEDkBwxVTu0iDRQFIJwnb6FRCitUk6OY0gXq+O root@host';
const _edFingerprint = 'SHA256:qE7DINQygLvL65rC8Sg9X6JJCR6CfWr9J/+JuQGheCg';
const _other = 'SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('fingerprints from public key files', () {
    test('matches ssh-keygen -lf for a real ed25519 key', () {
      expect(sshFingerprintFromPublicKeyLine(_edLine), _edFingerprint);
      expect(sshFingerprintPattern.hasMatch(_edFingerprint), isTrue);
    });

    test('rejects lines that are not public keys', () {
      for (final line in [
        '',
        '# comment',
        'ssh-ed25519',
        'ssh-ed25519 !!!notbase64',
        // Valid base64 whose embedded type does not match the declared one.
        'ssh-rsa AAAAC3NzaC1lZDI1NTE5AAAAIOqKeBsEDkBwxVTu0iDRQFIJwnb6FRCitUk6OY0gXq+O',
        '-----BEGIN OPENSSH PRIVATE KEY-----',
      ]) {
        expect(sshFingerprintFromPublicKeyLine(line), isNull, reason: line);
      }
    });

    test('collects every key line across files', () {
      expect(
        sshFingerprintsFromPublicKeyFiles(['$_edLine\n', 'junk\n$_edLine']),
        {_edFingerprint},
      );
      expect(sshFingerprintsFromPublicKeyFiles(['nothing']), isEmpty);
    });
  });

  group('HostKeyResolver', () {
    HostKeyResolver withProbe(String? key, {void Function()? onProbe}) =>
        HostKeyResolver(
          probe: (_, _) async {
            onProbe?.call();
            return key;
          },
        );

    test('a typed fingerprint wins and nothing is probed', () async {
      var probed = false;
      final r = await withProbe(
        _edFingerprint,
        onProbe: () => probed = true,
      ).resolve(host: 'h', port: 22, manualFingerprint: ' $_other ');
      expect(r, isA<HostKeyTrusted>());
      expect((r as HostKeyTrusted).fingerprint, _other);
      expect(r.source, HostKeySource.manual);
      expect(probed, isFalse);
    });

    test('unreachable server', () async {
      final r = await withProbe(
        null,
      ).resolve(host: 'h', port: 22, manualFingerprint: '');
      expect(r, isA<HostKeyUnreachable>());
    });

    test('gateway-reported key is trusted and remembered', () async {
      final r = await withProbe(_edFingerprint).resolve(
        host: 'H',
        port: 22,
        manualFingerprint: '',
        gatewayKeys: () async => {_other, _edFingerprint},
      );
      expect((r as HostKeyTrusted).source, HostKeySource.gateway);
      expect(await const SshHostPinStore().read('h', 22), _edFingerprint);
    });

    test('a key the gateway does not report is a mismatch', () async {
      final r = await withProbe(_edFingerprint).resolve(
        host: 'h',
        port: 22,
        manualFingerprint: '',
        gatewayKeys: () async => {_other},
      );
      expect(r, isA<HostKeyMismatch>());
      expect((r as HostKeyMismatch).againstGateway, isTrue);
      expect(await const SshHostPinStore().read('h', 22), isNull);
    });

    test(
      'no gateway keys: first use asks, remembered key passes, a changed key fails',
      () async {
        final resolver = withProbe(_edFingerprint);
        Future<HostKeyResolution> go() => resolver.resolve(
          host: 'h',
          port: 2222,
          manualFingerprint: '',
          gatewayKeys: () async => throw StateError('older gateway'),
        );
        expect(await go(), isA<HostKeyNeedsConfirmation>());
        await const SshHostPinStore().remember('h', 2222, _edFingerprint);
        final again = await go();
        expect((again as HostKeyTrusted).source, HostKeySource.remembered);
        await const SshHostPinStore().remember('h', 2222, _other);
        final changed = await go();
        expect((changed as HostKeyMismatch).againstGateway, isFalse);
      },
    );

    test('a malformed typed fingerprint fails closed, never probed', () async {
      for (final bad in [
        'SHA256:short',
        'sha256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB',
        'SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB=',
        'SHA256:BB:BB:BB:BB:BB:BB:BB:BB:BB:BB:BB:BB:BB:BB:BB:BB',
        'not-a-fingerprint',
        'SHA256:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB!',
      ]) {
        var probed = false;
        final r = await withProbe(
          _edFingerprint,
          onProbe: () => probed = true,
        ).resolve(host: 'h', port: 22, manualFingerprint: bad);
        expect(r, isA<HostKeyInvalidManual>(), reason: bad);
        expect(probed, isFalse, reason: bad);
      }
    });

    test('pins are per host and port', () async {
      await const SshHostPinStore().remember('h', 22, _edFingerprint);
      expect(await const SshHostPinStore().read('h', 2222), isNull);
      expect(await const SshHostPinStore().read('other', 22), isNull);
    });
  });

}
