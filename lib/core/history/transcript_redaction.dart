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
/// by real spaces outside a quoted-key/assignment shape, written with
/// homoglyph/fullwidth letters, UTF-8 percent bytes (`%C3%A9`), or
/// presented as a short (<4) word-like tail after a bare scheme word
/// (`Bearer abcd`) can still pass. A plain word in a comparison
/// (`==`, `!=`, `>=`, `<=`, also split/fullwidth/unicode forms)
/// also stays (`access token == ready`, `api_key != ready` are
/// state checks, not credentials), as do the plain words after
/// it, for every secret name; a token-shaped or quoted comparison
/// value still redacts, with the operator preserved. Punctuation
/// wrapped in quotes/brackets after a scheme word is a separator
/// substitute (`Bearer"!" <secret>` redacts, `Bearer"!"
/// certificate` stays).
/// An unknown scheme word itself is kept, like the Authorization
/// rule (`api_key=Custom [redacted]`), so a word-like value followed
/// by a secret tail reads as scheme plus credential. Values in a
/// secret-named assignment/header position are treated more strictly
/// than bare prose, which is why scheme and benign-head tails there
/// redact at length >= 4, while a prose word after an
/// already-redacted or env-lookup value stays.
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
/// Assignment/comparison separator: `=`, `==` (also split `= =`,
/// mixed fullwidth `= ＝`), `!=`, `>=`, `<=` (also split `! =`,
/// `!==`, `! ! =`, mixed fullwidth `！ =` / `! ＝`, unicode
/// `≠`/`≥`/`≤`). A comparison against a plain word is a
/// benign state check for every operator; a token-shaped or
/// quoted value still redacts with the operator preserved.
/// Gap between comparison operator chars: whitespace (including
/// Unicode spaces, which `\s` covers), invisible/format runes and
/// their astral forms as surrogate pairs (`!` + ZWSP + `=`,
/// `!` + NBSP + `=`, `!` + U+E0020 + `=` are the same split
/// comparison as `! =`; the benign plain word stays, a secret
/// redacts with the operator bytes preserved).
const _opGap =
    r'(?:\s|[\u0000-\u001F\u007F-\u009F\u00AD\u034F\u061C\u070F'
    r'\u08E2\u115F\u1160\u17B4\u17B5\u180B-\u180F\u200B-\u200F'
    r'\u202A-\u202E\u2060-\u206F\u2800\u3164\uFE00-\uFE0F\uFFA0'
    r'\uFFFC\uFFF0\uFFF9-\uFFFB]|\uDB40[\uDC01\uDC20-\uDC7F'
    r'\uDD00-\uDDEF]|\uD82E[\uDCA0-\uDCA3]|\uD834[\uDD73-\uDD7A])*';

const _assignSep =
    '(?:(?:[!\uFF01](?:$_opGap[!\uFF01])?|[<>\uFF1E\uFF1C])'
    '$_opGap[=\uFF1D]+(?:$_opGap[=\uFF1D])*'
    '|=(?:$_opGap[=\uFF1D])*|[\u2260\u2265\u2264])';

const _scheme =
    r'(?:[Bb][Ee][Aa][Rr][Ee][Rr]|[Bb][Aa][Ss][Ii][Cc]|'
    r'[Tt][Oo][Kk][Ee][Nn]|[Aa][Pp][Ii][Kk][Ee][Yy]|'
    r'[Aa][Pp][Ii][_-]+[Kk][Ee][Yy])'
    '(?:$_assignSep|:)?';

/// Quote characters that can delimit a credential after a scheme
/// word: ASCII quotes, backtick, typographic quotes, guillemets and
/// prime/acute/modifier-apostrophe lookalikes (U+201B, U+FF40,
/// U+00B4, U+2032, U+02BC, U+2033, U+02B9, U+02BB, U+02BD,
/// U+2035, U+275B, U+201F, U+301D, U+2036, U+2037, U+275C,
/// U+275D, U+275E, U+301E, U+301F, U+300A, U+300B, U+276E,
/// U+276F, U+A78C, U+A78D, U+02C8, U+02CA, U+02CB, U+275F,
/// U+2760 and the bracket pairs U+27E8/U+27E9, U+27EA/U+27EB,
/// U+3014/U+3015, U+3010/U+3011, U+FF3B/U+FF3D, the sibling
/// brackets U+3008/U+3009, U+3016/U+3017, U+3018/U+3019,
/// U+301A/U+301B, U+27E6/U+27E7, U+FF08/U+FF09, U+FF5B/U+FF5D
/// and quotes U+FF62, U+FF63, U+FE41, U+FE43, U+2034, U+2017)
/// (`Bearer` + curly quote, backtick or guillemet + secret).
const _q =
    r'''["'`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017]''';
const _qChars =
    r'''"'`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017''';

/// One tail token in an assignment/header value.
const _tailToken =
    r'''[^\s'",}&;`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017]+''';
const _tailTokenQuery =
    r'''[^&\s#'",}`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017]+''';
const _tailTokenAws =
    r'''[^,\s'",}&;`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017]+''';

/// Benign value heads: already-redacted forms, null-ish words and
/// env lookups. A benign head only stays benign when the WHOLE
/// remainder after it is benign (`api_key=*** ***`); a secret tail
/// after it (`api_key=*** <secret>`) is part of the same span.
const _benignHead =
    r'''(?:\*{3,}|\[redacted\]|<redacted>|\.{2,}|\u2026+|'''
    r'''(?:none|null|nil|undefined|true|false)|'''
    r'''\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}|'''
    r'''\{\{[A-Z_][A-Z0-9_.]*\}\}|<[A-Z_][A-Z0-9_-]*>|'''
    r'''%[A-Z_][A-Z0-9_]*%|'''
    r'''(?:os\.environ|os\.getenv|getenv|process\.env|'''
    r'''import\.meta\.env|System\.getenv|Platform\.environment|env)'''
    r'''(?:\[[^\]]*\]?|\.[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\)?)?|'''
    r'''\([^)]*\)?)?)''';

/// A plain prose letter, including accented Latin letters
/// (`café`, `résumé`, `über`): not a credential alphabet, so a
/// word built from them is prose, not a token shape.
const _letter = r'[A-Za-z\u00C0-\u00D6\u00D8-\u00F6\u00F8-\u00FF\u0100-\u017F]';
const _marks = r'[\u0300-\u036F]*';

/// A plain prose word: letters joined by hyphen, underscore,
/// apostrophe, em/en dash, slash or plus between letters
/// (`ready-now`, `don't`, `ready—now`, `ready/now`, `ready+now`),
/// the same joiners the hyphen form already allowed. Digits and
/// other symbols stay token-shaped.
const _plainWord =
    '$_letter+$_marks'
    r"(?:[-_/'+\u2019\u2014\u2013]"
    '$_letter+$_marks)*';

/// Further tail tokens after the first: benign forms, token-shaped
/// tokens and plain prose words keep consuming the span, so plain
/// words cannot shield a secret behind them
/// (`api_key == ready now please <secret>`,
/// `api_key = ready now please <secret>`); the handlers decide
/// which tokens redact, and a following assignment or header label
/// is never swallowed (the `[:=]` lookahead). Sentence punctuation
/// between tail words (`now, please` plus a secret,
/// `now;please` plus a secret) is part of the span.
const _tailNext =
    r'''(?:\*{3,}|\[redacted\]|<redacted>|\.{2,}|\u2026+|'''
    r'''none|null|nil|undefined|true|false|'''
    r'''\$[A-Z_][A-Z0-9_]*|<[A-Z_][A-Z0-9_-]*>|%[A-Z_][A-Z0-9_]*%|'''
    r'''[A-Za-z0-9._~+/-]*[0-9._~+/-][A-Za-z0-9._~+/-]*|'''
    '$_letter{12,}|[(\\[{]?$_plainWord)'
    '(?![A-Za-z0-9._~+/-])(?![ \\t]*(?:[:=]|[!<>]$_opGap[=＝]|[≠≥≤]))';

/// Separator between a value head/scheme and its tail, and between
/// tail words: whitespace including line breaks (a plain shield
/// across a transcript newline, `ready\nnow please <secret>`, is
/// still one span; a following label is stopped by the tail
/// lookahead), an ellipsis/dot run (`ready... <secret>`,
/// `ready…… <secret>`), `&`/`&&`/`|`/`||` (`ready & <secret>`,
/// `ready | <secret>`; benign `ready || denied` in a `==`
/// comparison stays whole), em/en
/// dash, slash or plus (`ready — <secret>`, `ready / <secret>`),
/// a single sentence dot only with following whitespace (a bare
/// dot is member access: `process.env.GITHUB_TOKEN` stays one
/// benign env lookup),
/// other sentence punctuation runs, or an apostrophe between
/// letters (`don't` as a tail word). The punctuation run is one
/// unit, so a long run stays linear work.
const _tailSep =
    r'''(?:[ \t\r\n]+(?:[&|/+\u2014\u2013\uff06\uff5c\uff0f\uff0b]+[ \t\r\n]*)*|'''
    r'''(?:[&|\uff06\uff5c]+[ \t\r\n]*){1,16}|'''
    r'''[,;!?:\u2026|/+\u2014\u2013\uff06\uff5c\uff0f\uff0b)\]}]+[ \t\r\n]*|'''
    r'''\.{2,}[ \t\r\n]*|\.[ \t\r\n]+|'''
    r"['\u2019](?="
    '$_letter))';

String _tailSeq(String token) => '$token(?:$_tailSep$_tailNext)*';

/// A following assignment/header label at the very start of a
/// tail is never part of the value span: the first tail token is
/// otherwise unrestricted, so a benign head at the end of a line
/// swallowed the next line's assignment whole
/// (`api_key = os.environ["X"]` + newline + ``` + `api_key=***`
/// lost the label, and `api_key=*** note: hello` mangled the
/// label). The label gets its own match instead. Bare `:` labels
/// are letters/`-`/`_` only, so a token-shaped tail
/// (`abc123:def456`) still redacts; `=` labels need a value, so
/// base64 padding (`abc123==`) still redacts; a quoted label
/// needs its closing quote before `:` (a quoted secret
/// `"abc:def123"` still redacts), while a quote run before a
/// label is a markdown fence, not a quote pair.
const _tailLabelLookahead =
    '(?!(?:[{\\[(][ \\t]*)?(?:'
    '$_q{2,}[A-Za-z_][A-Za-z0-9_-]{0,63}[ \\t]*(?::|=|[!<>]$_opGap[=＝])|'
    '$_q+[A-Za-z_][A-Za-z0-9_-]{0,63}(?:$_q[ \\t]*(?::|=|[!<>]$_opGap[=＝])|[ \\t]*(?:=|[!<>]$_opGap[=＝])[^\\s=])|'
    '[A-Za-z_][A-Za-z0-9_-]{0,63}$_q?[ \\t]*(?:=|[!<>]$_opGap[=＝])[^\\s=]|'
    '[A-Za-z_][A-Za-z_-]{0,63}$_q?[ \\t]*:))';

/// Value alternatives shared by assignment/header/query/AWS rules.
/// Groups relative to the scheme group: scheme, separator, open
/// quote, tail, close quote, head, separator, open quote, tail,
/// close quote, plain value (11 groups). The head alternative is an
/// unknown scheme or a benign head followed by a tail: the whole
/// span is consumed so the tail cannot leak behind a head the plain
/// alternative would have judged alone. A long plain head
/// (`internationalization now <secret>`) is a head too, not a
/// plain value judged alone; the handlers keep the old
/// head-alone outcome when its tail is plain prose.
String _valueAlt(String token, String plain) =>
    '(?:($_scheme)($_tailSep|[ \\t\\r\\n]*(?:$_q[ \\t\\r\\n]*)+)'
    '$_tailLabelLookahead($_q*)(${_tailSeq(token)})($_q*)'
    '|($_benignHead|[(\\[{&|\uff06\uff5c](?:$_benignHead|$_plainWord)|$_plainWord)'
    '($_tailSep|[ \\t\\r\\n]*(?:$_q[ \\t\\r\\n]*)+)'
    '$_tailLabelLookahead($_q*)(${_tailSeq(token)})($_q*)'
    '|($plain))';

/// A bare assignment/header label where a scheme value would
/// start (`Bearer<LF>api_key=...`, `Token<LF>note: ...`): the
/// label is the next assignment, not the credential. Token-shaped
/// colon values (`abc123:def456`) and base64 padding
/// (`abc123==`) are not labels and still redact.
const _labelValueLookahead =
    '(?!(?:[A-Za-z_][A-Za-z0-9_-]{0,63}$_q?[ \\t]*(?:=|[!<>]$_opGap[=＝])[^\\s=]|'
    '[A-Za-z_][A-Za-z_-]{0,63}$_q?[ \\t]*:))';

/// `Bearer <credential>` outside a header line. The separator may be
/// whitespace, `:`/`=` (`Bearer:<token>`), or a quote with optional
/// space (`Bearer"<token>`, `Bearer" <token>`): inserting a space
/// after the quote during normalisation must not break the shape.
final _bearer = RegExp(
  '\\b(Bearer(?:\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*|\\s+(?:$_q\\s*)*|(?:$_q\\s*)+))'
  '$_labelValueLookahead([A-Za-z0-9._~+/-]{4,}(?::[A-Za-z0-9._~+/-]+)*=*)($_q*)',
  caseSensitive: false,
);

/// Standalone `Basic <base64>` outside a header line.
final _basic = RegExp(
  '\\b(basic(?:\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*|\\s+(?:$_q\\s*)*|(?:$_q\\s*)+))'
  '([A-Za-z0-9+/]{4,}={0,2})($_q*)',
  caseSensitive: false,
);

/// Standalone `Token <credential>` / `ApiKey <credential>` scheme.
final _schemeStandalone = RegExp(
  '\\b((?:token|apikey|api[_-]+key)'
  '(?:\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*|\\s+(?:$_q\\s*)*|(?:$_q\\s*)+))'
  '$_labelValueLookahead([A-Za-z0-9._~+/-]{4,}(?::[A-Za-z0-9._~+/-]+)*=*)($_q*)',
  caseSensitive: false,
);

/// Standalone scheme plus plain words plus a pipe plus a secret
/// (Bearer certificate, pipe, secret; Token certificate, double
/// pipe, plain word, secret; fullwidth pipe): the plain words
/// are prose, the secret behind the pipe is still in scheme
/// position. A plain tail behind the pipe stays whole. Plain
/// words are bounded so long prose after a scheme word stays
/// linear work.
final _schemePlainPipe = RegExp(
  '\\b((?:bearer|basic|token|apikey|api[_-]+key)\\s+)'
  '($_plainWord(?:[ \\t]+$_plainWord){0,7})'
  '(\\s*(?:\\|\\|?|\\uFF5C+)\\s*)'
  '$_tailLabelLookahead(${_tailSeq(_tailToken)})($_q*)',
  caseSensitive: false,
);

/// Standalone scheme plus plain words plus a credential tail
/// (`Bearer ready <secret>`, `Bearer certificate now <secret>`,
/// `Token: ready <secret>`, `Bearer [redacted] ready <secret>`):
/// the plain words are prose and stay, the secret behind them is
/// still in scheme position and cannot hide behind them. This is
/// also where a wrapped structural segment lands after
/// normalisation (`Bearer";" ready <secret>` normalises to
/// `Bearer ready <secret>`). A plain tail with no credential
/// (`the bearer certificate is ready`) stays whole. Plain words
/// are bounded; further plain words ride in the tail span.
final _schemePlainTail = RegExp(
  '\\b((?:bearer|basic|token|apikey|api[_-]+key)'
  '(?:\\s+|\\s*(?::|$_assignSep)\\s*|(?:\\s*$_q\\s*)+))'
  '((?:$_plainWord|$_benignHead)'
  '(?:[ \\t\\r\\n]+(?:$_plainWord|$_benignHead)){0,7})'
  '($_tailSep)$_tailLabelLookahead(${_tailSeq(_tailToken)})($_q*)',
  caseSensitive: false,
);

/// Bare secret name plus plain words plus a credential tail
/// (`password ready <secret>`, `api_key ready <secret>`,
/// `private key ready <secret>`): the wrapped form
/// (`password";" ready <secret>`) normalises to this shape for
/// scheme-like names, and the plain words cannot shield the
/// secret. Plain prose after a name (`password correct horse
/// battery`, `secret recipe is ready`) has no credential tail
/// and stays whole; a following label is never swallowed.
final _namePlainTail = RegExp(
  '(?<![A-Za-z0-9_-])'
  '((?:$_secretNames|authorization|api[ ]key|private[ ]key|'
  'master[ ]key|secret[ ]key|client[ ]secret|access[ ]token|'
  'token[ ]value|bearer[ ]token)\\s+)'
  '((?:$_plainWord|$_benignHead)'
  '(?:[ \\t\\r\\n]+(?:$_plainWord|$_benignHead)){0,7})'
  '($_tailSep)$_tailLabelLookahead(${_tailSeq(_tailToken)})($_q*)',
  caseSensitive: false,
);

/// Sensitive headers quoted mid-line, e.g. inside a curl command.
/// A scheme-headed value consumes its tail as one span.
final _sensitiveHeader = RegExp(
  r'\b(x[_-]+api[_-]+key|x[_-]+auth[_-]+token|api[_-]+key|apikey|'
  'proxy[_-]+authorization|x[_-]+[a-z_-]*auth[a-z_-]*)(\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*)'
  "${_valueAlt(_tailToken, r'''[^\s'"`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017]+''')}",
  caseSensitive: false,
);

/// Cookie headers carrying at least one name=value pair.
final _cookieHeader = RegExp(
  '\\b(cookie|set[_-]+cookie)(\\s*(?::|$_assignSep)\\s*)([^\\n]+)',
  caseSensitive: false,
);

/// The leading quote run is bounded ({0,16}): unbounded, it is
/// retried at every delimiter of a nested run (`Bearer <run>`) and
/// rescans the rest of the run each time, which is quadratic. The
/// run after the word stays unbounded, so `Authorization<run>:`
/// and `Authorization: <run>` still redact.
///
/// `Authorization: [scheme] <credential>`, wherever it is quoted.
/// A quote after the colon may be followed by space
/// (`Authorization:" <secret>`, `Authorization:" Token <secret>`):
/// the quote+space is part of the prefix, not a value boundary.
final _authorization = RegExp(
  '((?:$_q{0,16}authorization$_q*\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*))'
  '((?:bearer|basic|token|apikey|api[_-]+key)'
  '(?:\\s+|\\s*(?::|$_assignSep)\\s*|(?:\\s*$_q\\s*)+))?'
  "(?:$_q\\s*)*$_labelValueLookahead([^\\s'\"$_qChars]+)"
  '(?![A-Za-z0-9._~+/-])'
  '(?!(?:[ ]+|$_q[ ]*|[ ]+$_q[ ]*)(?:\\[redacted\\]|'
  '[A-Za-z0-9._~+/-]{16,})|'
  '[ ]+$_plainWord(?:[ ]+$_plainWord){0,7}[ ]*'
  '(?:\\|\\|?|\\uFF5C+)[ ]*\\[redacted\\])',
  caseSensitive: false,
);

/// Digest parameters carry the credential in response=/nonce= pairs.
final _authorizationDigest = RegExp(
  '((?:$_q{0,16}authorization$_q*\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*digest'
  '(?:\\s+|\\s*(?::|$_assignSep)\\s*|(?:$_q\\s*)+)))'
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
  '(authorization\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*)'
  '((?!(?:bearer|basic|token|apikey|api[_-]+key|digest)(?:\\s|$_q))'
  '$_benignHead|[([{&|\uff06\uff5c](?:$_benignHead|$_plainWord)|$_plainWord)'
  '($_tailSep|[ \\t\\r\\n]*(?:$_q[ \\t\\r\\n]*)+)'
  '$_tailLabelLookahead($_q*)(${_tailSeq(_tailToken)})($_q*)',
  caseSensitive: false,
);

/// The gateway's `_SECRET_ENV_NAMES`: `OPENAI_API_KEY=...`.
/// Groups: 1 name, 2 separator, 3 quote, then the [_valueAlt]
/// groups (scheme at 4, head at 9, plain value at 14).
final _envAssigned = RegExp(
  r'(?<![A-Za-z0-9_])'
  r'([A-Z0-9_-]{0,50}?'
  r'(?:API[_-]*KEY|TOKEN|SECRET|PASSWORD|PASS[_-]*WORD|PASSWD|CREDENTIAL)'
  r'[A-Z0-9_-]{0,50})'
  '(\\s*$_assignSep\\s*)'
  '($_q*)'
  "${_valueAlt(_tailToken, r'''[^\s'"`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017]+''')}",
);

const _secretNames =
    r'(?:(?:secret|access|private|signing|encryption|master)[_-]+key|'
    r'(?:token|secret)[_-]+value|api[_-]+secret|'
    r'bearer[_-]+token|pwd|passphrase|pass[_-]+word|'
    r'aws_secret_access_key|'
    r'[a-z]+(?:Secret|Token|Password|Passphrase)|'
    r'(?:private|signing|encryption|access|api|master|secret)Key|'
    r'auth|session|jwt|session[_-]*id|sessionId|'
    r'(?:[a-z0-9]+[_-]+)+(?:key|pass)|pass|otp|pin|'
    r'(?:token|secret|auth)Value|(?:session|auth)[_-]+cookie|jsessionid|'
    r'cvc|cvv|card[_-]*number|cardNumber|signature|'
    r'(?:[a-z0-9]+[_-]+)*'
    r'(?:api[_-]*key|api[_-]+secret|bearer[_-]+token|pass[_-]+word|'
    r'(?:token|secret)[_-]+value|session[_-]*id|card[_-]*number|'
    r'client[_-]+secret|token|secret|password|passwd|credentials?))';

/// `access_token = ...` (the gateway's lower-case assignment rule).
/// Same group layout as [_envAssigned].
final _assigned = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  '(\\s*$_assignSep\\s*)'
  '($_q*)'
  "${_valueAlt(_tailToken, r'''[^\s'"`\u201c\u201d\u2018\u2019\u201a\u201e\u00ab\u00bb\u2039\u203a\u300c\u300d\u300e\u300f\uff02\uff07\u201b\uff40\u00b4\u2032\u02bc\u2033\u02b9\u02bb\u02bd\u2035\u275b\u201f\u301d\u2036\u2037\u275c\u275d\u275e\u301e\u301f\u300a\u300b\u276e\u276f\ua78c\ua78d\u02c8\u02ca\u02cb\u275f\u2760\u27e8\u27e9\u27ea\u27eb\u3014\u3015\u3010\u3011\uff3b\uff3d\u3008\u3009\u3016\u3017\u3018\u3019\u301a\u301b\u27e6\u27e7\uff08\uff09\uff5b\uff5d\uff62\uff63\ufe41\ufe43\u2034\u2017]+''')}",
  caseSensitive: false,
);

