/// Removes credential-shaped text before a transcript is shown, exported or
/// sent.
///
/// The shapes follow the gateway's force-mode export redaction
/// (b7ee21c14e `agent/redact.py`, what `session.export --redact` runs):
/// known token prefixes, secret-named assignments, `Authorization` headers,
/// credentials in URLs and private key blocks. Like the gateway it leaves
/// benign text alone: prose that merely mentions a secret, code that looks
/// a key up (`api_key = os.environ["OPENAI_API_KEY"]`) and text that is
/// already redacted (`api_key=***`).
///
/// [containsSecret] is defined by [redactSecrets] itself, so redacted
/// output can never be judged to still hold a secret.
library;

/// What a redacted value becomes.
const redactedMark = '[redacted]';

/// The gateway's known token prefixes (`_PREFIX_PATTERNS`).
const _prefixes = <String>[
  r'sk-[A-Za-z0-9_-](?:\.?[A-Za-z0-9_-]){7,}',
  r'ctx7sk-[A-Za-z0-9_-]{10,}',
  r'ghp_[A-Za-z0-9]{8,}',
  r'github_pat_[A-Za-z0-9_]{8,}',
  r'gh[ousr]_[A-Za-z0-9]{10,}',
  r'xapp-\d+-[A-Za-z0-9-]{10,}',
  r'xox[baprs]-[A-Za-z0-9-]{8,}',
  r'AIza[A-Za-z0-9_-]{30,}',
  r'GOCSPX-[A-Za-z0-9_-]{8,}',
  r'ya29\.(?:[a-z]\.)?[A-Za-z0-9_-]{20,}',
  r'AQ\.[A-Za-z0-9_-]{40,}',
  r'1//0[A-Za-z0-9_-]{20,}',
  r'pplx-[A-Za-z0-9]{10,}',
  r'fal_[A-Za-z0-9_-]{10,}',
  r'fc-[A-Za-z0-9]{10,}',
  r'bb_live_[A-Za-z0-9_-]{10,}',
  r'gAAAA[A-Za-z0-9_=-]{20,}',
  r'AKIA[A-Z0-9]{16}',
  r'sk_live_[A-Za-z0-9]{10,}',
  r'sk_test_[A-Za-z0-9]{10,}',
  r'rk_live_[A-Za-z0-9]{10,}',
  r'SG\.[A-Za-z0-9_-]{10,}(?:\.[A-Za-z0-9_-]{10,})?',
  r'hf_[A-Za-z0-9]{10,}',
  r'r8_[A-Za-z0-9]{10,}',
  r'npm_[A-Za-z0-9]{10,}',
  r'pypi-[A-Za-z0-9_-]{10,}',
  r'do[op]_v1_[A-Za-z0-9]{10,}',
  r'tvly-(?:(?:dev|prod)-)?[A-Za-z0-9]{10,}',
  r'exa_[A-Za-z0-9]{10,}',
  r'gsk_[A-Za-z0-9]{10,}',
  r'syt_[A-Za-z0-9]{10,}',
  r'xai-[A-Za-z0-9]{30,}',
  r'ntn_[A-Za-z0-9]{10,}',
  r'gl(?:pat|oas|dt|cbt|ptt|ft|imt|agent|soat|ffct|wt)-[A-Za-z0-9_-]{10,}',
  r'glrtr?-[A-Za-z0-9_.-]{10,}',
  r'glsa_[A-Za-z0-9]{10,}',
  r'ASIA[A-Z0-9]{16}',
  r'whsec_[A-Za-z0-9]{10,}',
  r'sbp_[A-Za-z0-9]{10,}',
  r'xoxe-[A-Za-z0-9-]{10,}',
  r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}',
];

final _token = RegExp(
  '(?<![A-Za-z0-9_-])(?:${_prefixes.join('|')})(?![A-Za-z0-9_-])',
);

/// `Bearer <credential>` outside a header line.
final _bearer = RegExp(
  r'''\b(Bearer\s+)(["']?)([A-Za-z0-9._~+/-]{8,}(?::[A-Za-z0-9._~+/-]+)*=*)\2''',
  caseSensitive: false,
);

/// Standalone `Basic <base64>` outside a header line.
final _basic = RegExp(
  r'\b(basic\s+)([A-Za-z0-9+/]{12,}={0,2})',
  caseSensitive: false,
);

