/// Pure validation and sanitization for operator-supplied per-gateway headers.
///
/// The rules mirror the Electron Desktop client (see
/// `desktop/apps/desktop/electron/remote-ws-headers.ts`) so a connection that
/// works against a Desktop gateway works against Ares:
///
///  - names must be RFC 7230 token characters and must not be in the
///    forbidden list (auth, host, content-type, etc. — those are set by the
///    client itself and never passed through);
///  - values are stripped of CR/LF (header injection) and trimmed;
///  - malformed or forbidden entries are dropped, not repaired;
///  - headers are attached only to the REST/WS requests of the gateway they
///    were saved for — never to any other origin.
library;

import '../../l10n/app_localizations.dart';
import '../../src/rust/api/gateway_headers.dart' as rust_headers;
import '../../src/rust/frb_generated.dart' show RustLib;

/// RFC 7230 token characters for a header name.
final remoteHeaderNameRe = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");

/// Names the client sets itself (or that must never reach a gateway) and that
/// must never be passed through from user-supplied header text.
const List<String> forbiddenRemoteHeaderNames = [
  'authorization',
  'connection',
  'content-length',
  'content-type',
  'cookie',
  'host',
  'origin',
  'referer',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
  'x-hermes-session-token',
];

/// Trims a header value and strips any CR/LF (header injection guard). Returns
/// the empty string for a value that had no non-whitespace content.
String _sanitizeHeaderValueOriginal(String value) {
  final stripped = value.replaceAll(RegExp(r'[\r\n]+'), '').trim();
  return stripped;
}

/// Normalizes a map of custom headers for a single gateway.
///
/// Names with characters outside the RFC 7230 token set are dropped; values
/// are CR/LF-stripped and trimmed; forbidden names are dropped; duplicates
/// collapse with the later entry winning (matching Map semantics — first wins
/// in Desktop; Ares keeps "later wins", which is the simpler rule and a
/// defensible one).
Map<String, String> _normalizeRemoteHeadersOriginal(Map<String, dynamic> raw) {
  final out = <String, String>{};
  for (final entry in raw.entries) {
    final name = entry.key.trim();
    if (name.isEmpty) continue;
    if (!remoteHeaderNameRe.hasMatch(name)) continue;
    if (forbiddenRemoteHeaderNames.contains(name.toLowerCase())) continue;
    final value = _sanitizeHeaderValueOriginal('${entry.value ?? ''}');
    if (value.isEmpty) continue;
    out[name] = value;
  }
  return Map<String, String>.unmodifiable(out);
}

/// Parses a user-entered "Name: Value" block (one per line, blank lines and
/// lines starting with `#` ignored) into normalized headers. Returns the
/// normalized map plus a list of per-line human-readable problems for any
/// line that could not be kept. Lines with problems are dropped, never
/// repaired.
class ParsedRemoteHeaders {
  const ParsedRemoteHeaders({
    required this.headers,
    required this.problems,
    this.issues = const [],
  });

  final Map<String, String> headers;

  /// English descriptions (logs, tests). Show [issues] through
  /// [describeHeaderIssue] in the UI instead.
  final List<String> problems;

  /// The same problems, typed, in line order, for localised display.
  final List<HeaderIssue> issues;
}

/// Why a line of the custom headers block was dropped.
enum HeaderIssueKind { format, missingName, invalidName, reserved, emptyValue }

/// One dropped line of the custom headers block.
class HeaderIssue {
  const HeaderIssue(this.kind, this.line, [this.name = '']);

  final HeaderIssueKind kind;

  /// 1-based line number.
  final int line;

  /// The header name, for [HeaderIssueKind.invalidName] and
  /// [HeaderIssueKind.reserved].
  final String name;
}

/// The localised message for [issue].
String describeHeaderIssue(AppLocalizations l10n, HeaderIssue issue) =>
    switch (issue.kind) {
      HeaderIssueKind.format => l10n.custom_headers_problem_format(issue.line),
      HeaderIssueKind.missingName => l10n.custom_headers_problem_missing_name(
        issue.line,
      ),
      HeaderIssueKind.invalidName => l10n.custom_headers_problem_invalid_name(
        issue.line,
        issue.name,
      ),
      HeaderIssueKind.reserved => l10n.custom_headers_problem_reserved(
        issue.line,
        issue.name,
      ),
      HeaderIssueKind.emptyValue => l10n.custom_headers_problem_empty_value(
        issue.line,
      ),
    };

