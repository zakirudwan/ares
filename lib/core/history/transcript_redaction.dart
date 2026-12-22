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
///
/// Residual bounds (documented, not silently assumed away): this is a
/// shape-based redactor, not a decoder for arbitrary encodings. It
/// normalises the invisible/escape/percent shapes in
/// [normalizeRedactionInput] and the credential shapes below, but a
/// secret that is base64/rot13/HTML-entity encoded as a whole, split
/// by real spaces inside its name (`api _key=`), written with
/// homoglyph/fullwidth letters, UTF-8 percent bytes (`%C3%A9`), or
/// presented as a short (<4) word-like tail after a bare scheme word
/// (`Bearer abcd`) can still pass. Values in a secret-named
/// assignment/header position are treated more strictly than bare
/// prose, which is why scheme tails there redact at length >= 4.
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

/// Auth scheme words that can head a credential value. In an
/// assignment/header value (`api_key=Token <tail>`) the tail is part
/// of the same credential span, even when it is too short for the
/// standalone Bearer/Basic rules.
const _scheme =
    r'(?:[Bb][Ee][Aa][Rr][Ee][Rr]|[Bb][Aa][Ss][Ii][Cc]|'
    r'[Tt][Oo][Kk][Ee][Nn]|[Aa][Pp][Ii][Kk][Ee][Yy]|'
    r'[Aa][Pp][Ii]-[Kk][Ee][Yy])[:=]?';

/// `Bearer <credential>` outside a header line. The separator may be
/// whitespace, `:`/`=` (`Bearer:<token>`), or a quote with optional
/// space (`Bearer"<token>`, `Bearer" <token>`): inserting a space
/// after the quote during normalisation must not break the shape.
final _bearer = RegExp(
  r'''\b(Bearer(?:\s*[:=]\s*|\s+|["']\s*))(["']?)'''
  r'''([A-Za-z0-9._~+/-]{4,}(?::[A-Za-z0-9._~+/-]+)*=*)\2''',
  caseSensitive: false,
);

/// Standalone `Basic <base64>` outside a header line.
final _basic = RegExp(
  r'''\b(basic(?:\s*[:=]\s*|\s+|["']\s*))(["']?)'''
  r'''([A-Za-z0-9+/]{4,}={0,2})\2''',
  caseSensitive: false,
);

/// Standalone `Token <credential>` / `ApiKey <credential>` scheme.
final _schemeStandalone = RegExp(
  r'''\b((?:token|apikey|api-key)(?:\s*[:=]\s*|\s+|["']\s*))(["']?)'''
  r'''([A-Za-z0-9._~+/-]{4,}(?::[A-Za-z0-9._~+/-]+)*=*)\2''',
  caseSensitive: false,
);

/// Sensitive headers quoted mid-line, e.g. inside a curl command.
/// A scheme-headed value consumes its tail as one span.
final _sensitiveHeader = RegExp(
  r'\b(x-api-key|x-auth-token|api-key|apikey|proxy-authorization|'
  r'''x-[a-z-]*auth[a-z-]*)(\s*:\s*["']?\s*)'''
  '(?:($_scheme)([ \\t]+)([^\\s\'",}&;]+)|([^\\s\'"]+))',
  caseSensitive: false,
);

/// Cookie headers carrying at least one name=value pair.
final _cookieHeader = RegExp(
  r'\b(cookie|set-cookie)(\s*:\s*)([^\n]+)',
  caseSensitive: false,
);

/// `Authorization: [scheme] <credential>`, wherever it is quoted.
/// A quote after the colon may be followed by space
/// (`Authorization:" <secret>`, `Authorization:" Token <secret>`):
/// the quote+space is part of the prefix, not a value boundary.
final _authorization = RegExp(
  r'''((?:["']?authorization["']?\s*:\s*["']?\s*))'''
  r'''((?:bearer|basic|token|apikey|api-key)(?:\s+|\s*[:=]\s*))?'''
  r'''["']?\s*([^\s'"]+)'''
  r'''(?![A-Za-z0-9._~+/-])(?![ ]+(?:\[redacted\]|[A-Za-z0-9._~+/-]{16,}))''',
  caseSensitive: false,
);

/// Digest parameters carry the credential in response=/nonce= pairs.
final _authorizationDigest = RegExp(
  r'''((?:["']?authorization["']?\s*:\s*["']?\s*digest(?:\s+|\s*[:=]\s*)))'''
  r'''([^\n]+)''',
  caseSensitive: false,
);