/// Sensitive headers quoted mid-line, e.g. inside a curl command.
final _sensitiveHeader = RegExp(
  r'''\b(x-api-key|x-auth-token|api-key|proxy-authorization|x-[a-z-]*auth[a-z-]*)(\s*:\s*["']?)([^\s'"]+)''',
  caseSensitive: false,
);

/// Cookie headers carrying at least one name=value pair.
final _cookieHeader = RegExp(
  r'\b(cookie|set-cookie)(\s*:\s*)([^\n]+)',
  caseSensitive: false,
);

/// `Authorization: [scheme] <credential>`, wherever it is quoted.
final _authorization = RegExp(
  r'''((?:["']?authorization["']?\s*:\s*["']?))'''
  r'''((?:bearer|basic|token|apikey|api-key)\s+)?["']?([^\s'"]+)'''
  r'''(?![A-Za-z0-9._~+/-])(?![ ]+(?:\[redacted\]|[A-Za-z0-9._~+/-]{16,}))''',
  caseSensitive: false,
);

/// Digest parameters carry the credential in response=/nonce= pairs.
final _authorizationDigest = RegExp(
  r'''((?:["']?authorization["']?\s*:\s*["']?digest\s+))([^\n]+)''',
  caseSensitive: false,
);

/// Unknown scheme: redact the token after the scheme word, never the
/// scheme word alone (which would leave the credential behind).
final _authorizationUnknown = RegExp(
  r'(authorization\s*:\s*)'
  r'((?!(?:bearer|basic|token|apikey|api-key|digest)\s)'
  r'[A-Za-z][A-Za-z0-9_-]*\s+)'
  r'([A-Za-z0-9._~+/-]{4,}={0,2})',
  caseSensitive: false,
);

/// The gateway's `_SECRET_ENV_NAMES`: `OPENAI_API_KEY=...`.
final _envAssigned = RegExp(
  r'(?<![A-Za-z0-9_])'
  r'([A-Z0-9_]{0,50}?'
  r'(?:API_?KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL)'
  r'[A-Z0-9_]{0,50})'
  r'(\s*=\s*)'
  r'''(['"]?)([^\s'"]+)''',
);

const _secretNames =
    r'(?:(?:secret|access|private|signing|encryption)[_-]key|'
    r'token[_-]value|secret[_-]value|pwd|passphrase|'
    r'aws_secret_access_key|'
    r'[a-z]+(?:Secret|Token|Password|Passphrase)|'
    r'(?:private|signing|encryption|access|api)Key|'
    r'auth|session|jwt|session[_-]?id|sessionId|'
    r'(?:[a-z0-9]+[_-])+(?:key|pass)|pass|otp|pin|'
    r'(?:token|secret|auth)Value|(?:session|auth)[_-]cookie|jsessionid|'
    r'cvc|cvv|card[_-]?number|cardNumber|'
    r'(?:[a-z0-9]+[_-])*'
    r'(?:api[_-]?key|token|secret|password|passwd|credentials?))';

/// `access_token = ...` (the gateway's lower-case assignment rule).
final _assigned = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  r'(\s*=\s*)'
  r'''(['"]?)([^\s'"]+)''',
  caseSensitive: false,
);

/// A YAML, JSON or header-style `key: value` whose key starts the line.
/// Prose such as "The secret: rotate it weekly" is not one.
final _keyed = RegExp(
  '^([ \\t]*[-{,]?[ \\t]*["\']?)($_secretNames)'
  r'''(["']?\s*:\s*)(?:(["'])((?:(?!\4).)+)\4|([^\n]+))''',
  caseSensitive: false,
  multiLine: true,
);

final _keyedInline = RegExp(
  '([{,]\\s*["\'])($_secretNames)'
  r'''(["']\s*:\s*)(?:(["'])((?:(?!\4).)+)\4|([^\s'",}]+))''',
  caseSensitive: false,
);

/// Quoted multi-word assigned value: password = "correct horse ...".
final _quotedAssigned = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  r'''(\s*=\s*)(["'])((?:(?!\3).)+)\3''',
  caseSensitive: false,
);

/// `scheme://user:password@host`.
final _urlPassword = RegExp(r'(://[^/\s:@]+:)([^@\s/]+)(@)');

/// A credential in a URL query (the gateway's `_SENSITIVE_QUERY_PARAMS`).
final _queryParam = RegExp(
  r'([?&](?:access_token|refresh_token|id_token|token|api_key|apikey|'
  r'api-key|access-token|refresh-token|id-token|auth|session|jwt|session[_-]?id|sessionId|'
  r'client_secret|password|secret|signature|sig)=)([^&\s#]+)',
  caseSensitive: false,
);

