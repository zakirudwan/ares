// Integrate14 dormant media validator: pure accept/reject, no
// frame/RPC/payload, no caller in lib. Mutant killers for cap,
// consent, canonical base64, traversal, and the caller allowlist.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/nextgen/data/media_attach_validator.dart';

void main() {
  const allowed = {'image/png', 'audio/ogg'};
  test('integrate16 safeName cap never splits surrogate pair', () {
    final name = '${'a' * 199}\u{1F600}${'b' * 10}.png';
    final safe = ngMediaSafeName(name);
    expect(safe.length, lessThanOrEqualTo(200));
    expect(safe.runes.any((r) => r >= 0xD800 && r <= 0xDFFF), isFalse);
    expect(safe, 'a' * 199);
  });


  NgMediaAttachResult bytes(
    int length, {
    String filename = 'foto.png',
    String mime = 'image/png',
    Set<String> allow = allowed,
    bool consent = true,
  }) => validateMediaAttachBytes(
    bytes: Uint8List(length),
    filename: filename,
    mimeType: mime,
    allowedMimeTypes: allow,
    consent: consent,
  );

  NgMediaAttachResult b64(
    String value, {
    String filename = 'foto.png',
    String mime = 'image/png',
    Set<String> allow = allowed,
    bool consent = true,
  }) => validateMediaAttachBase64(
    base64: value,
    filename: filename,
    mimeType: mime,
    allowedMimeTypes: allow,
    consent: consent,
  );

  NgMediaAttachError? errorOf(NgMediaAttachResult r) =>
      r is NgMediaAttachRejected ? r.error : null;

  test('dormant: no lib caller imports the validator', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('media_attach_validator.dart')) continue;
      if (entity.readAsStringSync().contains('media_attach_validator')) {
        offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty);
    final header = File(
      'lib/nextgen/data/media_attach_validator.dart',
    ).readAsStringSync();
    expect(header, contains('media.attach_bytes'));
    expect(header, contains('openrpc'));
    expect(header, contains('no callers wired'));
    expect(header, contains('magic-byte'));
    expect(header, contains('untrusted'));
  });

  test('cap: at cap accepts, one over rejects, empty rejects', () {
    expect(ngMediaAttachMaxBytes, 12000000);
    expect(bytes(12000000), isA<NgMediaAttachOk>());
    expect(errorOf(bytes(12000001)), NgMediaAttachError.tooLarge);
    expect(errorOf(bytes(0)), NgMediaAttachError.empty);
    expect(bytes(1), isA<NgMediaAttachOk>());
  });

  test('consent is explicit and judged first', () {
    expect(
      errorOf(bytes(10, consent: false)),
      NgMediaAttachError.consentRequired,
    );
    // Even an otherwise-invalid request reports consent first.
    expect(
      errorOf(bytes(0, consent: false, mime: 'text/html')),
      NgMediaAttachError.consentRequired,
    );
    expect(
      errorOf(b64('!!!', consent: false)),
      NgMediaAttachError.consentRequired,
    );
  });

  test('mime allowlist is the caller\'s, exact after normalize', () {
    expect(bytes(10, mime: ' IMAGE/PNG '), isA<NgMediaAttachOk>());
    expect(
      (bytes(10, mime: 'IMAGE/PNG') as NgMediaAttachOk).mimeType,
      'image/png',
    );
    expect(
      errorOf(bytes(10, mime: 'image/jpeg')),
      NgMediaAttachError.mimeNotAllowed,
    );
    expect(
      errorOf(bytes(10, mime: 'image/png; charset=binary')),
      NgMediaAttachError.mimeNotAllowed,
    );
    expect(errorOf(bytes(10, mime: '')), NgMediaAttachError.mimeNotAllowed);
    expect(
      errorOf(bytes(10, allow: const {})),
      NgMediaAttachError.mimeNotAllowed,
      reason: 'empty allowlist accepts nothing',
    );
    expect(
      bytes(10, mime: 'audio/ogg', allow: const {'Audio/OGG'}),
      isA<NgMediaAttachOk>(),
    );
  });

  test('filename traversal sanitizes to one safe segment', () {
    String safe(String name) =>
        (bytes(10, filename: name) as NgMediaAttachOk).safeName;
    expect(safe('../../etc/passwd'), 'passwd');
    expect(safe(r'C:\Users\me\secret.txt'), 'secret.txt');
    expect(safe('..'), 'attachment');
    expect(safe(''), 'attachment');
    expect(safe('  .hidden. '), 'hidden');
    expect(safe('NUL.txt'), '_NUL.txt');
    expect(safe('a/b/c.png'), 'c.png');
    expect(safe('foto 😀.jpg'), 'foto 😀.jpg');
    for (final name in ['../../x', r'..\..\y', '/abs/path.png']) {
      expect(safe(name), isNot(contains('/')));
      expect(safe(name), isNot(contains(r'\')));
      expect(safe(name), isNot(contains('..')));
    }
  });

  test('base64 canonical only: whitespace/data:/padding/pad-bits', () {
    final good = base64Encode([1, 2, 3, 4, 5]);
    expect(b64(good), isA<NgMediaAttachOk>());
    expect((b64(good) as NgMediaAttachOk).byteLength, 5);
    for (final bad in [
      'data:image/png;base64,$good',
      '$good\n',
      ' $good',
      '${good.substring(0, 2)} ${good.substring(2)}',
      good.replaceAll('=', ''),
      'AB=C',
      'A===',
      '====',
      '',
      'AB',
      'AB-_', // url-safe alphabet is not canonical here
      'AR==', // non-canonical pad bits (decodes to 0x01, encodes AQ==)
    ]) {
      expect(errorOf(b64(bad)), NgMediaAttachError.base64Invalid, reason: bad);
    }
    expect(b64('AQ=='), isA<NgMediaAttachOk>());
  });

  test('base64 over-cap encoded length rejects before decode', () {
    final huge = 'A' * (((ngMediaAttachMaxBytes + 2) ~/ 3) * 4 + 4);
    expect(errorOf(b64(huge)), NgMediaAttachError.tooLarge);
  });

  test('error taxonomy is closed and complete', () {
    expect(NgMediaAttachError.values, hasLength(5));
  });
}