ParsedRemoteHeaders _parseRemoteHeadersBlockOriginal(String text) {
  final out = <String, String>{};
  final problems = <String>[];
  final issues = <HeaderIssue>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final colon = raw.indexOf(':');
    if (colon < 0) {
      problems.add('Line ${i + 1}: expected "Name: Value"');
      issues.add(HeaderIssue(HeaderIssueKind.format, i + 1));
      continue;
    }
    final name = raw.substring(0, colon).trim();
    final value = raw.substring(colon + 1).trim();
    if (name.isEmpty) {
      problems.add('Line ${i + 1}: missing header name');
      issues.add(HeaderIssue(HeaderIssueKind.missingName, i + 1));
      continue;
    }
    if (!remoteHeaderNameRe.hasMatch(name)) {
      problems.add('Line ${i + 1}: invalid header name "$name"');
      issues.add(HeaderIssue(HeaderIssueKind.invalidName, i + 1, name));
      continue;
    }
    if (forbiddenRemoteHeaderNames.contains(name.toLowerCase())) {
      problems.add(
        'Line ${i + 1}: "$name" is reserved and cannot be passed through',
      );
      issues.add(HeaderIssue(HeaderIssueKind.reserved, i + 1, name));
      continue;
    }
    final sanitized = _sanitizeHeaderValueOriginal(value);
    if (sanitized.isEmpty) {
      problems.add('Line ${i + 1}: empty header value');
      issues.add(HeaderIssue(HeaderIssueKind.emptyValue, i + 1));
      continue;
    }
    out[name] = sanitized;
  }
  return ParsedRemoteHeaders(
    headers: _normalizeRemoteHeadersOriginal(out),
    problems: problems,
    issues: issues,
  );
}

/// Serializes normalized headers back to the "Name: Value" block used in the
/// settings UI. Order follows the map's insertion order.
String _headersBlockFromMapOriginal(Map<String, String> headers) {
  return headers.entries.map((e) => '${e.key}: ${e.value}').join('\n');
}

bool _rustHeadersInitStarted = false;