/// Generic key/code query params only when the value is token-shaped.
final _queryLongParam = RegExp(
  r'([?&](?:key|code)=)([A-Za-z0-9._~+/-]{16,})',
  caseSensitive: false,
);

/// AWS SigV4 header params.
final _awsParams = RegExp(
  r'\b(Credential|Signature)=([^,\s]+)',
  caseSensitive: false,
);

/// Mid-line `key: value` (note: api_key: v) — token-shaped values only,
/// so prose like "The secret: rotate it weekly" stays intact.
final _keyedMidLine = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  r'''(\s*:\s*)(["']?)([^\s'",}]+)''',
  caseSensitive: false,
);

/// Token-only userinfo: `https://token@host` (no user:password pair).
final _urlToken = RegExp(r'(://)([A-Za-z0-9._~+/-]{16,})(@)');

final _privateKey = RegExp(
  r'-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?'
  r'(?:-----END [A-Z ]*PRIVATE KEY-----|$)',
  caseSensitive: false,
);

/// Values that are not a secret: already redacted, empty, or code that
/// looks the secret up somewhere else.
final _benignValue = RegExp(
  r'^(?:\*{3,}|\[redacted\]|<redacted>|\.{3}|…|'
  r'(?:none|null|nil|undefined|true|false)(?![A-Za-z0-9])|'
  r'(?:os\.environ|os\.getenv|getenv\(|process\.env|import\.meta\.env|'
  r'env\[|env\(|System\.getenv|Platform\.environment)(?![A-Za-z0-9])|'
  r'\$[A-Z_][A-Z0-9_]*$|\$\{[A-Z_][A-Z0-9_]*\}$|'
  r'\{\{[A-Z_][A-Z0-9_.]*\}\}$|<[A-Z_][A-Z0-9_-]*>$|'
  r'%[A-Za-z_][A-Za-z0-9_]*$)',
  caseSensitive: false,
);
// NOTE: $VAR/<VAR>/{{VAR}} benign forms are uppercase-only in practice;
// _isSecretValue re-checks mixed-case secret-shaped values below.

bool _isSecretValue(String value) {
  if (value.length < 4) return false;
  // $S3cr3t... is a secret wearing a $VAR costume, not a variable ref:
  // real refs are SCREAMING_SNAKE or plain identifiers without digits
  // mixed into lowercase.
  if (RegExp(r'^[\$<\{]').hasMatch(value) &&
      RegExp(r'[a-z]').hasMatch(value) &&
      RegExp(r'[0-9]').hasMatch(value) &&
      !value.contains('_')) {
    return true;
  }
  return !_benignValue.hasMatch(value);
}

/// Whether [input] can hold anything this file redacts. One cheap scan
/// keeps ordinary prose (and megabytes of it) off the slower rules.
final _candidate = RegExp(
  r'key|token|secret|passw|pass|otp|pin|cvc|cvv|card|credential|authorization|bearer|basic|cookie|'
  r'x-api|pwd|auth|session|jwt|session[_-]?id|sessionId|sig|code|passphrase|://|PRIVATE KEY|sk-|sk_|gh[pousr]_|github_pat_|xox|xapp-|AIza|'
  r'AKIA|ASIA|ya29\.|GOCSPX-|hf_|npm_|pypi-|gl[a-z]+-|glsa_|gAAAA|SG\.|'
  r'AQ\.|1//0|pplx-|fal_|fc-|bb_live_|rk_live_|r8_|do[op]_v1_|tvly-|'
  r'exa_|gsk_|syt_|xai-|ntn_|eyj|whsec_|sbp_',
  caseSensitive: false,
);

