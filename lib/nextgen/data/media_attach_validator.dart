// Dormant leaf (integrate14), no callers wired: a pure validator
// for a future generic media attach. It builds NO frame, RPC, or
// payload: there is no `media.attach_bytes` method in the gateway
// openrpc contract in this repo (only `image.attach_bytes`), so
// wiring is blocked until that contract exists upstream, a consent
// UI is wired, and the caller supplies its mime allowlist.
// Wiring gate: mime is a caller claim (no magic-byte sniffing
// here) and the filename extension is not matched to it, so the
// caller must sniff/treat mime as an untrusted label and align
// the extension before any payload is built. This
// file never touches the network, storage, or a socket; it only
// answers accept/reject for bytes the caller already holds.
library;

import 'dart:convert';
import 'dart:typed_data';

/// Inline cap, matching the existing inline attachment limit
/// (`ngMaxInlineAttachmentBytes`): larger media must not ride
/// inside one message.
const ngMediaAttachMaxBytes = 12000000;

/// Closed rejection taxonomy: every refusal is exactly one of
/// these, never a free-form string a caller might misread.
enum NgMediaAttachError {
  /// Explicit user consent was not given.
  consentRequired,

  /// Zero bytes is not an attachment.
  empty,

  /// Over [ngMediaAttachMaxBytes].
  tooLarge,

  /// Mime type is not in the caller-supplied allowlist.
  mimeNotAllowed,

  /// Base64 was not canonical (whitespace, `data:` prefix, bad
  /// alphabet/padding, or non-canonical pad bits).
  base64Invalid,
}

/// Validation outcome: either the sanitized facts a future payload
/// may use, or one closed [NgMediaAttachError].
sealed class NgMediaAttachResult {
  const NgMediaAttachResult();
}

final class NgMediaAttachOk extends NgMediaAttachResult {
  const NgMediaAttachOk({
    required this.byteLength,
    required this.safeName,
    required this.mimeType,
  });

  final int byteLength;

  /// One path segment, sanitized with the `ngSafeUploadName`
  /// pattern: no folders, no `..`, no shell/path metacharacters.
  final String safeName;

  /// Normalized (trimmed, lowercased) mime type that matched the
  /// caller's allowlist.
  final String mimeType;
}

final class NgMediaAttachRejected extends NgMediaAttachResult {
  const NgMediaAttachRejected(this.error);
  final NgMediaAttachError error;
}

/// The `ngSafeUploadName` pattern, pure: basename only, control
/// and `<>:\"|?*$%` characters dropped, leading/trailing dots and
/// spaces trimmed, empty becomes `attachment`, capped at 200 code
/// units, Windows device stems prefixed with `_`.
String ngMediaSafeName(String name) {
  final base = name.split('/').last.split(r'\').last;
  var cleaned = base
      .split('')
      .where((c) {
        final unit = c.codeUnitAt(0);
        return unit >= 0x20 && unit != 0x7f && !'<>:"|?*\$%'.contains(c);
      })
      .join()
      .replaceAll(RegExp(r'^[ .]+|[ .]+$'), '');
  if (cleaned.isEmpty) cleaned = 'attachment';
  if (cleaned.length > 200) {
    // Rune-aware cap: never split a surrogate pair at the boundary.
    final buf = StringBuffer();
    for (final rune in cleaned.runes) {
      final ch = String.fromCharCode(rune);
      if (buf.length + ch.length > 200) break;
      buf.write(ch);
    }
    cleaned = buf.toString().replaceAll(RegExp(r'[ .]+$'), '');
  }
  const devices = {'CON', 'PRN', 'AUX', 'NUL'};
  final stem = cleaned.split('.').first.toUpperCase();
  final device =
      devices.contains(stem) || RegExp(r'^(COM|LPT)[1-9]$').hasMatch(stem);
  return device ? '_$cleaned' : cleaned;
}

String _normalizeMime(String mime) => mime.trim().toLowerCase();

NgMediaAttachResult _validate({
  required int byteLength,
  required String filename,
  required String mimeType,
  required Set<String> allowedMimeTypes,
  required bool consent,
}) {
  // Consent first: without it nothing else is even judged.
  if (!consent) {
    return const NgMediaAttachRejected(NgMediaAttachError.consentRequired);
  }
  if (byteLength == 0) {
    return const NgMediaAttachRejected(NgMediaAttachError.empty);
  }
  if (byteLength > ngMediaAttachMaxBytes) {
    return const NgMediaAttachRejected(NgMediaAttachError.tooLarge);
  }
  final mime = _normalizeMime(mimeType);
  final allowed = allowedMimeTypes.map(_normalizeMime).toSet();
  if (mime.isEmpty || !allowed.contains(mime)) {
    return const NgMediaAttachRejected(NgMediaAttachError.mimeNotAllowed);
  }
  return NgMediaAttachOk(
    byteLength: byteLength,
    safeName: ngMediaSafeName(filename),
    mimeType: mime,
  );
}

/// Validates raw [bytes]. [allowedMimeTypes] is mandatory: the
/// caller decides what it accepts; an empty allowlist accepts
/// nothing. [consent] must be explicit true.
NgMediaAttachResult validateMediaAttachBytes({
  required Uint8List bytes,
  required String filename,
  required String mimeType,
  required Set<String> allowedMimeTypes,
  required bool consent,
}) => _validate(
  byteLength: bytes.length,
  filename: filename,
  mimeType: mimeType,
  allowedMimeTypes: allowedMimeTypes,
  consent: consent,
);

/// Validates canonical base64: no whitespace anywhere, no `data:`
/// prefix, standard alphabet, padding only as the final one or
/// two characters, and re-encoding the decoded bytes must
/// reproduce the input exactly (canonical pad bits). An encoded
/// length that cannot decode within the cap is [tooLarge] before
/// any decode of a giant string.
NgMediaAttachResult validateMediaAttachBase64({
  required String base64,
  required String filename,
  required String mimeType,
  required Set<String> allowedMimeTypes,
  required bool consent,
}) {
  if (!consent) {
    return const NgMediaAttachRejected(NgMediaAttachError.consentRequired);
  }
  const maxEncoded = ((ngMediaAttachMaxBytes + 2) ~/ 3) * 4;
  if (base64.length > maxEncoded) {
    return const NgMediaAttachRejected(NgMediaAttachError.tooLarge);
  }
  if (base64.isEmpty ||
      base64.length % 4 != 0 ||
      base64.startsWith('data:') ||
      base64.contains(RegExp(r'\s')) ||
      !RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(base64)) {
    return const NgMediaAttachRejected(NgMediaAttachError.base64Invalid);
  }
  final Uint8List decoded;
  try {
    decoded = base64Decode(base64);
  } on FormatException {
    return const NgMediaAttachRejected(NgMediaAttachError.base64Invalid);
  }
  if (base64Encode(decoded) != base64) {
    return const NgMediaAttachRejected(NgMediaAttachError.base64Invalid);
  }
  return _validate(
    byteLength: decoded.length,
    filename: filename,
    mimeType: mimeType,
    allowedMimeTypes: allowedMimeTypes,
    consent: consent,
  );
}