/// Unknown scheme: redact the token after the scheme word, never the
/// scheme word alone (which would leave the credential behind).
/// The scheme word is word-like (letters/`-`/`_`, no digits, bounded
/// length): a digit-bearing first token is the credential itself
/// (`Authorization:"<secret123> denied`), not a scheme heading a
/// second token.
final _authorizationUnknown = RegExp(
  r'''(authorization\s*:\s*["']?\s*)'''
  r'((?!(?:bearer|basic|token|apikey|api-key|digest)\s)'
  r'[A-Za-z][A-Za-z_-]{1,15}\s+)'
  r'([A-Za-z0-9._~+/-]{4,}={0,2})',
  caseSensitive: false,
);

/// The gateway's `_SECRET_ENV_NAMES`: `OPENAI_API_KEY=...`.
/// Groups: 1 name, 2 separator, 3 quote, 4 scheme, 5 space, 6 tail,
/// 7 plain value. The scheme alternative consumes the tail only when
/// the value really is a scheme word, so a following assignment is
/// never swallowed as a "tail".
final _envAssigned = RegExp(
  r'(?<![A-Za-z0-9_])'
  r'([A-Z0-9_]{0,50}?'
  r'(?:API_?KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL)'
  r'[A-Z0-9_]{0,50})'
  r'(\s*=\s*)'
  r'''(['"]?)'''
  '(?:($_scheme)([ \\t]+)([^\\s\'",}&;]+)|([^\\s\'"]+))',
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
    r'cvc|cvv|card[_-]?number|cardNumber|signature|'
    r'(?:[a-z0-9]+[_-])*'
    r'(?:api[_-]?key|token|secret|password|passwd|credentials?))';

/// `access_token = ...` (the gateway's lower-case assignment rule).
/// Same group layout as [_envAssigned].
final _assigned = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  r'(\s*=\s*)'
  r'''(['"]?)'''
  '(?:($_scheme)([ \\t]+)([^\\s\'",}&;]+)|([^\\s\'"]+))',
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

/// Groups: 1 prefix, 2 name, 3 separator, 4 quote, 5 quoted value,
/// 6 scheme, 7 space, 8 tail, 9 plain value.
final _keyedInline = RegExp(
  '([{,]\\s*["\'])($_secretNames)'
  r'''(["']\s*:\s*)(?:(["'])((?:(?!\4).)+)\4|'''
  '(?:($_scheme)([ \\t]+)([^\\s\'",}&;]+)|([^\\s\'",}&;]+)))',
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
/// Groups: 1 prefix, 2 scheme, 3 space, 4 tail, 5 plain value.
final _queryParam = RegExp(
  r'([?&](?:access_token|refresh_token|id_token|token|api_key|apikey|'
  r'api-key|access-token|refresh-token|id-token|auth|session|jwt|session[_-]?id|sessionId|'
  r'client_secret|password|secret|signature|sig)=)'
  '(?:($_scheme)([ \\t]+)([^\\s\'",}&;]+)|([^&\\s#]+))',
  caseSensitive: false,
);

/// Generic key/code query params only when the value is token-shaped.
final _queryLongParam = RegExp(
  r'([?&](?:key|code)=)([A-Za-z0-9._~+/-]{16,})',
  caseSensitive: false,
);

/// AWS SigV4 header params. Groups: 1 name, 2 scheme, 3 space,
/// 4 tail, 5 plain value.
final _awsParams = RegExp(
  r'\b(Credential|Signature)='
  '(?:($_scheme)([ \\t]+)([^\\s\'",}&;]+)|([^,\\s]+))',
  caseSensitive: false,
);

/// Mid-line `key: value` (note: api_key: v) — token-shaped values only,
/// so prose like "The secret: rotate it weekly" stays intact.
/// Same group layout as [_assigned].
final _keyedMidLine = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  r'''(\s*:\s*)(["']?)'''
  '(?:($_scheme)([ \\t]+)([^\\s\'",}&;]+)|([^\\s\'",}&;]+))',
  caseSensitive: false,
);

/// Token-only userinfo: `https://token@host` (no user:password pair).
final _urlToken = RegExp(r'(://)([A-Za-z0-9._~+/-]{16,})(@)');

/// Private key block. Spacing between BEGIN/type/PRIVATE/KEY is
/// `\s*` (plus C0/C1 controls), so `BEGIN<NUL>RSA`, `BEGINPRIVATEKEY`
/// and `BEGIN\nRSA\nPRIVATE\nKEY` are the same shape as the canonical
/// `BEGIN RSA PRIVATE KEY`.
final _privateKey = RegExp(
  r'-----BEGIN[\s\x00-\x1F\x7F-\x9F]*'
  r'(?:[A-Z0-9]+[\s\x00-\x1F\x7F-\x9F]*)*?'
  r'PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY-----[\s\S]*?'
  r'(?:-----END[\s\x00-\x1F\x7F-\x9F]*'
  r'(?:[A-Z0-9]+[\s\x00-\x1F\x7F-\x9F]*)*?'
  r'PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY-----|$)',
  caseSensitive: false,
);

/// Values that are not a secret: already redacted, empty, or code that
/// looks the secret up somewhere else. Anchored to the WHOLE value:
/// a benign prefix must not shield a secret tail
/// (`api_key=***<secret>`, `password=none-<secret>`,
/// `api_key=os.environ-<secret>` are secrets, not benign forms).
/// Pure benign forms, optionally with trailing punctuation, and
/// env lookups (whose captured value may be truncated at a quote,
/// e.g. `os.environ[`) stay benign.
final _benignValue = RegExp(
  r'^(?:(?:\*{3,}|\[redacted\]|<redacted>|\.{3}|…|'
  r'(?:none|null|nil|undefined|true|false)|'
  r'\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}|'
  r'\{\{[A-Z_][A-Z0-9_.]*\}\}|<[A-Z_][A-Z0-9_-]*>|'
  r'%[A-Z_][A-Z0-9_]*%|'
  r'(?:bearer|basic|token|apikey|api-key)\s+'
  r'(?:\*{3,}|\[redacted\]|<redacted>|\$[A-Z_][A-Z0-9_]*))'
  r'[,;.)\]}]*$|'
  r'(?:os\.environ|os\.getenv|getenv|process\.env|import\.meta\.env|'
  r'System\.getenv|Platform\.environment|env)'
  r'(?:\[[^\]]*\]?|\.[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\)?)?|'
  r'\([^)]*\)?)?[,;.)\]}]*$)',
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

/// Invisible / format / blank runes that can split a secret shape
/// while rendering as nothing or a gap: C0/C1 controls, DEL, NBSP and
/// other Unicode spaces, soft hyphen, grapheme joiner, Hangul fillers,
/// Khmer inherent vowels, Mongolian variation selectors, zero-width
/// and bidi controls, word joiner, unassigned format slots (U+2065,
/// U+FFF0), variation selectors, interlinear annotation anchors, tag
/// characters, shorthand/musical format controls, braille blank and
/// BOM. A secret name split by any of these (`api<U+1680>_key=`) is
/// the same shape as the plain name.
bool _isInvisibleRune(int r) =>
    r <= 0x1F ||
    (r >= 0x7F && r <= 0x9F) ||
    r == 0xA0 ||
    r == 0xAD ||
    r == 0x34F ||
    r == 0x61C ||
    r == 0x115F ||
    r == 0x1160 ||
    r == 0x1680 ||
    (r >= 0x17B4 && r <= 0x17B5) ||
    (r >= 0x180B && r <= 0x180F) ||
    (r >= 0x2000 && r <= 0x200F) ||
    (r >= 0x2028 && r <= 0x202E) ||
    r == 0x202F ||
    r == 0x205F ||
    (r >= 0x2060 && r <= 0x206F) ||
    r == 0x2800 ||
    r == 0x3000 ||
    r == 0x3164 ||
    (r >= 0xFE00 && r <= 0xFE0F) ||
    r == 0xFEFF ||
    r == 0xFFA0 ||
    r == 0xFFF0 ||
    (r >= 0xFFF9 && r <= 0xFFFB) ||
    r == 0xE0001 ||
    (r >= 0xE0020 && r <= 0xE007F) ||
    (r >= 0xE0100 && r <= 0xE01EF) ||
    (r >= 0x1BCA0 && r <= 0x1BCA3) ||
    (r >= 0x1D173 && r <= 0x1D17A);

bool _isWordRune(int r) =>
    (r >= 0x30 && r <= 0x39) ||
    (r >= 0x41 && r <= 0x5A) ||
    (r >= 0x61 && r <= 0x7A) ||
    r == 0x5F ||
    r == 0x2D;

int? _hexValue(int r) {
  if (r >= 0x30 && r <= 0x39) return r - 0x30;
  if (r >= 0x41 && r <= 0x46) return r - 0x41 + 10;
  if (r >= 0x61 && r <= 0x66) return r - 0x61 + 10;
  return null;
}

/// Characters a backslash escape can expose: `api\_key\=...`,
/// `{\"api_key\":...}`, `Bearer\ token`.
bool _isEscapableRune(int r) =>
    r == 0x22 || // "
    r == 0x27 || // '
    r == 0x5F || // _
    r == 0x3D || // =
    r == 0x3A || // :
    r == 0x2D || // -
    r == 0x2F || // /
    r == 0x20; // space

/// Whether [word] names a secret assignment whose joined value the
/// assignment rules redact (`api_key=`, `OPENAI_API_KEY=`,
/// `clientSecret=`). Deliberately narrower than "contains token":
/// `token_budget=` is not one, and joining its value would hide a
/// scheme tail from the standalone rules.
bool _isSecretAssignmentName(String word) {
  if (word.isEmpty) return false;
  final w = word.toLowerCase();
  const exact = {
    'api_key',
    'api-key',
    'apikey',
    'x-api-key',
    'x-auth-token',
    'token',
    'secret',
    'password',
    'passwd',
    'pass',
    'passphrase',
    'pwd',
    'credential',
    'credentials',
    'auth',
    'session',
    'jwt',
    'otp',
    'pin',
    'cvc',
    'cvv',
    'cookie',
    'set-cookie',
    'signature',
    'client_secret',
    'access_token',
    'refresh_token',
    'id_token',
    'auth_token',
    'session_id',
    'sessionid',
    'private_key',
    'secret_key',
    'access_key',
    'signing_key',
    'encryption_key',
    'card_number',
    'cardnumber',
  };
  if (exact.contains(w)) return true;
  const suffixes = [
    '_api_key',
    '-api-key',
    '_apikey',
    '_token',
    '-token',
    '_secret',
    '-secret',
    '_password',
    '_passwd',
    '_credential',
    '_credentials',
    '_key',
    '-key',
    '_pass',
    '-pass',
  ];
  if (suffixes.any(w.endsWith)) return true;
  // Env-style names: MY_TOKEN_VALUE=... (the env rule matches these).
  if (word == word.toUpperCase() &&
      (w.contains('api_key') ||
          w.contains('apikey') ||
          w.contains('token') ||
          w.contains('secret') ||
          w.contains('password') ||
          w.contains('passwd') ||
          w.contains('credential'))) {
    return true;
  }
  // Camel-case names: clientSecret, accessToken, privateKey.
  if (word.contains(RegExp(r'[A-Z]')) &&
      (w.endsWith('secret') ||
          w.endsWith('token') ||
          w.endsWith('password') ||
          w.endsWith('passphrase') ||
          w.endsWith('key') ||
          w == 'sessionid' ||
          w == 'cardnumber')) {
    return true;
  }
  return false;
}

/// Colon names whose joined value the mid-line/header rules redact
/// even when word-like. Weaker colon names (`secret:`, `auth:`) keep
/// the space instead, so the scheme-tail rule can redact the tail
/// without over-redacting prose (`The secret: rotate-weekly`).
bool _isStrongColonName(String word) {
  final w = word.toLowerCase();
  const exact = {
    'api_key',
    'api-key',
    'apikey',
    'x-api-key',
    'x-auth-token',
    'password',
    'passwd',
    'passphrase',
    'pwd',
    'token',
    'credential',
    'credentials',
    'client_secret',
    'access_token',
    'refresh_token',
    'private_key',
    'secret_key',
    'access_key',
    'signing_key',
    'encryption_key',
    'session_id',
    'sessionid',
    'jwt',
    'otp',
    'pin',
    'cvc',
    'cvv',
    'card_number',
    'cardnumber',
  };
  if (exact.contains(w)) return true;
  const suffixes = [
    '_api_key',
    '-api-key',
    '_apikey',
    '_token',
    '-token',
    '_password',
    '_passwd',
    '_credential',
    '_credentials',
  ];
  return suffixes.any(w.endsWith);
}

/// Normalise invisible/escaped/percent-encoded shapes in ONE pass so
/// the redaction rules see the plain credential shape, without
/// picking between whole-string variants (which leaks whichever
/// secret the winning variant missed when both shapes are mixed).
///
/// Each invisible rune is decided by its left context, tracked with a
/// bounded tail buffer and O(1) assignment state (no whole-buffer
/// rescans, no repeated unescape passes):
/// - after a quote in a credential context (`Authorization:"<NUL>`,
///   `Bearer"<NUL>`) it is dropped, never spaced: the quote already
///   delimits the value, and the patterns allow quote+optional space;
/// - inside a secret assignment value (`api_key=Token<NUL><tail>`)
///   it is dropped, joining scheme and tail into the one value the
///   assignment rule redacts whole, short tails included;
/// - after Bearer/Basic/Token/ApiKey, `Authorization:` or a private
///   key word (`BEGIN<NUL>RSA`) it becomes the separator space;
/// - elsewhere it is dropped in [aggressive] mode (HTTP error text,
///   capped for display), joining a split name (`api<NUL>_key=`).
///   In transcript mode it is preserved unless it sits in a
///   secret-shape adjacency, so benign NBSP prose, emoji variation
///   selectors and line breaks survive an export.
///
/// Escapes are decoded in the same pass, including invisibles
/// between the backslash and the escaped character
/// (`api\<NUL>_key=`, `api\<NUL>u005fkey=`), repeated encoding
/// (`api\\_key`, `api\\u005fkey`, `Bearer%2520<token>`), `\u00XX`,
/// `\xXX` and percent codes (`%5f` `_`, `%22` quote, `%00` NUL,
/// `%3d` `=`, `%3a` `:`). An encoded space (`%20`, `\u0020`, `\x20`,
/// `\ `) is contextual like NBSP: separator after a scheme, join
/// inside a name/value, never a literal space splitting the name
/// before redaction.
String normalizeRedactionInput(String input, {required bool aggressive}) {
  final runes = input.runes.toList();
  final out = <int>[];
  var i = 0;
  var currentWord = '';
  var wordBeforeSeparator = '';
  var valuePending = false;
  var inSecretValue = false;
  int? valueQuote;

  String tail() {
    final start = out.length > 64 ? out.length - 64 : 0;
    return String.fromCharCodes(out.sublist(start));
  }

  void emit(int r) {
    if (inSecretValue) {
      if (valueQuote != null) {
        if (r == valueQuote) {
          inSecretValue = false;
          valueQuote = null;
        }
      } else if (r == 0x20 ||
          r == 0x09 ||
          r == 0x0A ||
          r == 0x0D ||
          r == 0x2C ||
          r == 0x3B ||
          r == 0x7D ||
          r == 0x5D ||
          r == 0x29) {
        inSecretValue = false;
      }
    } else if (valuePending) {
      if (r == 0x20 || r == 0x09) {
        // Still waiting for the value.
      } else if (r == 0x22 || r == 0x27) {
        inSecretValue = true;
        valueQuote = r;
        valuePending = false;
      } else if (r == 0x2C ||
          r == 0x3B ||
          r == 0x7D ||
          r == 0x5D ||
          r == 0x29 ||
          r == 0x0A) {
        valuePending = false;
      } else {
        inSecretValue = true;
        valueQuote = null;
        valuePending = false;
      }
    } else if ((r == 0x3D || r == 0x3A) &&
        _isSecretAssignmentName(currentWord) &&
        (r == 0x3D || _isStrongColonName(currentWord))) {
      valuePending = true;
    }
    if (r == 0x3D || r == 0x3A) wordBeforeSeparator = currentWord;
    out.add(r);
    if (_isWordRune(r)) {
      currentWord += String.fromCharCode(r);
      if (currentWord.length > 64) {
        currentWord = currentWord.substring(currentWord.length - 64);
      }
    } else {
      currentWord = '';
    }
  }

  bool needsSpaceTail() => RegExp(
    r'''(?:\b(?:bearer|basic|token|apikey|api-key)|authorization\s*:|'''
    r'''-----begin|\bbegin|\bprivate|\bend)$''',
    caseSensitive: false,
  ).hasMatch(tail().trimRight());

  bool quoteContextTail() => RegExp(
    r'''(?:authorization\s*:\s*|\b(?:bearer|basic|token|apikey|api-key)\s*|'''
    r'''[:=]\s*)["']$''',
    caseSensitive: false,
  ).hasMatch(tail());

  int skipInvisible(int idx) {
    var j = idx;
    while (j < runes.length && _isInvisibleRune(runes[j])) {
      j++;
    }
    return j;
  }

  /// Transcript mode only: is this invisible splitting a secret
  /// shape (name before `=`/`:`), rather than benign prose?
  bool secretShapeAdjacency(int nextIdx) {
    if (out.isEmpty) return false;
    final prev = out.last;
    final j = skipInvisible(nextIdx);
    if (j >= runes.length) return false;
    final next = runes[j];
    if ((prev == 0x3D || prev == 0x3A) &&
        _isSecretAssignmentName(wordBeforeSeparator)) {
      return true;
    }
    if (!_isWordRune(prev)) return false;
    if (next == 0x3D || next == 0x3A) {
      return _isSecretAssignmentName(currentWord);
    }
    if (!_isWordRune(next)) return false;
    var k = j;
    while (k < runes.length && _isWordRune(runes[k])) {
      k++;
    }
    if (k >= runes.length || (runes[k] != 0x3D && runes[k] != 0x3A)) {
      return false;
    }
    final nextToken = String.fromCharCodes(runes.sublist(j, k));
    // If the next token alone is a secret name, the invisible is a
    // real separator before it (`line\napi_key=...`,
    // `hello<NBSP>api_key=...`): joining would break the name.
    // Only join when the two fragments together form the name
    // (`api<NBSP>_key=`, `pass<NBSP>word=`).
    if (!nextToken.startsWith('_') &&
        !nextToken.startsWith('-') &&
        _isSecretAssignmentName(nextToken)) {
      return false;
    }
    final combined = (currentWord + nextToken).toLowerCase();
    const keywords = [
      'key',
      'token',
      'secret',
      'pass',
      'auth',
      'credential',
      'session',
      'jwt',
      'pwd',
      'otp',
      'pin',
      'cvc',
      'cvv',
      'card',
      'private',
      'bearer',
      'basic',
      'cookie',
      'signature',
    ];
    return keywords.any(combined.contains);
  }

  void emitInvisible(
    int original,
    int nextIdx, {
    bool decodedSpace = false,
    bool forceContextual = false,
  }) {
    // Transcript line breaks are real separators, never joiners:
    // patterns already allow \s around separators/schemes, and
    // joining would swallow the break before/after an assignment.
    if (!aggressive && (original == 0x0A || original == 0x0D)) {
      emit(original);
      return;
    }
    // Inside a secret value / after its separator: join, so scheme
    // and tail stay one redactable value.
    if (inSecretValue || valuePending) return;
    // After a credential-context quote: drop, never space.
    if (quoteContextTail()) return;
    if (needsSpaceTail()) {
      emit(0x20);
      return;
    }
    if (aggressive) return;
    if (secretShapeAdjacency(nextIdx)) return;
    if (decodedSpace) {
      emit(0x20);
      return;
    }
    final isControl =
        original <= 0x1F || (original >= 0x7F && original <= 0x9F);
    final isTabNewline =
        original == 0x09 || original == 0x0A || original == 0x0D;
    if (forceContextual || (isControl && !isTabNewline)) return;
    emit(original);
  }

  void emitDecoded(int code, int nextIdx, {bool fromPercent = false}) {
    if (code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D) {
      emitInvisible(0xA0, nextIdx, decodedSpace: true);
      return;
    }
    if (_isInvisibleRune(code)) {
      emitInvisible(code, nextIdx, forceContextual: true);
      return;
    }
    if (fromPercent && code >= 0x80) {
      // Not an ASCII separator: keep the percent form rather than
      // mangling UTF-8 percent bytes into Latin-1.
      emit(0x25);
      for (final unit
          in code.toRadixString(16).toUpperCase().padLeft(2, '0').codeUnits) {
        emit(unit);
      }
      return;
    }
    emit(code);
  }

  /// Parse [digits] hex digits at [idx], skipping invisibles between
  /// them (`\u00<NUL>5f`, `%2<NUL>0`). Returns (value, endIndex).
  (int, int)? parseHex(int idx, int digits) {
    var value = 0;
    var j = idx;
    for (var count = 0; count < digits; count++) {
      j = skipInvisible(j);
      if (j >= runes.length) return null;
      final h = _hexValue(runes[j]);
      if (h == null) return null;
      value = value * 16 + h;
      j++;
    }
    return (value, j);
  }

  /// Resolve a percent escape at [idx] (a `%`), including repeated
  /// encoding: `%2520` -> `%20` -> space, `%255f` -> `_`.
  (int, int)? resolvePercent(int idx) {
    final parsed = parseHex(idx + 1, 2);
    if (parsed == null) return null;
    var code = parsed.$1;
    var end = parsed.$2;
    while (code == 0x25) {
      final next = parseHex(end, 2);
      if (next == null) break;
      code = next.$1;
      end = next.$2;
    }
    return (code, end);
  }

  /// Parse one escape chain starting with introducer [intro]
  /// (`\` or `%`); [start] is the index just after it. Decoded
  /// introducers (`\u005c_`, `%5c_`, `\u00255f`) continue the chain
  /// iteratively, so encoding depth cannot blow the stack or force
  /// repeated whole-string passes.
  void parseChain(int intro, int start) {
    var currentIntro = intro;
    var idx = start;
    while (true) {
      if (currentIntro == 0x5C) {
        // Count a backslash run, allowing invisibles between the
        // backslashes and before the escaped character.
        var count = 1;
        var j = idx;
        while (true) {
          final k = skipInvisible(j);
          if (k < runes.length && runes[k] == 0x5C) {
            count++;
            j = k + 1;
            continue;
          }
          j = k;
          break;
        }
        if (j >= runes.length) {
          for (var n = 0; n < count; n++) {
            emit(0x5C);
          }
          i = j;
          return;
        }
        final f = runes[j];
        if (f == 0x75 || f == 0x78) {
          // \uXXXX (ASCII only) or \xXX.
          final parsed = parseHex(j + 1, f == 0x75 ? 4 : 2);
          if (parsed != null && parsed.$1 <= 0xFF) {
            idx = parsed.$2;
            final code = parsed.$1;
            if (code == 0x5C || code == 0x25) {
              currentIntro = code;
              continue;
            }
            emitDecoded(code, idx);
            i = idx;
            return;
          }
        }
        if (_isEscapableRune(f)) {
          idx = j + 1;
          if (f == 0x20) {
            emitInvisible(0xA0, idx, decodedSpace: true);
          } else {
            emit(f);
          }
          i = idx;
          return;
        }
        if (f == 0x25) {
          // \<percent-escape>: \%20, %5c%5f and friends.
          final parsed = resolvePercent(j);
          if (parsed != null) {
            final code = parsed.$1;
            if (_isEscapableRune(code) ||
                code == 0x20 ||
                _isInvisibleRune(code) ||
                code == 0x5C ||
                code == 0x25) {
              idx = parsed.$2;
              if (code == 0x5C || code == 0x25) {
                currentIntro = code;
                continue;
              }
              emitDecoded(code, idx, fromPercent: true);
              i = idx;
              return;
            }
          }
        }
        // Not an escape: keep the backslashes literal.
        for (var n = 0; n < count; n++) {
          emit(0x5C);
        }
        i = j;
        return;
      } else {
        final parsed = parseHex(idx, 2);
        if (parsed == null) {
          emit(0x25);
          i = idx;
          return;
        }
        var code = parsed.$1;
        var end = parsed.$2;
        while (code == 0x25) {
          final next = parseHex(end, 2);
          if (next == null) break;
          code = next.$1;
          end = next.$2;
        }
        idx = end;
        if (code == 0x5C) {
          currentIntro = 0x5C;
          continue;
        }
        emitDecoded(code, idx, fromPercent: true);
        i = idx;
        return;
      }
    }
  }

  while (i < runes.length) {
    final r = runes[i];
    if (r == 0x5C || r == 0x25) {
      parseChain(r, i + 1);
    } else if (_isInvisibleRune(r)) {
      emitInvisible(r, i + 1);
      i++;
    } else {
      emit(r);
      i++;
    }
  }
  return String.fromCharCodes(out);
}

/// Whether a bare scheme value looks like a credential rather than
/// prose: a digit or internal symbol, or long. A trailing sentence
/// period does not count (`pick a token budget.` stays).
bool _tokenLike(String value) {
  final core = value.replaceAll(RegExp(r'[._~+/-]+$'), '');
  return core.contains(RegExp(r'[0-9._~+/-]')) || core.length >= 12;
}

/// A whole-line value that starts with a benign form and then carries
/// another assignment (`cvc: [redacted] card_number: 4111...`): leave
/// it for the later rules to redact the second secret, instead of
/// swallowing the line or letting the benign prefix shield it. A
/// benign prefix plus a bare secret tail has no later shape, so the
/// caller redacts the whole value.
bool _benignPrefixWithAssignmentRest(String value) {
  final match = RegExp(
    r'^(?:\*{3,}|\[redacted\]|<redacted>|\.{3}|…|'
    r'none|null|nil|undefined|true|false)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(value);
  if (match == null) return false;
  return RegExp(
    r'[A-Za-z][A-Za-z0-9_-]*\s*[:=]|authorization\s*:|bearer\s|basic\s',
    caseSensitive: false,
  ).hasMatch(match[1]!);
}

/// Encoded shapes that can hide a candidate from [_hasCandidate]:
/// percent codes, backslash escapes and invisible runes (tab/newline
/// excluded: ordinary prose is full of them).
final _encodedTrigger = RegExp(
  r'%[0-9a-fA-F]{2}|\\(?:u00[0-9a-fA-F]{2}|x[0-9a-fA-F]{2}|["'
  r"'_=:\- /])|"
  '[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u00A0\u00AD'
  '\u034F\u061C\u115F\u1160\u1680\u17B4\u17B5\u180B-\u180F'
  '\u2000-\u200F\u2028-\u202E\u202F\u205F\u2060-\u206F\u2800'
  '\u3000\u3164\uFE00-\uFE0F\uFEFF\uFFA0\uFFF0\uFFF9-\uFFFB]',
  caseSensitive: false,
);

String redactSecrets(String input) {
  if (!_hasCandidate(input) && !_encodedTrigger.hasMatch(input)) {
    return input;
  }
  final normalized = normalizeRedactionInput(input, aggressive: false);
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
    // A short tail still redacts when token-shaped (`Bearer abc123`,
    // `Bearer:abc123`); a short word-like tail is residual prose.
    return _tokenLike(value) && _isSecretValue(value)
        ? '${match[1]}${match[2]}$redactedMark${match[2]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_basic, (match) {
    final value = match[3]!;
    // Anti-prose for lowercase: "basic understanding" (no digit/+/=) stays.
    final base64Like =
        value.length % 4 != 1 &&
        (value.contains(RegExp(r'[0-9+/=]')) || value.length >= 16);
    return base64Like && _isSecretValue(value)
        ? '${match[1]}${match[2]}$redactedMark${match[2]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_schemeStandalone, (match) {
    final value = match[3]!;
    return _tokenLike(value) && _isSecretValue(value)
        ? '${match[1]}${match[2]}$redactedMark${match[2]}'
        : match[0]!;
  });

  /// Scheme-headed value: redact the tail as part of the same span,
  /// however short (`api_key=Bearer ab12`), unless the tail itself
  /// is a benign form (`api_key=Bearer ***` stays).
  String schemeTail(Match match, String prefix, int schemeGroup) {
    final tail = match[schemeGroup + 2]!;
    return _isSecretValue(tail)
        ? '$prefix${match[schemeGroup]}${match[schemeGroup + 1]}'
              '$redactedMark'
        : match[0]!;
  }

  out = out.replaceAllMapped(_sensitiveHeader, (match) {
    final prefix = '${match[1]}${match[2]}';
    if (match[3] != null) return schemeTail(match, prefix, 3);
    return _isSecretValue(match[6]!) ? '$prefix$redactedMark' : match[0]!;
  });
  out = out.replaceAllMapped(_cookieHeader, (match) {
    final value = match[3]!.trim();
    final redact =
        value.contains('=') || (!value.contains(' ') && value.length >= 8);
    return redact ? '${match[1]}${match[2]}$redactedMark' : match[0]!;
  });

  /// Assignment-shaped match with the [_envAssigned] group layout.
  String assigned(Match match) {
    final prefix = '${match[1]}${match[2]}${match[3]}';
    if (match[4] != null) return schemeTail(match, prefix, 4);
    return _isSecretValue(match[7]!) ? '$prefix$redactedMark' : match[0]!;
  }

  out = out.replaceAllMapped(_quotedAssigned, (match) {
    if (_benignPrefixWithAssignmentRest(match[4]!.trim())) {
      return match[0]!;
    }
    return _isSecretValue(match[4]!)
        ? '${match[1]}${match[2]}${match[3]}$redactedMark${match[3]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_envAssigned, assigned);
  out = out.replaceAllMapped(_assigned, assigned);
  out = out.replaceAllMapped(_keyedInline, (match) {
    final prefix = '${match[1]}${match[2]}${match[3]}';
    if (match[6] != null) return schemeTail(match, prefix, 6);
    final value = match[5] ?? match[9]!;
    if (_benignPrefixWithAssignmentRest(value.trim())) return match[0]!;
    final quote = match[4] ?? '';
    return _isSecretValue(value)
        ? '$prefix$quote$redactedMark$quote'
        : match[0]!;
  });
  out = out.replaceAllMapped(_keyed, (match) {
    final value = (match[5] ?? match[6]!).trim();
    if (_benignPrefixWithAssignmentRest(value)) return match[0]!;
    final quote = match[4] ?? '';
    return _isSecretValue(value)
        ? '${match[1]}${match[2]}${match[3]}$quote$redactedMark$quote'
        : match[0]!;
  });
  out = out.replaceAllMapped(_awsParams, (match) {
    final prefix = '${match[1]}=';
    if (match[2] != null) return schemeTail(match, prefix, 2);
    return _isSecretValue(match[5]!) ? '$prefix$redactedMark' : match[0]!;
  });
  out = out.replaceAllMapped(_keyedMidLine, (match) {
    final prefix = '${match[1]}${match[2]}${match[3]}';
    // A scheme-headed value is a credential span whatever the key
    // strength (`secret: Bearer ab12`); the tail rule decides.
    if (match[4] != null) return schemeTail(match, prefix, 4);
    final value = match[7]!;
    final strongKey = RegExp(
      r'api[_-]?key|private|signing|encryption|access[_-]?key|password|'
      r'passwd|passphrase|pwd|token|credential|client[_-]?secret|'
      r'secret[_-]?key|session[_-]?id|sessionId|jwt|otp|pin|cvc|cvv|card',
      caseSensitive: false,
    ).hasMatch(match[1]!);
    final tokenLike = strongKey || value.contains(RegExp(r'[0-9]'));
    return tokenLike && _isSecretValue(value)
        ? '$prefix$redactedMark'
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
  out = out.replaceAllMapped(_queryParam, (match) {
    if (match[2] != null) return schemeTail(match, match[1]!, 2);
    return _isSecretValue(match[5]!) ? '${match[1]}$redactedMark' : match[0]!;
  });
  return out.replaceAllMapped(
    _queryLongParam,
    (match) =>
        _isSecretValue(match[2]!) ? '${match[1]}$redactedMark' : match[0]!,
  );
}

/// Whether [input] still holds something [redactSecrets] would remove.
/// Redacted output never does: the check is the redaction itself.
bool containsSecret(String input) => redactSecrets(input) != input;