/// Candidate needles grouped by first letter, mirroring [_candidate].
/// A manual scan keeps megabytes of prose off the case-insensitive regex,
/// whose alternation costs ~1s per 2 MiB on CI. False positives are fine
/// (the rules then decide); every [_candidate] alternative is covered.
const _candidateNeedles = <int, List<String>>{
  0x61: ['authorization', 'aiza', 'akia', 'aq.', 'asia', 'auth'],
  0x62: ['bearer', 'bb_live_', 'basic'],
  0x63: ['credential', 'cookie', 'code', 'cvc', 'cvv', 'card'],
  0x64: ['dop_v1_', 'doo_v1_'],
  0x65: ['exa_', 'eyj'],
  0x66: ['fal_', 'fc-'],
  0x67: [
    'gho_',
    'ghu_',
    'ghs_',
    'ghr_',
    'ghp_',
    'github_pat_',
    'gocspx-',
    'glsa_',
    'gaaaa',
    'gsk_',
  ],
  0x68: ['hf_'],
  0x6a: ['jwt'],
  0x6b: ['key'],
  0x6e: ['npm_', 'ntn_'],
  0x6f: ['otp'],
  0x70: [
    'passw',
    'passphrase',
    'pass',
    'pin',
    'private key',
    'pypi-',
    'pplx-',
    'pwd',
  ],
  0x72: ['rk_live_', 'r8_'],
  0x73: ['secret', 'sk-', 'sk_', 'sg.', 'syt_', 'sbp_', 'session', 'sig'],
  0x74: ['token', 'tvly-'],
  0x78: ['xox', 'xapp-', 'xai-', 'x-api'],
  0x77: ['whsec_'],
  0x79: ['ya29.'],
  0x31: ['1//0'],
  0x3a: ['://'],
};

bool _hasCandidate(String input) {
  final units = input.codeUnits;
  for (var i = 0; i < units.length; i++) {
    var c = units[i];
    if (c > 0x7f) return _candidate.hasMatch(input);
    if (c >= 0x41 && c <= 0x5a) c += 0x20;
    // gl[a-z]+- (glpat-, gloas-, ...), not a fixed needle.
    if (c == 0x67 && i + 2 < units.length) {
      var j = i + 1;
      var d = units[j];
      if (d >= 0x41 && d <= 0x5a) d += 0x20;
      if (d == 0x6c) {
        j++;
        while (j < units.length) {
          var e = units[j];
          if (e >= 0x41 && e <= 0x5a) e += 0x20;
          if (e < 0x61 || e > 0x7a) break;
          j++;
        }
        if (j > i + 2 && j < units.length && units[j] == 0x2d) return true;
      }
    }
    final needles = _candidateNeedles[c];
    if (needles == null) continue;
    for (final needle in needles) {
      if (i + needle.length > units.length) continue;
      var matched = true;
      for (var k = 1; k < needle.length; k++) {
        var u = units[i + k];
        if (u >= 0x41 && u <= 0x5a) u += 0x20;
        if (u != needle.codeUnitAt(k)) {
          matched = false;
          break;
        }
      }
      if (matched) return true;
    }
  }
  return false;
}