void _noteRustHeadersFailure() {
  if (!_rustHeadersInitStarted) {
    _rustHeadersInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Validates a Rust plan before trusting it: exact length,
/// codes in range, keep slots introduced in order without
/// gaps (overwrite only into an existing slot). [keepBase] is
/// the code of slot 0; codes below it are drop/skip/issue.
bool _planValid(List<int> plan, int length, int keepBase) {
  if (plan.length != length) return false;
  var slots = 0;
  for (final code in plan) {
    if (code < 0) return false;
    if (code >= keepBase) {
      final slot = code - keepBase;
      if (slot > slots) return false;
      if (slot == slots) slots++;
    }
  }
  return true;
}

/// Sanitizing is a single CR/LF strip plus trim: Dart only, the
/// value (which may be a token) never crosses into Rust.
String sanitizeHeaderValue(String value) => _sanitizeHeaderValueOriginal(value);

Map<String, String> normalizeRemoteHeaders(Map<String, dynamic> raw) {
  // One pass capturing trimmed names, sanitized values and
  // guarded flags; values are stringified only after the name
  // checks pass, exactly like the original.
  final names = <String>[];
  final values = <String>[];
  final nameEmpty = <bool>[];
  final nameValid = <bool>[];
  final nameForbidden = <bool>[];
  final valueEmpty = <bool>[];
  final firstSameName = <int>[];
  final firstByName = <String, int>{};
  for (final entry in raw.entries) {
    final name = entry.key.trim();
    final empty = name.isEmpty;
    final valid = !empty && remoteHeaderNameRe.hasMatch(name);
    final forbidden =
        valid && forbiddenRemoteHeaderNames.contains(name.toLowerCase());
    final passes = !empty && valid && !forbidden;
    final value = passes
        ? _sanitizeHeaderValueOriginal('${entry.value ?? ''}')
        : '';
    names.add(name);
    values.add(value);
    nameEmpty.add(empty);
    nameValid.add(valid);
    nameForbidden.add(forbidden);
    valueEmpty.add(passes && value.isEmpty);
    firstSameName.add(firstByName.putIfAbsent(name, () => names.length - 1));
  }
  try {
    final plan = rust_headers.normalizeHeadersPlan(
      nameEmpty: nameEmpty,
      nameValid: nameValid,
      nameForbidden: nameForbidden,
      valueEmpty: valueEmpty,
      firstSameName: firstSameName,
    );
    if (_planValid(plan, names.length, 1)) {
      final slots = <int, MapEntry<String, String>>{};
      for (var i = 0; i < plan.length; i++) {
        if (plan[i] > 0) slots[plan[i] - 1] = MapEntry(names[i], values[i]);
      }
      return Map<String, String>.unmodifiable({
        for (var slot = 0; slot < slots.length; slot++)
          slots[slot]!.key: slots[slot]!.value,
      });
    }
  } catch (_) {
    _noteRustHeadersFailure();
  }
  return _normalizeRemoteHeadersOriginal(raw);
}

ParsedRemoteHeaders parseRemoteHeadersBlock(String text) {
  final lines = text.split('\n');
  final names = <String>[];
  final values = <String>[];
  final skip = <bool>[];
  final hasColon = <bool>[];
  final nameEmpty = <bool>[];
  final nameValid = <bool>[];
  final nameForbidden = <bool>[];
  final valueEmpty = <bool>[];
  final firstSameName = <int>[];
  final firstByName = <String, int>{};
  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final trimmed = raw.trim();
    final isSkip = trimmed.isEmpty || trimmed.startsWith('#');
    final colon = isSkip ? -1 : raw.indexOf(':');
    final colonFound = colon >= 0;
    final name = colonFound ? raw.substring(0, colon).trim() : '';
    final empty = colonFound && name.isEmpty;
    final valid = colonFound && !empty && remoteHeaderNameRe.hasMatch(name);
    final forbidden =
        valid && forbiddenRemoteHeaderNames.contains(name.toLowerCase());
    final passes = colonFound && !empty && valid && !forbidden;
    final sanitized = passes
        ? _sanitizeHeaderValueOriginal(raw.substring(colon + 1).trim())
        : '';
    names.add(name);
    values.add(sanitized);
    skip.add(isSkip);
    hasColon.add(colonFound);
    nameEmpty.add(empty);
    nameValid.add(valid);
    nameForbidden.add(forbidden);
    valueEmpty.add(passes && sanitized.isEmpty);
    firstSameName.add(
      colonFound && !empty ? firstByName.putIfAbsent(name, () => i) : -1,
    );
  }
  try {
    final plan = rust_headers.parseHeadersBlockPlan(
      skip: skip,
      hasColon: hasColon,
      nameEmpty: nameEmpty,
      nameValid: nameValid,
      nameForbidden: nameForbidden,
      valueEmpty: valueEmpty,
      firstSameName: firstSameName,
    );
    if (_planValid(plan, lines.length, 6)) {
      final slots = <int, MapEntry<String, String>>{};
      final problems = <String>[];
      final issues = <HeaderIssue>[];
      for (var i = 0; i < plan.length; i++) {
        final code = plan[i];
        if (code >= 6) {
          slots[code - 6] = MapEntry(names[i], values[i]);
        } else if (code >= 1) {
          final kind = HeaderIssueKind.values[code - 1];
          // The original only carries the name for invalid and
          // reserved issues.
          final name =
              kind == HeaderIssueKind.invalidName ||
                  kind == HeaderIssueKind.reserved
              ? names[i]
              : '';
          issues.add(HeaderIssue(kind, i + 1, name));
          problems.add(switch (kind) {
            HeaderIssueKind.format => 'Line ${i + 1}: expected "Name: Value"',
            HeaderIssueKind.missingName => 'Line ${i + 1}: missing header name',
            HeaderIssueKind.invalidName =>
              'Line ${i + 1}: invalid header name "$name"',
            HeaderIssueKind.reserved =>
              'Line ${i + 1}: "$name" is reserved and cannot be passed through',
            HeaderIssueKind.emptyValue => 'Line ${i + 1}: empty header value',
          });
        }
      }
      return ParsedRemoteHeaders(
        headers: _normalizeRemoteHeadersOriginal({
          for (var slot = 0; slot < slots.length; slot++)
            slots[slot]!.key: slots[slot]!.value,
        }),
        problems: problems,
        issues: issues,
      );
    }
  } catch (_) {
    _noteRustHeadersFailure();
  }
  return _parseRemoteHeadersBlockOriginal(text);
}

/// Serializing is a plain join: Dart only, header values never
/// cross into Rust.
String headersBlockFromMap(Map<String, String> headers) =>
    _headersBlockFromMapOriginal(headers);