/// A YAML, JSON or header-style `key: value` whose key starts the line.
/// Prose such as "The secret: rotate it weekly" is not one.
final _keyed = RegExp(
  '^([ \\t]*[-{,]?[ \\t]*$_q?)($_secretNames)'
  '($_q?\\s*:\\s*)(?:($_q)((?:(?!\\4).)+)($_q)|([^\\n]+))',
  caseSensitive: false,
  multiLine: true,
);

/// Groups: 1 prefix, 2 name, 3 separator, 4 open quote, 5 quoted
/// value, 6 close quote (any quote rune: typographic pairs like
/// U+201C/U+201D mismatch), then the [_valueAlt] groups (scheme
/// at 7, head at 12, plain 17).
final _keyedInline = RegExp(
  '([{,]\\s*$_q)($_secretNames)'
  '($_q\\s*(?::|$_assignSep)\\s*)(?:($_q)((?:(?!\\4).)+)($_q)|'
  '${_valueAlt(_tailToken, _tailToken)})',
  caseSensitive: false,
);

/// Quoted multi-word assigned value: password = "correct horse ...".
final _quotedAssigned = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  '(\\s*$_assignSep\\s*)($_q)((?:(?!\\3).)+)($_q)',
  caseSensitive: false,
);

/// Quoted-key assignment: `"api_key"="..."`, `'token' = '...'`,
/// non-ASCII delimited keys too. Same group layout as
/// [_keyedInline] (prefix 1-3, value open quote 4, quoted value
/// 5, close quote 6, [_valueAlt] scheme at 7, plain value at 17).
final _quotedKeyAssigned = RegExp(
  '($_q)($_secretNames)($_q\\s*$_assignSep\\s*)'
  '(?:($_q)((?:(?!\\4).)+)($_q)|${_valueAlt(_tailToken, _tailToken)})',
  caseSensitive: false,
);

/// Quoted-key assignment whose value quote pair mismatches
/// (`<U+301E>api_key<U+301F>=<U+301E>secret<U+301F>`): the value
/// open quote rides in the separator group, so the layout matches
/// [_assigned] (prefix 1-3, [_valueAlt] scheme at 4, plain at 14).
/// Runs after [_quotedKeyAssigned], which owns same-quote
/// multi-word values.
final _quotedKeyAssignedAlt = RegExp(
  '($_q)($_secretNames)($_q\\s*$_assignSep\\s*$_q*)'
  '${_valueAlt(_tailToken, _tailToken)}',
  caseSensitive: false,
);

/// Quoted-key colon pair outside a brace (`x "api_key":"..."`,
/// bracket-delimited keys too): [_keyedInline] owns the brace/comma
/// form, this owns the bare JSON fragment. Same group layout as
/// [_keyedInline].
final _quotedKeyColon = RegExp(
  '($_q)($_secretNames)($_q\\s*:\\s*)'
  '(?:($_q)((?:(?!\\4).)+)($_q)|${_valueAlt(_tailToken, _tailToken)})',
  caseSensitive: false,
);

/// `scheme://user:password@host`.
final _urlPassword = RegExp(r'(://[^/\s:@]+:)([^@\s/]+)(@)');

/// A credential in a URL query (the gateway's `_SENSITIVE_QUERY_PARAMS`).
/// Groups: 1 prefix, then the [_valueAlt] groups (scheme at 2,
/// head at 7, plain value at 12).
final _queryParam = RegExp(
  r'([?&](?:access[_-]+token|refresh[_-]+token|id[_-]+token|token|api[_-]*key|'
  r'api[_-]+secret|bearer[_-]+token|auth|session|jwt|session[_-]*id|sessionId|'
  'client[_-]+secret|password|pass[_-]+word|secret|signature|sig)\\s*$_assignSep\\s*)'
  "${_valueAlt(_tailTokenQuery, r'[^&\s#]+')}",
  caseSensitive: false,
);

/// Generic key/code query params only when the value is token-shaped.
final _queryLongParam = RegExp(
  '([?&](?:key|code)\\s*$_assignSep\\s*)([A-Za-z0-9._~+/-]{16,})',
  caseSensitive: false,
);

/// AWS SigV4 header params. Groups: 1 name, 2 separator, then the
/// [_valueAlt] groups (scheme at 3, head at 8, plain value at 13).
final _awsParams = RegExp(
  '\\b(Credential|Signature)(\\s*$_assignSep\\s*)'
  "${_valueAlt(_tailTokenAws, r'[^,\s]+')}",
  caseSensitive: false,
);

/// Mid-line `key: value` (note: api_key: v) — token-shaped values only,
/// so prose like "The secret: rotate it weekly" stays intact.
/// Same group layout as [_assigned].
final _keyedMidLine = RegExp(
  '(?<![A-Za-z0-9_-])($_secretNames)'
  r'''(\s*:\s*)'''
  '($_q*)'
  '${_valueAlt(_tailToken, _tailToken)}',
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
  r'PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY'
  r'(?:[\s\x00-\x1F\x7F-\x9F]*BLOCK)?'
  r'[\s\x00-\x1F\x7F-\x9F]*-----[\s\S]*?'
  r'(?:-----END[\s\x00-\x1F\x7F-\x9F]*'
  r'(?:[A-Z0-9]+[\s\x00-\x1F\x7F-\x9F]*)*?'
  r'PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY'
  r'(?:[\s\x00-\x1F\x7F-\x9F]*BLOCK)?'
  r'[\s\x00-\x1F\x7F-\x9F]*-----|$)',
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
  r'^(?:(?:\*{3,}|\[redacted\]|<redacted>|\.{2,}|…+|'
  r'(?:none|null|nil|undefined|true|false)|'
  // A variable form whose closing brace the tail token cut off
  // (`Bearer ${TOKEN}` captures `${TOKEN`) is still the form,
  // like a truncated env lookup (`os.environ[`).
  r'\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}?|'
  r'\{\{[A-Z_][A-Z0-9_.]*\}?\}?|<[A-Z_][A-Z0-9_-]*>|'
  r'%[A-Z_][A-Z0-9_]*%|'
  // Punctuation before a variable form (`Bearer !$TOKEN`,
  // `Bearer ...$TOKEN`, `Bearer ($TOKEN)`) is around the form,
  // not part of a credential; a glued lowercase tail
  // (`!$TOKENabc123`) still fails the anchor.
  r'[^\w\s]{0,4}(?:\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}?|'
  r'\{\{[A-Z_][A-Z0-9_.]*\}?\}?|<[A-Z_][A-Z0-9_-]*>|'
  r'%[A-Z_][A-Z0-9_]*%)|'
  r'(?:bearer|basic|token|apikey|api[_-]+key)\s+'
  r'(?:\*{3,}|\[redacted\]|<redacted>|\$[A-Z_][A-Z0-9_]*|'
  r'\$\{[A-Z_][A-Z0-9_]*\}?))'
  r'[,;.!?)\]}>]*$|'
  r'(?:os\.environ|os\.getenv|getenv|process\.env|import\.meta\.env|'
  r'System\.getenv|Platform\.environment|env)'
  r'(?:\[[^\]]*\]?|\.[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\)?)?|'
  r'\([^)]*\)?)?[,;.)\]}]*$)',
  caseSensitive: false,
);
// NOTE: $VAR/<VAR>/{{VAR}} benign forms are uppercase-only in practice;
// _isSecretValue re-checks mixed-case secret-shaped values below.

final _benignHeadRe = RegExp('^$_benignHead\$', caseSensitive: false);
final _varCostumeRe = RegExp(r'^[\$<\{]');
final _lowerRe = RegExp(r'[a-z]');
final _digitRe = RegExp(r'[0-9]');
final _tailSplitRe = RegExp(r'[ \t\r\n]+');

/// Tail tokens split on spaces and on the sentence punctuation
/// that can separate them (`now,please`, `now; please`).
final _tailTokenSplitRe = RegExp(
  r"(?:[,;.!?:…&|/+\u2014\u2013\uff06\uff5c\uff0f\uff0b'\u2019)\]}]+[ \t\r\n]*|[ \t\r\n]+)",
);

List<String> _tailTokens(String tail) =>
    tail.split(_tailTokenSplitRe).where((token) => token.isNotEmpty).toList();

bool _isSecretValue(String value) {
  if (value.length < 4) return false;
  // $S3cr3t... is a secret wearing a $VAR costume, not a variable ref:
  // real refs are SCREAMING_SNAKE or plain identifiers without digits
  // mixed into lowercase.
  if (_varCostumeRe.hasMatch(value) &&
      _lowerRe.hasMatch(value) &&
      _digitRe.hasMatch(value) &&
      !value.contains('_')) {
    return true;
  }
  return !_benignValue.hasMatch(value);
}

/// Whether [head] alone is a benign value form. Only the whole
/// remainder being benign keeps a head+tail span benign. A leading
/// ASCII bracket is punctuation around the form (`(***`,
/// `([redacted]`), not part of it.
bool _isBenignHead(String head) {
  if (_benignValue.hasMatch(head) || _benignHeadRe.hasMatch(head)) {
    return true;
  }
  if (head.length > 1 && '[({'.contains(head[0])) {
    final core = head.substring(1);
    return _benignValue.hasMatch(core) || _benignHeadRe.hasMatch(core);
  }
  return false;
}

/// Whether [sep] is a comparison (`==`, `!=`, `>=`, `<=`, also
/// split `= =`/`! =`, fullwidth and unicode forms): comparing a
/// secret name against a plain word (`access token == ready`,
/// `api_key != ready`, `api_key == null`) is a state check, not a
/// credential assignment, so a short word-like value there stays.
/// A token-shaped value (`api_key != <secret>`) and a quoted value
/// still redact, with the operator preserved.
bool _isComparisonSep(String sep) {
  // Split forms carry arbitrary whitespace, Unicode spaces or
  // invisible runes between the operator chars (`!  =`, `!\t=`,
  // `!\n=`, `! ! =`, `!` + NBSP/ZWSP + `=`) and may mix ASCII
  // with fullwidth (`！ =`, `! ＝`, `= ＝`): strip the gap,
  // then any operator char before an `=`/`＝`, a
  // unicode operator, or two `=`/`＝` is a comparison.
  final compact = sep.replaceAll(_sepWhitespaceRe, '');
  return _comparisonSepRe.hasMatch(compact);
}

final _sepWhitespaceRe = RegExp(_opGap);
final _comparisonSepRe = RegExp(r'[!<>！＞＜][=＝]|[≠≥≤]|[=＝][=＝]');

final _plainWordValueRe = RegExp('^$_plainWord\$');

final _plainWordTrailRe = RegExp(
  r'[,;.!?:…&|/+\u2014\u2013\uff06\uff5c\uff0f\uff0b)\]}]+$',
);
final _plainWordLeadRe = RegExp(r'^[(\[{&|\uff06\uff5c]+');

/// A plain prose word, optionally wrapped in sentence punctuation
/// (`ready!`, `ready?`, `ready:`, `ready…`, `(ready)`) or joined
/// between letters (`ready-now`, `don't`, `ready—now`,
/// `ready/now`, `café`): a benign state-check word, not a
/// credential shape. Digits and other symbols stay token-shaped.
bool _isPlainWordValue(String value) {
  final core = value
      .replaceAll(_plainWordTrailRe, '')
      .replaceAll(_plainWordLeadRe, '');
  return _plainWordValueRe.hasMatch(core);
}

/// Whether a quote rune sits after the last `=` of [sep]: the value
/// was quoted (`Authorization == "ready"`), so the comparison is a
/// credential comparison, not a benign state check. Quotes around
/// the name itself (`{"api_key" == ready}`) sit before the `=`.
bool _quotedAfterComparison(String sep) {
  var eq = -1;
  for (var i = 0; i < sep.length; i++) {
    if ('=＝≠≥≤'.contains(sep[i])) eq = i;
  }
  if (eq < 0) return false;
  return sep.substring(eq + 1).runes.any(_isQuoteRune);
}

/// Whether a [_valueAlt] match (scheme at [base], head at base+5,
/// plain value at base+10) under a comparison separator [sep] is a
/// benign state check with its following words intact, for every
/// secret name: a plain value (`api_key == ready.`), a plain or
/// benign head plus plain tail words (`password == correct horse`,
/// `api_key == *** ready now`), or a scheme plus plain tail words
/// (`api_key == Bearer certificate`). A token-shaped tail
/// (`api_key == ready <secret>`, `api_key == Custom <secret>`) and
/// a quoted value still redact; [quoted] marks a quote the caller
/// already saw before the value.
bool _comparisonBenignValue(
  Match match,
  String sep,
  int base, {
  bool quoted = false,
}) {
  if (quoted || !_isComparisonSep(sep)) return false;
  final plain = match[base + 10];
  if (plain != null) return _isPlainWordValue(plain);
  final scheme = match[base] != null;
  final head = match[base + 5];
  if (!scheme && head == null) return false;
  if (head != null && !_isPlainWordValue(head) && !_isBenignHead(head)) {
    return false;
  }
  final valueSep = match[scheme ? base + 1 : base + 6] ?? '';
  final openQuote = match[scheme ? base + 2 : base + 7] ?? '';
  final closeQuote = match[scheme ? base + 4 : base + 9] ?? '';
  if (openQuote.isNotEmpty ||
      closeQuote.isNotEmpty ||
      valueSep.runes.any(_isQuoteRune)) {
    return false;
  }
  final tail = match[scheme ? base + 3 : base + 8] ?? '';
  return _tailTokens(
    tail,
  ).every((token) => _isPlainWordValue(token) || _isBenignHead(token));
}

/// Whether [s] ends (ignoring trailing space) in a quote rune: the
/// value was quoted, so a quote+space separator after its head is
/// the closing quote plus prose (`api_key="***" denied`), not an
/// unknown scheme with a quoted tail (`api_key=Custom" secret`).
bool _endsWithQuote(String s) {
  final trimmed = s.trimRight();
  return trimmed.isNotEmpty && _isQuoteRune(trimmed.runes.last);
}

/// Whether a head/tail separator is quote followed by space.
bool _sepQuoteSpace(String sep) =>
    sep.runes.any(_isQuoteRune) && (sep.endsWith(' ') || sep.endsWith('\t'));

/// Whether any token in a tail sequence is a secret value. A tail
/// of only benign/short tokens (`*** ***`, `is`) is not.
bool _tailIsSecret(String tail) => tail.split(_tailSplitRe).any(_isSecretValue);

/// Whether a tail holds a credential-like token (token-shaped and
/// secret-valued, or a long plain word), as opposed to plain prose
/// words. A long plain head with a plain tail keeps the old
/// head-alone outcome instead of redacting the prose tail.
bool _tailHasCredentialLike(String tail) => _tailTokens(tail).any((token) {
  if (_isBenignHead(token)) return false;
  final core = token
      .replaceAll(_plainWordTrailRe, '')
      .replaceAll(_plainWordLeadRe, '');
  return (!_isPlainWordValue(token) && _isSecretValue(token)) ||
      (_isPlainWordValue(token) && core.length >= 12);
});

/// Redact a tail span up to its last credential-like token,
/// preserving plain prose after it (`Custom <secret> denied` ->
/// `Custom [redacted] denied`, `Bearer certificate is ready` ->
/// `Bearer [redacted] is ready`). Plain words before the secret
/// are part of the span (`ready now please <secret>` -> `ready
/// [redacted]`): they cannot shield it, and the span stays one
/// mark. A token is credential-like when it is the first tail
/// token and secret-valued (credential position), token-shaped
/// (digit/symbol, not a plain word or benign form), or a long
/// plain word (>= 12 letters).
String _redactTailSpan(String tail) {
  // A pipe is a clause boundary: plain/scheme words before it
  // stay, only the secret behind it redacts
  // (`Bearer certificate | <secret>` in an assignment tail ->
  // `certificate | [redacted]`, `Custom certificate | <secret>`
  // likewise). Plain words after the pipe still cannot shield
  // the secret (`certificate | plain <secret>` ->
  // `certificate | [redacted]`).
  final pipe = RegExp(r'^(.*?(?:\|\||\||\uFF5C+)\s*)(\S.*)$').firstMatch(tail);
  if (pipe != null &&
      _tailTokens(
        pipe[1]!,
      ).every((token) => _isPlainWordValue(token) || _isBenignHead(token))) {
    // No credential behind the pipe: the whole tail is the plain
    // clause (`certificate | denied`, `certificate | [redacted]`
    // after the standalone pipe rule already redacted it).
    if (!_tailHasCredentialLike(pipe[2]!)) return tail;
    return '${pipe[1]}${_redactTailSpan(pipe[2]!)}';
  }
  final tokens = tail.split(_tailSplitRe);
  var last = -1;
  var lastEnd = 0;
  var pos = 0;
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    final start = tail.indexOf(token, pos);
    final end = start + token.length;
    pos = end;
    if (_isBenignHead(token)) continue;
    final core = token
        .replaceAll(_plainWordTrailRe, '')
        .replaceAll(_plainWordLeadRe, '');
    final credentialLike =
        (i == 0 && _isSecretValue(token)) ||
        (!_isPlainWordValue(token) && _isSecretValue(token)) ||
        (_isPlainWordValue(token) && core.length >= 12);
    if (credentialLike) {
      last = i;
      // Keep trailing sentence punctuation outside the mark
      // (`<secret>, denied` -> `[redacted], denied`).
      final leadLength =
          token.length - token.replaceAll(_plainWordLeadRe, '').length;
      lastEnd = start + leadLength + core.length;
      if (lastEnd > end) lastEnd = end;
    }
  }
  if (last < 0) {
    // No credential-like token (benign/short head plus plain
    // prose): redact the first token only, keep the prose.
    final first = tokens.first;
    final core = _isBenignHead(first)
        ? first
        : first
              .replaceAll(_plainWordTrailRe, '')
              .replaceAll(_plainWordLeadRe, '');
    final leadLength = _isBenignHead(first)
        ? 0
        : first.length - first.replaceAll(_plainWordLeadRe, '').length;
    final end = leadLength + core.length;
    if (end >= tail.length) return redactedMark;
    return '$redactedMark${tail.substring(end)}';
  }
  if (lastEnd >= tail.length) return redactedMark;
  return '$redactedMark${tail.substring(lastEnd)}';
}

final _percentCodeRe = RegExp(r'%([0-9a-fA-F]{2})');
final _percentProseRe = RegExp(r'^[A-Za-z]+(?: [A-Za-z]+)*$');