String redactSecrets(String input) {
  if (!_hasCandidate(input) &&
      !RegExp(
        r'%3[da]|%20|\\u00|\u200b|\u200c|\u200d|\ufeff',
        caseSensitive: false,
      ).hasMatch(input)) {
    return input;
  }
  var normalized = input
      .replaceAll(RegExp(r'[\u200b-\u200d\ufeff]'), '')
      .replaceAllMapped(
        RegExp(r'\\u00([0-9a-fA-F]{2})'),
        (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
      )
      .replaceAll(RegExp(r'%3d', caseSensitive: false), '=')
      .replaceAll(RegExp(r'%3a', caseSensitive: false), ':')
      .replaceAll(RegExp(r'%20', caseSensitive: false), ' ');
  if (!_hasCandidate(normalized)) return input;
  var out = normalized.replaceAll(_privateKey, redactedMark);
  out = out.replaceAll(_token, redactedMark);
  out = out.replaceAllMapped(
    RegExp(r'\b(cvc|cvv|pin|otp)(\s*[:=]\s*)\d{3,8}\b', caseSensitive: false),
    (m) => '${m[1]}${m[2]}$redactedMark',
  );
  out = out.replaceAllMapped(
    RegExp(
      r'\b(card[_-]?number|cardNumber)(\s*[:=]\s*)[0-9][0-9 ]{11,}[0-9]',
      caseSensitive: false,
    ),
    (m) => '${m[1]}${m[2]}$redactedMark',
  );
  out = out.replaceAllMapped(_authorizationDigest, (match) {
    return _isSecretValue(match[2]!.trim())
        ? '${match[1]}$redactedMark'
        : match[0]!;
  });
  out = out.replaceAllMapped(_authorizationUnknown, (match) {
    final value = match[3]!;
    final tokenLike = value.length >= 4;
    return tokenLike && _isSecretValue(value)
        ? '${match[1]}${match[2]}$redactedMark'
        : match[0]!;
  });
  out = out.replaceAllMapped(_authorization, (match) {
    final value = match[3]!;
    if (!_isSecretValue(value)) return match[0]!;
    return '${match[1]}${match[2] ?? ''}$redactedMark';
  });
  out = out.replaceAllMapped(_bearer, (match) {
    final value = match[3]!;
    // Anti-prose: "the bearer certificate is ready" stays intact.
    final tokenLike =
        value.contains(RegExp(r'[0-9._~+/-]')) || value.length >= 12;
    return tokenLike && _isSecretValue(value)
        ? '${match[1]}${match[2]}$redactedMark${match[2]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_basic, (match) {
    final value = match[2]!;
    // Anti-prose for lowercase: "basic understanding" (no digit/+/=) stays.
    final base64Like =
        value.length % 4 != 1 &&
        (value.contains(RegExp(r'[0-9+/=]')) || value.length >= 16);
    return base64Like && _isSecretValue(value)
        ? '${match[1]}$redactedMark'
        : match[0]!;
  });
  out = out.replaceAllMapped(
    _sensitiveHeader,
    (match) => _isSecretValue(match[3]!)
        ? '${match[1]}${match[2]}$redactedMark'
        : match[0]!,
  );
  out = out.replaceAllMapped(_cookieHeader, (match) {
    final value = match[3]!.trim();
    final redact =
        value.contains('=') || (!value.contains(' ') && value.length >= 8);
    return redact ? '${match[1]}${match[2]}$redactedMark' : match[0]!;
  });
  String assigned(Match match) => _isSecretValue(match[4]!)
      ? '${match[1]}${match[2]}${match[3]}$redactedMark'
      : match[0]!;
  out = out.replaceAllMapped(_quotedAssigned, (match) {
    return _isSecretValue(match[4]!)
        ? '${match[1]}${match[2]}${match[3]}$redactedMark${match[3]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_envAssigned, assigned);
  out = out.replaceAllMapped(_assigned, assigned);
  out = out.replaceAllMapped(_keyedInline, (match) {
    final value = match[5] ?? match[6]!;
    final quote = match[4] ?? '';
    return _isSecretValue(value)
        ? '${match[1]}${match[2]}${match[3]}$quote$redactedMark$quote'
        : match[0]!;
  });
  out = out.replaceAllMapped(_keyed, (match) {
    final value = (match[5] ?? match[6]!).trim();
    final quote = match[4] ?? '';
    return _isSecretValue(value)
        ? '${match[1]}${match[2]}${match[3]}$quote$redactedMark$quote'
        : match[0]!;
  });
  out = out.replaceAllMapped(_awsParams, (match) {
    return _isSecretValue(match[2]!) ? '${match[1]}=$redactedMark' : match[0]!;
  });
  out = out.replaceAllMapped(_keyedMidLine, (match) {
    final value = match[4]!;
    final strongKey = RegExp(
      r'api[_-]?key|private|signing|encryption|access[_-]?key|password|passwd|token|credential',
      caseSensitive: false,
    ).hasMatch(match[1]!);
    final tokenLike = strongKey || value.contains(RegExp(r'[0-9]'));
    return tokenLike && _isSecretValue(value)
        ? '${match[1]}${match[2]}${match[3]}$redactedMark'
        : match[0]!;
  });
  out = out.replaceAllMapped(
    _urlPassword,
    (match) => _isSecretValue(match[2]!)
        ? '${match[1]}$redactedMark${match[3]}'
        : match[0]!,
  );
  out = out.replaceAllMapped(_urlToken, (match) {
    final value = match[2]!;
    final tokenLike = value.contains(RegExp(r'[0-9_-]'));
    return tokenLike && _isSecretValue(value)
        ? '${match[1]}$redactedMark${match[3]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(
    _queryParam,
    (match) =>
        _isSecretValue(match[2]!) ? '${match[1]}$redactedMark' : match[0]!,
  );
  return out.replaceAllMapped(
    _queryLongParam,
    (match) =>
        _isSecretValue(match[2]!) ? '${match[1]}$redactedMark' : match[0]!,
  );
}

/// Whether [input] still holds something [redactSecrets] would remove.
/// Redacted output never does: the check is the redaction itself.
bool containsSecret(String input) => redactSecrets(input) != input;