/// Percent-encoded prose (`hello%20world`) is not a secret tail,
/// even though the raw token carries digits and symbols.
bool _isPercentProse(String token) {
  if (!_percentCodeRe.hasMatch(token)) return false;
  var decoded = token;
  for (var pass = 0; pass < 3; pass++) {
    final next = decoded.replaceAllMapped(
      _percentCodeRe,
      (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
    );
    if (next == decoded) break;
    decoded = next;
  }
  return _percentProseRe.hasMatch(decoded);
}

/// Whether a tail is token-shaped (digit/symbol/long), as opposed
/// to a plain prose word after an already-redacted value.
bool _tailTokenLike(String tail) => tail
    .split(_tailSplitRe)
    .any((token) => !_isPercentProse(token) && _tokenLike(token));

/// Benign heads that are code forms or our own mark: a prose word
/// after them (`api_key = os.environ["X"] then ...`,
/// `api_key=[redacted] denied`) is not a secret tail, only a
/// token-shaped tail is. Mask/null heads (`***`, `none`) redact
/// any secret-valued tail.
bool _isGuardedBenignHead(String rawHead) {
  final head = rawHead.length > 1 && '[({'.contains(rawHead[0])
      ? rawHead.substring(1)
      : rawHead;
  return rawHead == redactedMark ||
      rawHead.startsWith('{') ||
      head == redactedMark ||
      head.startsWith('\$') ||
      head.startsWith('{') ||
      head.startsWith('<') && head != '<redacted>' ||
      head.startsWith('%') ||
      head.startsWith('os.') ||
      head.startsWith('process.') ||
      head.startsWith('import.') ||
      head.startsWith('System.') ||
      head.startsWith('Platform.') ||
      head.startsWith('getenv') ||
      head.startsWith('env');
}

/// Whether [input] can hold anything this file redacts. One cheap scan
/// keeps ordinary prose (and megabytes of it) off the slower rules.
final _candidate = RegExp(
  r'key|token|secret|passw|pass|otp|pin|cvc|cvv|card|credential|authorization|bearer|basic|cookie|api|tok|secr|cred|sess|priv|clie|sign|encr|'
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
  0x61: ['authorization', 'aiza', 'akia', 'aq.', 'asia', 'auth', 'api'],
  0x62: ['bearer', 'bb_live_', 'basic'],
  0x63: ['credential', 'cookie', 'code', 'cvc', 'cvv', 'card', 'cred', 'clie'],
  0x64: ['dop_v1_', 'doo_v1_'],
  0x65: ['exa_', 'eyj', 'encr'],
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
    'priv',
    'pypi-',
    'pplx-',
    'pwd',
  ],
  0x72: ['rk_live_', 'r8_'],
  0x73: [
    'secret',
    'sk-',
    'sk_',
    'sg.',
    'syt_',
    'sbp_',
    'session',
    'sig',
    'secr',
    'sess',
    'sign',
  ],
  0x74: ['token', 'tvly-', 'tok'],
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
    r == 0x70F ||
    r == 0x8E2 ||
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
    r == 0xFFFC ||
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

/// ASCII punctuation/symbols (`!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~`).
bool _isAsciiPunctRune(int r) =>
    (r >= 0x21 && r <= 0x2F) ||
    (r >= 0x3A && r <= 0x40) ||
    (r >= 0x5B && r <= 0x60) ||
    (r >= 0x7B && r <= 0x7E);

/// Fullwidth punctuation/symbols (U+FF01-U+FF5E forms of the ASCII
/// set, halfwidth brackets U+FF5F-U+FF65, CJK `、。・`): the same
/// trailing shape as their ASCII counterparts (`api_key！=`,
/// `Bearer｜ <secret>`, `{"api_key"＃:"..."}`).
bool _isFullwidthPunctRune(int r) =>
    (r >= 0xFF01 && r <= 0xFF0F) ||
    (r >= 0xFF1A && r <= 0xFF20) ||
    (r >= 0xFF3B && r <= 0xFF40) ||
    (r >= 0xFF5B && r <= 0xFF65) ||
    r == 0x3001 ||
    r == 0x3002 ||
    r == 0x30FB;

/// A fullwidth separator (`＝` U+FF1D, `：` U+FF1A): in secret
/// context it is the `=`/`:` separator itself
/// (`api_key＝<secret>`, `Authorization：<secret>`).
bool _isFullwidthSeparatorRune(int r) => r == 0xFF1D || r == 0xFF1A;

/// Characters a backslash escape can expose: every ASCII or
/// fullwidth punctuation/symbol (`api\_key\=...`, `api_key\!=...`,
/// `{"api_key":...}`, `Bearer\ token`), ellipsis/dashes and space.
bool _isEscapableRune(int r) =>
    _isAsciiPunctRune(r) ||
    _isFullwidthPunctRune(r) ||
    r == 0x2026 || // …
    r == 0x2014 || // —
    r == 0x2013 || // –
    r == 0x20; // space

/// Trailing punctuation that can hide between a whole secret name
/// and its separator or value (`api_key...=`, `api_key&=`,
/// `api_key!=`, `api_key#=`, `api_key(`, `{"api_key"...:}`,
/// `{"api_key"!:}`, `Bearer... <secret>`, `Bearer! <secret>`,
/// fullwidth `api_key！=`): every ASCII punctuation/symbol except
/// the separators `:`/`=` themselves and the escape introducers
/// `\`/`%` (handled as escape forms), every fullwidth counterpart
/// except `：`/`＝`, ellipsis/dashes, and every quote/bracket rune,
/// plain or escaped/encoded. Dropping is context-gated by the
/// callers (secret name, scheme, quoted secret key), so benign
/// punctuation in prose stays byte-identical.
bool _isTrailingPunctRune(int r) =>
    (_isAsciiPunctRune(r) &&
        r != 0x3A && // :
        r != 0x3D && // =
        r != 0x5C && // \
        r != 0x25) || // %
    (_isFullwidthPunctRune(r) && !_isFullwidthSeparatorRune(r)) ||
    r == 0x2026 || // …
    r == 0x2014 || // —
    r == 0x2013 || // –
    _isQuoteRune(r);

/// Whether [word] names a secret assignment whose joined value the
/// assignment rules redact (`api_key=`, `OPENAI_API_KEY=`,
/// `clientSecret=`). Deliberately narrower than "contains token":
/// `token_budget=` is not one, and joining its value would hide a
/// scheme tail from the standalone rules.
final _upperRe = RegExp(r'[A-Z]');
final _sepRunRe = RegExp(r'[_-]+');

bool _isSecretAssignmentName(String word) {
  if (word.isEmpty) return false;
  final w = word.toLowerCase().replaceAll(_sepRunRe, '_');
  const exact = {
    'api_key',
    'api-key',
    'apikey',
    'x-api-key',
    'x_api_key',
    'x-auth-token',
    'x_auth_token',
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
    'set_cookie',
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
    'token_value',
    'secret_value',
    'pass-word',
    'pass_word',
    'api_secret',
    'bearer_token',
    'master_key',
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
  if (word.contains(_upperRe) &&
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
  final w = word.toLowerCase().replaceAll(_sepRunRe, '_');
  const exact = {
    'api_key',
    'api-key',
    'apikey',
    'x-api-key',
    'x_api_key',
    'x-auth-token',
    'x_auth_token',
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
    'token_value',
    'secret_value',
    'pass-word',
    'pass_word',
    'api_secret',
    'bearer_token',
    'master_key',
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
  ];
  return suffixes.any(w.endsWith);
}

const _schemeWords = {'bearer', 'basic', 'token', 'apikey', 'api-key'};

bool _isQuoteRune(int r) =>
    r == 0x22 ||
    r == 0x27 ||
    r == 0x60 ||
    r == 0x201C ||
    r == 0x201D ||
    r == 0x2018 ||
    r == 0x2019 ||
    r == 0x201A ||
    r == 0x201E ||
    r == 0xAB ||
    r == 0xBB ||
    r == 0x2039 ||
    r == 0x203A ||
    r == 0x300C ||
    r == 0x300D ||
    r == 0x300E ||
    r == 0x300F ||
    r == 0xFF02 ||
    r == 0xFF07 ||
    r == 0x201B ||
    r == 0xFF40 ||
    r == 0xB4 ||
    r == 0x2032 ||
    r == 0x2BC ||
    r == 0x2033 ||
    r == 0x2B9 ||
    r == 0x2BB ||
    r == 0x2BD ||
    r == 0x2035 ||
    r == 0x275B ||
    r == 0x201F ||
    r == 0x301D ||
    r == 0x2036 ||
    r == 0x2037 ||
    r == 0x275C ||
    r == 0x275D ||
    r == 0x275E ||
    r == 0x301E ||
    r == 0x301F ||
    r == 0x300A ||
    r == 0x300B ||
    r == 0x276E ||
    r == 0x276F ||
    r == 0xA78C ||
    r == 0xA78D ||
    r == 0x02C8 ||
    r == 0x02CA ||
    r == 0x02CB ||
    r == 0x275F ||
    r == 0x2760 ||
    r == 0x27E8 ||
    r == 0x27E9 ||
    r == 0x27EA ||
    r == 0x27EB ||
    r == 0x3014 ||
    r == 0x3015 ||
    r == 0x3010 ||
    r == 0x3011 ||
    r == 0xFF3B ||
    r == 0xFF3D ||
    r == 0x3008 ||
    r == 0x3009 ||
    r == 0x3016 ||
    r == 0x3017 ||
    r == 0x3018 ||
    r == 0x3019 ||
    r == 0x301A ||
    r == 0x301B ||
    r == 0x27E6 ||
    r == 0x27E7 ||
    r == 0xFF08 ||
    r == 0xFF09 ||
    r == 0xFF5B ||
    r == 0xFF5D ||
    r == 0xFF62 ||
    r == 0xFF63 ||
    r == 0xFE41 ||
    r == 0xFE43 ||
    r == 0x2034 ||
    r == 0x2017;

/// Invisibles that may stay in benign transcript text (NBSP prose,
/// variation selectors, tabs, line breaks). Controls never stay.
bool _preserveEligible(int r) =>
    !(r <= 0x1F && r != 0x09 && r != 0x0A && r != 0x0D) &&
    !(r >= 0x7F && r <= 0x9F);

// Cached: constructing these per invisible rune was the hot cost on
// invisible clusters.
final _needsSpaceTailRe = RegExp(
  r'(?:\b(?:bearer|basic|token|apikey|api[_-]+key|pgp|block)|'
  'authorization\\s*(?::|$_assignSep)|-----begin|\\bbegin|\\bprivate|'
  r'\bprivate\s+key|\bend)$',
  caseSensitive: false,
);
final _quoteContextTailRe = RegExp(
  '(?:authorization\\s*(?::|$_assignSep)\\s*|'
  '\\b(?:bearer|basic|token|apikey|api[_-]+key)\\s*|[:=]\\s*)$_q\$',
  caseSensitive: false,
);
final _schemeValueTailRe = RegExp(
  '(?:\\b(?:bearer|basic|token|apikey|api[_-]+key)'
  '(?:\\s+|\\s*(?::|$_assignSep)\\s*|(?:\\s*$_q\\s*)+)|'
  '\\bauthorization\\s*(?::|$_assignSep)\\s*'
  '(?:[A-Za-z][A-Za-z_-]{0,15}\\s+|(?:$_q\\s*)+)?|'
  '\\b(?:x[_-]+api[_-]+key|x[_-]+auth[_-]+token|api[_-]+key|apikey|proxy[_-]+authorization|'
  'cookie|set[_-]+cookie)\\s*(?::|$_assignSep)\\s*(?:$_q\\s*)*)'
  '([A-Za-z0-9._~+/-]*)\$',
  caseSensitive: false,
);
final _urlValueTailRe = RegExp(
  r'://[^/\s:@]+:[A-Za-z0-9._~+/-]*$|://[A-Za-z0-9._~+/-]*$',
);
final _secretSeparatorTailRe = RegExp(
  '(?:^|[^A-Za-z0-9_-])($_secretNames|authorization)$_q?\\s*(?::|$_assignSep)\\s*\$',
  caseSensitive: false,
);

/// A secret/scheme/Authorization separator plus an unknown-scheme
/// head word at the tail (`api_key=Custom `, `Authorization:
/// Custom`, `secret: Custom `): wrapped punctuation after the
/// head (`Custom"!" <secret>`) is a separator substitute, like
/// after a known scheme word.
final _separatorHeadTailRe = RegExp(
  '(?:^|[^A-Za-z0-9_-])(?:$_secretNames|authorization|bearer|basic|'
  'token|apikey|api[_-]+key)$_q?\\s*(?::|$_assignSep)\\s*'
  '$_q?[A-Za-z][A-Za-z_-]{0,31}\\s*\$',
  caseSensitive: false,
);
final _plainHeadRe = RegExp(r'^[A-Za-z][A-Za-z_-]*$');
final _prefixStartRe = RegExp(
  r'^(?:sk-|ctx7sk-|ghp_|github_pat_|gh[ousr]_|xapp-|xox[baprs]-|'
  r'AIza|GOCSPX-|ya29\.|AQ\.|1//0|pplx-|fal_|fc-|bb_live_|gAAAA|'
  r'AKIA|ASIA|sk_live_|sk_test_|rk_live_|SG\.|hf_|r8_|npm_|pypi-|'
  r'do[op]_v1_|tvly-|exa_|gsk_|syt_|xai-|ntn_|gl[a-z]+-|glsa_|'
  r'whsec_|sbp_|xoxe-|eyJ)',
);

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
/// `\u{...}`, `\xXX`, JSON escapes (`\n`, `\t`, `\r`, `\b`, `\f`)
/// and percent codes (`%5f` `_`, `%22` quote, `%00` NUL, `%3d` `=`,
/// `%3a` `:`) — but only in a secret-shape context: a benign
/// percent/quote/JSON escape in prose stays literal, so benign
/// text touching the normaliser is byte-faithful. An encoded space
/// (`%20`, `\u0020`, `\x20`, `\ `) is contextual like NBSP:
/// separator after a scheme, join inside a name/value, never a
/// literal space splitting the name before redaction. Invisible
/// runs are decided as one unit (cluster lookahead is taken after
/// the whole run), so NBSP clusters and Bearer NUL runs stay
/// linear, and an invisible splitting a scheme word, credential
/// value, token prefix or private-key dashes joins in transcript
/// mode instead of leaking the tail.
String normalizeRedactionInput(String input, {required bool aggressive}) {
  final runes = input.runes.toList();
  final out = <int>[];
  var i = 0;
  var currentWord = '';
  var wordBeforeSeparator = '';
  var valuePending = false;
  var inSecretValue = false;
  int? valueQuote;
  var schemeValuePending = false;
  // End of a wrapped segment whose first unit was decoded
  // (`Bearer\"!\" <secret>`): the remaining raw units (`!"`)
  // drop whole in the main loop, even though they no longer
  // start with a wrapper.
  var wrappedRemainderEnd = -1;
  var inSchemeValue = false;

  String tail() {
    final start = out.length > 64 ? out.length - 64 : 0;
    return String.fromCharCodes(out.sublist(start));
  }

  void emit(int r) {
    final curLower = currentWord.toLowerCase().replaceAll(_sepRunRe, '-');
    if ((r == 0x20 ||
            r == 0x09 ||
            r == 0x3A ||
            r == 0x3D ||
            r == 0x21 ||
            r == 0x3E ||
            r == 0x3C ||
            _isQuoteRune(r)) &&
        (_schemeWords.contains(curLower) ||
            ((r == 0x3A || r == 0x3D) &&
                (curLower == 'authorization' ||
                    curLower == 'cookie' ||
                    curLower == 'set-cookie')))) {
      schemeValuePending = true;
      inSchemeValue = false;
    } else if (inSchemeValue) {
      if (r == 0x20 ||
          r == 0x09 ||
          r == 0x0A ||
          r == 0x0D ||
          r == 0x2C ||
          r == 0x3B ||
          r == 0x7D ||
          r == 0x5D ||
          r == 0x29) {
        inSchemeValue = false;
      }
    } else if (schemeValuePending) {
      if (_isWordRune(r) || _isQuoteRune(r)) {
        inSchemeValue = true;
        schemeValuePending = false;
      } else if (r != 0x20 &&
          r != 0x09 &&
          r != 0x3D &&
          r != 0x3A &&
          r != 0x21 &&
          r != 0x3E &&
          r != 0x3C &&
          r != 0xFF01 &&
          r != 0xFF1E &&
          r != 0xFF1C &&
          r != 0xFF1D) {
        // `Bearer==<secret>`: the second `=` is still separator,
        // and `Bearer != <secret>` is still awaiting its value.
        schemeValuePending = false;
      }
    }
    if (inSecretValue) {
      if (valueQuote != null) {
        if (r == valueQuote || (valueQuote! > 0x7F && _isQuoteRune(r))) {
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
      if (r == 0x20 || r == 0x09 || r == 0x3D) {
        // Still waiting for the value (`api_key==<secret>`).
      } else if (_isQuoteRune(r)) {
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
        ((_isSecretAssignmentName(currentWord) &&
                (r == 0x3D || _isStrongColonName(currentWord))) ||
            ((r == 0x3A || r == 0x3D) && curLower == 'authorization'))) {
      valuePending = true;
    }
    if (r == 0x3D || r == 0x3A) {
      if (currentWord.isNotEmpty) {
        wordBeforeSeparator = currentWord;
      } else if (out.isEmpty || out.last != 0x3D) {
        // Also after a space (`api_key =`, `{"api_key" =`): the tail
        // regex spans the space, and a split second `=` (`= =`)
        // re-matches the same name instead of losing it.
        final separatorMatch = _secretSeparatorTailRe.firstMatch(
          tail() + String.fromCharCode(r),
        );
        if (separatorMatch != null) {
          wordBeforeSeparator = separatorMatch[1]!;
          valuePending = true;
        } else {
          wordBeforeSeparator = '';
        }
      }
      // Else a second separator (`{"api_key"==...}`): keep the
      // name the first separator recorded.
    }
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

  bool needsSpaceTail() => _needsSpaceTailRe.hasMatch(tail().trimRight());

  bool quoteContextTail() => _quoteContextTailRe.hasMatch(tail());

  int skipInvisible(int idx) {
    var j = idx;
    while (j < runes.length && _isInvisibleRune(runes[j])) {
      j++;
    }
    return j;
  }

  /// The tail ends in a quoted secret name (`{"api_key"`), so an
  /// escaped slash between the closing quote and the JSON
  /// separator (`{"api_key"\/:"..."}`) is in secret context even
  /// though the quote cleared [currentWord].
  bool quotedSecretNameTail() {
    var end = out.length;
    while (end > 0 && (out[end - 1] == 0x20 || out[end - 1] == 0x09)) {
      end--;
    }
    if (end == 0 || !_isQuoteRune(out[end - 1])) return false;
    end--;
    var start = end;
    while (start > 0 && _isWordRune(out[start - 1]) && end - start <= 64) {
      start--;
    }
    if (start == end) return false;
    final word = String.fromCharCodes(out.sublist(start, end));
    return _isSecretAssignmentName(word) ||
        word.toLowerCase() == 'authorization';
  }

  int skipSpaceInvisible(int idx) {
    var j = idx;
    while (j < runes.length &&
        (runes[j] == 0x20 || runes[j] == 0x09 || _isInvisibleRune(runes[j]))) {
      j++;
    }
    return j;
  }

  /// [skipSpaceInvisible] plus line breaks: a split comparison
  /// operator may span a transcript newline (`api_key !\n= ready`).
  int skipWhitespaceInvisible(int idx) {
    var j = idx;
    while (j < runes.length &&
        (runes[j] == 0x20 ||
            runes[j] == 0x09 ||
            runes[j] == 0x0A ||
            runes[j] == 0x0D ||
            _isInvisibleRune(runes[j]))) {
      j++;
    }
    return j;
  }

  /// End of a benign variable name at [idx] (SCREAMING_SNAKE,
  /// bounded), or null when no name starts there. A lowercase
  /// tail glued to the name is a costume, not a reference, so
  /// callers check the boundary after the name.
  int? benignVarNameEnd(
    int idx, {
    bool allowDot = false,
    bool allowHyphen = false,
  }) {
    if (idx >= runes.length) return null;
    final first = runes[idx];
    if (!((first >= 0x41 && first <= 0x5A) || first == 0x5F)) return null;
    var j = idx + 1;
    while (j < runes.length && j - idx <= 128) {
      final r = runes[j];
      final ok =
          (r >= 0x41 && r <= 0x5A) ||
          (r >= 0x30 && r <= 0x39) ||
          r == 0x5F ||
          (allowDot && r == 0x2E) ||
          (allowHyphen && r == 0x2D);
      if (!ok) break;
      j++;
    }
    if (j - idx > 128) return null;
    return j;
  }

  bool benignVarBoundary(int end) =>
      end >= runes.length ||
      !((runes[end] >= 0x41 && runes[end] <= 0x5A) ||
          (runes[end] >= 0x61 && runes[end] <= 0x7A) ||
          (runes[end] >= 0x30 && runes[end] <= 0x39) ||
          runes[end] == 0x5F);

  /// A benign variable-reference form whose leading punctuation
  /// [code] was just decoded, with the rest at [idx]
  /// (`Bearer \$TOKEN`, `Bearer %24TOKEN`): the punctuation is
  /// part of the form, not trailing punctuation hiding a secret.
  /// Dropping it (`Bearer $TOKEN` -> `Bearer TOKEN`) destroys
  /// the benign marker and the scheme rules redact the name.
  bool benignVarTail(int code, int idx) {
    if (code == 0x24) {
      // $VAR / ${VAR}
      if (idx < runes.length && runes[idx] == 0x7B) {
        final end = benignVarNameEnd(idx + 1);
        return end != null && end < runes.length && runes[end] == 0x7D;
      }
      final end = benignVarNameEnd(idx);
      return end != null && benignVarBoundary(end);
    }
    if (code == 0x3C) {
      // <VAR>
      final end = benignVarNameEnd(idx, allowHyphen: true);
      return end != null && end < runes.length && runes[end] == 0x3E;
    }
    if (code == 0x7B) {
      // {{VAR}}
      if (idx >= runes.length || runes[idx] != 0x7B) return false;
      final end = benignVarNameEnd(idx + 1, allowDot: true);
      return end != null &&
          end + 1 < runes.length &&
          runes[end] == 0x7D &&
          runes[end + 1] == 0x7D;
    }
    if (code == 0x25) {
      // %VAR%
      final end = benignVarNameEnd(idx);
      return end != null && end < runes.length && runes[end] == 0x25;
    }
    return false;
  }

  /// A benign variable-reference form at [idx] (`$TOKEN`,
  /// `${TOKEN}`, `<TOKEN>`, `{{TOKEN}}`, `%TOKEN%`).
  bool benignVarFormAt(int idx) =>
      idx < runes.length && benignVarTail(runes[idx], idx + 1);

  /// [idx] is punctuation inside a benign variable form already
  /// partly emitted (`$TOKEN_1A`, `${TOKEN_1A}`, `{{TOKEN.PATH1}}`,
  /// `<TOKEN-1A>`, `%TOKEN_1A%`): the name fragment before it is
  /// a scheme word (`TOKEN`), so the trailing-punctuation drop
  /// would otherwise turn the internal `_`/`-`/`.` into a
  /// separator and redact the rest of the name. A lowercase
  /// continuation (`$TOKEN_abc123`) is a costume, not a form.
  bool benignVarInProgress(int idx) {
    // Second opening brace (`{{TOKEN}}`): the form starts at the
    // brace already emitted.
    if (idx > 0 &&
        out.isNotEmpty &&
        out.last == runes[idx - 1] &&
        benignVarFormAt(idx - 1)) {
      return true;
    }
    final r = runes[idx];
    if (r != 0x5F && r != 0x2D && r != 0x2E) return false;
    // Name fragment at the end of the output, preceded by the
    // form's opening (`$`, `${`, `{{`, `<`, `%`).
    var start = out.length;
    while (start > 0 && out.length - start <= 128) {
      final c = out[start - 1];
      final ok =
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x5F ||
          c == 0x2E ||
          c == 0x2D;
      if (!ok) break;
      start--;
    }
    if (start == out.length || start == 0) return false;
    final first = out[start];
    if (!((first >= 0x41 && first <= 0x5A) || first == 0x5F)) return false;
    final opening = out[start - 1];
    if (opening != 0x24 &&
        opening != 0x7B &&
        opening != 0x3C &&
        opening != 0x25) {
      return false;
    }
    if (opening == 0x7B &&
        (start < 2 || (out[start - 2] != 0x7B && out[start - 2] != 0x24))) {
      return false;
    }
    // Continuation from [idx]: name characters, then the
    // form's closing punctuation or a clean boundary.
    var j = idx;
    while (j < runes.length && j - idx <= 128) {
      final c = runes[j];
      final ok =
          (c >= 0x41 && c <= 0x5A) ||
          (c >= 0x30 && c <= 0x39) ||
          c == 0x5F ||
          (opening == 0x3C && c == 0x2D) ||
          (opening == 0x7B && c == 0x2E);
      if (!ok) break;
      j++;
    }
    return benignVarBoundary(j);
  }

  /// A comparison operator at [idx]: `!=`, `>=`, `<=` (also split
  /// `! =`, fullwidth `！＝`) or unicode `≠`/`≥`/`≤`. It is a
  /// separator, never trailing punctuation to drop: dropping the
  /// `!`/`>`/`<` turned `api_key != ready` into an assignment and
  /// redacted the benign plain word.
  bool isComparisonOpAt(int idx) {
    if (idx >= runes.length) return false;
    final r = runes[idx];
    if (r == 0x2260 || r == 0x2265 || r == 0x2264) return true;
    if (r != 0x21 &&
        r != 0x3E &&
        r != 0x3C &&
        r != 0xFF01 &&
        r != 0xFF1E &&
        r != 0xFF1C) {
      return false;
    }
    // Split forms may carry multi-space/tab/newline between the
    // operator chars (`!  =`, `!\t=`, `!\n=`) and a second `!`
    // for `!==` (`! ! =`, mixed `！ ! ＝`).
    var j = skipWhitespaceInvisible(idx + 1);
    if ((r == 0x21 || r == 0xFF01) &&
        j < runes.length &&
        (runes[j] == 0x21 || runes[j] == 0xFF01)) {
      j = skipWhitespaceInvisible(j + 1);
    }
    if (j >= runes.length || (runes[j] != 0x3D && runes[j] != 0xFF1D)) {
      return false;
    }
    // Trailing punctuation before a `==` comparison
    // (`api_key! == ready`, `api_key！ == ready`) is not a
    // `!=` operator: the space before the glued `==` gives it
    // away. Split `! = ready` and glued `!== ready` stay
    // comparisons.
    if (j > idx + 1 &&
        j + 1 < runes.length &&
        (runes[j + 1] == 0x3D || runes[j + 1] == 0xFF1D)) {
      return false;
    }
    return true;
  }

  /// A `:`/`=`/comparison separator right after [idx] (skipping
  /// spaces/invisibles).
  bool separatorAfter(int idx) {
    final j = skipSpaceInvisible(idx);
    return j < runes.length &&
        (runes[j] == 0x3A ||
            runes[j] == 0x3D ||
            _isFullwidthSeparatorRune(runes[j]) ||
            isComparisonOpAt(j));
  }

  /// A quote or `:`/`=` right after [idx]: a decoded slash there
  /// joins (`{"token\/":"..."}`, `Bearer\/"..."`) instead of
  /// becoming the separator space a bare scheme value needs.
  bool separatorOrQuoteAfter(int idx) {
    final j = skipSpaceInvisible(idx);
    return j < runes.length &&
        (runes[j] == 0x3A ||
            runes[j] == 0x3D ||
            _isFullwidthSeparatorRune(runes[j]) ||
            _isQuoteRune(runes[j]));
  }

  /// A closing quote then a `:`/`=` separator right after [idx]:
  /// a trailing separator run ends at the quote
  /// (`{"api_key\_-":...}`), unlike a run before a word fragment
  /// inside the key (`{"pass-word":...}`), which is part of the
  /// name and must stay.
  bool jsonQuoteSeparatorAfter(int idx) {
    final j = skipSpaceInvisible(idx);
    return j < runes.length && _isQuoteRune(runes[j]) && separatorAfter(j + 1);
  }

  /// End index of a slash form at [idx] (plain `/`, escaped
  /// `\/`, percent/unicode-encoded slash), or null.
  int? slashEscapeEnd(int idx) {
    if (idx >= runes.length) return null;
    if (runes[idx] == 0x2F) return idx + 1;
    if (runes[idx] != 0x5C && runes[idx] != 0x25) return null;
    (int, int)? hexAt(int start, int digits) {
      var value = 0;
      var j = start;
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

    var intro = runes[idx];
    var pos = idx + 1;
    while (true) {
      if (intro == 0x5C) {
        var j = skipInvisible(pos);
        while (j < runes.length && runes[j] == 0x5C) {
          j = skipInvisible(j + 1);
        }
        if (j >= runes.length) return null;
        final f = runes[j];
        if (f == 0x2F) return j + 1;
        if (f == 0x25) {
          intro = 0x25;
          pos = j + 1;
          continue;
        }
        (int, int)? parsed;
        if (f == 0x75) {
          final brace = skipInvisible(j + 1);
          if (brace < runes.length && runes[brace] == 0x7B) {
            var value = 0;
            var digits = 0;
            var k = brace + 1;
            while (digits < 6) {
              k = skipInvisible(k);
              if (k >= runes.length) break;
              final h = _hexValue(runes[k]);
              if (h == null) break;
              value = value * 16 + h;
              digits++;
              k++;
            }
            k = skipInvisible(k);
            if (digits == 0 || k >= runes.length || runes[k] != 0x7D) {
              return null;
            }
            parsed = (value, k + 1);
          } else {
            parsed = hexAt(j + 1, 4);
          }
        } else if (f == 0x78) {
          parsed = hexAt(j + 1, 2);
        }
        if (parsed == null) return null;
        if (parsed.$1 == 0x2F) return parsed.$2;
        if (parsed.$1 == 0x5C || parsed.$1 == 0x25) {
          intro = parsed.$1;
          pos = parsed.$2;
          continue;
        }
        return null;
      }
      final parsed = hexAt(pos, 2);
      if (parsed == null) return null;
      var code = parsed.$1;
      var end = parsed.$2;
      while (code == 0x25) {
        final next = hexAt(end, 2);
        if (next == null) break;
        code = next.$1;
        end = next.$2;
      }
      if (code == 0x2F) return end;
      if (code == 0x5C) {
        intro = 0x5C;
        pos = end;
        continue;
      }
      return null;
    }
  }

  /// JSON key shape to the right of [idx]: word fragments split by
  /// invisibles, spaces or slash forms, a closing quote, then
  /// `:`/`=`/`==` (`_key":"`, `_key" : "`, ` _key"==`), so a split
  /// secret name inside a quoted key (`{"api\/_key":...}`,
  /// `{"api _key":...}`) decodes like the bare `api\/_key=` form.
  /// Capped scan.
  bool jsonKeySeparatorAfter(int idx) {
    var j = idx;
    while (j < runes.length && j - idx <= 96) {
      final r = runes[j];
      if (_isWordRune(r) || _isInvisibleRune(r) || r == 0x20) {
        j++;
        continue;
      }
      final slashEnd = slashEscapeEnd(j);
      if (slashEnd == null) break;
      j = slashEnd;
    }
    if (j >= runes.length || !_isQuoteRune(runes[j])) return false;
    return separatorAfter(j + 1);
  }

  /// The word fragments to the right of [nextIdx], rejoined across
  /// invisible runs (`api<NBSP>_<NBSP>key=` -> `_key`), capped so a
  /// long token or invisible cluster stays linear work. With
  /// [spaced], real spaces join the fragments too, for the JSON
  /// quoted-key shapes (`{"api _key":...}`, `{"access token":...}`).
  ({String word, String first, int? afterChar}) rightFragments(
    int nextIdx, {
    bool spaced = false,
  }) {
    var j = spaced ? skipSpaceInvisible(nextIdx) : skipInvisible(nextIdx);
    final fragments = <String>[];
    var total = 0;
    while (j < runes.length && _isWordRune(runes[j]) && total <= 80) {
      final start = j;
      while (j < runes.length && _isWordRune(runes[j]) && total <= 80) {
        j++;
        total++;
      }
      fragments.add(String.fromCharCodes(runes.sublist(start, j)));
      final k = spaced ? skipSpaceInvisible(j) : skipInvisible(j);
      if (k == j || k >= runes.length || !_isWordRune(runes[k])) break;
      j = k;
    }
    return (
      word: fragments.join(),
      first: fragments.isEmpty ? '' : fragments.first,
      afterChar: j < runes.length ? runes[j] : null,
    );
  }

  /// How two name fragments join into a secret name: 1 = directly
  /// (`api` + `_key`, `pass` + `word`, `api` + `key`), 2 = with an
  /// underscore (`access` + `token`, `secret` + `key`,
  /// `client` + `secret`), 0 = they do not.
  int joinActionFor(String left, String right) {
    if (left.isEmpty || right.isEmpty) return 0;
    // Underscore joins only for known two-word names
    // (`access token`, `secret key`, `client secret`, `api secret`,
    // `bearer token`): a generic suffix join would merge prose into
    // the next assignment. The underscore form is preferred over
    // the direct join so capitalised pairs (`Secret Key`,
    // `Master Key`) reach a name the rules recognise; `api key`
    // keeps its direct `apikey` join.
    const heads = {
      'access',
      'secret',
      'private',
      'client',
      'token',
      'auth',
      'refresh',
      'signing',
      'encryption',
      'master',
      'session',
      'id',
      'api',
      'bearer',
    };
    const tails = {'token', 'key', 'secret', 'value', 'cookie'};
    final leftLower = left.toLowerCase();
    final rightLower = right.toLowerCase();
    final head = heads.any(
      (h) =>
          leftLower == h ||
          leftLower.endsWith('_$h') ||
          leftLower.endsWith('-$h'),
    );
    if (head &&
        tails.contains(rightLower) &&
        !(leftLower == 'api' && rightLower == 'key') &&
        _isSecretAssignmentName('${left}_$right')) {
      return 2;
    }
    if (_isSecretAssignmentName(left + right)) return 1;
    return 0;
  }

  /// A whole joined word that is a secret name, including the
  /// two-word names whose space/invisible was already dropped
  /// (`accesstoken` from `{"access token":...}`).
  bool isJoinedSecretWord(String word) {
    if (_isSecretAssignmentName(word)) return true;
    const joined = {
      'accesstoken',
      'refreshtoken',
      'idtoken',
      'authtoken',
      'secretkey',
      'privatekey',
      'accesskey',
      'signingkey',
      'encryptionkey',
      'clientsecret',
      'tokenvalue',
      'secretvalue',
      'apisecret',
      'bearertoken',
      'masterkey',
    };
    return joined.contains(word.toLowerCase());
  }

  /// End of the word/space/invisible/slash run at [idx], capped.
  int wordSpaceEnd(int idx) {
    var j = idx;
    while (j < runes.length && j - idx <= 96) {
      final r = runes[j];
      if (_isWordRune(r) || _isInvisibleRune(r) || r == 0x20) {
        j++;
        continue;
      }
      final slashEnd = slashEscapeEnd(j);
      if (slashEnd == null) break;
      j = slashEnd;
    }
    return j;
  }

  /// A credential shape after the fragments at [idx]: a quoted-key
  /// separator (`_key":"`, `_key"==`) or a bare assignment/colon
  /// separator after the fragment run (`_key=`, `word:`, `token ==`).
  bool shapeAfterFragments(int idx) =>
      jsonKeySeparatorAfter(idx) || separatorAfter(wordSpaceEnd(idx));

  /// A comparison operator at [idx] against a benign plain word
  /// (`!= ready`, `!\n= ready`, `== ***`): the operator and the
  /// plain word stay byte-identical, including after a quoted
  /// two-word key (`{"access token" != ready}`), whose closing
  /// quote is not trailing punctuation.
  bool comparisonBenignOperatorAt(int idx) {
    var j = idx;
    if (j < runes.length &&
        (runes[j] == 0x2260 || runes[j] == 0x2265 || runes[j] == 0x2264)) {
      j = skipWhitespaceInvisible(j + 1);
    } else if (isComparisonOpAt(j)) {
      // Consume the operator chars (`!`, optional second `!`,
      // then the `=`/`＝` run) across any split whitespace
      // (`!  =`, `!\t=`, `!\n=`, `! ! =`, `！ =`).
      j = skipWhitespaceInvisible(j + 1);
      if (j < runes.length && (runes[j] == 0x21 || runes[j] == 0xFF01)) {
        j = skipWhitespaceInvisible(j + 1);
      }
      while (j < runes.length && (runes[j] == 0x3D || runes[j] == 0xFF1D)) {
        j = skipWhitespaceInvisible(j + 1);
      }
    } else {
      if (j >= runes.length || (runes[j] != 0x3D && runes[j] != 0xFF1D)) {
        return false;
      }
      j = skipWhitespaceInvisible(j + 1);
      if (j >= runes.length || (runes[j] != 0x3D && runes[j] != 0xFF1D)) {
        return false;
      }
      while (j < runes.length && (runes[j] == 0x3D || runes[j] == 0xFF1D)) {
        j = skipWhitespaceInvisible(j + 1);
      }
    }
    if (j >= runes.length) return false;
    final rest = String.fromCharCodes(
      runes.sublist(j, j + 24 > runes.length ? runes.length : j + 24),
    );
    if (rest.startsWith('***') || rest.startsWith('[redacted]')) {
      return true;
    }
    var k = j;
    while (k < runes.length && _isWordRune(runes[k]) && k - j <= 24) {
      k++;
    }
    if (k == j) return false;
    final word = String.fromCharCodes(runes.sublist(j, k));
    return _isPlainWordValue(word);
  }

  /// A comparison against a benign plain word after the fragments at
  /// [idx] (`access token == ready`, `{"api key" == null`,
  /// `api key == ***`): the two-word name must not join, so the
  /// benign text stays byte-identical even in aggressive mode. A
  /// token-shaped or quoted value is a credential comparison and
  /// still joins/redacts.
  bool comparisonBenignAfter(int idx) {
    var j = wordSpaceEnd(idx);
    j = skipWhitespaceInvisible(j);
    while (j < runes.length && _isQuoteRune(runes[j])) {
      j = skipWhitespaceInvisible(j + 1);
    }
    return comparisonBenignOperatorAt(j);
  }

  /// The output tail is inside a quoted key: a quote/bracket, then
  /// only word fragments and spaces (`{"api`, `{"access`,
  /// `{<U+27E8>api`). A space there splits the key name; a space in
  /// prose before a whole secret name (`hello api_key=`) does not.
  bool insideQuotedKeyTail() {
    var end = out.length;
    while (end > 0 &&
        (_isWordRune(out[end - 1]) ||
            out[end - 1] == 0x20 ||
            out[end - 1] == 0x09)) {
      end--;
    }
    return end > 0 && _isQuoteRune(out[end - 1]);
  }

  /// An invisible/space/slash between [currentWord] and the next
  /// fragment joins with an underscore (`{"access<ZWSP>token":...}`,
  /// `access token=...`, `{"access\\/token":...}`), so the plain
  /// `access_token` shape reaches the rules. Prose adjacency
  /// (`access<ZWSP>token is ready`) has no separator shape after
  /// the fragment and stays.
  bool underscoreJoinAdjacency(int nextIdx) {
    if (inSecretValue || valuePending || currentWord.isEmpty) return false;
    final j = skipSpaceInvisible(nextIdx);
    final start = slashEscapeEnd(j) ?? j;
    final right = rightFragments(start, spaced: true);
    if (right.word.isEmpty) return false;
    if (right.first != right.word && !insideQuotedKeyTail()) return false;
    if (joinActionFor(currentWord, right.word) != 2) return false;
    if (comparisonBenignAfter(start)) return false;
    return shapeAfterFragments(start);
  }

  /// Decide a real space run at [idx] inside/around a JSON quoted
  /// key: 1 = drop it (`{"api _key":...}`, `{" api_key":...}`,
  /// `{"api_key ":...}`), 2 = it becomes the underscore of a
  /// two-word name (`{"access token":...}`), 0 = keep it (benign
  /// note keys, prose, values). Invisible+space mixes in every key
  /// position reach here or [secretJoinAdjacency] with the same
  /// lookahead, so `{"api<ZWSP> _key":...}` and
  /// `{"api <ZWSP>_key":...}` both normalise to `{"api_key":...}`.
  int jsonKeySpaceAction(int idx) {
    if (inSecretValue || valuePending || inSchemeValue || schemeValuePending) {
      return 0;
    }
    if (out.isEmpty) return 0;
    final j = skipSpaceInvisible(idx);
    if (j >= runes.length) return 0;
    final prev = out.last;
    if (_isQuoteRune(prev)) {
      // After the opening quote/bracket: `{" api_key":...}`,
      // `{" access token":...}`, `{" \\/api_key":...}`.
      final start = slashEscapeEnd(j) ?? j;
      final right = rightFragments(start, spaced: true);
      if (right.word.isNotEmpty &&
          shapeAfterFragments(start) &&
          (isJoinedSecretWord(right.word) ||
              _isSecretAssignmentName(right.first))) {
        return 1;
      }
      return 0;
    }
    if (currentWord.isEmpty) return 0;
    if (_schemeWords.contains(currentWord.toLowerCase()) &&
        !insideQuotedKeyTail()) {
      // A known two-word name headed by a scheme word (`token
      // value=`, `bearer token=`) still joins; bare scheme prose
      // (`Bearer <secret>`, `token budget=`) does not.
      final schemeRight = rightFragments(j, spaced: true);
      if (schemeRight.word.isNotEmpty &&
          joinActionFor(currentWord, schemeRight.word) == 2 &&
          shapeAfterFragments(j) &&
          !comparisonBenignAfter(j)) {
        return 2;
      }
      return 0;
    }
    if (_isQuoteRune(runes[j]) &&
        separatorAfter(j + 1) &&
        _isSecretAssignmentName(currentWord)) {
      // Before the closing quote: `{"api_key ":...}`.
      return 1;
    }
    final slashEnd = slashEscapeEnd(j);
    if (slashEnd != null) {
      // Before a slash form: `{"api \\/_key":...}`,
      // `{"token \\/":...}`. Benign `path /to` keeps its space.
      final right = rightFragments(slashEnd, spaced: true);
      if (right.word.isEmpty) {
        return (_isSecretAssignmentName(currentWord) ||
                    _schemeWords.contains(currentWord.toLowerCase())) &&
                (separatorAfter(slashEnd) || jsonKeySeparatorAfter(slashEnd))
            ? 1
            : 0;
      }
      if (!shapeAfterFragments(slashEnd)) return 0;
      if (right.first != right.word && !insideQuotedKeyTail()) return 0;
      final action = joinActionFor(currentWord, right.word);
      if (action == 1 &&
          _isSecretAssignmentName(right.word) &&
          right.word.toLowerCase() != 'key' &&
          !insideQuotedKeyTail()) {
        // `path /to api_key=...`: benign slash prose before a
        // whole secret name, not a split key.
        return 0;
      }
      if (comparisonBenignAfter(slashEnd)) return 0;
      return action;
    }
    final right = rightFragments(j, spaced: true);
    if (right.word.isEmpty || !shapeAfterFragments(j)) return 0;
    if (right.first != right.word && !insideQuotedKeyTail()) return 0;
    final action = joinActionFor(currentWord, right.word);
    if (action == 0) return 0;
    if (comparisonBenignAfter(j)) return 0;
    if (action == 1 &&
        _isSecretAssignmentName(right.word) &&
        right.word.toLowerCase() != 'key' &&
        !right.word.startsWith('_') &&
        !right.word.startsWith('-') &&
        !insideQuotedKeyTail()) {
      // `hello api_key=...`: the space is a real separator before
      // a whole secret name; the assignment rule owns the value.
      return 0;
    }
    return action;
  }

  /// Transcript mode only: is this invisible splitting a secret
  /// shape (name before `=`/`:`), rather than benign prose?
  bool secretShapeAdjacency(int nextIdx) {
    if (out.isEmpty) return false;
    final prev = out.last;
    final j = skipSpaceInvisible(nextIdx);
    if (j >= runes.length) return false;
    final next = runes[j];
    if ((prev == 0x3D || prev == 0x3A) &&
        _isSecretAssignmentName(wordBeforeSeparator)) {
      return true;
    }
    if (!_isWordRune(prev)) return false;
    if (next == 0x3D || next == 0x3A || isComparisonOpAt(j)) {
      return _isSecretAssignmentName(currentWord);
    }
    if (!_isWordRune(next)) return false;
    var k = j;
    while (k < runes.length && _isWordRune(runes[k]) && k - j <= 80) {
      k++;
    }
    if (!separatorAfter(k)) return false;
    final nextToken = String.fromCharCodes(runes.sublist(j, k));
    // If the next token alone is a secret name, the invisible is a
    // real separator before it (`line\napi_key=...`,
    // `hello<NBSP>api_key=...`): joining would break the name.
    // Only join when the two fragments together form the name
    // (`api<NBSP>_key=`, `pass<NBSP>word=`).
    if (!nextToken.startsWith('_') &&
        !nextToken.startsWith('-') &&
        _isSecretAssignmentName(nextToken) &&
        joinActionFor(currentWord, nextToken) != 2) {
      return false;
    }
    if (joinActionFor(currentWord, nextToken) != 0) return true;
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

  /// A plain slash splitting a JSON secret key
  /// (`{"api/_key":...}`, `{"token/":...}`, `{"api_key"/:...}`)
  /// joins like the escaped form. Benign `path/to` and
  /// `{"note"/:"path"}` keep their slash.
  bool slashJoinContext(int idx) {
    if (quotedSecretNameTail() && separatorAfter(idx + 1)) return true;
    if (currentWord.isEmpty) return false;
    final right = rightFragments(idx + 1, spaced: true);
    if (joinActionFor(currentWord, right.word) == 1 &&
        (right.first == right.word || insideQuotedKeyTail()) &&
        shapeAfterFragments(idx + 1) &&
        !((_schemeWords.contains(currentWord.toLowerCase()) ||
                currentWord.toLowerCase() == 'authorization') &&
            !insideQuotedKeyTail()) &&
        !(_isSecretAssignmentName(right.word) &&
            right.word.toLowerCase() != 'key' &&
            !insideQuotedKeyTail())) {
      return true;
    }
    return (_isSecretAssignmentName(currentWord) ||
            _schemeWords.contains(currentWord.toLowerCase())) &&
        right.word.isEmpty &&
        (separatorAfter(idx + 1) || jsonKeySeparatorAfter(idx + 1));
  }

  /// Transcript join adjacency beyond a split name: an invisible
  /// splitting a scheme word (`Bea<NBSP>rer <secret>`), a credential
  /// value (`Bearer abc123<NBSP>tail456`), a known token prefix
  /// (`sk<NBSP>-...`, `ghp<NBSP>_...`) or private-key dashes
  /// (`--<NBSP>---BEGIN ...`, `...KEY--<NBSP>---`) joins, so the
  /// plain shape reaches the rules. Benign prose adjacency (NBSP
  /// between ordinary words) does not.
  bool secretJoinAdjacency(int nextIdx, {bool newlineRun = false}) {
    if (out.isEmpty) return false;
    final prev = out.last;
    final right = rightFragments(nextIdx);
    final spacedRight = rightFragments(nextIdx, spaced: true);
    final j = skipInvisible(nextIdx);
    final nextChar = j < runes.length ? runes[j] : null;
    final jSpace = skipSpaceInvisible(nextIdx);
    final nextCharSpace = jSpace < runes.length ? runes[jSpace] : null;
    // Invisible inside a JSON quoted key, alone or mixed with real
    // spaces in every position: before the slash form
    // (`{"api<ZWSP>\/_key":...}`, `{"api_key"<ZWSP> \/:...}`),
    // before the closing quote (`{"api_key<ZWSP> ":...}`), after
    // the opening quote or brace (`{"<ZWSP> api_key":...}`,
    // `{<ZWSP> "api_key":...}`), inside the name
    // (`{"api<ZWSP> _key":...}`), or between closing quote and
    // separator (`{"api_key"<ZWSP> :...}`). Benign note keys and
    // prose keep their invisible.
    if (quotedSecretNameTail() &&
        (nextCharSpace == 0x3A ||
            nextCharSpace == 0x3D ||
            slashEscapeEnd(jSpace) != null)) {
      return true;
    }
    final slashEnd = slashEscapeEnd(jSpace);
    if (slashEnd != null && currentWord.isNotEmpty) {
      final slashRight = rightFragments(slashEnd, spaced: true);
      if (joinActionFor(currentWord, slashRight.word) != 0 &&
          shapeAfterFragments(slashEnd)) {
        return true;
      }
      if ((_isSecretAssignmentName(currentWord) ||
              _schemeWords.contains(currentWord.toLowerCase())) &&
          slashRight.word.isEmpty &&
          (separatorAfter(slashEnd) || jsonKeySeparatorAfter(slashEnd))) {
        return true;
      }
    }
    if (nextCharSpace != null &&
        _isQuoteRune(nextCharSpace) &&
        separatorAfter(jSpace + 1) &&
        (_isSecretAssignmentName(currentWord) ||
            currentWord.toLowerCase() == 'authorization')) {
      return true;
    }
    if (prev == 0x7B || prev == 0x2C || _isQuoteRune(prev)) {
      final keyStart = (nextCharSpace != null && _isQuoteRune(nextCharSpace))
          ? jSpace + 1
          : jSpace;
      final keyRight = rightFragments(keyStart, spaced: true);
      if ((isJoinedSecretWord(keyRight.word) ||
              _isSecretAssignmentName(keyRight.first)) &&
          shapeAfterFragments(keyStart)) {
        return true;
      }
    }
    // Private-key dashes split by an invisible.
    if (prev == 0x2D || nextChar == 0x2D) {
      final look = String.fromCharCodes(
        runes.sublist(j, j + 40 > runes.length ? runes.length : j + 40),
      ).toUpperCase();
      final tailUpper = tail().toUpperCase();
      if (look.contains('BEGIN') ||
          look.contains('END') ||
          tailUpper.contains('BEGIN') ||
          tailUpper.contains('PRIVATE') ||
          tailUpper.contains('PGP')) {
        return true;
      }
    }
    final combined = currentWord + right.word;
    final combinedLower = combined.toLowerCase();
    final after = right.afterChar;
    final afterIsSeparator =
        after == null ||
        after == 0x20 ||
        after == 0x09 ||
        after == 0x0A ||
        after == 0x0D ||
        after == 0x3A ||
        after == 0x3D ||
        after == 0x2D ||
        _isQuoteRune(after);
    if (currentWord.isNotEmpty && spacedRight.word.isNotEmpty) {
      // Split secret name across invisibles and/or real spaces
      // (`{"api<ZWSP> _key":...}`, `{"pass<ZWSP> word":...}`).
      // When the right fragment alone is already a secret name and
      // the join is direct, the invisible is a real separator
      // before it (`ordinary line\napi_key=...`), not a joiner;
      // an underscore join (`access<ZWSP>token=`) and a split
      // inside a quoted key (`{"my<ZWSP>api_key":...}`) do join.
      final joinAction = joinActionFor(currentWord, spacedRight.word);
      if (joinAction != 0 &&
          (spacedRight.first == spacedRight.word || insideQuotedKeyTail()) &&
          !((_schemeWords.contains(currentWord.toLowerCase()) ||
                  currentWord.toLowerCase() == 'authorization') &&
              joinAction != 2 &&
              !insideQuotedKeyTail()) &&
          shapeAfterFragments(nextIdx) &&
          !comparisonBenignAfter(nextIdx) &&
          (joinAction == 2 ||
              spacedRight.word.startsWith('_') ||
              spacedRight.word.startsWith('-') ||
              spacedRight.word.toLowerCase() == 'key' ||
              !_isSecretAssignmentName(spacedRight.word) ||
              insideQuotedKeyTail())) {
        return true;
      }
    }
    if (currentWord.isNotEmpty && right.word.isNotEmpty) {
      // Split scheme / private-key word.
      if ((_schemeWords.contains(combinedLower) ||
              combinedLower == 'authorization' ||
              combinedLower == 'begin' ||
              combinedLower == 'end' ||
              combinedLower == 'private' ||
              combinedLower == 'pgp' ||
              combinedLower == 'block' ||
              combinedLower == 'digest' ||
              combinedLower == 'cookie') &&
          afterIsSeparator) {
        return true;
      }
      // Split known token prefix, or a prefix value split where
      // the tail fragment is token-shaped.
      final prefix = _prefixStartRe.firstMatch(combined);
      if (prefix != null &&
          (prefix.end > currentWord.length ||
              currentWord.endsWith('-') ||
              currentWord.endsWith('_') ||
              currentWord.endsWith('.') ||
              _tokenLike(right.first))) {
        return true;
      }
    }
    // Split credential value after a scheme / Authorization /
    // sensitive header / cookie. A real line break only joins when
    // the next line's first token is itself token-shaped, so prose
    // on the next line is not swallowed.
    if (right.first.isNotEmpty) {
      final valueLike = newlineRun
          ? _tokenLike(right.first)
          : _tokenLike(currentWord) || _tokenLike(right.first);
      if (valueLike && inSchemeValue) return true;
      if (valueLike && _schemeValueTailRe.hasMatch(tail())) return true;
      // Split URL password / token userinfo: `://user:pass<NBSP>word@`.
      if (right.afterChar == 0x40 &&
          _urlValueTailRe.hasMatch(tail()) &&
          (_tokenLike(currentWord) ||
              _tokenLike(right.first) ||
              combined.length >= 16)) {
        return true;
      }
    }
    return secretShapeAdjacency(nextIdx);
  }

  /// A complete assignment/header label right after an invisible
  /// run (`Custom<LF>api_key=...`, `Bearer<NBSP>note: ...`): the
  /// invisible is a real separator before that label, not a joiner
  /// splitting a secret shape, so joining would merge the previous
  /// word into the label and swallow it. A split name
  /// (`api<LF>_key=...`, `access<NBSP>token=...`), a split scheme
  /// word (`Bea<NBSP>rer:`) and a split token-shaped value
  /// (`abc123<NBSP>def=ghi`) still join.
  bool completeLabelAfter(int idx) {
    if (currentWord.isNotEmpty && insideQuotedKeyTail()) return false;
    if (currentWord.isEmpty) {
      // After a complete value (`os.environ["X"]<LF>api_key=...`,
      // `api_key=***<LF>api_key=...`) the label still starts a
      // new assignment; after an opening quote
      // (`{"<ZWSP>api_key":...}`) it is the quoted key itself.
      if (out.isEmpty) return false;
      final last = out.last;
      final closedValue =
          last == 0x5D ||
          last == 0x29 ||
          last == 0x7D ||
          last == 0x2A ||
          last == 0x3D ||
          last == 0x3A ||
          (_isQuoteRune(last) &&
              out.length > 1 &&
              (_isWordRune(out[out.length - 2]) ||
                  out[out.length - 2] == 0x2A));
      if (!closedValue) return false;
    }
    var j = skipSpaceInvisible(idx);
    if (j < runes.length &&
        (runes[j] == 0x7B || runes[j] == 0x28 || runes[j] == 0x5B)) {
      j = skipSpaceInvisible(j + 1);
    }
    var quoted = false;
    while (j < runes.length && _isQuoteRune(runes[j])) {
      quoted = true;
      j++;
    }
    if (quoted) j = skipSpaceInvisible(j);
    final start = j;
    while (j < runes.length && _isWordRune(runes[j]) && j - start <= 64) {
      j++;
    }
    if (j == start) return false;
    // A fragment (`_key`, `-token`) is a split name, not a label.
    final first = runes[start];
    if (!((first >= 0x41 && first <= 0x5A) ||
        (first >= 0x61 && first <= 0x7A))) {
      return false;
    }
    final word = String.fromCharCodes(runes.sublist(start, j));
    var k = skipSpaceInvisible(j);
    if (quoted && k < runes.length && _isQuoteRune(runes[k])) {
      k = skipSpaceInvisible(k + 1);
    }
    if (k >= runes.length ||
        (runes[k] != 0x3A && runes[k] != 0x3D && !isComparisonOpAt(k))) {
      return false;
    }
    if (runes[k] == 0x3A &&
        !quoted &&
        word.runes.any((r) => r >= 0x30 && r <= 0x39)) {
      // Token-shaped colon tail (`abc123:def456`), not a label.
      return false;
    }
    if (runes[k] == 0x3D && k + 1 < runes.length && runes[k + 1] == 0x3D) {
      // Base64 padding (`abc123==`) is a value, not a label; a
      // comparison label (`api_key == ready`) has a value after.
      final v = skipSpaceInvisible(k + 2);
      if (v >= runes.length ||
          (!_isWordRune(runes[v]) && !_isQuoteRune(runes[v]))) {
        return false;
      }
    }
    // A right word that is already a whole secret name is a
    // complete label even when the joined form also ends in a
    // secret suffix (`Custom` + `api_key`); a fragment that only
    // joins into a name (`secret` + `key`) still joins.
    if (joinActionFor(currentWord, word) != 0 &&
        !_isSecretAssignmentName(word)) {
      return false;
    }
    final combined = (currentWord + word).toLowerCase();
    if (_schemeWords.contains(combined) ||
        combined == 'authorization' ||
        combined == 'begin' ||
        combined == 'end' ||
        combined == 'private' ||
        combined == 'pgp' ||
        combined == 'block' ||
        combined == 'digest' ||
        combined == 'cookie') {
      return false;
    }
    return _isSecretAssignmentName(word) || !_tokenLike(currentWord);
  }

  /// Decide one invisible run as a unit: a cluster of NBSP or a
  /// Bearer NUL run is one decision with the lookahead taken after
  /// the whole run, never a rescan per rune (quadratic on clusters).
  void emitInvisibleRun(
    List<int> segment,
    int nextIdx, {
    bool decodedSpace = false,
    bool forceContextual = false,
  }) {
    final hasNewline = segment.any((r) => r == 0x0A || r == 0x0D);
    if (completeLabelAfter(nextIdx)) {
      // Separator before a complete label: keep the original
      // separator runes (line break, tab, NBSP), never join into
      // the label; a control-only run becomes one space.
      var emitted = false;
      for (final r in segment) {
        if (_preserveEligible(r)) {
          emit(r);
          emitted = true;
        }
      }
      if (!emitted) emit(0x20);
      return;
    }
    // Transcript line breaks are real separators unless they split
    // a secret shape; patterns already allow \s around separators.
    if (!aggressive && hasNewline) {
      if (underscoreJoinAdjacency(nextIdx)) {
        emit(0x5F);
        return;
      }
      if (secretJoinAdjacency(nextIdx, newlineRun: true)) return;
      for (final r in segment) {
        if (_preserveEligible(r)) emit(r);
      }
      return;
    }
    // Inside a secret value / after its separator: join, so scheme
    // and tail stay one redactable value.
    if (inSecretValue || valuePending) return;
    // An invisible splitting a comparison/assignment `==` after a
    // scheme or secret name (`Bearer=<ZWSP>= <secret>`,
    // `api_key =<ZWSP>= "<secret>"`) joins the two equals.
    var prevNonSpace = out.length - 1;
    while (prevNonSpace >= 0 &&
        (out[prevNonSpace] == 0x20 || out[prevNonSpace] == 0x09)) {
      prevNonSpace--;
    }
    if (prevNonSpace >= 0 && out[prevNonSpace] == 0x3D) {
      final j = skipSpaceInvisible(nextIdx);
      if (j < runes.length &&
          runes[j] == 0x3D &&
          (schemeValuePending ||
              _schemeWords.contains(wordBeforeSeparator.toLowerCase()) ||
              _isSecretAssignmentName(wordBeforeSeparator) ||
              wordBeforeSeparator.toLowerCase() == 'authorization')) {
        return;
      }
    }
    // After a credential-context quote: drop, never space.
    if (quoteContextTail()) return;
    // Join before spacing: a scheme word inside a JSON key
    // (`{"token<ZWSP>\/":...}`) must join, not become
    // `token \/`; a bare scheme (`Bearer<ZWSP><secret>`) does
    // not join and still gets its separator space below.
    if (underscoreJoinAdjacency(nextIdx)) {
      emit(0x5F);
      return;
    }
    if (secretJoinAdjacency(nextIdx)) return;
    if (needsSpaceTail()) {
      emit(0x20);
      return;
    }
    if (aggressive) return;
    if (decodedSpace) {
      emit(0x20);
      return;
    }
    if (forceContextual) return;
    for (final r in segment) {
      if (_preserveEligible(r)) emit(r);
    }
  }

  void emitInvisible(
    int original,
    int nextIdx, {
    bool decodedSpace = false,
    bool forceContextual = false,
  }) {
    emitInvisibleRun(
      [original],
      nextIdx,
      decodedSpace: decodedSpace,
      forceContextual: forceContextual,
    );
  }

  // Assigned after resolveChain below; emitDecoded (declared
  // before it) captures the variable.
  late final int Function(int, {bool allowQuotes}) separatorRunEnd;

  /// The last word emitted, ignoring trailing spaces: after a
  /// space/invisible before trailing punctuation
  /// (`Bearer ... <secret>`, `Bearer%20! <secret>`) the space
  /// cleared [currentWord], but the scheme/secret context is
  /// still the word before it.
  String tailWord() {
    if (currentWord.isNotEmpty) return currentWord;
    var end = out.length;
    while (end > 0 && (out[end - 1] == 0x20 || out[end - 1] == 0x09)) {
      end--;
    }
    var start = end;
    while (start > 0 && _isWordRune(out[start - 1]) && end - start <= 64) {
      start--;
    }
    return String.fromCharCodes(out.sublist(start, end));
  }

  /// The tail word is a scheme name whose space-separated value
  /// already redacts (`Bearer <secret>`, `api_key <secret>`), so
  /// trailing punctuation before that space is the same shape
  /// (`Bearer... <secret>`, `Bearer! <secret>`, `api_key& "<secret>"`).
  /// Names whose space form is prose (`password correct horse`)
  /// are excluded; they take the strong-value path below.
  bool schemeNameTail() {
    final cur = tailWord().toLowerCase().replaceAll(_sepRunRe, '-');
    return _schemeWords.contains(cur) || cur == 'x-api-key' || cur == 'api-key';
  }

  /// [currentWord] is a quoted key name (`{"api_key"`): a quote
  /// right after it is its closing delimiter, never trailing
  /// punctuation to drop. An extra quote after that
  /// (`{"api_key"" :...}`) has an empty [currentWord] and drops.
  bool namePrecededByQuote() {
    if (currentWord.isEmpty || currentWord.length >= 64) return false;
    final start = out.length - currentWord.length;
    return start > 0 && _isQuoteRune(out[start - 1]);
  }

  /// A token-shaped or quoted value after a trailing punctuation
  /// run at [idx] (`password!<secret>`, `password! "<secret>"`,
  /// `Authorization![<secret>]`): the punctuation is a separator
  /// substitute for a strong secret name. A plain prose word
  /// (`password! correct`, `Authorization! certificate`) and a
  /// following label (`password! note: hello`) are not values.
  bool strongValuePunctDrop(int idx) {
    final word = tailWord();
    if (!_isStrongColonName(word) && word.toLowerCase() != 'authorization') {
      return false;
    }
    var j = skipSpaceInvisible(idx);
    var quoted = false;
    while (j < runes.length && _isQuoteRune(runes[j])) {
      quoted = true;
      j = skipSpaceInvisible(j + 1);
    }
    final start = j;
    while (j < runes.length &&
        (_isWordRune(runes[j]) ||
            runes[j] == 0x2E ||
            runes[j] == 0x7E ||
            runes[j] == 0x2B ||
            runes[j] == 0x2F)) {
      j++;
    }
    if (j == start) return false;
    final value = String.fromCharCodes(runes.sublist(start, j));
    if (!quoted && !_tokenLike(value)) return false;
    // A plain label after the punctuation is the next assignment,
    // not this name's value.
    final k = skipSpaceInvisible(j);
    if (k < runes.length &&
        (runes[k] == 0x3A || runes[k] == 0x3D || isComparisonOpAt(k)) &&
        value.runes.every(
          (r) =>
              (r >= 0x41 && r <= 0x5A) ||
              (r >= 0x61 && r <= 0x7A) ||
              r == 0x5F ||
              r == 0x2D,
        )) {
      return false;
    }
    return true;
  }

  // Assigned after resolveChain below; emitDecoded and
  // trailingSeparatorAction capture the variables.
  late final int? Function(int, {int? firstCode}) wrappedPunctRunEnd;
  late final int Function(int, {int? firstCode}) wrappedPunctAction;

  /// A trailing punctuation run at [idx] (or just decoded, ending
  /// at [idx]) after a scheme name, followed by a value word or
  /// quote, spaced or glued (`Bearer... <secret>`,
  /// `Bearer!<secret>`, `Bearer(<secret>)`): drop the run and
  /// keep one separator space. A plain word after it
  /// (`Bearer! certificate`) stays prose through the fidelity
  /// return.
  bool schemeTrailingPunctDrop(int idx) {
    if (!schemeNameTail()) return false;
    final runEnd = separatorRunEnd(idx);
    final j = skipSpaceInvisible(runEnd);
    if (j >= runes.length) return false;
    if (_isWordRune(runes[j]) && j == runEnd && runEnd > idx) {
      // A glued `_`/`-` run before a word fragment is a name
      // continuation (`bearer___token=...`, `api_key--denied`),
      // not trailing punctuation. Spaced (`Bearer- <secret>`)
      // and other glued punctuation (`Bearer!<secret>`) drop.
      final units = runes
          .sublist(idx, runEnd)
          .where((r) => r != 0x5C && r != 0x25 && !_isInvisibleRune(r));
      if (units.isNotEmpty && units.every((r) => r == 0x5F || r == 0x2D)) {
        return false;
      }
    }
    return _isQuoteRune(runes[j]) || _isWordRune(runes[j]);
  }

  void emitDecoded(int code, int nextIdx, {bool fromPercent = false}) {
    if (code == 0x2F) {
      // Decoded slash (JSON \/, %2f, \u002f) only reaches here in a
      // secret-shape context: separator after a scheme word
      // (`Bearer\/<secret>`), joiner inside or before a secret name
      // (`api\/_key=`, `api_key\/=`, `{"api\/_key":...}`,
      // `{"token\/":...}`, `{"api_key"\/:...}`). Before a quote or
      // `:`/`=` it joins instead of spacing, so the quoted JSON
      // key stays one name. Benign `path\/to` never decodes
      // (decodeContext), so it stays literal.
      if ((_isSecretAssignmentName(currentWord) ||
              currentWord.toLowerCase() == 'authorization' ||
              quotedSecretNameTail()) &&
          (separatorAfter(separatorRunEnd(nextIdx)) ||
              jsonQuoteSeparatorAfter(separatorRunEnd(nextIdx)))) {
        // Trailing mixed separator run (`api_key\/\_=`,
        // `{"api_key"\/-:...}`): drop the slash like the rest of
        // the run, never a separator space.
        return;
      }
      if (underscoreJoinAdjacency(nextIdx)) {
        emit(0x5F);
      } else if (needsSpaceTail() && !separatorOrQuoteAfter(nextIdx)) {
        emit(0x20);
      } else if (strongValuePunctDrop(nextIdx)) {
        emit(0x3D);
      }
      return;
    }
    if (code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D) {
      emitInvisible(0xA0, nextIdx, decodedSpace: true);
      return;
    }
    if (_isInvisibleRune(code)) {
      emitInvisible(code, nextIdx, forceContextual: true);
      return;
    }
    if (_isQuoteRune(code) && inSecretValue && valueQuote != null) {
      // Escaped quote inside a quoted secret value
      // (`{"api_key":"Custom\"secret\""}`) separates head and
      // tail like a space, so the quoted value redacts whole
      // instead of closing at the head and leaking the tail. A
      // benign/short remainder (`os.environ[\"X\"]`, `***\"***`)
      // keeps the decoded quote.
      // Wrapped punctuation inside the quoted value
      // (`{"api_key":"Custom\"!\" <secret>"}`) separates head and
      // tail the same way; without this the decoded quote closed
      // the value at the head and leaked the tail.
      final quotedWrappedEnd = wrappedPunctRunEnd(nextIdx, firstCode: code);
      if (quotedWrappedEnd != null) {
        wrappedRemainderEnd = quotedWrappedEnd;
        emit(0x20);
        return;
      }
      final right = rightFragments(nextIdx);
      if (right.word.length >= 4 && !_isBenignHead(right.word)) {
        emit(0x20);
        return;
      }
    }
    if (_isFullwidthSeparatorRune(code)) {
      // Encoded fullwidth separator in secret context
      // (`api_key\uFF1D<secret>`): the ASCII separator itself.
      emit(code == 0xFF1D ? 0x3D : 0x3A);
      return;
    }
    if ((code == 0x3A || code == 0x3D) &&
        ((_isSecretAssignmentName(currentWord) &&
                namePrecededByQuote() &&
                jsonQuoteSeparatorAfter(nextIdx)) ||
            (quotedSecretNameTail() &&
                nextIdx < runes.length &&
                ((code == 0x3D && runes[nextIdx] == 0x3A) ||
                    (code == 0x3A && runes[nextIdx] == 0x3D))))) {
      // Encoded separator char trailing inside/after a quoted
      // secret key (`{"api_key\u003a":"..."}`, `{"api_key"\u003d:"..."}`):
      // drop it, the real separator follows.
      return;
    }
    if ((code == 0x24 || code == 0x3C || code == 0x7B || code == 0x25) &&
        benignVarTail(code, nextIdx)) {
      // Decoded leading punctuation of a benign variable form
      // (`Bearer \$TOKEN`, `Bearer %24TOKEN`): keep it, so the
      // benign marker survives normalisation.
      emit(code);
      return;
    }
    if (code == 0x5F ||
        code == 0x2D ||
        code == 0x25 ||
        code == 0x5C ||
        _isTrailingPunctRune(code)) {
      // Trailing escaped separator/punctuation run after a whole
      // secret name (`api_key\_\_=`, `{"api_key\_":...}`,
      // `api_key\.=`, `api_key\!=`, `{"api_key"\_:"..."}` --
      // escape after the closing quote, where the quote cleared
      // [currentWord], so the quoted tail is scanned too; also
      // after a space before the escape, `api_key \%21=...`,
      // where [tailWord] carries the context): drop it, so the
      // plain assignment shape reaches the rules instead of
      // splitting name from separator. A separator before a word
      // fragment (`api_key\_key=`) is kept. After a scheme name
      // the run before the value drops too (`Bearer\. <secret>`,
      // `Bearer\!<secret>`), with one separator space when the
      // value is glued; a strong name takes `=` instead
      // (`password\!<secret>`). The closing quote of a quoted
      // key (`{\"api_key\":...}`) is never dropped.
      // Escaped/encoded wrapped punctuation (`Bearer\"!\"
      // <secret>`, `Bearer%22!%22 <secret>`,
      // `api_key=Custom\"!\" <secret>`) drops like the plain
      // form; the remaining raw units drop in the main loop.
      final wrapped = wrappedPunctAction(nextIdx, firstCode: code);
      if (wrapped != 0) {
        wrappedRemainderEnd =
            wrappedPunctRunEnd(nextIdx, firstCode: code) ?? -1;
        if (wrapped == 3) {
          emit(0x3D);
        } else if (out.isEmpty || (out.last != 0x20 && out.last != 0x09)) {
          emit(0x20);
        }
        return;
      }
      // An escaped quote after an unknown-scheme head in a secret
      // value (`api_key=Custom\"<secret>\"`) is the tail
      // delimiter, like after a known scheme word.
      if (_isQuoteRune(code) &&
          inSecretValue &&
          valueQuote == null &&
          _plainHeadRe.hasMatch(currentWord)) {
        final j = skipSpaceInvisible(nextIdx);
        if (j < runes.length && _isWordRune(runes[j])) {
          emit(0x20);
          return;
        }
      }
      final secretContext =
          _isSecretAssignmentName(tailWord()) ||
          tailWord().toLowerCase() == 'authorization' ||
          quotedSecretNameTail();
      if (secretContext && !(_isQuoteRune(code) && namePrecededByQuote())) {
        final runEnd = separatorRunEnd(nextIdx, allowQuotes: true);
        if (separatorAfter(runEnd) || jsonQuoteSeparatorAfter(runEnd)) {
          return;
        }
      }
      if ((_isTrailingPunctRune(code) || code == 0x25 || code == 0x5C) &&
          schemeTrailingPunctDrop(nextIdx)) {
        final runEnd = separatorRunEnd(nextIdx);
        final j = skipSpaceInvisible(runEnd);
        if (j < runes.length &&
            _isWordRune(runes[j]) &&
            j == runEnd &&
            !runes
                .sublist(nextIdx, runEnd)
                .any((r) => r == 0x20 || r == 0x09 || _isInvisibleRune(r)) &&
            (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
          emit(0x20);
        } else if (j < runes.length &&
            _isQuoteRune(runes[j]) &&
            !namePrecededByQuote() &&
            j > runEnd &&
            (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
          // `Bearer\. "<secret>"`: keep the separator space
          // before the quote.
          emit(0x20);
        }
        return;
      }
      if ((_isTrailingPunctRune(code) || code == 0x25 || code == 0x5C) &&
          !(_isQuoteRune(code) && namePrecededByQuote()) &&
          strongValuePunctDrop(nextIdx)) {
        emit(0x3D);
        return;
      }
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

  /// Resolve one escape chain starting with introducer [intro]
  /// (`\` or `%`); [start] is the index just after it. Decoded
  /// introducers (`\u005c_`, `%5c_`, `\u00255f`) continue the chain
  /// iteratively, so encoding depth cannot blow the stack or force
  /// repeated whole-string passes. JSON escapes (`\n`, `\t`, `\r`,
  /// `\b`, `\f`) and `\u{...}` resolve like `\u00XX`. Returns the
  /// decoded code, the end index and whether the final step was a
  /// percent code, or null when this is not an escape.
  (int, int, bool)? resolveChain(int intro, int start) {
    var currentIntro = intro;
    var idx = start;
    while (true) {
      if (currentIntro == 0x5C) {
        // Backslash run, allowing invisibles between the
        // backslashes and before the escaped character.
        var j = idx;
        while (true) {
          final k = skipInvisible(j);
          if (k < runes.length && runes[k] == 0x5C) {
            j = k + 1;
            continue;
          }
          j = k;
          break;
        }
        if (j >= runes.length) return null;
        final f = runes[j];
        int? code;
        var end = j + 1;
        if (f == 0x75) {
          // \u{...} or \uXXXX.
          final brace = skipInvisible(j + 1);
          if (brace < runes.length && runes[brace] == 0x7B) {
            var value = 0;
            var digits = 0;
            var k = brace + 1;
            while (digits < 6) {
              k = skipInvisible(k);
              if (k >= runes.length) break;
              final h = _hexValue(runes[k]);
              if (h == null) break;
              value = value * 16 + h;
              digits++;
              k++;
            }
            k = skipInvisible(k);
            if (digits == 0 ||
                k >= runes.length ||
                runes[k] != 0x7D ||
                value > 0x10FFFF) {
              return null;
            }
            code = value;
            end = k + 1;
          } else {
            final parsed = parseHex(j + 1, 4);
            if (parsed == null) return null;
            code = parsed.$1;
            end = parsed.$2;
          }
          if (code > 0xFF &&
              !_isInvisibleRune(code) &&
              !_isQuoteRune(code) &&
              !_isFullwidthPunctRune(code) &&
              code != 0x2026 &&
              code != 0x2014 &&
              code != 0x2013) {
            // A printable non-ASCII escape is benign text, not a
            // separator shape: keep it literal (fidelity).
            return null;
          }
        } else if (f == 0x78) {
          final parsed = parseHex(j + 1, 2);
          if (parsed == null) return null;
          code = parsed.$1;
          end = parsed.$2;
        } else if (f == 0x6E || f == 0x74 || f == 0x72) {
          code = f == 0x6E ? 0x0A : (f == 0x74 ? 0x09 : 0x0D);
        } else if (f == 0x62 || f == 0x66) {
          code = f == 0x62 ? 0x08 : 0x0C;
        } else if (_isEscapableRune(f)) {
          code = f;
        } else if (f == 0x25) {
          final parsed = resolvePercent(j);
          if (parsed == null) return null;
          final percentCode = parsed.$1;
          if (!_isEscapableRune(percentCode) &&
              percentCode != 0x20 &&
              !_isInvisibleRune(percentCode) &&
              percentCode != 0x5C &&
              percentCode != 0x25) {
            return null;
          }
          code = percentCode;
          end = parsed.$2;
          if (code != 0x5C && code != 0x25) return (code, end, true);
        } else {
          return null;
        }
        if (code == 0x5C || code == 0x25) {
          currentIntro = code;
          idx = end;
          continue;
        }
        return (code, end, false);
      } else {
        final parsed = parseHex(idx, 2);
        // A decoded `%` with no hex after it is the trailing
        // percent itself (`api_key\%=...`, `api_key\u0025=...`),
        // not a failed escape.
        if (parsed == null) return (0x25, idx, false);
        var code = parsed.$1;
        var end = parsed.$2;
        while (code == 0x25) {
          final next = parseHex(end, 2);
          if (next == null) break;
          code = next.$1;
          end = next.$2;
        }
        if (code == 0x5C) {
          currentIntro = 0x5C;
          idx = end;
          continue;
        }
        return (code, end, true);
      }
    }
  }

  /// End of a mixed trailing separator run at [idx]: plain,
  /// escaped, percent/unicode-encoded separator and trailing
  /// punctuation units in any mix (every ASCII/fullwidth
  /// punctuation, quote/bracket when [allowQuotes]), with
  /// invisibles or spaces between them (`\_-`, `_\_`, `\/_`,
  /// `%5f-`, `- %5f`, `...\_`, `\&...`, `!#%21`). Quotes are
  /// excluded unless [allowQuotes], so the closing quote of a
  /// quoted key (`{"api_key!":...}`) survives the run; a caller
  /// that has ruled that out scans with quotes to drop an extra
  /// quote run whole (`api_key""=`, `{"api_key"" :...}`). A plain
  /// `%` that is not a percent escape is a trailing unit too
  /// (`api_key%=...`). Each escape in the run decodes to a
  /// separator, so the run is scanned as one unit and dropped
  /// whole by the caller, so a huge run (4000 dots, 4000
  /// escapes) is one linear scan, never a rescan per unit.
  /// Callers check the secret context before scanning, so a huge
  /// benign run is never scanned at all.
  separatorRunEnd = (idx, {bool allowQuotes = false}) {
    var j = idx;
    while (j < runes.length) {
      j = skipInvisible(j);
      while (j < runes.length && (runes[j] == 0x20 || runes[j] == 0x09)) {
        j++;
      }
      j = skipInvisible(j);
      if (j >= runes.length) break;
      final r = runes[j];
      if (r == 0x5F ||
          r == 0x2D ||
          r == 0x2F ||
          (_isTrailingPunctRune(r) && (allowQuotes || !_isQuoteRune(r)))) {
        j++;
        continue;
      }
      if (r == 0x5C || r == 0x25) {
        final resolved = resolveChain(r, j + 1);
        if (resolved != null &&
            (resolved.$1 == 0x5F ||
                resolved.$1 == 0x2D ||
                resolved.$1 == 0x2F ||
                resolved.$1 == 0x25 ||
                resolved.$1 == 0x5C ||
                (_isTrailingPunctRune(resolved.$1) &&
                    (allowQuotes || !_isQuoteRune(resolved.$1))))) {
          j = resolved.$2;
          continue;
        }
        if (r == 0x25 && resolved == null) {
          j++;
          continue;
        }
      }
      break;
    }
    return j;
  };

  /// Plain words at [idx] shielding a credential token
  /// (`ready now please <secret>`, `ready, <secret>`,
  /// `certificate <secret>`): a wrapped segment before them is a
  /// separator substitute even though the first word after it is
  /// plain prose. Plain words alone (`ready denied`,
  /// `certificate`), a following label (`ready note: hello`) and
  /// a benign form tail (`ready [redacted]`) are not a shield.
  /// Bounded plain-word scan, so long prose stays linear work.
  bool plainShieldCredentialAfter(int idx) {
    var j = skipSpaceInvisible(idx);
    var plain = 0;
    while (plain <= 16 && j < runes.length) {
      while (j < runes.length &&
          (runes[j] == 0x2C ||
              runes[j] == 0x3B ||
              runes[j] == 0x2E ||
              runes[j] == 0x21 ||
              runes[j] == 0x3F ||
              runes[j] == 0x3A ||
              runes[j] == 0x2026 ||
              runes[j] == 0x26 ||
              runes[j] == 0x7C ||
              runes[j] == 0x2F ||
              runes[j] == 0x2B ||
              runes[j] == 0x2014 ||
              runes[j] == 0x2013 ||
              runes[j] == 0x29 ||
              runes[j] == 0x5D ||
              runes[j] == 0x7D)) {
        j = skipSpaceInvisible(j + 1);
      }
      final start = j;
      while (j < runes.length &&
          j - start <= 256 &&
          (_isWordRune(runes[j]) ||
              runes[j] == 0x2E ||
              runes[j] == 0x7E ||
              runes[j] == 0x2B ||
              runes[j] == 0x2F ||
              runes[j] == 0x2A ||
              runes[j] == 0x24 ||
              runes[j] == 0x25 ||
              runes[j] == 0x3C ||
              runes[j] == 0x3E ||
              runes[j] == 0x5B ||
              runes[j] == 0x5D ||
              runes[j] == 0x7B ||
              runes[j] == 0x7D)) {
        j++;
      }
      if (j == start) return false;
      final token = String.fromCharCodes(runes.sublist(start, j));
      if (_isBenignHead(token)) {
        plain++;
        j = skipSpaceInvisible(j);
        continue;
      }
      if (_isPlainWordValue(token)) {
        // A long plain word behind plain words is credential-like
        // in this position (`ready internationalization`).
        if (plain > 0 && token.length >= 12) return true;
        plain++;
        j = skipSpaceInvisible(j);
        continue;
      }
      if (plain == 0) return false;
      // A following label is the next assignment, not a tail.
      final k = skipSpaceInvisible(j);
      if (k < runes.length &&
          (runes[k] == 0x3A || runes[k] == 0x3D || isComparisonOpAt(k))) {
        return false;
      }
      return _tokenLike(token) || _isSecretValue(token);
    }
    return false;
  }

  /// End of a punctuation segment wrapped in quotes/brackets at
  /// [idx] (`"!"`, `⟨!⟩`, `("!")`, `["!"]`, `"..."`, also escaped
  /// units `"\!"`, `\"!\"`), or null. The segment must hold a
  /// wrapper and a punctuation unit with a wrapper after the
  /// punctuation, and a value word or benign form must follow:
  /// a quoted value (`Bearer"certificate"`, `Bearer"!certificate"`)
  /// is not a wrapped segment. The scan is bounded (32 units), so
  /// a huge delimiter run stays linear work; a benign form right
  /// after a complete segment (`Bearer"!"$TOKEN`) is not part of
  /// the segment.
  wrappedPunctRunEnd = (idx, {firstCode}) {
    var units = 0;
    var hasWrapper = false;
    var hasPunct = false;
    var wrapperAfterPunct = false;
    var firstUnit = true;
    void note(int code) {
      final wrapper =
          _isQuoteRune(code) ||
          code == 0x28 ||
          code == 0x29 ||
          code == 0x5B ||
          code == 0x5D ||
          code == 0x7B ||
          code == 0x7D ||
          code == 0x3C ||
          code == 0x3E;
      if (wrapper) {
        hasWrapper = true;
        if (hasPunct) wrapperAfterPunct = true;
      }
      // An ASCII bracket/angle unit after the opening wrapper is
      // the segment interior itself (`Bearer"<"`, `Bearer"()"`):
      // wrapper-only segments are separator substitutes too. The
      // first unit never counts, so a JSON opener (`{"api_key"`)
      // is not a segment.
      if (!wrapper ||
          (units > 0 &&
              (code == 0x28 ||
                  code == 0x29 ||
                  code == 0x5B ||
                  code == 0x5D ||
                  code == 0x7B ||
                  code == 0x7D ||
                  code == 0x3C ||
                  code == 0x3E))) {
        hasPunct = true;
      }
      units++;
      firstUnit = false;
    }

    if (firstCode != null) {
      note(firstCode);
      if (!hasWrapper ||
          firstCode == 0x29 ||
          firstCode == 0x5D ||
          firstCode == 0x7D) {
        return null;
      }
    }
    var j = idx;
    var end = idx;
    while (units <= 32 && j < runes.length && j - idx <= 128) {
      final k = skipSpaceInvisible(j);
      if (k >= runes.length) break;
      if (hasWrapper && hasPunct && wrapperAfterPunct) {
        final rest = String.fromCharCodes(
          runes.sublist(k, k + 10 > runes.length ? runes.length : k + 10),
        );
        if (benignVarFormAt(k) ||
            rest.startsWith('[redacted]') ||
            rest.startsWith('<redacted>') ||
            rest.startsWith('***')) {
          break;
        }
      }
      final r = runes[k];
      int code;
      int unitEnd;
      if (r == 0x5C || r == 0x25) {
        final resolved = resolveChain(r, k + 1);
        if (resolved == null) break;
        code = resolved.$1;
        unitEnd = resolved.$2;
      } else {
        code = r;
        unitEnd = k + 1;
      }
      // The segment must start with a wrapper, so a plain
      // trailing run (`ready... [redacted]`, `api_key...
      // "secret"`) is not re-read as wrapped punctuation.
      if (firstUnit &&
          !_isQuoteRune(code) &&
          code != 0x28 &&
          code != 0x5B &&
          code != 0x7B &&
          code != 0x3C) {
        break;
      }
      // Structural punctuation (`:`, `,`, `;`, `=`) inside a
      // wrapper is a separator substitute in scheme/head/
      // separator context (`Bearer";" <secret>`,
      // `api_key=Custom"," <secret>`); wrappedPunctAction keeps
      // the JSON separator form (`{"api_key":"***"}`) intact.
      final structural =
          code == 0x3A ||
          code == 0x2C ||
          code == 0x3B ||
          code == 0x3D ||
          code == 0xFF1A ||
          code == 0xFF0C ||
          code == 0xFF1B ||
          code == 0xFF1D;
      if (!structural &&
          !_isTrailingPunctRune(code) &&
          code != 0x5F &&
          code != 0x2D &&
          code != 0x2F &&
          code != 0x25 &&
          code != 0x5C) {
        break;
      }
      note(code);
      end = unitEnd;
      j = unitEnd;
    }
    if (!hasWrapper || !hasPunct || !wrapperAfterPunct) return null;
    final after = skipSpaceInvisible(end);
    if (after >= runes.length) return null;
    // A segment spanning two redacted markers
    // (`[redacted] && [redacted]`) is not wrapped punctuation.
    final restAfter = String.fromCharCodes(
      runes.sublist(after, after + 9 > runes.length ? runes.length : after + 9),
    );
    if (restAfter.startsWith('redacted]') ||
        restAfter.startsWith('redacted>')) {
      return null;
    }
    final next = runes[after];
    if (!_isWordRune(next) &&
        next != 0x2A &&
        next != 0x24 &&
        next != 0x25 &&
        next != 0x5B &&
        next != 0x7B &&
        next != 0x3C) {
      return null;
    }
    return end;
  };

  /// Action for a wrapped punctuation segment at [idx] (or just
  /// decoded as [firstCode], ending at [idx]): 2 = drop it and
  /// keep one separator space, 3 = drop it and emit `=`, 0 = keep.
  /// After a scheme word (`Bearer"!" <secret>`), after a separator
  /// awaiting its value (`Bearer: "!" <secret>`,
  /// `Authorization: "!" <secret>`), after an unknown-scheme head
  /// in a secret value (`api_key=Custom"!" <secret>`) and after a
  /// secret name before a token-shaped value
  /// (`password"!" <secret>`, `secret"!" <secret>`) the segment is
  /// a separator substitute. A plain word after it
  /// (`Bearer"!" certificate`, `password"!" certificate`) stays
  /// prose through the fidelity return; benign prose with no
  /// secret context (`note"!" hello`) is never touched.
  wrappedPunctAction = (idx, {firstCode}) {
    final end = wrappedPunctRunEnd(idx, firstCode: firstCode);
    if (end == null) return 0;
    // A `:`/`=` interior right after a quoted secret key is the
    // JSON separator itself (`{"api_key":"***"}`,
    // `{"api_key":"<secret>"}`), never a wrapped substitute;
    // other interiors there (`{"api_key";" <secret>"}`) drop.
    if (namePrecededByQuote() || quotedSecretNameTail()) {
      var structuralSep = false;
      void noteSep(int code) {
        if (code == 0x3A || code == 0x3D || code == 0xFF1A || code == 0xFF1D) {
          structuralSep = true;
        }
      }

      if (firstCode != null) noteSep(firstCode);
      var j = idx;
      while (j < end) {
        final k = skipSpaceInvisible(j);
        if (k >= end) break;
        final r = runes[k];
        if (r == 0x5C || r == 0x25) {
          final resolved = resolveChain(r, k + 1);
          if (resolved == null) break;
          noteSep(resolved.$1);
          j = resolved.$2;
        } else {
          noteSep(r);
          j = k + 1;
        }
      }
      if (structuralSep) return 0;
    }
    // A masked marker segment (`api_key="***" denied`,
    // `api_key="..." denied`) is the benign value itself, not a
    // separator substitute, except after a scheme word
    // (`Bearer"..." <secret>` still drops).
    // A segment spanning a line break inside a secret value is
    // the closing delimiters of a benign form plus a fence
    // (`os.environ["X"]` + newline + fence + label), not a
    // wrapped substitute after a head word.
    if (inSecretValue &&
        runes.sublist(idx, end).any((r) => r == 0x0A || r == 0x0D)) {
      return 0;
    }
    if (!schemeNameTail()) {
      var markerOnly = true;
      var sawPunct = false;
      void noteMarker(int code) {
        final wrapper =
            _isQuoteRune(code) ||
            code == 0x28 ||
            code == 0x29 ||
            code == 0x5B ||
            code == 0x5D ||
            code == 0x7B ||
            code == 0x7D ||
            code == 0x3C ||
            code == 0x3E;
        if (!wrapper) {
          sawPunct = true;
          // Structural units beside a marker (`"***","note"`)
          // are JSON syntax after the benign masked value, not
          // part of a substitute segment.
          if (code != 0x2A &&
              code != 0x2E &&
              code != 0x2026 &&
              code != 0x3A &&
              code != 0x2C &&
              code != 0x3B &&
              code != 0x3D &&
              code != 0xFF1A &&
              code != 0xFF0C &&
              code != 0xFF1B &&
              code != 0xFF1D) {
            markerOnly = false;
          }
        }
      }

      if (firstCode != null) noteMarker(firstCode);
      var j = idx;
      while (j < end) {
        final k = skipSpaceInvisible(j);
        if (k >= end) break;
        final r = runes[k];
        if (r == 0x5C || r == 0x25) {
          final resolved = resolveChain(r, k + 1);
          if (resolved == null) break;
          noteMarker(resolved.$1);
          j = resolved.$2;
        } else {
          noteMarker(r);
          j = k + 1;
        }
      }
      if (markerOnly && sawPunct) {
        // A token-shaped word after the marker
        // (`api_key="***" <secret>`) still redacts; a plain word
        // (`api_key="***" denied`) keeps the marker form.
        var m = skipSpaceInvisible(end);
        final start = m;
        while (m < runes.length &&
            (_isWordRune(runes[m]) ||
                runes[m] == 0x2E ||
                runes[m] == 0x7E ||
                runes[m] == 0x2B ||
                runes[m] == 0x2F)) {
          m++;
        }
        final afterWord = String.fromCharCodes(runes.sublist(start, m));
        // A following label (`api_key="***"\napi_key=***`) is
        // not a token tail.
        final labelSep = skipSpaceInvisible(m);
        final isLabel =
            labelSep < runes.length &&
            (runes[labelSep] == 0x3D || runes[labelSep] == 0x3A);
        // Plain words shielding a secret (`api_key="***" ready
        // <secret>`, `api_key=Custom";" ready <secret>`,
        // `api_key=";" ready <secret>`) are not a benign marker
        // value either: the segment drops and the tail redacts.
        // A structural-only segment with plain prose alone after
        // it (`{"api_key":";"}`, `api_key=";" certificate`) keeps
        // its bytes through this guard.
        if ((!_tokenLike(afterWord) || isLabel) &&
            !plainShieldCredentialAfter(end)) {
          return 0;
        }
      }
    }
    if (schemeNameTail() && !namePrecededByQuote()) return 2;
    if (schemeValuePending || valuePending) return 2;
    if (inSecretValue &&
        valueQuote == null &&
        _plainHeadRe.hasMatch(currentWord)) {
      return 2;
    }
    if (_separatorHeadTailRe.hasMatch(tail())) return 2;
    final word = tailWord();
    if (_isSecretAssignmentName(word) ||
        word.toLowerCase() == 'authorization' ||
        quotedSecretNameTail()) {
      if (strongValuePunctDrop(end)) return 3;
      var j = skipSpaceInvisible(end);
      final start = j;
      while (j < runes.length &&
          (_isWordRune(runes[j]) ||
              runes[j] == 0x2E ||
              runes[j] == 0x7E ||
              runes[j] == 0x2B ||
              runes[j] == 0x2F)) {
        j++;
      }
      if (j > start &&
          _tokenLike(String.fromCharCodes(runes.sublist(start, j)))) {
        return 3;
      }
      // Plain words after the segment shielding a secret
      // (`password";" ready <secret>`,
      // `{"api_key";" ready <secret>}`): the segment is the
      // separator, the plain words stay in the value span.
      if (plainShieldCredentialAfter(end)) return 3;
    }
    return 0;
  };

  /// Whether a decoded escape sits in a secret-shape context and
  /// must be decoded for the rules to see the plain shape. A benign
  /// percent/quote/JSON escape in prose (`hello%20world`,
  /// `{\"note\":\"hi\"}`, `line1\nline2`) stays literal, so benign
  /// text that merely touches the normaliser is byte-faithful even
  /// when another secret in the same text is redacted.
  bool decodeContext(int code, int end) {
    if (inSecretValue || valuePending || schemeValuePending) return true;
    if (quoteContextTail() || needsSpaceTail()) return true;
    final cur = currentWord.toLowerCase();
    final isScheme = _schemeWords.contains(cur);
    final isSecretName = _isSecretAssignmentName(currentWord);
    final codeIsSeparator =
        code == 0x20 ||
        _isInvisibleRune(code) ||
        _isQuoteRune(code) ||
        code == 0x3D ||
        code == 0x3A ||
        code == 0x2D ||
        code == 0x2F ||
        code == 0x25 ||
        code == 0x5C ||
        _isFullwidthSeparatorRune(code) ||
        _isTrailingPunctRune(code);
    // `{"api_key"\/:"..."}`: escaped slash between the closing
    // quote of a secret key and its separator. The quote cleared
    // currentWord, so scan the tail for the quoted name.
    if ((codeIsSeparator || code == 0x5F) &&
        quotedSecretNameTail() &&
        (_isFullwidthSeparatorRune(code) ||
            separatorAfter(separatorRunEnd(end, allowQuotes: true)))) {
      // Includes a trailing escape after the closing quote
      // (`{"api_key"\_:"..."}`, `{"api_key"\-:"..."}`).
      return true;
    }
    if (code == 0x5F || code == 0x2D) {
      // Escaped separator run inside a secret name
      // (`api\_\_key=`, `api\-\-key=`, `pass\_\_word=`,
      // `{"api\_\_key":...}`, `x\-\-api\-\-key:`): the first
      // escape alone has no word fragment after it (the next
      // escape is in the way), so scan through the whole run and
      // the name fragments after it before judging the shape.
      // Benign `path\_to\_file` forms no secret name and stays
      // literal. A trailing run after a whole secret name
      // (`api_key\_\_=`, `{"api_key\_":...}`) decodes too and is
      // dropped in emitDecoded.
      var j = end;
      var collected = String.fromCharCode(code);
      for (var steps = 0; steps < 64 && j < runes.length; steps++) {
        j = skipInvisible(j);
        if (j >= runes.length) break;
        final r = runes[j];
        if (_isWordRune(r)) {
          collected += String.fromCharCode(r);
          j++;
          continue;
        }
        if (r == 0x5C || r == 0x25) {
          final resolved = resolveChain(r, j + 1);
          if (resolved != null &&
              (resolved.$1 == 0x5F || resolved.$1 == 0x2D)) {
            collected += String.fromCharCode(resolved.$1);
            j = resolved.$2;
            continue;
          }
        }
        break;
      }
      if (_isSecretAssignmentName(currentWord + collected) &&
          shapeAfterFragments(j)) {
        return true;
      }
      if (isSecretName || cur == 'authorization') {
        final runEnd = separatorRunEnd(end, allowQuotes: true);
        if (separatorAfter(runEnd) || jsonQuoteSeparatorAfter(runEnd)) {
          return true;
        }
      }
    }
    if (codeIsSeparator &&
        currentWord.isEmpty &&
        (_isSecretAssignmentName(tailWord()) ||
            tailWord().toLowerCase() == 'authorization' ||
            schemeNameTail()) &&
        (separatorAfter(separatorRunEnd(end, allowQuotes: true)) ||
            jsonQuoteSeparatorAfter(separatorRunEnd(end, allowQuotes: true)) ||
            schemeTrailingPunctDrop(end) ||
            strongValuePunctDrop(end) ||
            _isFullwidthSeparatorRune(code))) {
      // Space/invisible before an encoded trailing unit
      // (`api_key %21=...`, `password %21<secret>`,
      // `Bearer %21 <secret>`): the space cleared [currentWord],
      // [tailWord] still carries the secret/scheme context.
      return true;
    }
    if ((isScheme ||
            isSecretName ||
            cur == 'authorization' ||
            cur == 'begin' ||
            cur == 'private' ||
            cur == 'end' ||
            cur == 'pgp' ||
            cur == 'block' ||
            cur == 'digest' ||
            cur == 'cookie' ||
            cur == 'key') &&
        codeIsSeparator) {
      return true;
    }
    if (out.isNotEmpty &&
        (out.last == 0x3D || out.last == 0x3A) &&
        (_isSecretAssignmentName(wordBeforeSeparator) ||
            wordBeforeSeparator.toLowerCase() == 'authorization' ||
            wordBeforeSeparator.toLowerCase() == 'cookie')) {
      return true;
    }
    if (_isQuoteRune(code) && _secretSeparatorTailRe.hasMatch(tail())) {
      return true;
    }
    // Encoded characters inside a scheme/URL credential value.
    if (inSchemeValue && _isWordRune(code)) return true;
    if (_prefixStartRe.hasMatch(currentWord) &&
        (_isWordRune(code) || codeIsSeparator)) {
      return true;
    }
    final right = rightFragments(end);
    final spacedRight = rightFragments(end, spaced: true);
    final rightLower = right.word.toLowerCase();
    final codeChar = _isWordRune(code) ? String.fromCharCode(code) : '';
    final combined = currentWord + codeChar + right.word;
    final combinedLower = combined.toLowerCase();
    final decodeJoin =
        (spacedRight.first == spacedRight.word || insideQuotedKeyTail())
        ? joinActionFor(currentWord + codeChar, spacedRight.word)
        : 0;
    if ((_isSecretAssignmentName(combined) || decodeJoin != 0) &&
        !((isScheme || cur == 'authorization') && !insideQuotedKeyTail()) &&
        shapeAfterFragments(end) &&
        !(decodeJoin == 1 &&
            _isSecretAssignmentName(spacedRight.word) &&
            spacedRight.word.toLowerCase() != 'key' &&
            !insideQuotedKeyTail())) {
      // The guard keeps benign slash prose literal:
      // `path\/to api_key=...` is not a split secret name.
      return true;
    }
    if ((_schemeWords.contains(combinedLower) ||
            combinedLower == 'authorization' ||
            combinedLower == 'begin' ||
            combinedLower == 'private' ||
            combinedLower == 'pgp' ||
            combinedLower == 'block') &&
        (right.afterChar == null ||
            right.afterChar == 0x20 ||
            right.afterChar == 0x09 ||
            right.afterChar == 0x3A ||
            right.afterChar == 0x3D ||
            right.afterChar == 0x2D ||
            (right.afterChar != null && _isQuoteRune(right.afterChar!)))) {
      return true;
    }
    if ((code == 0x20 || _isInvisibleRune(code) || _isQuoteRune(code)) &&
        (_isSecretAssignmentName(right.word) ||
            _schemeWords.contains(rightLower) ||
            rightLower == 'authorization' ||
            rightLower == 'begin' ||
            rightLower == 'private')) {
      return true;
    }
    final prefix = _prefixStartRe.firstMatch(combined);
    if (prefix != null && prefix.end > currentWord.length) return true;
    if (code == 0x2D &&
        (rightLower.startsWith('begin') ||
            rightLower.startsWith('end') ||
            tail().toUpperCase().contains('PRIVATE'))) {
      return true;
    }
    if (right.afterChar == 0x40 && _urlValueTailRe.hasMatch(tail())) {
      return true;
    }
    return secretJoinAdjacency(end);
  }

  void parseChain(int intro, int start) {
    final resolved = resolveChain(intro, start);
    if (resolved == null) {
      emit(intro);
      i = start;
      return;
    }
    final (code, end, fromPercent) = resolved;
    if (!decodeContext(code, end)) {
      // Benign escape: keep the original bytes.
      for (var k = i; k < end; k++) {
        emit(runes[k]);
      }
      i = end;
      return;
    }
    if ((_isTrailingPunctRune(code) || code == 0x25) && code != 0x2F) {
      // A trailing escaped run after a whole secret name, after
      // the closing quote of a JSON secret key, or after a scheme
      // name drops WHOLE in one scan (`api_key\.\.\.=`,
      // `{"api_key"\_\_:"..."}`, `Bearer\.\. <secret>`), so a
      // huge escape run stays linear instead of rescanning the
      // remainder at every unit.
      final secretContext =
          _isSecretAssignmentName(tailWord()) ||
          tailWord().toLowerCase() == 'authorization' ||
          quotedSecretNameTail();
      if (secretContext || schemeNameTail()) {
        final runEnd = separatorRunEnd(end, allowQuotes: true);
        // Small runs keep the per-unit path, which preserves the
        // original spacing (`api_key\- - = ...`); only a large
        // run needs the whole-run drop to stay linear.
        if (runEnd - i > 256) {
          if (secretContext &&
              (separatorAfter(runEnd) || jsonQuoteSeparatorAfter(runEnd))) {
            i = runEnd;
            return;
          }
          if (schemeTrailingPunctDrop(end)) {
            final j = skipSpaceInvisible(runEnd);
            i = runEnd;
            if (j < runes.length &&
                _isWordRune(runes[j]) &&
                (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
              emit(0x20);
            }
            return;
          }
        }
      }
    }
    emitDecoded(code, end, fromPercent: fromPercent);
    i = end;
  }

  /// A plain trailing separator/punctuation run after a whole
  /// secret name (`api_key--=`, `api_key!=`, `api_key#=`,
  /// `{"api_key"-:...}`, `x-api-key!:`, `api_key...=`,
  /// `{"api_key"...:}`, `{"api_key!":...}`, fullwidth
  /// `api_key！=`) drops whole, mixed with escaped units, so the
  /// plain assignment shape reaches the rules. After a scheme
  /// name a punctuation run before the value drops too
  /// (`Bearer... <secret>`, `Bearer!<secret>`), keeping one
  /// separator space; a strong name takes `=` before a
  /// token-shaped value (`password!<secret>`). A run before a
  /// word fragment (`secret-key=`, `api_key--denied`) is not
  /// trailing and stays; benign comparison text stays
  /// byte-identical through the fidelity return. The secret
  /// context is checked before scanning the run, so a huge
  /// benign punctuation run is never scanned (linear work).
  /// Returns 0 = keep, 1 = drop the run, 2 = drop + emit space,
  /// 3 = drop + emit `=`.
  int trailingSeparatorAction(int idx) {
    if (idx < wrappedRemainderEnd) return 1;
    // A comparison operator is a separator, never trailing
    // punctuation (`api_key != ready` stays a benign state check,
    // `api_key != <secret>` redacts with the operator preserved).
    if (isComparisonOpAt(idx)) return 0;
    if (_isQuoteRune(runes[idx])) {
      // Bounded quote run: rescanning a long delimiter run at
      // every quote is quadratic (must-fix5 perf pin).
      var j = idx;
      var quotes = 0;
      while (j < runes.length && _isQuoteRune(runes[j]) && quotes <= 16) {
        j = skipWhitespaceInvisible(j + 1);
        quotes++;
      }
      if (quotes <= 16 && comparisonBenignOperatorAt(j)) return 0;
    }
    if (_isQuoteRune(runes[idx]) && namePrecededByQuote()) {
      // A wrapped segment after the closing quote
      // (`{"api_key";" <secret>"}`) is a separator substitute;
      // the plain closing quote (`{"api_key":"..."}`) stays.
      final wrapped = wrappedPunctAction(idx);
      return wrapped;
    }
    // An already-redacted value is not trailing punctuation
    // (`Bearer [redacted]`, `Bearer <redacted>` stay idempotent).
    final rest = String.fromCharCodes(
      runes.sublist(idx, idx + 10 > runes.length ? runes.length : idx + 10),
    );
    if (rest.startsWith('[redacted]') || rest.startsWith('<redacted>')) {
      return 0;
    }
    // A benign variable form is not trailing punctuation
    // (`Bearer $TOKEN`, `Bearer ${TOKEN}`, `Bearer <TOKEN>`,
    // `Bearer {{TOKEN}}`, `Bearer %TOKEN%` stay byte-identical;
    // dropping the leading punctuation destroyed the benign
    // marker and the Authorization rule redacted the name).
    // Punctuation before the form (`Bearer !$TOKEN`,
    // `Bearer ... $TOKEN`) is part of the same benign shape;
    // the scan is bounded so a huge punctuation run stays
    // linear work.
    if (benignVarFormAt(idx) || benignVarInProgress(idx)) return 0;
    if (runes[idx] == 0x25 || runes[idx] == 0x5C) {
      // Encoded form (`Bearer %24TOKEN`): the decoded leading
      // punctuation is part of the benign form.
      final resolved = resolveChain(runes[idx], idx + 1);
      if (resolved != null && benignVarTail(resolved.$1, resolved.$2)) {
        return 0;
      }
    }
    if (schemeNameTail() && !namePrecededByQuote()) {
      var k = idx;
      while (k < runes.length &&
          k - idx < 16 &&
          (_isTrailingPunctRune(runes[k]) ||
              runes[k] == 0x25 ||
              runes[k] == 0x20 ||
              runes[k] == 0x09 ||
              _isInvisibleRune(runes[k]))) {
        k++;
        if (benignVarFormAt(k)) return 0;
      }
    }
    // A benign masked head (`Bearer ***"`, `Bearer ..."`) before a
    // closing quote/end is the value itself, not trailing
    // punctuation hiding a secret.
    if (schemeNameTail() &&
        !namePrecededByQuote() &&
        (runes[idx] == 0x2A || runes[idx] == 0x2E || runes[idx] == 0x2026)) {
      var j = idx;
      while (j < runes.length && runes[j] == runes[idx]) {
        j++;
      }
      final masked = runes[idx] == 0x2026 ? j > idx : j - idx >= 2;
      final k = skipSpaceInvisible(j);
      if (masked && k >= runes.length) return 0;
      if (masked && _isQuoteRune(runes[k])) {
        // A token-shaped word after the quote is a quoted value
        // (`api_key... "<secret>"`), not a closing quote.
        var m = skipSpaceInvisible(k + 1);
        final start = m;
        while (m < runes.length &&
            (_isWordRune(runes[m]) ||
                runes[m] == 0x2E ||
                runes[m] == 0x7E ||
                runes[m] == 0x2B ||
                runes[m] == 0x2F)) {
          m++;
        }
        final after = String.fromCharCodes(runes.sublist(start, m));
        if (after.isEmpty || !_tokenLike(after)) return 0;
      }
    }
    // Wrapped punctuation after a scheme/head/separator
    // (`Bearer"!" <secret>`, `api_key=Custom"!" <secret>`,
    // `Bearer: "!" <secret>`) is a separator substitute; the
    // plain-word form stays prose through the fidelity return.
    final wrapped = wrappedPunctAction(idx);
    if (wrapped != 0) return wrapped;
    final word = tailWord();
    final context =
        _isSecretAssignmentName(word) ||
        word.toLowerCase() == 'authorization' ||
        quotedSecretNameTail() ||
        schemeNameTail();
    if (!context) {
      // Plain punctuation after a separator awaiting its value
      // (`Bearer: ! <secret>`, `api_key= ! <secret>`) is the same
      // separator substitute; a quote alone there is the value
      // delimiter the rules already own.
      // Only a `!` run drops there: other punctuation is a
      // benign form lead/closer or marker (`api_key=*** <secret>`,
      // `api_key=$<secret>`, `api_key=${TOKEN} <secret>`,
      // `Authorization: [redacted] && [redacted]` stay intact).
      if ((schemeValuePending || valuePending) &&
          (runes[idx] == 0x21 || runes[idx] == 0xFF01)) {
        final runEnd = separatorRunEnd(idx, allowQuotes: true);
        final j = skipSpaceInvisible(runEnd);
        if (runEnd > idx &&
            j < runes.length &&
            (_isWordRune(runes[j]) || _isQuoteRune(runes[j]))) {
          return 2;
        }
      }
      return 0;
    }
    final runEndQuotes = separatorRunEnd(idx, allowQuotes: true);
    if (runEndQuotes == idx) return 0;
    if (separatorAfter(runEndQuotes) || jsonQuoteSeparatorAfter(runEndQuotes)) {
      return 1;
    }
    if (_isQuoteRune(runes[idx]) && schemeNameTail()) {
      // `Bearer"<secret>` / `Bearer" <secret>`: the quote is the
      // value delimiter the scheme rules already own.
      return 0;
    }
    if (schemeTrailingPunctDrop(idx)) {
      final runEnd = separatorRunEnd(idx);
      final j = skipSpaceInvisible(runEnd);
      return j < runes.length && _isQuoteRune(runes[j]) ? 1 : 2;
    }
    if (strongValuePunctDrop(runEndQuotes)) return 3;
    return 0;
  }

  /// End of the run [trailingSeparatorAction] drops at [idx]:
  /// with quotes when the whole quote run goes before a
  /// separator or a strong value (`api_key""=`,
  /// `password!"<secret>"`), without when only the punctuation
  /// before a quote goes (`Bearer("<secret>")` keeps its quote).
  int trailingRunEnd(int idx, int action) {
    if (idx < wrappedRemainderEnd) {
      return skipSpaceInvisible(wrappedRemainderEnd);
    }
    // A wrapped segment drops exactly to its own end, so a benign
    // form right after it (`Bearer"!"$TOKEN`, `Bearer"!" ***`)
    // is not swallowed into the run.
    final wrappedEnd = wrappedPunctRunEnd(idx);
    if (wrappedEnd != null && wrappedPunctAction(idx) != 0) {
      return skipSpaceInvisible(wrappedEnd);
    }
    if (namePrecededByQuote()) return separatorRunEnd(idx);
    if (action == 2 || action == 3) {
      return separatorRunEnd(idx, allowQuotes: true);
    }
    final runEndQuotes = separatorRunEnd(idx, allowQuotes: true);
    if (separatorAfter(runEndQuotes) || jsonQuoteSeparatorAfter(runEndQuotes)) {
      return runEndQuotes;
    }
    return separatorRunEnd(idx);
  }

  /// Space/invisible before a trailing punctuation run after a
  /// scheme/secret name (`Bearer ... <secret>`,
  /// `Bearer<ZWSP>! <secret>`, `{"api_key ...":"..."}`,
  /// `Authorization<ZWSP>...: <secret>`, `password ! <secret>`):
  /// the space and the run drop together, keeping one separator
  /// space for a scheme value or `=` for a strong value. Benign
  /// forms (`Bearer ! certificate`, `api_key ! == ready`) stay
  /// byte-identical through the fidelity return.
  (int, int)? spaceTrailingRun(int idx, {bool invisible = false}) {
    if (inSecretValue || valuePending || inSchemeValue) return null;
    final j = skipSpaceInvisible(idx);
    if (j >= runes.length) return null;
    final r = runes[j];
    if (!_isTrailingPunctRune(r) && r != 0x25 && r != 0x5C) return null;
    if (r == 0x5C || r == 0x25) {
      final resolved = resolveChain(r, j + 1);
      // An encoded benign variable form (`Bearer %24TOKEN`,
      // `Bearer \$TOKEN`) is the value itself, not a trailing
      // punctuation run hiding a secret.
      if (resolved != null && benignVarTail(resolved.$1, resolved.$2)) {
        return null;
      }
      if (resolved == null && r == 0x5C) return null;
      if (resolved != null &&
          resolved.$1 != 0x25 &&
          !_isTrailingPunctRune(resolved.$1) &&
          resolved.$1 != 0x5F &&
          resolved.$1 != 0x2D &&
          resolved.$1 != 0x2F) {
        return null;
      }
    }
    final action = trailingSeparatorAction(j);
    if (action == 0) return null;
    // Only intercept where the space itself hides the shape:
    // a scheme value (`Bearer ... <secret>`), inside a quoted
    // key (`{"api_key ...":"..."}`) or a strong value
    // (`password ! <secret>`). A secret name before a separator
    // (`api_key - = <secret>`, `{"api_key" ! :...}`) already
    // redacts through the trailing drop after the space, with
    // its original spacing preserved.
    if (!schemeNameTail() &&
        !namePrecededByQuote() &&
        action != 3 &&
        !(invisible && tailWord().toLowerCase() == 'authorization')) {
      return null;
    }
    if (action == 1 &&
        !namePrecededByQuote() &&
        !(invisible && tailWord().toLowerCase() == 'authorization') &&
        !const {
          'bearer',
          'basic',
          'token',
          'apikey',
        }.contains(tailWord().toLowerCase().replaceAll(_sepRunRe, '-'))) {
      // `api_key & = <secret>` / `x-api-key & : <secret>` already
      // redact after the space with spacing preserved.
      return null;
    }
    return (action, trailingRunEnd(j, action));
  }

  /// A fullwidth separator in secret context is the ASCII
  /// separator (`api_key＝<secret>`, `Authorization：<secret>`,
  /// `{"api_key"：...}`, `api_key＝＝ready`); benign fullwidth
  /// prose (`note： hello`) keeps its bytes.
  bool fullwidthSeparatorContext() {
    // A fullwidth comparison (`api_key！＝ready`) keeps its
    // operator; the rules own the fullwidth form.
    if (out.isNotEmpty &&
        (out.last == 0x21 ||
            out.last == 0x3E ||
            out.last == 0x3C ||
            out.last == 0xFF01 ||
            out.last == 0xFF1E ||
            out.last == 0xFF1C)) {
      return false;
    }
    final word = tailWord();
    if (_isSecretAssignmentName(word) ||
        word.toLowerCase() == 'authorization' ||
        quotedSecretNameTail() ||
        schemeNameTail()) {
      return true;
    }
    return out.isNotEmpty &&
        (out.last == 0x3D || out.last == 0x3A) &&
        (_isSecretAssignmentName(wordBeforeSeparator) ||
            wordBeforeSeparator.toLowerCase() == 'authorization' ||
            _schemeWords.contains(wordBeforeSeparator.toLowerCase()));
  }

  while (i < runes.length) {
    final r = runes[i];
    final trailingAction = (_isTrailingPunctRune(r) || r == 0x25)
        ? trailingSeparatorAction(i)
        : 0;
    if (trailingAction != 0) {
      i = trailingRunEnd(i, trailingAction);
      if (trailingAction == 1 &&
          i < runes.length &&
          _isQuoteRune(runes[i]) &&
          schemeNameTail() &&
          !namePrecededByQuote() &&
          (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
        // `api_key... "<secret>"`: keep the separator space.
        emit(0x20);
      } else if (trailingAction == 2 &&
          (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
        emit(0x20);
      } else if (trailingAction == 3) {
        emit(0x3D);
      }
    } else if (r == 0x5C || r == 0x25) {
      parseChain(r, i + 1);
    } else if ((r == 0x3A || r == 0x3D || _isFullwidthSeparatorRune(r)) &&
        ((_isSecretAssignmentName(currentWord) &&
                namePrecededByQuote() &&
                jsonQuoteSeparatorAfter(i + 1)) ||
            (quotedSecretNameTail() &&
                i + 1 < runes.length &&
                ((r == 0x3D && runes[i + 1] == 0x3A) ||
                    (r == 0x3A && runes[i + 1] == 0x3D) ||
                    (r == 0xFF1D && runes[i + 1] == 0x3A) ||
                    (r == 0xFF1A && runes[i + 1] == 0x3D))))) {
      // Separator char trailing inside a quoted secret key
      // (`{"api_key:":"..."}`, `{"api_key=":"..."}`, fullwidth
      // `{"api_key：":"..."}`) or glued before the real separator
      // after the closing quote (`{"api_key"=:"..."}`): drop it.
      // A split comparison (`{"api_key" = = ...}`, `== ready`)
      // is a real separator and stays.
      i++;
    } else if (_isFullwidthSeparatorRune(r) && fullwidthSeparatorContext()) {
      emit(r == 0xFF1D ? 0x3D : 0x3A);
      i++;
    } else if (r == 0x20) {
      final spaced = spaceTrailingRun(i);
      if (spaced != null) {
        i = spaced.$2;
        if (spaced.$1 == 1 &&
            i < runes.length &&
            _isQuoteRune(runes[i]) &&
            schemeNameTail() &&
            !namePrecededByQuote() &&
            (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
          emit(0x20);
        } else if (spaced.$1 == 2 &&
            (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
          emit(0x20);
        } else if (spaced.$1 == 3) {
          emit(0x3D);
        }
        continue;
      }
      // A real space splitting a JSON quoted key name drops (or
      // becomes the two-word name's underscore); every other space
      // is ordinary text.
      final action = jsonKeySpaceAction(i);
      if (action == 1) {
        i = skipSpaceInvisible(i);
      } else if (action == 2) {
        emit(0x5F);
        i = skipSpaceInvisible(i);
      } else {
        emit(r);
        i++;
      }
    } else if (r == 0x2F && underscoreJoinAdjacency(i + 1)) {
      emit(0x5F);
      i++;
    } else if (r == 0x2F && slashJoinContext(i)) {
      i++;
    } else if (_isInvisibleRune(r)) {
      final spaced = spaceTrailingRun(i, invisible: true);
      if (spaced != null) {
        i = spaced.$2;
        if (spaced.$1 == 1 &&
            i < runes.length &&
            _isQuoteRune(runes[i]) &&
            schemeNameTail() &&
            !namePrecededByQuote() &&
            (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
          emit(0x20);
        } else if (spaced.$1 == 2 &&
            (out.isEmpty || (out.last != 0x20 && out.last != 0x09))) {
          emit(0x20);
        } else if (spaced.$1 == 3) {
          emit(0x3D);
        }
        continue;
      }
      var j = i;
      while (j < runes.length && _isInvisibleRune(runes[j])) {
        j++;
      }
      emitInvisibleRun(runes.sublist(i, j), j);
      i = j;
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
final _tokenLikeStripRe = RegExp(r'[._~+/-]+$');
final _tokenLikeCharRe = RegExp(r'[0-9._~+/-]');

bool _tokenLike(String value) {
  final core = value.replaceAll(_tokenLikeStripRe, '');
  return core.contains(_tokenLikeCharRe) || core.length >= 12;
}

/// A whole-line value that starts with a benign form and then carries
/// another assignment (`cvc: [redacted] card_number: 4111...`): leave
/// it for the later rules to redact the second secret, instead of
/// swallowing the line or letting the benign prefix shield it. A
/// benign prefix plus a bare secret tail has no later shape, so the
/// caller redacts the whole value.
final _benignPrefixRe = RegExp(
  r'^(?:\*{3,}|\[redacted\]|<redacted>|\.{2,}|…+|'
  r'none|null|nil|undefined|true|false)\s+(.+)$',
  caseSensitive: false,
);
final _assignmentRestRe = RegExp(
  r'[A-Za-z][A-Za-z0-9_-]*\s*(?:[:=]|[!<>]=)|authorization\s*:|bearer\s|basic\s',
  caseSensitive: false,
);

bool _benignPrefixWithAssignmentRest(String value) {
  final match = _benignPrefixRe.firstMatch(value);
  if (match == null) return false;
  return _assignmentRestRe.hasMatch(match[1]!);
}

/// Encoded shapes that can hide a candidate from [_hasCandidate]:
/// percent codes, backslash escapes and invisible runes (tab/newline
/// excluded: ordinary prose is full of them).
final _encodedTrigger = RegExp(
  r'%[0-9a-fA-F]{2}|\\(?:u\{[0-9a-fA-F]{1,6}\}|'
  r'u[0-9a-fA-F]{4}|x[0-9a-fA-F]{2}|[ntrbf]|[^\w\s])|'
  '[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F\u00A0\u00AD'
  '\u034F\u061C\u070F\u08E2\u115F\u1160\u1680\u17B4\u17B5'
  '\u180B-\u180F\u2000-\u200F\u2028-\u202E\u202F\u205F'
  '\u2060-\u206F\u2800\u3000\u3164\uFE00-\uFE0F\uFEFF\uFFA0'
  '\uFFFC\uFFF0\uFFF9-\uFFFB]',
  caseSensitive: false,
);

/// A quoted/bracket-delimited key shape whose name is split by
/// spaces/invisibles (`{"api_ke y":...}`, `{"tok en":...}`) can
/// hide every candidate needle; the shape itself is the trigger.
/// Bounded scan, benign quoted prose then decides by the rules
/// and stays byte-identical through the fidelity return.
final _jsonKeyShapeTrigger = RegExp('$_q[^\\n]{0,80}?$_q\\s*(?::|$_assignSep)');

final _cvcRe = RegExp(
  '\\b(cvc|cvv|pin|otp)(\\s*(?::|$_assignSep)\\s*)\\d{3,8}\\b',
  caseSensitive: false,
);
final _cardRe = RegExp(
  '\\b(card[_-]*number|cardNumber)(\\s*(?::|$_assignSep)\\s*)[0-9][0-9 ]{11,}[0-9]',
  caseSensitive: false,
);
final _basicLikeRe = RegExp(r'[0-9+/=]');
final _strongKeyRe = RegExp(
  r'api[_-]*key|api[_-]+secret|bearer[_-]+token|private|'
  r'signing|encryption|access[_-]+key|master[_-]+key|password|'
  r'pass[_-]+word|passwd|passphrase|pwd|token|credential|'
  r'client[_-]+secret|secret[_-]+key|session[_-]*id|'
  r'sessionId|jwt|otp|pin|cvc|cvv|card',
  caseSensitive: false,
);
final _urlTokenLikeRe = RegExp(r'[0-9_-]');

String redactSecrets(String input) {
  if (!_hasCandidate(input) &&
      !_encodedTrigger.hasMatch(input) &&
      !_jsonKeyShapeTrigger.hasMatch(input)) {
    return input;
  }
  final normalized = normalizeRedactionInput(input, aggressive: false);
  if (!_hasCandidate(normalized)) return input;
  var out = normalized.replaceAll(_privateKey, redactedMark);
  out = out.replaceAll(_token, redactedMark);
  out = out.replaceAllMapped(_cvcRe, (m) => '${m[1]}${m[2]}$redactedMark');
  out = out.replaceAllMapped(_cardRe, (m) => '${m[1]}${m[2]}$redactedMark');
  out = out.replaceAllMapped(_authorizationDigest, (match) {
    return _isSecretValue(match[2]!.trim())
        ? '${match[1]}$redactedMark'
        : match[0]!;
  });
  out = out.replaceAllMapped(_authorizationUnknown, (match) {
    // Unknown scheme or benign head plus tail: redact the tail,
    // keep the head. A wholly benign remainder stays.
    final tail = match[5]!;
    if (_isComparisonSep(match[1]!) &&
        !_quotedAfterComparison(match[1]!) &&
        (_isPlainWordValue(match[2]!) || _isBenignHead(match[2]!)) &&
        match[4]!.isEmpty &&
        match[6]!.isEmpty &&
        !match[3]!.runes.any(_isQuoteRune) &&
        _tailTokens(
          tail,
        ).every((token) => _isPlainWordValue(token) || _isBenignHead(token))) {
      return match[0]!;
    }
    if (_sepQuoteSpace(match[3]!) &&
        (_endsWithQuote(match[1]!) || _isGuardedBenignHead(match[2]!))) {
      // Closing quote plus prose (`Authorization: "***" denied`):
      // judge the head alone, never the prose tail.
      final head = match[2]!;
      if (_isBenignHead(head) || !_isSecretValue(head)) return match[0]!;
      return '${match[1]}$redactedMark${match[3]}${match[4]}'
          '$tail${match[6]}';
    }
    if (match[2]!.length > 16 &&
        _isPlainWordValue(match[2]!) &&
        !_tailHasCredentialLike(tail)) {
      // Long plain head plus plain prose: redact the head alone,
      // as the single-token Authorization rule did before the
      // head could consume a tail.
      return '${match[1]}$redactedMark${match[3]}${match[4]}'
          '$tail${match[6]}';
    }
    return _tailIsSecret(tail)
        ? '${match[1]}${match[2]}${match[3]}${match[4]}'
              '${_redactTailSpan(tail)}${match[6]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_authorization, (match) {
    final value = match[3]!;
    if (_isComparisonSep(match[1]!) &&
        !_quotedAfterComparison('${match[1]}${match[2] ?? ''}') &&
        _isPlainWordValue(value)) {
      return match[0]!;
    }
    if (!_isSecretValue(value)) return match[0]!;
    return '${match[1]}${match[2] ?? ''}$redactedMark';
  });
  // A comparison against a plain word (`api_key == ready-now`,
  // `Bearer == pending-review`) is a state check: the standalone
  // scheme rules must not redact the plain word before the
  // assignment comparison guard can see it. A secret behind the
  // plain words still redacts in the assignment rules below.
  bool comparisonPlain(Match match) =>
      _isComparisonSep(match[1]!) &&
      !_quotedAfterComparison(match[1]!) &&
      _isPlainWordValue(match[2]!);
  out = out.replaceAllMapped(_bearer, (match) {
    final value = match[2]!;
    // Anti-prose: "the bearer certificate is ready" stays intact.
    // A short tail still redacts when token-shaped (`Bearer abc123`,
    // `Bearer:abc123`); a short word-like tail is residual prose.
    return !comparisonPlain(match) && _tokenLike(value) && _isSecretValue(value)
        ? '${match[1]}$redactedMark${match[3]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_basic, (match) {
    final value = match[2]!;
    // Anti-prose for lowercase: "basic understanding" (no digit/+/=) stays.
    final base64Like =
        value.length % 4 != 1 &&
        (value.contains(_basicLikeRe) || value.length >= 16);
    return !comparisonPlain(match) && base64Like && _isSecretValue(value)
        ? '${match[1]}$redactedMark${match[3]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_schemeStandalone, (match) {
    final value = match[2]!;
    return !comparisonPlain(match) && _tokenLike(value) && _isSecretValue(value)
        ? '${match[1]}$redactedMark${match[3]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_schemePlainPipe, (match) {
    final tail = match[4]!;
    return _tailHasCredentialLike(tail)
        ? '${match[1]}${match[2]}${match[3]}${_redactTailSpan(tail)}${match[5]}'
        : match[0]!;
  });

  /// Scheme-headed value: redact the tail as part of the same span,
  /// however short (`api_key=Bearer ab12`), unless the tail itself
  /// is a benign form (`api_key=Bearer ***` stays).
  bool tailIsAssignmentLabel(String tail) {
    final first = tail.split(_tailSplitRe).first;
    return first.endsWith(':') &&
        _isSecretAssignmentName(first.substring(0, first.length - 1));
  }

  String schemeTail(Match match, String prefix, int base) {
    final tail = match[base + 3]!;
    if (tailIsAssignmentLabel(tail)) return match[0]!;
    return _tailIsSecret(tail)
        ? '$prefix${match[base]}${match[base + 1]}${match[base + 2]}'
              '${_redactTailSpan(tail)}${match[base + 4]}'
        : match[0]!;
  }

  /// Unknown-scheme / benign-head value: the whole span is
  /// consumed and the secret tail redacts, keeping the head like
  /// the Authorization unknown-scheme rule (`api_key=Custom
  /// [redacted]`, `api_key=*** [redacted]`), so redacted output
  /// stays idempotent. Benign only when the whole remainder is
  /// benign; a short prose tail means the head was the value.
  String headTail(
    Match match,
    String prefix,
    int base, {
    bool weakKey = false,
  }) {
    final head = match[base + 5]!;
    final tail = match[base + 8]!;
    if (tailIsAssignmentLabel(tail)) return match[0]!;
    final sep = match[base + 6]!;
    if (_sepQuoteSpace(sep) &&
        (_endsWithQuote(prefix) || _isGuardedBenignHead(head))) {
      // Closing quote plus prose (`api_key="***" denied`): judge
      // the head alone, never the prose tail. A quote-nempel tail
      // (`api_key=Custom"secret"`, `api_key="Custom"secret"`)
      // has no space after the quote and redacts the tail below.
      if (_isBenignHead(head) || !_isSecretValue(head)) return match[0]!;
      return '$prefix$redactedMark$sep${match[base + 7]}'
          '$tail${match[base + 9]}';
    }
    if (!weakKey &&
        head.length > 16 &&
        _isPlainWordValue(head) &&
        !_tailHasCredentialLike(tail)) {
      // Long plain head plus plain prose: judge the head alone,
      // as the plain-value alternative did before the head could
      // consume a tail.
      return _isSecretValue(head)
          ? '$prefix$redactedMark$sep${match[base + 7]}'
                '$tail${match[base + 9]}'
          : match[0]!;
    }
    final tailSecret = _tailIsSecret(tail);
    if (weakKey &&
        !tail
            .split(_tailSplitRe)
            .any((token) => _digitRe.hasMatch(token) || token.length >= 12)) {
      return match[0]!;
    }
    if (_isBenignHead(head)) {
      final redactTail =
          tailSecret && (!_isGuardedBenignHead(head) || _tailTokenLike(tail));
      return redactTail
          ? '$prefix$head${match[base + 6]}${match[base + 7]}'
                '${_redactTailSpan(tail)}${match[base + 9]}'
          : match[0]!;
    }
    if (tailSecret) {
      return '$prefix$head${match[base + 6]}${match[base + 7]}'
          '${_redactTailSpan(tail)}${match[base + 9]}';
    }
    if (tail.split(_tailSplitRe).every(_isBenignHead)) return match[0]!;
    if (_isSecretValue(head)) {
      return '$prefix$redactedMark${match[base + 6]}${match[base + 7]}'
          '$tail${match[base + 9]}';
    }
    return match[0]!;
  }

  /// [_valueAlt] dispatch: scheme at [base], head at base+5, plain
  /// value at base+10 (handled by the caller when null is returned).
  String? valueAlt(
    Match match,
    String prefix,
    int base, {
    bool weakKey = false,
  }) {
    if (match[base] != null) return schemeTail(match, prefix, base);
    if (match[base + 5] != null) {
      return headTail(match, prefix, base, weakKey: weakKey);
    }
    return null;
  }

  out = out.replaceAllMapped(_sensitiveHeader, (match) {
    final prefix = '${match[1]}${match[2]}';
    if (_comparisonBenignValue(
      match,
      match[2]!,
      3,
      quoted: _quotedAfterComparison(match[2]!),
    )) {
      return match[0]!;
    }
    return valueAlt(match, prefix, 3) ??
        (_isSecretValue(match[13]!) ? '$prefix$redactedMark' : match[0]!);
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
    if (_comparisonBenignValue(
      match,
      match[2]!,
      4,
      quoted: match[3]!.isNotEmpty,
    )) {
      return match[0]!;
    }
    return valueAlt(match, prefix, 4) ??
        (_isSecretValue(match[14]!) ? '$prefix$redactedMark' : match[0]!);
  }

  out = out.replaceAllMapped(_quotedAssigned, (match) {
    if (_benignPrefixWithAssignmentRest(match[4]!.trim())) {
      return match[0]!;
    }
    return _isSecretValue(match[4]!)
        ? '${match[1]}${match[2]}${match[3]}$redactedMark${match[5]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_envAssigned, assigned);
  out = out.replaceAllMapped(_assigned, assigned);
  String quotedKeyed(Match match) {
    final prefix = '${match[1]}${match[2]}${match[3]}';
    if (match[5] == null && _comparisonBenignValue(match, match[3]!, 7)) {
      return match[0]!;
    }
    final alt = valueAlt(match, prefix, 7);
    if (alt != null) return alt;
    final value = match[5] ?? match[17]!;
    if (_benignPrefixWithAssignmentRest(value.trim())) return match[0]!;
    return _isSecretValue(value)
        ? '$prefix${match[4] ?? ''}$redactedMark${match[6] ?? ''}'
        : match[0]!;
  }

  out = out.replaceAllMapped(_quotedKeyAssigned, quotedKeyed);
  String quotedKeyedAlt(Match match) {
    final prefix = '${match[1]}${match[2]}${match[3]}';
    if (_comparisonBenignValue(
      match,
      match[3]!,
      4,
      quoted: _quotedAfterComparison(match[3]!),
    )) {
      return match[0]!;
    }
    return valueAlt(match, prefix, 4) ??
        (_isSecretValue(match[14]!) ? '$prefix$redactedMark' : match[0]!);
  }

  out = out.replaceAllMapped(_quotedKeyAssignedAlt, quotedKeyedAlt);
  out = out.replaceAllMapped(_keyedInline, quotedKeyed);
  out = out.replaceAllMapped(_quotedKeyColon, quotedKeyed);
  out = out.replaceAllMapped(_keyed, (match) {
    final value = (match[5] ?? match[7]!).trim();
    if (_benignPrefixWithAssignmentRest(value)) return match[0]!;
    return _isSecretValue(value)
        ? '${match[1]}${match[2]}${match[3]}${match[4] ?? ''}'
              '$redactedMark${match[6] ?? ''}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_awsParams, (match) {
    final prefix = '${match[1]}${match[2]}';
    if (_comparisonBenignValue(match, match[2]!, 3)) {
      return match[0]!;
    }
    return valueAlt(match, prefix, 3) ??
        (_isSecretValue(match[13]!) ? '$prefix$redactedMark' : match[0]!);
  });
  out = out.replaceAllMapped(_keyedMidLine, (match) {
    final prefix = '${match[1]}${match[2]}${match[3]}';
    final strongKey = _strongKeyRe.hasMatch(match[1]!);
    // A scheme-headed value is a credential span whatever the key
    // strength (`secret: Bearer ab12`); the tail rule decides. A
    // head+tail span under a weak key needs a token-shaped tail, so
    // prose (`secret: rotate-weekly-please is our policy`) stays.
    final alt = valueAlt(match, prefix, 4, weakKey: !strongKey);
    if (alt != null) return alt;
    final value = match[14]!;
    final tokenLike = strongKey || value.contains(_digitRe);
    return tokenLike && _isSecretValue(value)
        ? '$prefix$redactedMark'
        : match[0]!;
  });
  // Plain words after a scheme/secret name cannot shield a
  // credential tail (`Bearer ready <secret>`,
  // `password ready <secret>`); the plain prose stays, only the
  // tail redacts. Runs late so assignment/header forms keep
  // their established output (`api_key=Bearer ready <secret>`
  // already redacted above).
  String plainTail(Match match) {
    final tail = match[4]!;
    // Percent-encoded prose (`hello%20world`) is not a credential
    // tail, matching the guarded benign-head rule.
    return _tailTokenLike(tail)
        ? '${match[1]}${match[2]}${match[3]}'
              '${_redactTailSpan(tail)}${match[5]}'
        : match[0]!;
  }

  out = out.replaceAllMapped(_schemePlainTail, plainTail);
  out = out.replaceAllMapped(_namePlainTail, plainTail);
  out = out.replaceAllMapped(
    _urlPassword,
    (match) => _isSecretValue(match[2]!)
        ? '${match[1]}$redactedMark${match[3]}'
        : match[0]!,
  );
  out = out.replaceAllMapped(_urlToken, (match) {
    final value = match[2]!;
    final tokenLike = value.contains(_urlTokenLikeRe);
    return tokenLike && _isSecretValue(value)
        ? '${match[1]}$redactedMark${match[3]}'
        : match[0]!;
  });
  out = out.replaceAllMapped(_queryParam, (match) {
    if (_comparisonBenignValue(match, match[1]!, 2)) {
      return match[0]!;
    }
    return valueAlt(match, match[1]!, 2) ??
        (_isSecretValue(match[12]!) ? '${match[1]}$redactedMark' : match[0]!);
  });
  out = out.replaceAllMapped(
    _queryLongParam,
    (match) =>
        _isSecretValue(match[2]!) ? '${match[1]}$redactedMark' : match[0]!,
  );
  // Fidelity: when nothing was secret, the original bytes stand —
  // a benign percent/quote/escape form that touched the normaliser
  // (`api_key=%2A%2A%2A`, `{\"api_key\":\"***\"}`) is not rewritten
  // into its decoded form.
  return out == normalized ? input : out;
}

/// Whether [input] still holds something [redactSecrets] would remove.
/// Redacted output never does: the check is the redaction itself.
bool containsSecret(String input) => redactSecrets(input) != input;
