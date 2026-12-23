//! Rust port of `lib/core/history/transcript_redaction.dart`.
//!
//! Same rules, same order, same `[redacted]` mark: known token prefixes,
//! secret-named assignments, Authorization headers, credentials in URLs and
//! private key blocks. The Dart original stays as the fallback for small
//! inputs and for platforms where the native library cannot load; this port
//! handles whole-transcript exports (the 2 MiB path that used to spawn a
//! Dart isolate). Parity is pinned by the unit tests below, which mirror
//! `test/transcript_redaction_test.dart` and the gateway shapes.

use fancy_regex::{Captures, Regex, RegexBuilder};
use std::sync::OnceLock;

const REDACTED: &str = "[redacted]";

/// Assignment/comparison separator: `=`, `==` (also split `= =`,
/// mixed fullwidth `= ＝`), `!=`, `>=`, `<=` (also split `! =`,
/// `!==`, `! ! =`, mixed fullwidth `！ =` / `! ＝`, unicode
/// `≠`/`≥`/`≤`). A comparison against a plain word is a benign
/// state check for every operator; a token-shaped or quoted
/// value still redacts with the operator preserved.
/// Gap between comparison operator chars: whitespace (including
/// Unicode spaces), invisible/format runes and astral forms
/// (`!` + ZWSP + `=`, `!` + NBSP + `=`, `!` + U+E0020 + `=`
/// are the same split comparison as `! =`; the benign plain
/// word stays, a secret redacts with the operator preserved).
const OP_GAP: &str = r"(?:\s|[\u{0}-\u{1f}\u{7f}-\u{9f}\u{ad}\u{34f}\u{61c}\u{70f}\u{8e2}\u{115f}\u{1160}\u{17b4}\u{17b5}\u{180b}-\u{180f}\u{200b}-\u{200f}\u{202a}-\u{202e}\u{2060}-\u{206f}\u{2800}\u{3164}\u{fe00}-\u{fe0f}\u{feff}\u{ffa0}\u{fffc}\u{fff0}\u{fff9}-\u{fffb}\u{e0001}\u{e0020}-\u{e007f}\u{e0100}-\u{e01ef}\u{1bca0}-\u{1bca3}\u{1d173}-\u{1d17a}])*";

const ASSIGN_SEP: &str = r"(?:(?:[!\u{ff01}](?:(?:\s|[\u{0}-\u{1f}\u{7f}-\u{9f}\u{ad}\u{34f}\u{61c}\u{70f}\u{8e2}\u{115f}\u{1160}\u{17b4}\u{17b5}\u{180b}-\u{180f}\u{200b}-\u{200f}\u{202a}-\u{202e}\u{2060}-\u{206f}\u{2800}\u{3164}\u{fe00}-\u{fe0f}\u{feff}\u{ffa0}\u{fffc}\u{fff0}\u{fff9}-\u{fffb}\u{e0001}\u{e0020}-\u{e007f}\u{e0100}-\u{e01ef}\u{1bca0}-\u{1bca3}\u{1d173}-\u{1d17a}])*[!\u{ff01}])?|[<>\u{ff1e}\u{ff1c}])(?:\s|[\u{0}-\u{1f}\u{7f}-\u{9f}\u{ad}\u{34f}\u{61c}\u{70f}\u{8e2}\u{115f}\u{1160}\u{17b4}\u{17b5}\u{180b}-\u{180f}\u{200b}-\u{200f}\u{202a}-\u{202e}\u{2060}-\u{206f}\u{2800}\u{3164}\u{fe00}-\u{fe0f}\u{feff}\u{ffa0}\u{fffc}\u{fff0}\u{fff9}-\u{fffb}\u{e0001}\u{e0020}-\u{e007f}\u{e0100}-\u{e01ef}\u{1bca0}-\u{1bca3}\u{1d173}-\u{1d17a}])*[=\u{ff1d}]+(?:(?:\s|[\u{0}-\u{1f}\u{7f}-\u{9f}\u{ad}\u{34f}\u{61c}\u{70f}\u{8e2}\u{115f}\u{1160}\u{17b4}\u{17b5}\u{180b}-\u{180f}\u{200b}-\u{200f}\u{202a}-\u{202e}\u{2060}-\u{206f}\u{2800}\u{3164}\u{fe00}-\u{fe0f}\u{feff}\u{ffa0}\u{fffc}\u{fff0}\u{fff9}-\u{fffb}\u{e0001}\u{e0020}-\u{e007f}\u{e0100}-\u{e01ef}\u{1bca0}-\u{1bca3}\u{1d173}-\u{1d17a}])*[=\u{ff1d}])*|=(?:(?:\s|[\u{0}-\u{1f}\u{7f}-\u{9f}\u{ad}\u{34f}\u{61c}\u{70f}\u{8e2}\u{115f}\u{1160}\u{17b4}\u{17b5}\u{180b}-\u{180f}\u{200b}-\u{200f}\u{202a}-\u{202e}\u{2060}-\u{206f}\u{2800}\u{3164}\u{fe00}-\u{fe0f}\u{feff}\u{ffa0}\u{fffc}\u{fff0}\u{fff9}-\u{fffb}\u{e0001}\u{e0020}-\u{e007f}\u{e0100}-\u{e01ef}\u{1bca0}-\u{1bca3}\u{1d173}-\u{1d17a}])*[=\u{ff1d}])*|[\u{2260}\u{2265}\u{2264}])";

const PREFIXES: &[&str] = &[
    "sk-[A-Za-z0-9_-](?:\\.?[A-Za-z0-9_-]){7,}",
    "ctx7sk-[A-Za-z0-9_-]{10,}",
    "ghp_[A-Za-z0-9]{8,}",
    "github_pat_[A-Za-z0-9_]{8,}",
    "gh[ousr]_[A-Za-z0-9]{10,}",
    "xapp-\\d+-[A-Za-z0-9-]{10,}",
    "xox[baprs]-[A-Za-z0-9-]{8,}",
    "AIza[A-Za-z0-9_-]{30,}",
    "GOCSPX-[A-Za-z0-9_-]{8,}",
    "ya29\\.(?:[a-z]\\.)?[A-Za-z0-9_-]{20,}",
    "AQ\\.[A-Za-z0-9_-]{40,}",
    "1//0[A-Za-z0-9_-]{20,}",
    "pplx-[A-Za-z0-9]{10,}",
    "fal_[A-Za-z0-9_-]{10,}",
    "fc-[A-Za-z0-9]{10,}",
    "bb_live_[A-Za-z0-9_-]{10,}",
    "gAAAA[A-Za-z0-9_=-]{20,}",
    "AKIA[A-Z0-9]{16}",
    "sk_live_[A-Za-z0-9]{10,}",
    "sk_test_[A-Za-z0-9]{10,}",
    "rk_live_[A-Za-z0-9]{10,}",
    "SG\\.[A-Za-z0-9_-]{10,}(?:\\.[A-Za-z0-9_-]{10,})?",
    "hf_[A-Za-z0-9]{10,}",
    "r8_[A-Za-z0-9]{10,}",
    "npm_[A-Za-z0-9]{10,}",
    "pypi-[A-Za-z0-9_-]{10,}",
    "do[op]_v1_[A-Za-z0-9]{10,}",
    "tvly-(?:(?:dev|prod)-)?[A-Za-z0-9]{10,}",
    "exa_[A-Za-z0-9]{10,}",
    "gsk_[A-Za-z0-9]{10,}",
    "syt_[A-Za-z0-9]{10,}",
    "xai-[A-Za-z0-9]{30,}",
    "ntn_[A-Za-z0-9]{10,}",
    "gl(?:pat|oas|dt|cbt|ptt|ft|imt|agent|soat|ffct|wt)-[A-Za-z0-9_-]{10,}",
    "glrtr?-[A-Za-z0-9_.-]{10,}",
    "glsa_[A-Za-z0-9]{10,}",
    "ASIA[A-Z0-9]{16}",
    "whsec_[A-Za-z0-9]{10,}",
    "sbp_[A-Za-z0-9]{10,}",
    "xoxe-[A-Za-z0-9-]{10,}",
    "eyJ[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}\\.[A-Za-z0-9_-]{10,}",
];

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
/// and quotes U+FF62, U+FF63, U+FE41, U+FE43, U+2034, U+2017).
const Q: &str = "[\"'`\u{201c}\u{201d}\u{2018}\u{2019}\u{201a}\u{201e}\u{ab}\u{bb}\u{2039}\u{203a}\u{300c}\u{300d}\u{300e}\u{300f}\u{ff02}\u{ff07}\u{201b}\u{ff40}\u{b4}\u{2032}\u{2bc}\u{2033}\u{2b9}\u{2bb}\u{2bd}\u{2035}\u{275b}\u{201f}\u{301d}\u{2036}\u{2037}\u{275c}\u{275d}\u{275e}\u{301e}\u{301f}\u{300a}\u{300b}\u{276e}\u{276f}\u{a78c}\u{a78d}\u{2c8}\u{2ca}\u{2cb}\u{275f}\u{2760}\u{27e8}\u{27e9}\u{27ea}\u{27eb}\u{3014}\u{3015}\u{3010}\u{3011}\u{ff3b}\u{ff3d}\u{3008}\u{3009}\u{3016}\u{3017}\u{3018}\u{3019}\u{301a}\u{301b}\u{27e6}\u{27e7}\u{ff08}\u{ff09}\u{ff5b}\u{ff5d}\u{ff62}\u{ff63}\u{fe41}\u{fe43}\u{2034}\u{2017}]";
const QCHARS: &str = "\"'`\u{201c}\u{201d}\u{2018}\u{2019}\u{201a}\u{201e}\u{ab}\u{bb}\u{2039}\u{203a}\u{300c}\u{300d}\u{300e}\u{300f}\u{ff02}\u{ff07}\u{201b}\u{ff40}\u{b4}\u{2032}\u{2bc}\u{2033}\u{2b9}\u{2bb}\u{2bd}\u{2035}\u{275b}\u{201f}\u{301d}\u{2036}\u{2037}\u{275c}\u{275d}\u{275e}\u{301e}\u{301f}\u{300a}\u{300b}\u{276e}\u{276f}\u{a78c}\u{a78d}\u{2c8}\u{2ca}\u{2cb}\u{275f}\u{2760}\u{27e8}\u{27e9}\u{27ea}\u{27eb}\u{3014}\u{3015}\u{3010}\u{3011}\u{ff3b}\u{ff3d}\u{3008}\u{3009}\u{3016}\u{3017}\u{3018}\u{3019}\u{301a}\u{301b}\u{27e6}\u{27e7}\u{ff08}\u{ff09}\u{ff5b}\u{ff5d}\u{ff62}\u{ff63}\u{fe41}\u{fe43}\u{2034}\u{2017}";
const TAIL_TOKEN: &str = "[^\\s'\",}&;`\u{201c}\u{201d}\u{2018}\u{2019}\u{201a}\u{201e}\u{ab}\u{bb}\u{2039}\u{203a}\u{300c}\u{300d}\u{300e}\u{300f}\u{ff02}\u{ff07}\u{201b}\u{ff40}\u{b4}\u{2032}\u{2bc}\u{2033}\u{2b9}\u{2bb}\u{2bd}\u{2035}\u{275b}\u{201f}\u{301d}\u{2036}\u{2037}\u{275c}\u{275d}\u{275e}\u{301e}\u{301f}\u{300a}\u{300b}\u{276e}\u{276f}\u{a78c}\u{a78d}\u{2c8}\u{2ca}\u{2cb}\u{275f}\u{2760}\u{27e8}\u{27e9}\u{27ea}\u{27eb}\u{3014}\u{3015}\u{3010}\u{3011}\u{ff3b}\u{ff3d}\u{3008}\u{3009}\u{3016}\u{3017}\u{3018}\u{3019}\u{301a}\u{301b}\u{27e6}\u{27e7}\u{ff08}\u{ff09}\u{ff5b}\u{ff5d}\u{ff62}\u{ff63}\u{fe41}\u{fe43}\u{2034}\u{2017}]+";
const TAIL_TOKEN_QUERY: &str = "[^&\\s#'\",}`\u{201c}\u{201d}\u{2018}\u{2019}\u{201a}\u{201e}\u{ab}\u{bb}\u{2039}\u{203a}\u{300c}\u{300d}\u{300e}\u{300f}\u{ff02}\u{ff07}\u{201b}\u{ff40}\u{b4}\u{2032}\u{2bc}\u{2033}\u{2b9}\u{2bb}\u{2bd}\u{2035}\u{275b}\u{201f}\u{301d}\u{2036}\u{2037}\u{275c}\u{275d}\u{275e}\u{301e}\u{301f}\u{300a}\u{300b}\u{276e}\u{276f}\u{a78c}\u{a78d}\u{2c8}\u{2ca}\u{2cb}\u{275f}\u{2760}\u{27e8}\u{27e9}\u{27ea}\u{27eb}\u{3014}\u{3015}\u{3010}\u{3011}\u{ff3b}\u{ff3d}\u{3008}\u{3009}\u{3016}\u{3017}\u{3018}\u{3019}\u{301a}\u{301b}\u{27e6}\u{27e7}\u{ff08}\u{ff09}\u{ff5b}\u{ff5d}\u{ff62}\u{ff63}\u{fe41}\u{fe43}\u{2034}\u{2017}]+";
const TAIL_TOKEN_AWS: &str = "[^,\\s'\",}&;`\u{201c}\u{201d}\u{2018}\u{2019}\u{201a}\u{201e}\u{ab}\u{bb}\u{2039}\u{203a}\u{300c}\u{300d}\u{300e}\u{300f}\u{ff02}\u{ff07}\u{201b}\u{ff40}\u{b4}\u{2032}\u{2bc}\u{2033}\u{2b9}\u{2bb}\u{2bd}\u{2035}\u{275b}\u{201f}\u{301d}\u{2036}\u{2037}\u{275c}\u{275d}\u{275e}\u{301e}\u{301f}\u{300a}\u{300b}\u{276e}\u{276f}\u{a78c}\u{a78d}\u{2c8}\u{2ca}\u{2cb}\u{275f}\u{2760}\u{27e8}\u{27e9}\u{27ea}\u{27eb}\u{3014}\u{3015}\u{3010}\u{3011}\u{ff3b}\u{ff3d}\u{3008}\u{3009}\u{3016}\u{3017}\u{3018}\u{3019}\u{301a}\u{301b}\u{27e6}\u{27e7}\u{ff08}\u{ff09}\u{ff5b}\u{ff5d}\u{ff62}\u{ff63}\u{fe41}\u{fe43}\u{2034}\u{2017}]+";
const PLAIN_VALUE: &str = "[^\\s'\"`\u{201c}\u{201d}\u{2018}\u{2019}\u{201a}\u{201e}\u{ab}\u{bb}\u{2039}\u{203a}\u{300c}\u{300d}\u{300e}\u{300f}\u{ff02}\u{ff07}\u{201b}\u{ff40}\u{b4}\u{2032}\u{2bc}\u{2033}\u{2b9}\u{2bb}\u{2bd}\u{2035}\u{275b}\u{201f}\u{301d}\u{2036}\u{2037}\u{275c}\u{275d}\u{275e}\u{301e}\u{301f}\u{300a}\u{300b}\u{276e}\u{276f}\u{a78c}\u{a78d}\u{2c8}\u{2ca}\u{2cb}\u{275f}\u{2760}\u{27e8}\u{27e9}\u{27ea}\u{27eb}\u{3014}\u{3015}\u{3010}\u{3011}\u{ff3b}\u{ff3d}\u{3008}\u{3009}\u{3016}\u{3017}\u{3018}\u{3019}\u{301a}\u{301b}\u{27e6}\u{27e7}\u{ff08}\u{ff09}\u{ff5b}\u{ff5d}\u{ff62}\u{ff63}\u{fe41}\u{fe43}\u{2034}\u{2017}]+";

/// Benign value heads: already-redacted forms, null-ish words and
/// env lookups. A benign head only stays benign when the WHOLE
/// remainder after it is benign.
const BENIGN_HEAD: &str = r#"(?:\*{3,}|\[redacted\]|<redacted>|\.{2,}|…+|(?:none|null|nil|undefined|true|false)|\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}|\{\{[A-Z_][A-Z0-9_.]*\}\}|<[A-Z_][A-Z0-9_-]*>|%[A-Z_][A-Z0-9_]*%|(?:os\.environ|os\.getenv|getenv|process\.env|import\.meta\.env|System\.getenv|Platform\.environment|env)(?:\[[^\]]*\]?|\.[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\)?)?|\([^)]*\)?)?)"#;

/// A plain prose letter, including accented Latin letters
/// (`café`, `résumé`, `über`): not a credential alphabet.
const LETTER: &str = "[A-Za-z\u{c0}-\u{d6}\u{d8}-\u{f6}\u{f8}-\u{ff}\u{100}-\u{17f}]";
const MARKS: &str = "[\u{300}-\u{36f}]*";

/// A plain prose word: letters joined by hyphen, underscore,
/// apostrophe, em/en dash, slash or plus between letters
/// (`ready-now`, `don't`, `ready—now`, `ready/now`, `ready+now`).
/// Built by `plain_word()` because it interpolates LETTER/MARKS.
fn plain_word() -> String {
    format!("{LETTER}+{MARKS}(?:[-_/'+’—–]{LETTER}+{MARKS})*")
}

/// Further tail tokens after the first: benign forms, token-shaped
/// tokens and plain prose words keep consuming the span, so plain
/// words cannot shield a secret behind them (`api_key == ready now
/// please <secret>`); a following assignment or header label is
/// never swallowed (the `[:=]` lookahead). Sentence punctuation
/// between tail words is part of the span for the same reason.
fn tail_next() -> String {
    format!(
        r#"(?:\*{{3,}}|\[redacted\]|<redacted>|\.{{2,}}|…+|none|null|nil|undefined|true|false|\$[A-Z_][A-Z0-9_]*|<[A-Z_][A-Z0-9_-]*>|%[A-Z_][A-Z0-9_]*%|[A-Za-z0-9._~+/-]*[0-9._~+/-][A-Za-z0-9._~+/-]*|{LETTER}{{12,}}|[(\[{{]?{})(?![A-Za-z0-9._~+/-])(?![ \t]*(?:[:=]|[!<>]{OP_GAP}[=＝]|[≠≥≤]))"#,
        plain_word()
    )
}

/// Separator between a value head/scheme and its tail, and between
/// tail words: whitespace including line breaks (a plain shield
/// across a transcript newline is still one span), an ellipsis/dot
/// run (`ready... <secret>`, `ready…… <secret>`), `&`/`&&`
/// (`ready & <secret>`, `ready | <secret>`; benign
/// `ready || denied` in a `==` comparison stays whole), em/en
/// dash, slash or plus, other sentence
/// punctuation runs, or an apostrophe between letters (`don't`).
/// A single sentence dot only separates with following whitespace
/// (a bare dot is member access: `process.env.GITHUB_TOKEN`).
fn tail_sep() -> String {
    format!(
        "(?:[ \\t\\r\\n]+(?:[&|/+—–\u{ff06}\u{ff5c}\u{ff0f}\u{ff0b}]+[ \\t\\r\\n]*)*|(?:[&|\u{ff06}\u{ff5c}]+[ \\t\\r\\n]*){{1,16}}|[,;!?:…|/+—–\u{ff06}\u{ff5c}\u{ff0f}\u{ff0b}\\])}}]+[ \\t\\r\\n]*|\\.{{2,}}[ \\t\\r\\n]*|\\.[ \\t\\r\\n]+|['’](?={LETTER}))"
    )
}

const SECRET_NAMES: &str = r#"(?:(?:secret|access|private|signing|encryption|master)[_-]+key|(?:token|secret)[_-]+value|api[_-]+secret|bearer[_-]+token|pwd|passphrase|pass[_-]+word|aws_secret_access_key|[a-z]+(?:Secret|Token|Password|Passphrase)|(?:private|signing|encryption|access|api|master|secret)Key|auth|session|jwt|session[_-]*id|sessionId|(?:[a-z0-9]+[_-]+)+(?:key|pass)|pass|otp|pin|(?:token|secret|auth)Value|(?:session|auth)[_-]+cookie|jsessionid|cvc|cvv|card[_-]*number|cardNumber|signature|(?:[a-z0-9]+[_-]+)*(?:api[_-]*key|api[_-]+secret|bearer[_-]+token|pass[_-]+word|(?:token|secret)[_-]+value|session[_-]*id|card[_-]*number|client[_-]+secret|token|secret|password|passwd|credentials?))"#;

fn tail_seq(token: &str) -> String {
    format!("{token}(?:{}{})*", tail_sep(), tail_next())
}

/// A following assignment/header label at the very start of a
/// tail is never part of the value span: the first tail token is
/// otherwise unrestricted, so a benign head at the end of a line
/// swallowed the next line's assignment whole. The label gets
/// its own match instead. Bare `:` labels are letters/`-`/`_`
/// only, so a token-shaped tail (`abc123:def456`) still
/// redacts; `=` labels need a value, so base64 padding
/// (`abc123==`) still redacts; a quoted label needs its closing
/// quote before `:` (a quoted secret `"abc:def123"` still
/// redacts), while a quote run before a label is a markdown
/// fence, not a quote pair.
fn tail_label_lookahead() -> String {
    format!(
        r#"(?!(?:[{{\[(][ \t]*)?(?:{Q}{{2,}}[A-Za-z_][A-Za-z0-9_-]{{0,63}}[ \t]*(?::|=|[!<>]{OP_GAP}[=＝])|{Q}+[A-Za-z_][A-Za-z0-9_-]{{0,63}}(?:{Q}[ \t]*(?::|=|[!<>]{OP_GAP}[=＝])|[ \t]*(?:=|[!<>]{OP_GAP}[=＝])[^\s=])|[A-Za-z_][A-Za-z0-9_-]{{0,63}}{Q}?[ \t]*(?:=|[!<>]{OP_GAP}[=＝])[^\s=]|[A-Za-z_][A-Za-z_-]{{0,63}}{Q}?[ \t]*:))"#
    )
}

/// A bare assignment/header label where a scheme value would
/// start (`Bearer<LF>api_key=...`, `Token<LF>note: ...`): the
/// label is the next assignment, not the credential.
fn label_value_lookahead() -> String {
    format!(
        r#"(?!(?:[A-Za-z_][A-Za-z0-9_-]{{0,63}}{Q}?[ \t]*(?:=|[!<>]{OP_GAP}[=＝])[^\s=]|[A-Za-z_][A-Za-z_-]{{0,63}}{Q}?[ \t]*:))"#
    )
}

/// Value alternatives shared by assignment/header/query/AWS rules.
/// Groups relative to the scheme group: scheme, separator, open
/// quote, tail, close quote, head, separator, open quote, tail,
/// close quote, plain value (11 groups). The head alternative is
/// an unknown scheme or a benign head followed by a tail: the
/// whole span is consumed so the tail cannot leak behind a head
/// the plain alternative would have judged alone. A long plain
/// head is a head too; handlers keep the head-alone outcome when
/// its tail is plain prose.
fn value_alt(token: &str, plain: &str) -> String {
    let tail = tail_seq(token);
    let sep = tail_sep();
    let plain_word = plain_word();
    let tail_label = tail_label_lookahead();
    format!(
        "(?:((?i:bearer|basic|token|apikey|api[_-]+key)(?:{ASSIGN_SEP}|:)?)({sep}|[ \\t\\r\\n]*(?:{Q}[ \\t\\r\\n]*)+){tail_label}({Q}*)({tail})({Q}*)|({BENIGN_HEAD}|[(\\[{{&|＆｜](?:{BENIGN_HEAD}|{plain_word})|{plain_word})({sep}|[ \\t\\r\\n]*(?:{Q}[ \\t\\r\\n]*)+){tail_label}({Q}*)({tail})({Q}*)|({plain}))"
    )
}

struct Rules {
    candidate: Regex,
    cvc: Regex,
    card: Regex,
    private_key: Regex,
    token: Regex,
    authorization: Regex,
    bearer: Regex,
    basic: Regex,
    scheme_standalone: Regex,
    scheme_plain_pipe: Regex,
    scheme_plain_tail: Regex,
    name_plain_tail: Regex,
    sensitive_header: Regex,
    cookie_header: Regex,
    authorization_digest: Regex,
    authorization_unknown: Regex,
    keyed_inline: Regex,
    quoted_assigned: Regex,
    quoted_key_assigned: Regex,
    quoted_key_assigned_alt: Regex,
    quoted_key_colon: Regex,
    json_key_shape: Regex,
    url_token: Regex,
    query_long_param: Regex,
    env_assigned: Regex,
    assigned: Regex,
    keyed: Regex,
    url_password: Regex,
    aws_params: Regex,
    keyed_mid_line: Regex,
    query_param: Regex,
    benign_value: Regex,
    benign_head_re: Regex,
}

fn build(pattern: &str, what: &str) -> Regex {
    // Whole exports are up to 2 MiB; the default backtrack budget is sized
    // for small inputs and the lazy env-name rule exhausts it.
    RegexBuilder::new(pattern)
        .backtrack_limit(100_000_000)
        .build()
        .expect(what)
}

fn rules() -> &'static Rules {
    static RULES: OnceLock<Rules> = OnceLock::new();
    RULES.get_or_init(|| {
        let token_pattern = format!(
            "(?<![A-Za-z0-9_-])(?:{})(?![A-Za-z0-9_-])",
            PREFIXES.join("|")
        );
        Rules {
            candidate: build(r#"(?i)key|token|secret|passw|pass|otp|pin|cvc|cvv|card|signature|code|credential|authorization|bearer|basic|cookie|api|tok|secr|cred|sess|priv|clie|sign|encr|x-api|pwd|auth|session|jwt|session[_-]?id|sessionId|sig|passphrase|://|PRIVATE KEY|sk-|sk_|gh[pousr]_|github_pat_|xox|xapp-|AIza|AKIA|ASIA|ya29\.|GOCSPX-|hf_|npm_|pypi-|gl[a-z]+-|glsa_|gAAAA|SG\.|AQ\.|1//0|pplx-|fal_|fc-|bb_live_|rk_live_|r8_|do[op]_v1_|tvly-|exa_|gsk_|syt_|xai-|ntn_|eyj|whsec_|sbp_"#, "candidate pattern"),
            cvc: build(
                &format!(r#"(?i)\b(cvc|cvv|pin|otp)(\s*(?::|{ASSIGN_SEP})\s*)\d{{3,8}}\b"#),
                "cvc pattern",
            ),
            card: build(
                &format!(r#"(?i)\b(card[_-]*number|cardNumber)(\s*(?::|{ASSIGN_SEP})\s*)[0-9][0-9 ]{{11,}}[0-9]"#),
                "card pattern",
            ),
            private_key: build(r#"-----BEGIN[\s\x00-\x1F\x7F-\x9F]*(?:[A-Z0-9]+[\s\x00-\x1F\x7F-\x9F]*)*?PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY(?:[\s\x00-\x1F\x7F-\x9F]*BLOCK)?[\s\x00-\x1F\x7F-\x9F]*-----[\s\S]*?(?:-----END[\s\x00-\x1F\x7F-\x9F]*(?:[A-Z0-9]+[\s\x00-\x1F\x7F-\x9F]*)*?PRIVATE[\s\x00-\x1F\x7F-\x9F]*KEY(?:[\s\x00-\x1F\x7F-\x9F]*BLOCK)?[\s\x00-\x1F\x7F-\x9F]*-----|$)"#, "private_key pattern"),
            token: build(&token_pattern, "token pattern"),
            // Leading quote run bounded ({0,16}): unbounded, it is
            // retried at every delimiter of a nested run and rescans
            // the rest each time (quadratic). Run after the word
            // stays unbounded so Authorization<run>: still redacts.
            authorization: build(&format!(r#"(?i)((?:{Q}{{0,16}}authorization{Q}*\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*))((?:bearer|basic|token|apikey|api[_-]+key)(?:\s+|\s*(?::|{ASSIGN_SEP})\s*|(?:\s*{Q}\s*)+))?(?:{Q}\s*)*{label}([^\s'\"{QCHARS}]+)(?![A-Za-z0-9._~+/-])(?!(?:[ ]+|{Q}[ ]*|[ ]+{Q}[ ]*)(?:\[redacted\]|[A-Za-z0-9._~+/-]{{16,}})|[ ]+{plain_word}(?:[ ]+{plain_word}){{0,7}}[ ]*(?:\|\|?|\u{{FF5C}}+)[ ]*\[redacted\])"#, label = label_value_lookahead(), plain_word = plain_word()), "authorization pattern"),
            bearer: build(&format!(r#"(?i)\b(Bearer(?:\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*|\s+(?:{Q}\s*)*|(?:{Q}\s*)+)){label}([A-Za-z0-9._~+/-]{{4,}}(?::[A-Za-z0-9._~+/-]+)*=*)({Q}*)"#, label = label_value_lookahead()), "bearer pattern"),
            basic: build(&format!(r#"(?i)\b(basic(?:\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*|\s+(?:{Q}\s*)*|(?:{Q}\s*)+))([A-Za-z0-9+/]{{4,}}={{0,2}})({Q}*)"#), "basic pattern"),
            scheme_standalone: build(&format!(r#"(?i)\b((?:token|apikey|api[_-]+key)(?:\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*|\s+(?:{Q}\s*)*|(?:{Q}\s*)+)){label}([A-Za-z0-9._~+/-]{{4,}}(?::[A-Za-z0-9._~+/-]+)*=*)({Q}*)"#, label = label_value_lookahead()), "scheme_standalone pattern"),
            scheme_plain_pipe: build(&format!(r#"(?i)\b((?:bearer|basic|token|apikey|api[_-]+key)\s+)({plain_word}(?:[ \t]+{plain_word}){{0,7}})(\s*(?:\|\|?|\u{{FF5C}}+)\s*){tail_label}({tail})({Q}*)"#, plain_word = plain_word(), tail_label = tail_label_lookahead(), tail = tail_seq(TAIL_TOKEN)), "scheme_plain_pipe pattern"),
            // Standalone scheme / bare secret name plus plain words
            // plus a credential tail (`Bearer ready <secret>`,
            // `password ready <secret>`): plain words stay, the
            // secret behind them cannot hide. Also where a wrapped
            // structural segment lands after normalisation
            // (`Bearer";" ready <secret>` -> `Bearer ready <secret>`).
            scheme_plain_tail: build(&format!(r#"(?i)\b((?:bearer|basic|token|apikey|api[_-]+key)(?:\s+|\s*(?::|{ASSIGN_SEP})\s*|(?:\s*{Q}\s*)+))((?:{plain_word}|{BENIGN_HEAD})(?:[ \t\r\n]+(?:{plain_word}|{BENIGN_HEAD})){{0,7}})({tail_sep}){tail_label}({tail})({Q}*)"#, plain_word = plain_word(), tail_sep = tail_sep(), tail_label = tail_label_lookahead(), tail = tail_seq(TAIL_TOKEN)), "scheme_plain_tail pattern"),
            name_plain_tail: build(&format!(r#"(?i)(?<![A-Za-z0-9_-])((?:{SECRET_NAMES}|authorization|api[ ]key|private[ ]key|master[ ]key|secret[ ]key|client[ ]secret|access[ ]token|token[ ]value|bearer[ ]token)\s+)((?:{plain_word}|{BENIGN_HEAD})(?:[ \t\r\n]+(?:{plain_word}|{BENIGN_HEAD})){{0,7}})({tail_sep}){tail_label}({tail})({Q}*)"#, plain_word = plain_word(), tail_sep = tail_sep(), tail_label = tail_label_lookahead(), tail = tail_seq(TAIL_TOKEN)), "name_plain_tail pattern"),
            sensitive_header: build(&format!(r#"(?i)\b(x[_-]+api[_-]+key|x[_-]+auth[_-]+token|api[_-]+key|apikey|proxy[_-]+authorization|x[_-]+[a-z_-]*auth[a-z_-]*)(\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*){}"#, value_alt(TAIL_TOKEN, PLAIN_VALUE)), "sensitive_header pattern"),
            cookie_header: build(&format!(r#"(?i)\b(cookie|set[_-]+cookie)(\s*(?::|{ASSIGN_SEP})\s*)([^\n]*=[^\n]*)"#), "cookie_header pattern"),
            authorization_digest: build(&format!(r#"(?i)((?:{Q}{{0,16}}authorization{Q}*\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*digest(?:\s+|\s*(?::|{ASSIGN_SEP})\s*|(?:{Q}\s*)+)))([^\n]+)"#), "authorization_digest pattern"),
            authorization_unknown: build(&format!(r#"(?i)(authorization\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*)((?!(?:bearer|basic|token|apikey|api[_-]+key|digest)(?:\s|{Q})){BENIGN_HEAD}|[(\[{{&|\u{{ff06}}\u{{ff5c}}](?:{BENIGN_HEAD}|{plain_word})|{plain_word})({tail_sep}|[ \t\r\n]*(?:{Q}[ \t\r\n]*)+){tail_label}({Q}*)({tail})({Q}*)"#, plain_word = plain_word(), tail_sep = tail_sep(), tail = tail_seq(TAIL_TOKEN), tail_label = tail_label_lookahead()), "authorization_unknown pattern"),
            keyed_inline: build(&format!(r#"(?i)([{{,]\s*{Q})({SECRET_NAMES})({Q}\s*(?::|{ASSIGN_SEP})\s*)(?:({Q})((?:(?!\4).)+)({Q})|{})"#, value_alt(TAIL_TOKEN, TAIL_TOKEN)), "keyed_inline pattern"),
            quoted_assigned: build(&format!(r#"(?i)(?<![A-Za-z0-9_-])({SECRET_NAMES})(\s*{ASSIGN_SEP}\s*)({Q})((?:(?!\3).)+)({Q})"#), "quoted_assigned pattern"),
            quoted_key_assigned: build(&format!(r#"(?i)({Q})({SECRET_NAMES})({Q}\s*{ASSIGN_SEP}\s*)(?:({Q})((?:(?!\4).)+)({Q})|{})"#, value_alt(TAIL_TOKEN, TAIL_TOKEN)), "quoted_key_assigned pattern"),
            quoted_key_assigned_alt: build(&format!(r#"(?i)({Q})({SECRET_NAMES})({Q}\s*{ASSIGN_SEP}\s*{Q}*){}"#, value_alt(TAIL_TOKEN, TAIL_TOKEN)), "quoted_key_assigned_alt pattern"),
            quoted_key_colon: build(&format!(r#"(?i)({Q})({SECRET_NAMES})({Q}\s*:\s*)(?:({Q})((?:(?!\4).)+)({Q})|{})"#, value_alt(TAIL_TOKEN, TAIL_TOKEN)), "quoted_key_colon pattern"),
            json_key_shape: build(&format!(r#"{Q}[^\n]{{0,80}}?{Q}\s*(?::|{ASSIGN_SEP})"#), "json_key_shape pattern"),
            url_token: build("(://)([A-Za-z0-9._~+/-]{16,})(@)", "url_token pattern"),
            query_long_param: build(&format!(r#"(?i)([?&](?:key|code)\s*{ASSIGN_SEP}\s*)([A-Za-z0-9._~+/-]{{16,}})"#), "query_long_param pattern"),
            env_assigned: build(&format!(r#"(?<![A-Za-z0-9_])([A-Z0-9_-]{{0,50}}?(?:API[_-]*KEY|TOKEN|SECRET|PASSWORD|PASS[_-]*WORD|PASSWD|CREDENTIAL)[A-Z0-9_-]{{0,50}})(\s*{ASSIGN_SEP}\s*)({Q}*){}"#, value_alt(TAIL_TOKEN, PLAIN_VALUE)), "env_assigned pattern"),
            assigned: build(&format!(r#"(?i)(?<![A-Za-z0-9_-])({SECRET_NAMES})(\s*{ASSIGN_SEP}\s*)({Q}*){}"#, value_alt(TAIL_TOKEN, PLAIN_VALUE)), "assigned pattern"),
            keyed: build(&format!(r#"(?i)(?m)^([ \t]*[-{{,]?[ \t]*{Q}?)({SECRET_NAMES})({Q}?\s*:\s*)({Q}*){}"#, value_alt(TAIL_TOKEN, TAIL_TOKEN)), "keyed pattern"),
            url_password: build("(://[^/\\s:@]+:)([^@\\s/]+)(@)", "url_password pattern"),
            aws_params: build(&format!(r#"(?i)\b(Credential|Signature)(\s*{ASSIGN_SEP}\s*){}"#, value_alt(TAIL_TOKEN_AWS, r#"[^,\s]+"#)), "aws_params pattern"),
            keyed_mid_line: build(&format!(r#"(?i)(?<![A-Za-z0-9_-])({SECRET_NAMES})(\s*:\s*)({Q}*){}"#, value_alt(TAIL_TOKEN, TAIL_TOKEN)), "keyed_mid_line pattern"),
            query_param: build(&format!(r#"(?i)([?&](?:access[_-]+token|refresh[_-]+token|id[_-]+token|token|api[_-]*key|api[_-]+secret|bearer[_-]+token|auth|session|jwt|session[_-]*id|sessionId|client[_-]+secret|password|pass[_-]+word|secret|signature|sig)\s*{ASSIGN_SEP}\s*){}"#, value_alt(TAIL_TOKEN_QUERY, r#"[^&\s#]+"#)), "query_param pattern"),
            benign_value: build(r#"(?i)^(?:(?:\*{3,}|\[redacted\]|<redacted>|\.{2,}|…+|(?:none|null|nil|undefined|true|false)|\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}?|\{\{[A-Z_][A-Z0-9_.]*\}?\}?|<[A-Z_][A-Z0-9_-]*>|%[A-Z_][A-Z0-9_]*%|[^\w\s]{0,4}(?:\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}?|\{\{[A-Z_][A-Z0-9_.]*\}?\}?|<[A-Z_][A-Z0-9_-]*>|%[A-Z_][A-Z0-9_]*%)|(?:bearer|basic|token|apikey|api[_-]+key)\s+(?:\*{3,}|\[redacted\]|<redacted>|\$[A-Z_][A-Z0-9_]*|\$\{[A-Z_][A-Z0-9_]*\}?))[,;.!?)\]}>]*$|(?:os\.environ|os\.getenv|getenv|process\.env|import\.meta\.env|System\.getenv|Platform\.environment|env)(?:\[[^\]]*\]?|\.[A-Za-z_][A-Za-z0-9_]*(?:\([^)]*\)?)?|\([^)]*\)?)?[,;.)\]}]*$)"#, "benign_value pattern"),
            benign_head_re: build(&format!(r#"(?i)^{BENIGN_HEAD}$"#), "benign_head pattern"),
        }
    })
}

fn is_secret_value(rules: &Rules, value: &str) -> bool {
    if value.encode_utf16().count() < 4 {
        return false;
    }
    // $S3cr3t... is a secret wearing a $VAR costume (Dart parity).
    if value.starts_with(['$', '<', '{'])
        && value.chars().any(|c| c.is_ascii_lowercase())
        && value.chars().any(|c| c.is_ascii_digit())
        && !value.contains('_')
    {
        return true;
    }
    !rules.benign_value.is_match(value).unwrap_or(false)
}

fn is_benign_head(rules: &Rules, head: &str) -> bool {
    if rules.benign_value.is_match(head).unwrap_or(false)
        || rules.benign_head_re.is_match(head).unwrap_or(false)
    {
        return true;
    }
    // A leading ASCII bracket is punctuation around the form
    // (`(***`, `([redacted]`), not part of it.
    if head.len() > 1 && head.starts_with(['(', '[', '{']) {
        let core = &head[1..];
        return rules.benign_value.is_match(core).unwrap_or(false)
            || rules.benign_head_re.is_match(core).unwrap_or(false);
    }
    false
}

/// Whether `sep` is a comparison (`==`, `!=`, `>=`, `<=`, also
/// split `= =`/`! =`, fullwidth and unicode forms): comparing a
/// secret name against a plain word (`access token == ready`,
/// `api_key != ready`) is a state check, not a credential
/// assignment. Token-shaped and quoted values still redact, with
/// the operator preserved.
fn is_comparison_sep(sep: &str) -> bool {
    // Split forms carry arbitrary whitespace, Unicode spaces or
    // invisible runes between the operator chars (`!  =`, `!\t=`,
    // `!\n=`, `! ! =`, `!` + NBSP/ZWSP + `=`) and may mix ASCII
    // with fullwidth (`！ =`, `! ＝`, `= ＝`): strip the gap,
    // then any operator char before an `=`/`＝`, a unicode
    // operator, or two `=`/`＝` is a comparison.
    let compact: String = sep
        .chars()
        .filter(|c| !c.is_whitespace() && !is_invisible(*c as u32))
        .collect();
    let chars: Vec<char> = compact.chars().collect();
    chars.windows(2).any(|w| {
        (matches!(w[0], '!' | '<' | '>' | '！' | '＞' | '＜') && matches!(w[1], '=' | '＝'))
            || (matches!(w[0], '=' | '＝') && matches!(w[1], '=' | '＝'))
    }) || compact.contains(['≠', '≥', '≤'])
}

fn is_plain_word_value(value: &str) -> bool {
    // Sentence punctuation around the word is not part of it
    // (`ready!`, `ready?`, `ready:`, `ready…`, `(ready)`), and a
    // hyphen/underscore/apostrophe/em-dash/slash/plus between
    // letters is prose (`ready-now`, `don't`, `ready—now`,
    // `ready/now`), as are accented letters (`café`). Digits and
    // other symbols stay token-shaped.
    let core = value
        .trim_end_matches([
            ',', ';', '.', '!', '?', ':', '…', '&', '|', '/', '+', '—', '–', '＆', '｜', '／',
            '＋', ')', ']', '}',
        ])
        .trim_start_matches(['(', '[', '{', '&', '|', '＆', '｜']);
    !core.is_empty()
        && core.split(['-', '_', '\'', '’', '—', '–', '/', '+']).all(|part| {
            !part.is_empty()
                && part.chars().next().is_some_and(|c| {
                    c.is_ascii_alphabetic()
                        || matches!(c as u32, 0xC0..=0xD6 | 0xD8..=0xF6 | 0xF8..=0xFF | 0x100..=0x17F)
                })
                && part.chars().all(|c| {
                    c.is_ascii_alphabetic()
                        || matches!(
                            c as u32,
                            0xC0..=0xD6 | 0xD8..=0xF6 | 0xF8..=0xFF | 0x100..=0x17F | 0x300..=0x36F
                        )
                })
        })
}

/// Tail tokens split on spaces and on the sentence punctuation
/// that can separate them (`now,please`, `now; please`).
fn tail_tokens(tail: &str) -> Vec<&str> {
    tail.split(|c| {
        matches!(
            c,
            ' ' | '\t'
                | '\r'
                | '\n'
                | ','
                | ';'
                | '.'
                | '!'
                | '?'
                | ':'
                | '…'
                | '&'
                | '|'
                | '/'
                | '+'
                | '—'
                | '–'
                | '＆'
                | '｜'
                | '／'
                | '＋'
                | '\''
                | '’'
                | ')'
                | ']'
                | '}'
        )
    })
    .filter(|token| !token.is_empty())
    .collect()
}

/// Whether a quote rune sits after the last `=` of `sep`: the value
/// was quoted (`Authorization == "ready"`), so the comparison is a
/// credential comparison. Quotes around the name sit before the `=`.
fn quoted_after_comparison(sep: &str) -> bool {
    match sep.rfind(['=', '＝', '≠', '≥', '≤']) {
        Some(eq) => sep[eq + sep[eq..].chars().next().unwrap().len_utf8()..]
            .chars()
            .any(|c| is_quote_rune(c as u32)),
        None => false,
    }
}

/// A comparison against a plain word (`api_key == ready-now`,
/// `Bearer == pending-review`) is a state check: standalone scheme
/// rules must not redact the plain word first.
fn comparison_plain(caps: &Captures) -> bool {
    is_comparison_sep(group(caps, 1))
        && !quoted_after_comparison(group(caps, 1))
        && is_plain_word_value(group(caps, 2))
}

/// Whether a value-alt match (scheme at `base`, head at base+5,
/// plain value at base+10) under a comparison separator is a benign
/// state check with its following words intact, for every secret
/// name. Token-shaped tails and quoted values still redact.
fn comparison_benign_value(
    rules: &Rules,
    caps: &Captures,
    sep: &str,
    base: usize,
    quoted: bool,
) -> bool {
    if quoted || !is_comparison_sep(sep) {
        return false;
    }
    if caps.get(base + 10).is_some() {
        return is_plain_word_value(group(caps, base + 10));
    }
    let scheme = caps.get(base).is_some();
    let head = group(caps, base + 5);
    if !scheme && caps.get(base + 5).is_none() {
        return false;
    }
    if caps.get(base + 5).is_some() && !is_plain_word_value(head) && !is_benign_head(rules, head) {
        return false;
    }
    let value_sep = group(caps, if scheme { base + 1 } else { base + 6 });
    let open_quote = group(caps, if scheme { base + 2 } else { base + 7 });
    let close_quote = group(caps, if scheme { base + 4 } else { base + 9 });
    if !open_quote.is_empty()
        || !close_quote.is_empty()
        || value_sep.chars().any(|c| is_quote_rune(c as u32))
    {
        return false;
    }
    let tail = group(caps, if scheme { base + 3 } else { base + 8 });
    tail_tokens(tail)
        .iter()
        .all(|token| is_plain_word_value(token) || is_benign_head(rules, token))
}

fn tail_is_secret(rules: &Rules, tail: &str) -> bool {
    tail.split([' ', '\t', '\r', '\n'])
        .any(|token| is_secret_value(rules, token))
}

/// Whether a tail holds a credential-like token (token-shaped and
/// secret-valued, or a long plain word), as opposed to plain
/// prose. A long plain head with a plain tail keeps the old
/// head-alone outcome instead of redacting the prose tail.
fn tail_has_credential_like(rules: &Rules, tail: &str) -> bool {
    tail_tokens(tail).iter().any(|token| {
        if is_benign_head(rules, token) {
            return false;
        }
        let core = token
            .trim_end_matches([
                ',', ';', '.', '!', '?', ':', '…', '&', '|', '/', '+', '—', '–', '＆', '｜', '／',
                '＋', ')', ']', '}',
            ])
            .trim_start_matches(['(', '[', '{', '&', '|', '＆', '｜']);
        (!is_plain_word_value(token) && is_secret_value(rules, token))
            || (is_plain_word_value(token) && core.len() >= 12)
    })
}

/// Redact a tail span up to its last credential-like token,
/// preserving plain prose after it (`Custom <secret> denied` ->
/// `Custom [redacted] denied`). Plain words before the secret are
/// part of the span: they cannot shield it. A token is
/// credential-like when it is the first tail token and
/// secret-valued, token-shaped, or a long plain word (>= 12).
fn redact_tail_span(rules: &Rules, tail: &str) -> String {
    // A pipe is a clause boundary: plain/scheme words before it
    // stay, only the secret behind it redacts
    // (`certificate | <secret>`, `Custom certificate | <secret>`).
    // Plain words after the pipe still cannot shield the secret
    // (`certificate | plain <secret>` -> `certificate | [redacted]`).
    // No credential behind the pipe: the whole tail is the plain
    // clause (`certificate | denied`, `certificate | [redacted]`
    // after the standalone pipe rule already redacted it).
    if let Some(pipe_at) = tail.find(['|', '｜']) {
        let mut pipe_end = pipe_at + tail[pipe_at..].chars().next().unwrap().len_utf8();
        if tail[pipe_at..].starts_with("||") {
            pipe_end += 1;
        } else if tail[pipe_at..].starts_with('｜') {
            while tail[pipe_end..].starts_with('｜') {
                pipe_end += '｜'.len_utf8();
            }
        }
        let rest_at = pipe_end
            + tail[pipe_end..]
                .chars()
                .take_while(|c| c.is_whitespace())
                .map(|c| c.len_utf8())
                .sum::<usize>();
        if rest_at < tail.len()
            && tail_tokens(&tail[..rest_at])
                .iter()
                .all(|token| is_plain_word_value(token) || is_benign_head(rules, token))
        {
            if !tail_has_credential_like(rules, &tail[rest_at..]) {
                return tail.to_string();
            }
            return format!(
                "{}{}",
                &tail[..rest_at],
                redact_tail_span(rules, &tail[rest_at..])
            );
        }
    }
    let tokens: Vec<&str> = tail.split([' ', '\t', '\r', '\n']).collect();
    let mut last: Option<usize> = None;
    let mut last_end = 0usize;
    let mut pos = 0usize;
    for (i, token) in tokens.iter().enumerate() {
        let start = tail[pos..].find(token).map(|off| pos + off).unwrap_or(pos);
        let end = start + token.len();
        pos = end;
        if is_benign_head(rules, token) {
            continue;
        }
        let core = token
            .trim_end_matches([
                ',', ';', '.', '!', '?', ':', '…', '&', '|', '/', '+', '—', '–', '＆', '｜', '／',
                '＋', ')', ']', '}',
            ])
            .trim_start_matches(['(', '[', '{', '&', '|', '＆', '｜']);
        let credential_like = (i == 0 && is_secret_value(rules, token))
            || (!is_plain_word_value(token) && is_secret_value(rules, token))
            || (is_plain_word_value(token) && core.len() >= 12);
        if credential_like {
            last = Some(i);
            let lead_len = token.len()
                - token
                    .trim_start_matches(['(', '[', '{', '&', '|', '＆', '｜'])
                    .len();
            last_end = (start + lead_len + core.len()).min(end);
        }
    }
    if last.is_none() {
        // No credential-like token: redact the first token only,
        // keep the prose after it.
        let first = tokens.first().copied().unwrap_or("");
        let (core, lead_len) = if is_benign_head(rules, first) {
            (first, 0)
        } else {
            (
                first
                    .trim_end_matches([
                        ',', ';', '.', '!', '?', ':', '…', '&', '|', '/', '+', '—', '–', '＆',
                        '｜', '／', '＋', ')', ']', '}',
                    ])
                    .trim_start_matches(['(', '[', '{', '&', '|', '＆', '｜']),
                first.len()
                    - first
                        .trim_start_matches(['(', '[', '{', '&', '|', '＆', '｜'])
                        .len(),
            )
        };
        let end = lead_len + core.len();
        if end >= tail.len() {
            return REDACTED.to_string();
        }
        return format!("{REDACTED}{}", &tail[end..]);
    }
    if last_end >= tail.len() {
        return REDACTED.to_string();
    }
    format!("{REDACTED}{}", &tail[last_end..])
}

/// Percent-encoded prose (`hello%20world`) is not a secret tail.
fn is_percent_prose(token: &str) -> bool {
    if !token.contains('%') {
        return false;
    }
    let mut decoded = token.to_string();
    for _ in 0..3 {
        let bytes = decoded.as_bytes();
        let mut next = String::new();
        let mut i = 0;
        let mut changed = false;
        while i < bytes.len() {
            if bytes[i] == b'%'
                && i + 2 < bytes.len()
                && (bytes[i + 1] as char).is_ascii_hexdigit()
                && (bytes[i + 2] as char).is_ascii_hexdigit()
            {
                let code = u8::from_str_radix(&decoded[i + 1..i + 3], 16).unwrap_or(b'%');
                next.push(code as char);
                i += 3;
                changed = true;
            } else {
                next.push(bytes[i] as char);
                i += 1;
            }
        }
        decoded = next;
        if !changed {
            break;
        }
    }
    !decoded.is_empty()
        && decoded
            .split(' ')
            .all(|word| !word.is_empty() && word.chars().all(|c| c.is_ascii_alphabetic()))
}

fn tail_token_like(tail: &str) -> bool {
    tail.split([' ', '\t', '\r', '\n'])
        .any(|token| !is_percent_prose(token) && token_like(token))
}

/// Benign heads that are code forms or our own mark: only a
/// token-shaped tail after them is a second secret.
fn is_guarded_benign_head(raw_head: &str) -> bool {
    let head = if raw_head.len() > 1 && raw_head.starts_with(['(', '[', '{']) {
        &raw_head[1..]
    } else {
        raw_head
    };
    raw_head == REDACTED
        || raw_head.starts_with('{')
        || head == REDACTED
        || head.starts_with('$')
        || head.starts_with('{')
        || (head.starts_with('<') && head != "<redacted>")
        || head.starts_with('%')
        || head.starts_with("os.")
        || head.starts_with("process.")
        || head.starts_with("import.")
        || head.starts_with("System.")
        || head.starts_with("Platform.")
        || head.starts_with("getenv")
        || head.starts_with("env")
}

fn tail_is_assignment_label(tail: &str) -> bool {
    let first = tail.split([' ', '\t', '\r', '\n']).next().unwrap_or("");
    first
        .strip_suffix(':')
        .is_some_and(is_secret_assignment_name)
}

/// Scheme-headed value: redact the tail as part of the same span,
/// however short, unless the tail itself is a benign form.
fn scheme_tail(rules: &Rules, caps: &Captures, prefix: String, base: usize) -> String {
    let tail = group(caps, base + 3);
    if tail_is_assignment_label(tail) {
        return group(caps, 0).to_string();
    }
    if tail_is_secret(rules, tail) {
        format!(
            "{}{}{}{}{}{}",
            prefix,
            group(caps, base),
            group(caps, base + 1),
            group(caps, base + 2),
            redact_tail_span(rules, tail),
            group(caps, base + 4)
        )
    } else {
        group(caps, 0).to_string()
    }
}

/// Whether `s` ends (ignoring trailing space) in a quote rune:
/// the value was quoted, so a quote+space separator after its
/// head is the closing quote plus prose (`api_key="***" denied`),
/// not an unknown scheme with a quoted tail.
fn ends_with_quote(s: &str) -> bool {
    s.trim_end()
        .chars()
        .last()
        .is_some_and(|c| is_quote_rune(c as u32))
}

/// Whether a head/tail separator is quote followed by space.
fn sep_quote_space(sep: &str) -> bool {
    sep.chars().any(|c| is_quote_rune(c as u32)) && sep.ends_with([' ', '\t'])
}

/// Unknown-scheme / benign-head value: the whole span is consumed
/// and the secret tail redacts, keeping the head like the
/// Authorization unknown-scheme rule, so redacted output stays
/// idempotent. Benign only when the whole remainder is benign.
fn head_tail(
    rules: &Rules,
    caps: &Captures,
    prefix: String,
    base: usize,
    weak_key: bool,
) -> String {
    let head = group(caps, base + 5);
    let tail = group(caps, base + 8);
    if tail_is_assignment_label(tail) {
        return group(caps, 0).to_string();
    }
    let sep = group(caps, base + 6);
    if sep_quote_space(sep) && (ends_with_quote(&prefix) || is_guarded_benign_head(head)) {
        // Closing quote plus prose (`api_key="***" denied`):
        // judge the head alone, never the prose tail. A
        // quote-nempel tail has no space after the quote and
        // redacts the tail below.
        if is_benign_head(rules, head) || !is_secret_value(rules, head) {
            return group(caps, 0).to_string();
        }
        return format!(
            "{}{}{}{}{}{}",
            prefix,
            REDACTED,
            sep,
            group(caps, base + 7),
            tail,
            group(caps, base + 9)
        );
    }
    if !weak_key
        && head.len() > 16
        && is_plain_word_value(head)
        && !tail_has_credential_like(rules, tail)
    {
        // Long plain head plus plain prose: judge the head alone,
        // as the plain-value alternative did before the head could
        // consume a tail.
        if is_secret_value(rules, head) {
            return format!(
                "{}{}{}{}{}{}",
                prefix,
                REDACTED,
                sep,
                group(caps, base + 7),
                tail,
                group(caps, base + 9)
            );
        }
        return group(caps, 0).to_string();
    }
    let tail_secret = tail_is_secret(rules, tail);
    if weak_key
        && !tail
            .split([' ', '\t', '\r', '\n'])
            .any(|token| token.chars().any(|c| c.is_ascii_digit()) || token.len() >= 12)
    {
        return group(caps, 0).to_string();
    }
    if is_benign_head(rules, head) {
        let redact_tail = tail_secret && (!is_guarded_benign_head(head) || tail_token_like(tail));
        return if redact_tail {
            format!(
                "{}{}{}{}{}{}",
                prefix,
                head,
                group(caps, base + 6),
                group(caps, base + 7),
                redact_tail_span(rules, tail),
                group(caps, base + 9)
            )
        } else {
            group(caps, 0).to_string()
        };
    }
    if tail_secret {
        return format!(
            "{}{}{}{}{}{}",
            prefix,
            head,
            group(caps, base + 6),
            group(caps, base + 7),
            redact_tail_span(rules, tail),
            group(caps, base + 9)
        );
    }
    if tail
        .split([' ', '\t', '\r', '\n'])
        .all(|t| is_benign_head(rules, t))
    {
        return group(caps, 0).to_string();
    }
    if is_secret_value(rules, head) {
        return format!(
            "{}{}{}{}{}{}",
            prefix,
            REDACTED,
            group(caps, base + 6),
            group(caps, base + 7),
            tail,
            group(caps, base + 9)
        );
    }
    group(caps, 0).to_string()
}

/// Value-alternative dispatch: scheme at `base`, head at base+5,
/// plain value at base+10 (handled by the caller on None).
fn value_alt_dispatch(
    rules: &Rules,
    caps: &Captures,
    prefix: String,
    base: usize,
    weak_key: bool,
) -> Option<String> {
    if caps.get(base).is_some() {
        Some(scheme_tail(rules, caps, prefix, base))
    } else if caps.get(base + 5).is_some() {
        Some(head_tail(rules, caps, prefix, base, weak_key))
    } else {
        None
    }
}

fn group<'a>(caps: &Captures<'a>, index: usize) -> &'a str {
    caps.get(index).map_or("", |m| m.as_str())
}

// --- Normalisation scanner (port of Dart normalizeRedactionInput) ---
//
// One pass, bounded tail buffer, O(1) assignment state: invisible
// runs are decided as a unit by left context (credential quote ->
// drop, secret assignment value -> join scheme+tail, scheme /
// Authorization: / private-key word -> space, secret-shape
// adjacency -> drop, otherwise preserved so benign NBSP prose and
// emoji variation selectors survive), and backslash/percent/JSON
// escapes decode in the same pass only in a secret-shape context,
// so benign percent/quote/escape text stays byte-faithful.
// Residual bounds match the Dart original.

fn is_invisible(r: u32) -> bool {
    r <= 0x1F
        || (0x7F..=0x9F).contains(&r)
        || r == 0xA0
        || r == 0xAD
        || r == 0x34F
        || r == 0x61C
        || r == 0x70F
        || r == 0x8E2
        || r == 0x115F
        || r == 0x1160
        || r == 0x1680
        || (0x17B4..=0x17B5).contains(&r)
        || (0x180B..=0x180F).contains(&r)
        || (0x2000..=0x200F).contains(&r)
        || (0x2028..=0x202E).contains(&r)
        || r == 0x202F
        || r == 0x205F
        || (0x2060..=0x206F).contains(&r)
        || r == 0x2800
        || r == 0x3000
        || r == 0x3164
        || (0xFE00..=0xFE0F).contains(&r)
        || r == 0xFEFF
        || r == 0xFFA0
        || r == 0xFFFC
        || r == 0xFFF0
        || (0xFFF9..=0xFFFB).contains(&r)
        || r == 0xE0001
        || (0xE0020..=0xE007F).contains(&r)
        || (0xE0100..=0xE01EF).contains(&r)
        || (0x1BCA0..=0x1BCA3).contains(&r)
        || (0x1D173..=0x1D17A).contains(&r)
}

fn is_word_rune(r: u32) -> bool {
    (0x30..=0x39).contains(&r)
        || (0x41..=0x5A).contains(&r)
        || (0x61..=0x7A).contains(&r)
        || r == 0x5F
        || r == 0x2D
}

fn hex_value(r: u32) -> Option<u32> {
    match r {
        0x30..=0x39 => Some(r - 0x30),
        0x41..=0x46 => Some(r - 0x41 + 10),
        0x61..=0x66 => Some(r - 0x61 + 10),
        _ => None,
    }
}

/// ASCII punctuation/symbols (`!"#$%&'()*+,-./:;<=>?@[\]^_`{|}~`).
fn is_ascii_punct(r: u32) -> bool {
    (0x21..=0x2F).contains(&r)
        || (0x3A..=0x40).contains(&r)
        || (0x5B..=0x60).contains(&r)
        || (0x7B..=0x7E).contains(&r)
}

/// Fullwidth punctuation/symbols (U+FF01-U+FF5E forms of the ASCII
/// set, halfwidth brackets U+FF5F-U+FF65, CJK `、。・`): the same
/// trailing shape as their ASCII counterparts (`api_key！=`,
/// `Bearer｜ <secret>`, `{"api_key"＃:"..."}`).
fn is_fullwidth_punct(r: u32) -> bool {
    (0xFF01..=0xFF0F).contains(&r)
        || (0xFF1A..=0xFF20).contains(&r)
        || (0xFF3B..=0xFF40).contains(&r)
        || (0xFF5B..=0xFF65).contains(&r)
        || matches!(r, 0x3001 | 0x3002 | 0x30FB)
}

/// A fullwidth separator (`＝` U+FF1D, `：` U+FF1A): in secret
/// context it is the `=`/`:` separator itself
/// (`api_key＝<secret>`, `Authorization：<secret>`).
fn is_fullwidth_separator(r: u32) -> bool {
    matches!(r, 0xFF1D | 0xFF1A)
}

/// Characters a backslash escape can expose: every ASCII or
/// fullwidth punctuation/symbol (`api\_key\=...`, `api_key\!=...`,
/// `{"api_key":...}`, `Bearer\ token`), ellipsis/dashes and space.
fn is_escapable(r: u32) -> bool {
    is_ascii_punct(r) || is_fullwidth_punct(r) || matches!(r, 0x2026 | 0x2014 | 0x2013 | 0x20)
}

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
fn is_trailing_punct(r: u32) -> bool {
    (is_ascii_punct(r) && !matches!(r, 0x3A | 0x3D | 0x5C | 0x25))
        || (is_fullwidth_punct(r) && !is_fullwidth_separator(r))
        || matches!(r, 0x2026 | 0x2014 | 0x2013)
        || is_quote_rune(r)
}

fn is_quote_rune(r: u32) -> bool {
    matches!(
        r,
        0x22 | 0x27
            | 0x60
            | 0x201C
            | 0x201D
            | 0x2018
            | 0x2019
            | 0x201A
            | 0x201E
            | 0xAB
            | 0xBB
            | 0x2039
            | 0x203A
            | 0x300C
            | 0x300D
            | 0x300E
            | 0x300F
            | 0xFF02
            | 0xFF07
            | 0x201B
            | 0xFF40
            | 0xB4
            | 0x2032
            | 0x2BC
            | 0x2033
            | 0x2B9
            | 0x2BB
            | 0x2BD
            | 0x2035
            | 0x275B
            | 0x201F
            | 0x301D
            | 0x2036
            | 0x2037
            | 0x275C
            | 0x275D
            | 0x275E
            | 0x301E
            | 0x301F
            | 0x300A
            | 0x300B
            | 0x276E
            | 0x276F
            | 0xA78C
            | 0xA78D
            | 0x02C8
            | 0x02CA
            | 0x02CB
            | 0x275F
            | 0x2760
            | 0x27E8
            | 0x27E9
            | 0x27EA
            | 0x27EB
            | 0x3014
            | 0x3015
            | 0x3010
            | 0x3011
            | 0xFF3B
            | 0xFF3D
            | 0x3008
            | 0x3009
            | 0x3016
            | 0x3017
            | 0x3018
            | 0x3019
            | 0x301A
            | 0x301B
            | 0x27E6
            | 0x27E7
            | 0xFF08
            | 0xFF09
            | 0xFF5B
            | 0xFF5D
            | 0xFF62
            | 0xFF63
            | 0xFE41
            | 0xFE43
            | 0x2034
            | 0x2017
    )
}

fn preserve_eligible(r: u32) -> bool {
    !(r <= 0x1F && !matches!(r, 0x09 | 0x0A | 0x0D)) && !(0x7F..=0x9F).contains(&r)
}

/// Collapse separator runs (`api___key` -> `api_key`,
/// `Api---Key` -> `api-key`) for name checks.
fn collapse_sep(word: &str, to: char) -> String {
    let mut out = String::with_capacity(word.len());
    let mut in_run = false;
    for c in word.chars() {
        if c == '_' || c == '-' {
            if !in_run {
                out.push(to);
            }
            in_run = true;
        } else {
            out.push(c);
            in_run = false;
        }
    }
    out
}

fn is_scheme_word(word: &str) -> bool {
    matches!(
        collapse_sep(&word.to_lowercase(), '-').as_str(),
        "bearer" | "basic" | "token" | "apikey" | "api-key"
    )
}

fn scheme_value_tail_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        build(
            &format!(
                r#"(?i)(?:\b(?:bearer|basic|token|apikey|api[_-]+key)(?:\s+|\s*(?::|{ASSIGN_SEP})\s*|(?:\s*{Q}\s*)+)|\bauthorization\s*(?::|{ASSIGN_SEP})\s*(?:[A-Za-z][A-Za-z_-]{{0,15}}\s+|(?:{Q}\s*)+)?|\b(?:x[_-]+api[_-]+key|x[_-]+auth[_-]+token|api[_-]+key|apikey|proxy[_-]+authorization|cookie|set[_-]+cookie)\s*(?::|{ASSIGN_SEP})\s*(?:{Q}\s*)*)([A-Za-z0-9._~+/-]*)$"#
            ),
            "scheme_value_tail pattern",
        )
    })
}

/// A secret/scheme/Authorization separator plus an unknown-scheme
/// head word at the tail (`api_key=Custom `, `Authorization:
/// Custom`, `secret: Custom `): wrapped punctuation after the
/// head (`Custom"!" <secret>`) is a separator substitute, like
/// after a known scheme word (Dart parity).
fn separator_head_tail_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        build(
            &format!(
                r#"(?i)(?:^|[^A-Za-z0-9_-])(?:{SECRET_NAMES}|authorization|bearer|basic|token|apikey|api[_-]+key){Q}?\s*(?::|{ASSIGN_SEP})\s*{Q}?[A-Za-z][A-Za-z_-]{{0,31}}\s*$"#
            ),
            "separator_head_tail pattern",
        )
    })
}

fn is_plain_head(word: &str) -> bool {
    let mut chars = word.chars();
    chars.next().is_some_and(|c| c.is_ascii_alphabetic())
        && chars.all(|c| c.is_ascii_alphabetic() || c == '_' || c == '-')
}

fn url_value_tail_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        build(
            r#"://[^/\s:@]+:[A-Za-z0-9._~+/-]*$|://[A-Za-z0-9._~+/-]*$"#,
            "url_value_tail pattern",
        )
    })
}

fn prefix_start_re() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        build(
            r#"^(?:sk-|ctx7sk-|ghp_|github_pat_|gh[ousr]_|xapp-|xox[baprs]-|AIza|GOCSPX-|ya29\.|AQ\.|1//0|pplx-|fal_|fc-|bb_live_|gAAAA|AKIA|ASIA|sk_live_|sk_test_|rk_live_|SG\.|hf_|r8_|npm_|pypi-|do[op]_v1_|tvly-|exa_|gsk_|syt_|xai-|ntn_|gl[a-z]+-|glsa_|whsec_|sbp_|xoxe-|eyJ)"#,
            "prefix_start pattern",
        )
    })
}

fn is_secret_assignment_name(word: &str) -> bool {
    if word.is_empty() {
        return false;
    }
    let w = collapse_sep(&word.to_lowercase(), '_');
    const EXACT: &[&str] = &[
        "api_key",
        "api-key",
        "apikey",
        "x-api-key",
        "x_api_key",
        "x-auth-token",
        "x_auth_token",
        "token",
        "secret",
        "password",
        "passwd",
        "pass",
        "passphrase",
        "pwd",
        "credential",
        "credentials",
        "auth",
        "session",
        "jwt",
        "otp",
        "pin",
        "cvc",
        "cvv",
        "cookie",
        "set-cookie",
        "set_cookie",
        "signature",
        "client_secret",
        "access_token",
        "refresh_token",
        "id_token",
        "auth_token",
        "session_id",
        "sessionid",
        "private_key",
        "secret_key",
        "access_key",
        "signing_key",
        "encryption_key",
        "card_number",
        "cardnumber",
        "token_value",
        "secret_value",
        "pass-word",
        "pass_word",
        "api_secret",
        "bearer_token",
        "master_key",
    ];
    if EXACT.contains(&w.as_str()) {
        return true;
    }
    const SUFFIXES: &[&str] = &[
        "_api_key",
        "-api-key",
        "_apikey",
        "_token",
        "-token",
        "_secret",
        "-secret",
        "_password",
        "_passwd",
        "_credential",
        "_credentials",
        "_key",
        "-key",
        "_pass",
        "-pass",
    ];
    if SUFFIXES.iter().any(|s| w.ends_with(s)) {
        return true;
    }
    if word == word.to_uppercase()
        && [
            "api_key",
            "apikey",
            "token",
            "secret",
            "password",
            "passwd",
            "credential",
        ]
        .iter()
        .any(|n| w.contains(n))
    {
        return true;
    }
    word.chars().any(|c| c.is_ascii_uppercase())
        && (w.ends_with("secret")
            || w.ends_with("token")
            || w.ends_with("password")
            || w.ends_with("passphrase")
            || w.ends_with("key")
            || w == "sessionid"
            || w == "cardnumber")
}

fn is_strong_colon_name(word: &str) -> bool {
    let w = collapse_sep(&word.to_lowercase(), '_');
    const EXACT: &[&str] = &[
        "api_key",
        "api-key",
        "apikey",
        "x-api-key",
        "x_api_key",
        "x-auth-token",
        "x_auth_token",
        "password",
        "passwd",
        "passphrase",
        "pwd",
        "token",
        "credential",
        "credentials",
        "client_secret",
        "access_token",
        "refresh_token",
        "private_key",
        "secret_key",
        "access_key",
        "signing_key",
        "encryption_key",
        "session_id",
        "sessionid",
        "jwt",
        "otp",
        "pin",
        "cvc",
        "cvv",
        "card_number",
        "cardnumber",
        "token_value",
        "secret_value",
        "pass-word",
        "pass_word",
        "api_secret",
        "bearer_token",
        "master_key",
    ];
    if EXACT.contains(&w.as_str()) {
        return true;
    }
    const SUFFIXES: &[&str] = &[
        "_api_key",
        "-api-key",
        "_apikey",
        "_token",
        "-token",
        "_secret",
        "-secret",
        "_password",
        "_passwd",
        "_credential",
        "_credentials",
    ];
    SUFFIXES.iter().any(|s| w.ends_with(s))
}

struct Normalizer {
    runes: Vec<u32>,
    out: Vec<u32>,
    i: usize,
    current_word: String,
    word_before_separator: String,
    value_pending: bool,
    in_secret_value: bool,
    value_quote: Option<u32>,
    scheme_value_pending: bool,
    in_scheme_value: bool,
    /// End of a wrapped segment whose first unit was decoded
    /// (`Bearer\"!\" <secret>`): the remaining raw units (`!"`)
    /// drop whole in the main loop, even though they no longer
    /// start with a wrapper.
    wrapped_remainder_end: usize,
}

impl Normalizer {
    fn tail(&self) -> String {
        let start = self.out.len().saturating_sub(64);
        self.out[start..]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect()
    }

    fn emit(&mut self, r: u32) {
        let cur_lower = collapse_sep(&self.current_word.to_lowercase(), '-');
        if (matches!(r, 0x20 | 0x09 | 0x3A | 0x3D | 0x21 | 0x3E | 0x3C) || is_quote_rune(r))
            && (is_scheme_word(&cur_lower)
                || (matches!(r, 0x3A | 0x3D)
                    && matches!(
                        cur_lower.as_str(),
                        "authorization" | "cookie" | "set-cookie"
                    )))
        {
            self.scheme_value_pending = true;
            self.in_scheme_value = false;
        } else if self.in_scheme_value {
            if matches!(
                r,
                0x20 | 0x09 | 0x0A | 0x0D | 0x2C | 0x3B | 0x7D | 0x5D | 0x29
            ) {
                self.in_scheme_value = false;
            }
        } else if self.scheme_value_pending {
            if is_word_rune(r) || is_quote_rune(r) {
                self.in_scheme_value = true;
                self.scheme_value_pending = false;
            } else if !matches!(
                r,
                0x20 | 0x09 | 0x3D | 0x3A | 0x21 | 0x3E | 0x3C | 0xFF01 | 0xFF1E | 0xFF1C | 0xFF1D
            ) {
                // `Bearer==<secret>`: second `=` is still
                // separator, and `Bearer != <secret>` is still
                // awaiting its value.
                self.scheme_value_pending = false;
            }
        }
        if self.in_secret_value {
            if let Some(q) = self.value_quote {
                if r == q || (q > 0x7F && is_quote_rune(r)) {
                    self.in_secret_value = false;
                    self.value_quote = None;
                }
            } else if matches!(
                r,
                0x20 | 0x09 | 0x0A | 0x0D | 0x2C | 0x3B | 0x7D | 0x5D | 0x29
            ) {
                self.in_secret_value = false;
            }
        } else if self.value_pending {
            if matches!(r, 0x20 | 0x09 | 0x3D) {
                // Still waiting (`api_key==<secret>`).
            } else if is_quote_rune(r) {
                self.in_secret_value = true;
                self.value_quote = Some(r);
                self.value_pending = false;
            } else if matches!(r, 0x2C | 0x3B | 0x7D | 0x5D | 0x29 | 0x0A) {
                self.value_pending = false;
            } else {
                self.in_secret_value = true;
                self.value_quote = None;
                self.value_pending = false;
            }
        } else if (r == 0x3D || r == 0x3A)
            && ((is_secret_assignment_name(&self.current_word)
                && (r == 0x3D || is_strong_colon_name(&self.current_word)))
                || (matches!(r, 0x3A | 0x3D) && cur_lower == "authorization"))
        {
            self.value_pending = true;
        }
        if r == 0x3D || r == 0x3A {
            if !self.current_word.is_empty() {
                self.word_before_separator = self.current_word.clone();
            } else if self.out.is_empty() || self.out.last() != Some(&0x3D) {
                // Also after a space (`{"api_key" =`): a split
                // second `=` re-matches the same name.
                // Quoted secret name before the separator:
                // {"api_key":...} — the quote cleared current_word.
                match self.secret_name_before_separator() {
                    Some(word) => {
                        self.word_before_separator = word;
                        self.value_pending = true;
                    }
                    None => self.word_before_separator.clear(),
                }
            }
            // Else a second separator (`{"api_key"==...}`): keep
            // the name the first separator recorded.
        }
        self.out.push(r);
        if is_word_rune(r) {
            if let Some(c) = char::from_u32(r) {
                self.current_word.push(c);
            }
            if self.current_word.len() > 64 {
                let cut = self.current_word.len() - 64;
                self.current_word.drain(..cut);
            }
        } else {
            self.current_word.clear();
        }
    }

    /// The secret name in `{"api_key":` just before the separator
    /// being emitted, if any. Slice scan, no allocation beyond the
    /// bounded word.
    fn quoted_name_before_separator(&self) -> Option<String> {
        let mut end = self.out.len();
        while end > 0 && matches!(self.out[end - 1], 0x20 | 0x09) {
            end -= 1;
        }
        if end == 0 || !is_quote_rune(self.out[end - 1]) {
            return None;
        }
        end -= 1;
        let mut start = end;
        while start > 0 && is_word_rune(self.out[start - 1]) && end - start <= 64 {
            start -= 1;
        }
        if start == end {
            return None;
        }
        let word: String = self.out[start..end]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        is_secret_assignment_name(&word).then_some(word)
    }

    /// The secret name before a separator being emitted, quoted
    /// (`{"api_key" =`) or bare with a space (`api_key =`): the
    /// space/quote cleared `current_word`, but a split second `=`
    /// (`api_key =<ZWSP>= "..."`) still belongs to the assignment.
    fn secret_name_before_separator(&self) -> Option<String> {
        let mut end = self.out.len();
        while end > 0 && matches!(self.out[end - 1], 0x20 | 0x09) {
            end -= 1;
        }
        if end > 0 && is_quote_rune(self.out[end - 1]) {
            end -= 1;
        }
        let mut start = end;
        while start > 0 && is_word_rune(self.out[start - 1]) && end - start <= 64 {
            start -= 1;
        }
        if start == end {
            return None;
        }
        let word: String = self.out[start..end]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        (is_secret_assignment_name(&word) || word.to_lowercase() == "authorization").then_some(word)
    }

    /// The tail ends in a quoted secret name (`{"api_key"`), so an
    /// escaped slash between the closing quote and the JSON
    /// separator (`{"api_key"\/:"..."}`) is in secret context even
    /// though the quote cleared `current_word`.
    fn quoted_secret_name_tail(&self) -> bool {
        let mut end = self.out.len();
        while end > 0 && matches!(self.out[end - 1], 0x20 | 0x09) {
            end -= 1;
        }
        if end == 0 || !is_quote_rune(self.out[end - 1]) {
            return false;
        }
        end -= 1;
        let mut start = end;
        while start > 0 && is_word_rune(self.out[start - 1]) && end - start <= 64 {
            start -= 1;
        }
        if start == end {
            return false;
        }
        let word: String = self.out[start..end]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        is_secret_assignment_name(&word) || word.to_lowercase() == "authorization"
    }

    fn ends_word_at(&self, end: usize, word: &str) -> bool {
        let w: Vec<u32> = word.chars().map(|c| c as u32).collect();
        if end < w.len() || end > self.out.len() {
            return false;
        }
        let slice = &self.out[end - w.len()..end];
        if !slice
            .iter()
            .zip(&w)
            .all(|(a, b)| *a < 128 && (*a as u8).eq_ignore_ascii_case(&(*b as u8)))
        {
            return false;
        }
        end == w.len()
            || !matches!(self.out[end - w.len() - 1], 0x30..=0x39 | 0x41..=0x5A | 0x61..=0x7A | 0x5F | 0x2D)
    }

    /// Whether the output tail at `end`, with separator runs
    /// collapsed to `-`, ends in `word` at a word boundary
    /// (`Api---Key` ends in `api-key`).
    fn tail_ends_collapsed(&self, end: usize, word: &str) -> bool {
        let start = end.saturating_sub(64);
        let tail: String = self.out[start..end]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        let collapsed = collapse_sep(&tail.to_lowercase(), '-');
        match collapsed.strip_suffix(word) {
            Some(before) => before
                .chars()
                .last()
                .is_none_or(|c| !(c.is_ascii_alphanumeric() || c == '_' || c == '-')),
            None => false,
        }
    }

    fn needs_space_tail(&self) -> bool {
        let mut end = self.out.len();
        while end > 0 && matches!(self.out[end - 1], 0x20 | 0x09) {
            end -= 1;
        }
        if end == 0 {
            return false;
        }
        for word in [
            "bearer", "basic", "token", "apikey", "api-key", "pgp", "block", "begin", "private",
            "end",
        ] {
            if self.ends_word_at(end, word) {
                return true;
            }
        }
        if self.tail_ends_collapsed(end, "api-key") {
            return true;
        }
        // -----begin (boundary is a dash, not a word break)
        if end >= 10 {
            let slice = &self.out[end - 10..end];
            let want: Vec<u32> = "-----begin".chars().map(|c| c as u32).collect();
            if slice
                .iter()
                .zip(&want)
                .all(|(a, b)| *a < 128 && (*a as u8).eq_ignore_ascii_case(&(*b as u8)))
            {
                return true;
            }
        }
        // private\s+key
        if self.ends_word_at(end, "key") {
            let mut e = end - 3;
            while e > 0 && matches!(self.out[e - 1], 0x20 | 0x09) {
                e -= 1;
            }
            if e < end - 3 && self.ends_word_at(e, "private") {
                return true;
            }
        }
        // authorization\s*[:=]
        if matches!(self.out[end - 1], 0x3A | 0x3D) {
            let mut e = end - 1;
            while e > 0
                && matches!(
                    self.out[e - 1],
                    0x20 | 0x09 | 0x3D | 0x21 | 0x3E | 0x3C | 0xFF01 | 0xFF1E | 0xFF1C | 0xFF1D
                )
            {
                e -= 1;
            }
            if self.ends_word_at(e, "authorization") {
                return true;
            }
        }
        false
    }

    fn quote_context_tail(&self) -> bool {
        let Some(&last) = self.out.last() else {
            return false;
        };
        if !is_quote_rune(last) {
            return false;
        }
        let mut end = self.out.len() - 1;
        while end > 0 && matches!(self.out[end - 1], 0x20 | 0x09) {
            end -= 1;
        }
        if end > 0
            && matches!(
                self.out[end - 1],
                0x3A | 0x3D
                    | 0x21
                    | 0x3E
                    | 0x3C
                    | 0xFF01
                    | 0xFF1E
                    | 0xFF1C
                    | 0xFF1D
                    | 0x2260
                    | 0x2265
                    | 0x2264
            )
        {
            return true;
        }
        [
            "bearer",
            "basic",
            "token",
            "apikey",
            "api-key",
            "authorization",
        ]
        .iter()
        .any(|word| self.ends_word_at(end, word))
            || self.tail_ends_collapsed(end, "api-key")
    }

    fn skip_invisible(&self, idx: usize) -> usize {
        let mut j = idx;
        while j < self.runes.len() && is_invisible(self.runes[j]) {
            j += 1;
        }
        j
    }

    fn skip_space_invisible(&self, idx: usize) -> usize {
        let mut j = idx;
        while j < self.runes.len()
            && (matches!(self.runes[j], 0x20 | 0x09) || is_invisible(self.runes[j]))
        {
            j += 1;
        }
        j
    }

    /// `skip_space_invisible` plus line breaks: a split
    /// comparison operator may span a transcript newline
    /// (`api_key !\n= ready`).
    fn skip_whitespace_invisible(&self, idx: usize) -> usize {
        let mut j = idx;
        while j < self.runes.len()
            && (matches!(self.runes[j], 0x20 | 0x09 | 0x0A | 0x0D) || is_invisible(self.runes[j]))
        {
            j += 1;
        }
        j
    }

    /// End of a benign variable name at `idx` (SCREAMING_SNAKE,
    /// bounded), or None when no name starts there (Dart parity).
    fn benign_var_name_end(
        &self,
        idx: usize,
        allow_dot: bool,
        allow_hyphen: bool,
    ) -> Option<usize> {
        let first = *self.runes.get(idx)?;
        if !(0x41..=0x5A).contains(&first) && first != 0x5F {
            return None;
        }
        let mut j = idx + 1;
        while j < self.runes.len() && j - idx <= 128 {
            let r = self.runes[j];
            let ok = (0x41..=0x5A).contains(&r)
                || (0x30..=0x39).contains(&r)
                || r == 0x5F
                || (allow_dot && r == 0x2E)
                || (allow_hyphen && r == 0x2D);
            if !ok {
                break;
            }
            j += 1;
        }
        if j - idx > 128 {
            return None;
        }
        Some(j)
    }

    fn benign_var_boundary(&self, end: usize) -> bool {
        end >= self.runes.len()
            || !matches!(self.runes[end], 0x41..=0x5A | 0x61..=0x7A | 0x30..=0x39 | 0x5F)
    }

    /// A benign variable-reference form whose leading punctuation
    /// `code` was just decoded, with the rest at `idx`
    /// (`Bearer \$TOKEN`, `Bearer %24TOKEN`): the punctuation is
    /// part of the form, not trailing punctuation hiding a
    /// secret. Dropping it (`Bearer $TOKEN` -> `Bearer TOKEN`)
    /// destroys the benign marker and the scheme rules redact
    /// the name (Dart parity, CI shard 0 perf).
    fn benign_var_tail(&self, code: u32, idx: usize) -> bool {
        match code {
            0x24 => {
                // $VAR / ${VAR}
                if self.runes.get(idx) == Some(&0x7B) {
                    match self.benign_var_name_end(idx + 1, false, false) {
                        Some(end) => self.runes.get(end) == Some(&0x7D),
                        None => false,
                    }
                } else {
                    match self.benign_var_name_end(idx, false, false) {
                        Some(end) => self.benign_var_boundary(end),
                        None => false,
                    }
                }
            }
            0x3C => match self.benign_var_name_end(idx, false, true) {
                Some(end) => self.runes.get(end) == Some(&0x3E),
                None => false,
            },
            0x7B => {
                // {{VAR}}
                if self.runes.get(idx) != Some(&0x7B) {
                    return false;
                }
                match self.benign_var_name_end(idx + 1, true, false) {
                    Some(end) => {
                        self.runes.get(end) == Some(&0x7D) && self.runes.get(end + 1) == Some(&0x7D)
                    }
                    None => false,
                }
            }
            0x25 => match self.benign_var_name_end(idx, false, false) {
                Some(end) => self.runes.get(end) == Some(&0x25),
                None => false,
            },
            _ => false,
        }
    }

    /// A benign variable-reference form at `idx` (`$TOKEN`,
    /// `${TOKEN}`, `<TOKEN>`, `{{TOKEN}}`, `%TOKEN%`).
    fn benign_var_form_at(&self, idx: usize) -> bool {
        idx < self.runes.len() && self.benign_var_tail(self.runes[idx], idx + 1)
    }

    /// `idx` is punctuation inside a benign variable form already
    /// partly emitted (`$TOKEN_1A`, `${TOKEN_1A}`,
    /// `{{TOKEN.PATH1}}`, `<TOKEN-1A>`, `%TOKEN_1A%`): the name
    /// fragment before it is a scheme word (`TOKEN`), so the
    /// trailing-punctuation drop would otherwise turn the
    /// internal `_`/`-`/`.` into a separator and redact the
    /// rest of the name. A lowercase continuation
    /// (`$TOKEN_abc123`) is a costume, not a form.
    fn benign_var_in_progress(&self, idx: usize) -> bool {
        // Second opening brace (`{{TOKEN}}`): the form starts at
        // the brace already emitted.
        if idx > 0
            && self.out.last() == Some(&self.runes[idx - 1])
            && self.benign_var_form_at(idx - 1)
        {
            return true;
        }
        let r = self.runes[idx];
        if !matches!(r, 0x5F | 0x2D | 0x2E) {
            return false;
        }
        let mut start = self.out.len();
        while start > 0 && self.out.len() - start <= 128 {
            let c = self.out[start - 1];
            let ok = (0x41..=0x5A).contains(&c)
                || (0x30..=0x39).contains(&c)
                || matches!(c, 0x5F | 0x2E | 0x2D);
            if !ok {
                break;
            }
            start -= 1;
        }
        if start == self.out.len() || start == 0 {
            return false;
        }
        let first = self.out[start];
        if !(0x41..=0x5A).contains(&first) && first != 0x5F {
            return false;
        }
        let opening = self.out[start - 1];
        if !matches!(opening, 0x24 | 0x7B | 0x3C | 0x25) {
            return false;
        }
        if opening == 0x7B && (start < 2 || !matches!(self.out[start - 2], 0x7B | 0x24)) {
            return false;
        }
        let mut j = idx;
        while j < self.runes.len() && j - idx <= 128 {
            let c = self.runes[j];
            let ok = (0x41..=0x5A).contains(&c)
                || (0x30..=0x39).contains(&c)
                || c == 0x5F
                || (opening == 0x3C && c == 0x2D)
                || (opening == 0x7B && c == 0x2E);
            if !ok {
                break;
            }
            j += 1;
        }
        self.benign_var_boundary(j)
    }

    /// A comparison operator at `idx`: `!=`, `>=`, `<=` (also
    /// split `! =`, fullwidth `！＝`) or unicode `≠`/`≥`/`≤`. It
    /// is a separator, never trailing punctuation to drop:
    /// dropping the `!`/`>`/`<` turned `api_key != ready` into
    /// an assignment and redacted the benign plain word.
    fn is_comparison_op_at(&self, idx: usize) -> bool {
        let Some(&r) = self.runes.get(idx) else {
            return false;
        };
        if matches!(r, 0x2260 | 0x2265 | 0x2264) {
            return true;
        }
        if !matches!(r, 0x21 | 0x3E | 0x3C | 0xFF01 | 0xFF1E | 0xFF1C) {
            return false;
        }
        // Split forms may carry multi-space/tab/newline between
        // the operator chars (`!  =`, `!\t=`, `!\n=`) and a
        // second `!` for `!==` (`! ! =`, mixed `！ ! ＝`).
        let mut j = self.skip_whitespace_invisible(idx + 1);
        if matches!(r, 0x21 | 0xFF01)
            && j < self.runes.len()
            && matches!(self.runes[j], 0x21 | 0xFF01)
        {
            j = self.skip_whitespace_invisible(j + 1);
        }
        if j >= self.runes.len() || !matches!(self.runes[j], 0x3D | 0xFF1D) {
            return false;
        }
        // Trailing punctuation before a `==` comparison
        // (`api_key! == ready`) is not a `!=` operator: the
        // space before the glued `==` gives it away. Split
        // `! = ready` and glued `!== ready` stay comparisons
        // (Dart parity).
        if j > idx + 1 && j + 1 < self.runes.len() && matches!(self.runes[j + 1], 0x3D | 0xFF1D) {
            return false;
        }
        true
    }

    /// A `:`/`=`/comparison separator right after `idx`
    /// (skipping spaces/invisibles).
    fn separator_after(&self, idx: usize) -> bool {
        let j = self.skip_space_invisible(idx);
        j < self.runes.len()
            && (matches!(self.runes[j], 0x3A | 0x3D)
                || is_fullwidth_separator(self.runes[j])
                || self.is_comparison_op_at(j))
    }

    /// A quote or `:`/`=` right after `idx`: a decoded slash there
    /// joins (`{"token\/":"..."}`, `Bearer\/"..."`) instead of
    /// becoming the separator space a bare scheme value needs.
    fn separator_or_quote_after(&self, idx: usize) -> bool {
        let j = self.skip_space_invisible(idx);
        j < self.runes.len()
            && (matches!(self.runes[j], 0x3A | 0x3D)
                || is_fullwidth_separator(self.runes[j])
                || is_quote_rune(self.runes[j]))
    }

    /// A closing quote then a `:`/`=` separator right after
    /// `idx`: a trailing separator run ends at the quote
    /// (`{"api_key\_-":...}`), unlike a run before a word
    /// fragment inside the key (`{"pass-word":...}`).
    fn json_quote_separator_after(&self, idx: usize) -> bool {
        let j = self.skip_space_invisible(idx);
        j < self.runes.len() && is_quote_rune(self.runes[j]) && self.separator_after(j + 1)
    }

    /// The last word emitted, ignoring trailing spaces: after a
    /// space/invisible before trailing punctuation
    /// (`Bearer ... <secret>`, `Bearer%20! <secret>`) the space
    /// cleared `current_word`, but the scheme/secret context is
    /// still the word before it.
    fn tail_word(&self) -> String {
        if !self.current_word.is_empty() {
            return self.current_word.clone();
        }
        let mut end = self.out.len();
        while end > 0 && matches!(self.out[end - 1], 0x20 | 0x09) {
            end -= 1;
        }
        let mut start = end;
        while start > 0 && is_word_rune(self.out[start - 1]) && end - start <= 64 {
            start -= 1;
        }
        self.out[start..end]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect()
    }

    /// The tail word is a scheme name whose space-separated value
    /// already redacts (`Bearer <secret>`, `api_key <secret>`), so
    /// trailing punctuation before that space is the same shape
    /// (`Bearer... <secret>`, `Bearer! <secret>`, `api_key& "<secret>"`).
    /// Names whose space form is prose (`password correct horse`)
    /// are excluded; they take the strong-value path below.
    fn scheme_name_tail(&self) -> bool {
        let cur = collapse_sep(&self.tail_word().to_lowercase(), '-');
        matches!(
            cur.as_str(),
            "bearer" | "basic" | "token" | "apikey" | "api-key" | "x-api-key"
        )
    }

    /// `current_word` is a quoted key name (`{"api_key"`): a quote
    /// right after it is its closing delimiter, never trailing
    /// punctuation to drop. An extra quote after that
    /// (`{"api_key"" :...}`) has an empty `current_word` and drops.
    fn name_preceded_by_quote(&self) -> bool {
        if self.current_word.is_empty() || self.current_word.len() >= 64 {
            return false;
        }
        let start = self.out.len() - self.current_word.chars().count();
        start > 0 && is_quote_rune(self.out[start - 1])
    }

    /// A token-shaped or quoted value after a trailing punctuation
    /// run at `idx` (`password!<secret>`, `password! "<secret>"`,
    /// `Authorization![<secret>]`): the punctuation is a separator
    /// substitute for a strong secret name. A plain prose word
    /// (`password! correct`, `Authorization! certificate`) and a
    /// following label (`password! note: hello`) are not values.
    fn strong_value_punct_drop(&self, idx: usize) -> bool {
        let word = self.tail_word();
        if !is_strong_colon_name(&word) && word.to_lowercase() != "authorization" {
            return false;
        }
        let mut j = self.skip_space_invisible(idx);
        let mut quoted = false;
        while j < self.runes.len() && is_quote_rune(self.runes[j]) {
            quoted = true;
            j = self.skip_space_invisible(j + 1);
        }
        let start = j;
        while j < self.runes.len()
            && (is_word_rune(self.runes[j]) || matches!(self.runes[j], 0x2E | 0x7E | 0x2B | 0x2F))
        {
            j += 1;
        }
        if j == start {
            return false;
        }
        let value: String = self.runes[start..j]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        if !quoted && !token_like(&value) {
            return false;
        }
        // A plain label after the punctuation is the next
        // assignment, not this name's value.
        let k = self.skip_space_invisible(j);
        if k < self.runes.len()
            && (matches!(self.runes[k], 0x3A | 0x3D) || self.is_comparison_op_at(k))
            && value
                .chars()
                .all(|c| c.is_ascii_alphabetic() || c == '_' || c == '-')
        {
            return false;
        }
        true
    }

    /// A trailing punctuation run at `idx` (or just decoded,
    /// ending at `idx`) after a scheme name, followed by a value
    /// word or quote, spaced or glued (`Bearer... <secret>`,
    /// `Bearer!<secret>`, `Bearer(<secret>)`): drop the run and
    /// keep one separator space. A plain word after it
    /// (`Bearer! certificate`) stays prose through the fidelity
    /// return.
    /// End of a punctuation segment wrapped in quotes/brackets
    /// at `idx` (`"!"`, `⟨!⟩`, `("!")`, `["!"]`, `"..."`, also
    /// escaped units `"\!"`, `\"!\"`), or None. The segment
    /// must hold a wrapper and a punctuation unit with a wrapper
    /// after the punctuation, and a value word or benign form
    /// must follow: a quoted value (`Bearer"certificate"`,
    /// `Bearer"!certificate"`) is not a wrapped segment. The
    /// scan is bounded (32 units), so a huge delimiter run stays
    /// linear work; a benign form right after a complete segment
    /// (`Bearer"!"$TOKEN`) is not part of the segment.
    /// Plain words at `idx` shielding a credential token
    /// (`ready now please <secret>`, `ready, <secret>`): a
    /// wrapped segment before them is a separator substitute
    /// even though the first word after it is plain prose.
    /// Plain words alone, a following label and a benign form
    /// tail are not a shield. Bounded scan, linear work.
    fn plain_shield_credential_after(&self, idx: usize) -> bool {
        fn benign_head_token(token: &str) -> bool {
            let lower = token.to_lowercase();
            token.starts_with("***")
                || token.starts_with("...")
                || token.starts_with('…')
                || matches!(
                    lower.as_str(),
                    "[redacted]"
                        | "<redacted>"
                        | "none"
                        | "null"
                        | "nil"
                        | "undefined"
                        | "true"
                        | "false"
                )
                || (token.starts_with(['$', '<', '{', '%'])
                    && token.chars().any(|c| c.is_ascii_uppercase()))
                || lower.starts_with("os.")
                || lower.starts_with("process.")
                || lower.starts_with("getenv")
                || lower.starts_with("env")
        }
        let mut j = self.skip_space_invisible(idx);
        let mut plain = 0usize;
        while plain <= 16 && j < self.runes.len() {
            while j < self.runes.len()
                && matches!(
                    self.runes[j],
                    0x2C | 0x3B
                        | 0x2E
                        | 0x21
                        | 0x3F
                        | 0x3A
                        | 0x2026
                        | 0x26
                        | 0x7C
                        | 0x2F
                        | 0x2B
                        | 0x2014
                        | 0x2013
                        | 0x29
                        | 0x5D
                        | 0x7D
                )
            {
                j = self.skip_space_invisible(j + 1);
            }
            let start = j;
            while j < self.runes.len()
                && j - start <= 256
                && (is_word_rune(self.runes[j])
                    || matches!(
                        self.runes[j],
                        0x2E | 0x7E
                            | 0x2B
                            | 0x2F
                            | 0x2A
                            | 0x24
                            | 0x25
                            | 0x3C
                            | 0x3E
                            | 0x5B
                            | 0x5D
                            | 0x7B
                            | 0x7D
                    ))
            {
                j += 1;
            }
            if j == start {
                return false;
            }
            let token: String = self.runes[start..j]
                .iter()
                .filter_map(|r| char::from_u32(*r))
                .collect();
            if benign_head_token(&token) {
                plain += 1;
                j = self.skip_space_invisible(j);
                continue;
            }
            if is_plain_word_value(&token) {
                // A long plain word behind plain words is
                // credential-like (`ready internationalization`).
                if plain > 0 && token.chars().count() >= 12 {
                    return true;
                }
                plain += 1;
                j = self.skip_space_invisible(j);
                continue;
            }
            if plain == 0 {
                return false;
            }
            // A following label is the next assignment, not a tail.
            let k = self.skip_space_invisible(j);
            if k < self.runes.len()
                && (matches!(self.runes[k], 0x3A | 0x3D) || self.is_comparison_op_at(k))
            {
                return false;
            }
            return token_like(&token) || token.chars().count() >= 4;
        }
        false
    }

    fn wrapped_punct_run_end(&self, idx: usize, first_code: Option<u32>) -> Option<usize> {
        let mut units = 0usize;
        let mut has_wrapper = false;
        let mut has_punct = false;
        let mut wrapper_after_punct = false;
        let note = |code: u32,
                    units: &mut usize,
                    has_wrapper: &mut bool,
                    has_punct: &mut bool,
                    wrapper_after_punct: &mut bool| {
            let wrapper = is_quote_rune(code)
                || matches!(code, 0x28 | 0x29 | 0x5B | 0x5D | 0x7B | 0x7D | 0x3C | 0x3E);
            if wrapper {
                *has_wrapper = true;
                if *has_punct {
                    *wrapper_after_punct = true;
                }
            }
            // An ASCII bracket/angle unit after the opening
            // wrapper is the segment interior itself
            // (`Bearer"<"`, `Bearer"()"`): wrapper-only segments
            // are separator substitutes too. The first unit
            // never counts, so a JSON opener (`{"api_key"`) is
            // not a segment.
            if !wrapper
                || (*units > 0
                    && matches!(code, 0x28 | 0x29 | 0x5B | 0x5D | 0x7B | 0x7D | 0x3C | 0x3E))
            {
                *has_punct = true;
            }
            *units += 1;
        };
        if let Some(code) = first_code {
            note(
                code,
                &mut units,
                &mut has_wrapper,
                &mut has_punct,
                &mut wrapper_after_punct,
            );
            if !has_wrapper || matches!(code, 0x29 | 0x5D | 0x7D) {
                return None;
            }
        }
        let mut j = idx;
        let mut end = idx;
        while units <= 32 && j < self.runes.len() && j - idx <= 128 {
            let k = self.skip_space_invisible(j);
            if k >= self.runes.len() {
                break;
            }
            if has_wrapper && has_punct && wrapper_after_punct {
                let rest: String = self.runes[k..(k + 10).min(self.runes.len())]
                    .iter()
                    .filter_map(|r| char::from_u32(*r))
                    .collect();
                if self.benign_var_form_at(k)
                    || rest.starts_with("[redacted]")
                    || rest.starts_with("<redacted>")
                    || rest.starts_with("***")
                {
                    break;
                }
            }
            let r = self.runes[k];
            let (code, unit_end) = if matches!(r, 0x5C | 0x25) {
                match self.resolve_chain(r, k + 1) {
                    Some((resolved, resolved_end, _)) => (resolved, resolved_end),
                    None => break,
                }
            } else {
                (r, k + 1)
            };
            // The segment must start with a wrapper, so a plain
            // trailing run (`ready... [redacted]`) is not
            // re-read as wrapped punctuation (Dart parity).
            if units == 0 && !is_quote_rune(code) && !matches!(code, 0x28 | 0x5B | 0x7B | 0x3C) {
                break;
            }
            // Structural punctuation (`:`, `,`, `;`, `=`) inside
            // a wrapper is a separator substitute in scheme/
            // head/separator context (`Bearer";" <secret>`);
            // wrapped_punct_action keeps the JSON separator
            // form (`{"api_key":"***"}`) intact.
            let structural = matches!(
                code,
                0x3A | 0x2C | 0x3B | 0x3D | 0xFF1A | 0xFF0C | 0xFF1B | 0xFF1D
            );
            if !structural
                && !is_trailing_punct(code)
                && !matches!(code, 0x5F | 0x2D | 0x2F | 0x25 | 0x5C)
            {
                break;
            }
            note(
                code,
                &mut units,
                &mut has_wrapper,
                &mut has_punct,
                &mut wrapper_after_punct,
            );
            end = unit_end;
            j = unit_end;
        }
        if !has_wrapper || !has_punct || !wrapper_after_punct {
            return None;
        }
        let after = self.skip_space_invisible(end);
        if after >= self.runes.len() {
            return None;
        }
        // A segment spanning two redacted markers
        // (`[redacted] && [redacted]`) is not wrapped
        // punctuation.
        let rest_after: String = self.runes[after..(after + 9).min(self.runes.len())]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        if rest_after.starts_with("redacted]") || rest_after.starts_with("redacted>") {
            return None;
        }
        let next = self.runes[after];
        if !is_word_rune(next) && !matches!(next, 0x2A | 0x24 | 0x25 | 0x5B | 0x7B | 0x3C) {
            return None;
        }
        Some(end)
    }

    /// Action for a wrapped punctuation segment at `idx` (or
    /// just decoded as `first_code`, ending at `idx`): 2 = drop
    /// it and keep one separator space, 3 = drop it and emit
    /// `=`, 0 = keep. After a scheme word (`Bearer"!" <secret>`),
    /// after a separator awaiting its value (`Bearer: "!"
    /// <secret>`, `Authorization: "!" <secret>`), after an
    /// unknown-scheme head in a secret value
    /// (`api_key=Custom"!" <secret>`) and after a secret name
    /// before a token-shaped value (`password"!" <secret>`,
    /// `secret"!" <secret>`) the segment is a separator
    /// substitute. A plain word after it (`Bearer"!"
    /// certificate`, `password"!" certificate`) stays prose
    /// through the fidelity return; benign prose with no secret
    /// context (`note"!" hello`) is never touched.
    fn wrapped_punct_action(&self, idx: usize, first_code: Option<u32>) -> u8 {
        let Some(end) = self.wrapped_punct_run_end(idx, first_code) else {
            return 0;
        };
        // A `:`/`=` interior right after a quoted secret key is
        // the JSON separator itself (`{"api_key":"***"}`),
        // never a wrapped substitute; other interiors there
        // (`{"api_key";" <secret>"}`) drop.
        if self.name_preceded_by_quote() || self.quoted_secret_name_tail() {
            let mut structural_sep = false;
            let mut note_sep = |code: u32| {
                if matches!(code, 0x3A | 0x3D | 0xFF1A | 0xFF1D) {
                    structural_sep = true;
                }
            };
            if let Some(code) = first_code {
                note_sep(code);
            }
            let mut j = idx;
            while j < end {
                let k = self.skip_space_invisible(j);
                if k >= end {
                    break;
                }
                let r = self.runes[k];
                if matches!(r, 0x5C | 0x25) {
                    match self.resolve_chain(r, k + 1) {
                        Some((resolved, resolved_end, _)) => {
                            note_sep(resolved);
                            j = resolved_end;
                        }
                        None => break,
                    }
                } else {
                    note_sep(r);
                    j = k + 1;
                }
            }
            if structural_sep {
                return 0;
            }
        }
        // A masked marker segment (`api_key="***" denied`,
        // `api_key="..." denied`) is the benign value itself,
        // not a separator substitute, except after a scheme word
        // (`Bearer"..." <secret>` still drops). A token-shaped
        // word after the marker still redacts.
        // A segment spanning a line break inside a secret
        // value is the closing delimiters of a benign form
        // plus a fence, not a wrapped substitute.
        if self.in_secret_value
            && self.runes[idx..end]
                .iter()
                .any(|r| matches!(r, 0x0A | 0x0D))
        {
            return 0;
        }
        if !self.scheme_name_tail() {
            let mut marker_only = true;
            let mut saw_punct = false;
            let mut note_marker = |code: u32| {
                let wrapper = is_quote_rune(code)
                    || matches!(code, 0x28 | 0x29 | 0x5B | 0x5D | 0x7B | 0x7D | 0x3C | 0x3E);
                if !wrapper {
                    saw_punct = true;
                    // Structural units beside a marker are JSON
                    // syntax after the benign masked value.
                    if !matches!(
                        code,
                        0x2A | 0x2E
                            | 0x2026
                            | 0x3A
                            | 0x2C
                            | 0x3B
                            | 0x3D
                            | 0xFF1A
                            | 0xFF0C
                            | 0xFF1B
                            | 0xFF1D
                    ) {
                        marker_only = false;
                    }
                }
            };
            if let Some(code) = first_code {
                note_marker(code);
            }
            let mut j = idx;
            while j < end {
                let k = self.skip_space_invisible(j);
                if k >= end {
                    break;
                }
                let r = self.runes[k];
                if matches!(r, 0x5C | 0x25) {
                    match self.resolve_chain(r, k + 1) {
                        Some((resolved, resolved_end, _)) => {
                            note_marker(resolved);
                            j = resolved_end;
                        }
                        None => break,
                    }
                } else {
                    note_marker(r);
                    j = k + 1;
                }
            }
            if marker_only && saw_punct {
                let mut m = self.skip_space_invisible(end);
                let start = m;
                while m < self.runes.len()
                    && (is_word_rune(self.runes[m])
                        || matches!(self.runes[m], 0x2E | 0x7E | 0x2B | 0x2F))
                {
                    m += 1;
                }
                let after_word: String = self.runes[start..m]
                    .iter()
                    .filter_map(|r| char::from_u32(*r))
                    .collect();
                // A following label (`api_key="***"` then
                // `api_key=***`) is not a token tail.
                let label_sep = self.skip_space_invisible(m);
                let is_label =
                    label_sep < self.runes.len() && matches!(self.runes[label_sep], 0x3D | 0x3A);
                // Plain words shielding a secret
                // (`api_key="***" ready <secret>`,
                // `api_key=Custom";" ready <secret>`) are not a
                // benign marker value either. A structural-only
                // segment with plain prose alone after it
                // (`{"api_key":";"}`, `api_key=";" certificate`)
                // keeps its bytes through this guard.
                if (!token_like(&after_word) || is_label)
                    && !self.plain_shield_credential_after(end)
                {
                    return 0;
                }
            }
        }
        if self.scheme_name_tail() && !self.name_preceded_by_quote() {
            return 2;
        }
        if self.scheme_value_pending || self.value_pending {
            return 2;
        }
        if self.in_secret_value && self.value_quote.is_none() && is_plain_head(&self.current_word) {
            return 2;
        }
        if separator_head_tail_re()
            .is_match(&self.tail())
            .unwrap_or(false)
        {
            return 2;
        }
        let word = self.tail_word();
        if is_secret_assignment_name(&word)
            || word.to_lowercase() == "authorization"
            || self.quoted_secret_name_tail()
        {
            if self.strong_value_punct_drop(end) {
                return 3;
            }
            let mut j = self.skip_space_invisible(end);
            let start = j;
            while j < self.runes.len()
                && (is_word_rune(self.runes[j])
                    || matches!(self.runes[j], 0x2E | 0x7E | 0x2B | 0x2F))
            {
                j += 1;
            }
            if j > start {
                let value: String = self.runes[start..j]
                    .iter()
                    .filter_map(|r| char::from_u32(*r))
                    .collect();
                if token_like(&value) {
                    return 3;
                }
            }
            // Plain words after the segment shielding a secret
            // (`password";" ready <secret>`): the segment is the
            // separator, plain words stay in the value span.
            if self.plain_shield_credential_after(end) {
                return 3;
            }
        }
        0
    }

    fn scheme_trailing_punct_drop(&self, idx: usize) -> bool {
        if !self.scheme_name_tail() {
            return false;
        }
        let run_end = self.separator_run_end(idx, false);
        let j = self.skip_space_invisible(run_end);
        if j >= self.runes.len() {
            return false;
        }
        if is_word_rune(self.runes[j]) && j == run_end && run_end > idx {
            // A glued `_`/`-` run before a word fragment is a name
            // continuation (`bearer___token=<secret>`,
            // `api_key--denied`), not trailing punctuation. Spaced
            // (`Bearer- <secret>`) and other glued punctuation
            // (`Bearer!<secret>`) drop.
            let units: Vec<u32> = self.runes[idx..run_end]
                .iter()
                .copied()
                .filter(|r| *r != 0x5C && *r != 0x25 && !is_invisible(*r))
                .collect();
            if !units.is_empty() && units.iter().all(|r| matches!(r, 0x5F | 0x2D)) {
                return false;
            }
        }
        is_quote_rune(self.runes[j]) || is_word_rune(self.runes[j])
    }

    /// JSON key shape to the right of `idx`: word fragments, a
    /// closing quote, then `:`/`=` (`_key":"`, `_key" : "`), so a
    /// split secret name inside a quoted key (`{"api\/_key":...}`)
    /// decodes like the bare `api\/_key=` form. Capped scan.
    fn json_key_separator_after(&self, idx: usize) -> bool {
        let mut j = idx;
        while j < self.runes.len() && j - idx <= 96 {
            let r = self.runes[j];
            if is_word_rune(r) || is_invisible(r) || r == 0x20 {
                j += 1;
                continue;
            }
            match self.slash_escape_end(j) {
                Some(slash_end) => j = slash_end,
                None => break,
            }
        }
        if j >= self.runes.len() || !is_quote_rune(self.runes[j]) {
            return false;
        }
        self.separator_after(j + 1)
    }

    /// Word fragments to the right, rejoined across invisible runs,
    /// capped so clusters stay linear. (word, first, after_char)
    fn right_fragments(&self, next_idx: usize, spaced: bool) -> (String, String, Option<u32>) {
        let mut j = if spaced {
            self.skip_space_invisible(next_idx)
        } else {
            self.skip_invisible(next_idx)
        };
        let mut fragments: Vec<String> = Vec::new();
        let mut total = 0usize;
        while j < self.runes.len() && is_word_rune(self.runes[j]) && total <= 80 {
            let start = j;
            while j < self.runes.len() && is_word_rune(self.runes[j]) && total <= 80 {
                j += 1;
                total += 1;
            }
            fragments.push(
                self.runes[start..j]
                    .iter()
                    .filter_map(|r| char::from_u32(*r))
                    .collect(),
            );
            let k = if spaced {
                self.skip_space_invisible(j)
            } else {
                self.skip_invisible(j)
            };
            if k == j || k >= self.runes.len() || !is_word_rune(self.runes[k]) {
                break;
            }
            j = k;
        }
        (
            fragments.concat(),
            fragments.first().cloned().unwrap_or_default(),
            self.runes.get(j).copied(),
        )
    }

    /// How two name fragments join into a secret name: 1 =
    /// directly (`api` + `_key`, `pass` + `word`), 2 = with an
    /// underscore (`access` + `token`, `secret` + `key`), 0 = no.
    fn join_action_for(&self, left: &str, right: &str) -> u8 {
        if left.is_empty() || right.is_empty() {
            return 0;
        }
        // Underscore joins only for known two-word names
        // (`access token`, `secret key`, `client secret`,
        // `api secret`, `bearer token`): a generic suffix join
        // would merge prose into the next assignment. The
        // underscore form is preferred over the direct join so
        // capitalised pairs (`Secret Key`, `Master Key`) reach a
        // name the rules recognise; `api key` keeps `apikey`.
        let left_lower = left.to_lowercase();
        let right_lower = right.to_lowercase();
        let head = [
            "access",
            "secret",
            "private",
            "client",
            "token",
            "auth",
            "refresh",
            "signing",
            "encryption",
            "master",
            "session",
            "id",
            "api",
            "bearer",
        ]
        .iter()
        .any(|h| {
            left_lower == *h
                || left_lower.ends_with(&format!("_{h}"))
                || left_lower.ends_with(&format!("-{h}"))
        });
        if head
            && matches!(
                right_lower.as_str(),
                "token" | "key" | "secret" | "value" | "cookie"
            )
            && !(left_lower == "api" && right_lower == "key")
            && is_secret_assignment_name(&format!("{left}_{right}"))
        {
            return 2;
        }
        if is_secret_assignment_name(&format!("{left}{right}")) {
            return 1;
        }
        0
    }

    /// A whole joined word that is a secret name, including the
    /// two-word names whose space/invisible was already dropped
    /// (`accesstoken` from `{"access token":...}`).
    fn is_joined_secret_word(&self, word: &str) -> bool {
        is_secret_assignment_name(word)
            || matches!(
                word.to_lowercase().as_str(),
                "accesstoken"
                    | "refreshtoken"
                    | "idtoken"
                    | "authtoken"
                    | "secretkey"
                    | "privatekey"
                    | "accesskey"
                    | "signingkey"
                    | "encryptionkey"
                    | "clientsecret"
                    | "tokenvalue"
                    | "secretvalue"
                    | "apisecret"
                    | "bearertoken"
                    | "masterkey"
            )
    }

    /// End of the word/space/invisible/slash run at `idx`, capped.
    fn word_space_end(&self, idx: usize) -> usize {
        let mut j = idx;
        while j < self.runes.len() && j - idx <= 96 {
            let r = self.runes[j];
            if is_word_rune(r) || is_invisible(r) || r == 0x20 {
                j += 1;
                continue;
            }
            match self.slash_escape_end(j) {
                Some(slash_end) => j = slash_end,
                None => break,
            }
        }
        j
    }

    /// A credential shape after the fragments at `idx`: a
    /// quoted-key separator (`_key":"`, `_key"==`) or a bare
    /// assignment/colon separator (`_key=`, `word:`, `token ==`).
    fn shape_after_fragments(&self, idx: usize) -> bool {
        self.json_key_separator_after(idx) || self.separator_after(self.word_space_end(idx))
    }

    /// A comparison against a benign plain word after the
    /// fragments at `idx` (`access token == ready`,
    /// `{"api key" == null`): the two-word name must not join, so
    /// benign text stays byte-identical. Token-shaped or quoted
    /// values still join/redact.
    fn comparison_benign_after(&self, idx: usize) -> bool {
        let mut j = self.skip_whitespace_invisible(self.word_space_end(idx));
        while j < self.runes.len() && is_quote_rune(self.runes[j]) {
            j = self.skip_whitespace_invisible(j + 1);
        }
        self.comparison_benign_operator_at(j)
    }

    /// A comparison operator at `idx` against a benign plain
    /// word (`!= ready`, `!\n= ready`, `== ***`): the operator
    /// and the plain word stay byte-identical, including after
    /// a quoted two-word key (`{"access token" != ready}`).
    fn comparison_benign_operator_at(&self, idx: usize) -> bool {
        let mut j = idx;
        if j < self.runes.len() && matches!(self.runes[j], 0x2260 | 0x2265 | 0x2264) {
            j = self.skip_whitespace_invisible(j + 1);
        } else if self.is_comparison_op_at(j) {
            // Consume the operator chars (`!`, optional second
            // `!`, then the `=`/`＝` run) across any split
            // whitespace (`!  =`, `!\t=`, `!\n=`, `! ! =`).
            j = self.skip_whitespace_invisible(j + 1);
            if j < self.runes.len() && matches!(self.runes[j], 0x21 | 0xFF01) {
                j = self.skip_whitespace_invisible(j + 1);
            }
            while j < self.runes.len() && matches!(self.runes[j], 0x3D | 0xFF1D) {
                j = self.skip_whitespace_invisible(j + 1);
            }
        } else {
            if j >= self.runes.len() || !matches!(self.runes[j], 0x3D | 0xFF1D) {
                return false;
            }
            j = self.skip_whitespace_invisible(j + 1);
            if j >= self.runes.len() || !matches!(self.runes[j], 0x3D | 0xFF1D) {
                return false;
            }
            while j < self.runes.len() && matches!(self.runes[j], 0x3D | 0xFF1D) {
                j = self.skip_whitespace_invisible(j + 1);
            }
        }
        if j >= self.runes.len() {
            return false;
        }
        let rest: String = self.runes[j..(j + 24).min(self.runes.len())]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        if rest.starts_with("***") || rest.starts_with("[redacted]") {
            return true;
        }
        let mut k = j;
        while k < self.runes.len() && is_word_rune(self.runes[k]) && k - j <= 24 {
            k += 1;
        }
        if k == j {
            return false;
        }
        let word: String = self.runes[j..k]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        is_plain_word_value(&word)
    }

    /// The output tail is inside a quoted key: a quote/bracket,
    /// then only word fragments and spaces (`{"api`, `{"access`).
    fn inside_quoted_key_tail(&self) -> bool {
        let mut end = self.out.len();
        while end > 0
            && (is_word_rune(self.out[end - 1]) || matches!(self.out[end - 1], 0x20 | 0x09))
        {
            end -= 1;
        }
        end > 0 && is_quote_rune(self.out[end - 1])
    }

    /// An invisible/space/slash between the current word and the
    /// next fragment joins with an underscore
    /// (`{"access<ZWSP>token":...}`, `access token=...`), so the
    /// plain `access_token` shape reaches the rules. Prose
    /// adjacency (`access<ZWSP>token is ready`) has no separator
    /// shape after the fragment and stays.
    fn underscore_join_adjacency(&self, next_idx: usize) -> bool {
        if self.in_secret_value || self.value_pending || self.current_word.is_empty() {
            return false;
        }
        let j = self.skip_space_invisible(next_idx);
        let start = self.slash_escape_end(j).unwrap_or(j);
        let (right_word, right_first, _after) = self.right_fragments(start, true);
        !right_word.is_empty()
            && (right_first == right_word || self.inside_quoted_key_tail())
            && self.join_action_for(&self.current_word, &right_word) == 2
            && !self.comparison_benign_after(start)
            && self.shape_after_fragments(start)
    }

    /// Decide a real space run at `idx` inside/around a JSON
    /// quoted key: 1 = drop it (`{"api _key":...}`,
    /// `{" api_key":...}`, `{"api_key ":...}`), 2 = it becomes
    /// the underscore of a two-word name
    /// (`{"access token":...}`), 0 = keep it (benign note keys,
    /// prose, values). Invisible+space mixes in every key
    /// position reach here or `secret_join_adjacency` with the
    /// same lookahead.
    fn json_key_space_action(&self, idx: usize) -> u8 {
        if self.in_secret_value
            || self.value_pending
            || self.in_scheme_value
            || self.scheme_value_pending
        {
            return 0;
        }
        let Some(&prev) = self.out.last() else {
            return 0;
        };
        let j = self.skip_space_invisible(idx);
        if j >= self.runes.len() {
            return 0;
        }
        if is_quote_rune(prev) {
            // After the opening quote/bracket.
            let start = self.slash_escape_end(j).unwrap_or(j);
            let (right_word, right_first, _after) = self.right_fragments(start, true);
            if !right_word.is_empty()
                && self.shape_after_fragments(start)
                && (self.is_joined_secret_word(&right_word)
                    || is_secret_assignment_name(&right_first))
            {
                return 1;
            }
            return 0;
        }
        if self.current_word.is_empty() {
            return 0;
        }
        if is_scheme_word(&self.current_word.to_lowercase()) && !self.inside_quoted_key_tail() {
            // A known two-word name headed by a scheme word
            // (`token value=`, `bearer token=`) still joins.
            let (scheme_right, _first, _after) = self.right_fragments(j, true);
            if !scheme_right.is_empty()
                && self.join_action_for(&self.current_word, &scheme_right) == 2
                && self.shape_after_fragments(j)
                && !self.comparison_benign_after(j)
            {
                return 2;
            }
            return 0;
        }
        if is_quote_rune(self.runes[j])
            && self.separator_after(j + 1)
            && is_secret_assignment_name(&self.current_word)
        {
            // Before the closing quote: `{"api_key ":...}`.
            return 1;
        }
        if let Some(slash_end) = self.slash_escape_end(j) {
            // Before a slash form: `{"api \/_key":...}`.
            // Benign `path /to` keeps its space.
            let (right_word, _first, _after) = self.right_fragments(slash_end, true);
            if right_word.is_empty() {
                return if (is_secret_assignment_name(&self.current_word)
                    || is_scheme_word(&self.current_word.to_lowercase()))
                    && (self.separator_after(slash_end) || self.json_key_separator_after(slash_end))
                {
                    1
                } else {
                    0
                };
            }
            if !self.shape_after_fragments(slash_end) {
                return 0;
            }
            if _first != right_word && !self.inside_quoted_key_tail() {
                return 0;
            }
            let action = self.join_action_for(&self.current_word, &right_word);
            if action == 1
                && is_secret_assignment_name(&right_word)
                && right_word.to_lowercase() != "key"
                && !self.inside_quoted_key_tail()
            {
                return 0;
            }
            if self.comparison_benign_after(slash_end) {
                return 0;
            }
            return action;
        }
        let (right_word, right_first, _after) = self.right_fragments(j, true);
        if right_word.is_empty() || !self.shape_after_fragments(j) {
            return 0;
        }
        if right_first != right_word && !self.inside_quoted_key_tail() {
            return 0;
        }
        let action = self.join_action_for(&self.current_word, &right_word);
        if action == 0 {
            return 0;
        }
        if self.comparison_benign_after(j) {
            return 0;
        }
        if action == 1
            && is_secret_assignment_name(&right_word)
            && right_word.to_lowercase() != "key"
            && !right_word.starts_with('_')
            && !right_word.starts_with('-')
            && !self.inside_quoted_key_tail()
        {
            // `hello api_key=...`: real separator before a whole
            // secret name; the assignment rule owns the value.
            return 0;
        }
        action
    }

    fn secret_shape_adjacency(&self, next_idx: usize) -> bool {
        let Some(&prev) = self.out.last() else {
            return false;
        };
        let j = self.skip_space_invisible(next_idx);
        if j >= self.runes.len() {
            return false;
        }
        let next = self.runes[j];
        if (prev == 0x3D || prev == 0x3A) && is_secret_assignment_name(&self.word_before_separator)
        {
            return true;
        }
        if !is_word_rune(prev) {
            return false;
        }
        if next == 0x3D || next == 0x3A || self.is_comparison_op_at(j) {
            return is_secret_assignment_name(&self.current_word);
        }
        if !is_word_rune(next) {
            return false;
        }
        let mut k = j;
        while k < self.runes.len() && is_word_rune(self.runes[k]) && k - j <= 80 {
            k += 1;
        }
        if !self.separator_after(k) {
            return false;
        }
        let next_token: String = self.runes[j..k]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        if !next_token.starts_with('_')
            && !next_token.starts_with('-')
            && is_secret_assignment_name(&next_token)
            && self.join_action_for(&self.current_word, &next_token) != 2
        {
            return false;
        }
        if self.join_action_for(&self.current_word, &next_token) != 0 {
            return true;
        }
        let combined = format!("{}{}", self.current_word, next_token).to_lowercase();
        [
            "key",
            "token",
            "secret",
            "pass",
            "auth",
            "credential",
            "session",
            "jwt",
            "pwd",
            "otp",
            "pin",
            "cvc",
            "cvv",
            "card",
            "private",
            "bearer",
            "basic",
            "cookie",
            "signature",
        ]
        .iter()
        .any(|n| combined.contains(n))
    }

    /// End index of a slash form at `idx` (plain `/`, escaped
    /// `\/`, percent/unicode-encoded slash), or None.
    fn slash_escape_end(&self, idx: usize) -> Option<usize> {
        match self.runes.get(idx) {
            Some(0x2F) => Some(idx + 1),
            Some(&intro @ (0x5C | 0x25)) => match self.resolve_chain(intro, idx + 1) {
                Some((0x2F, end, _)) => Some(end),
                _ => None,
            },
            _ => None,
        }
    }

    /// A plain slash splitting a JSON secret key joins like the
    /// escaped form. Benign `path/to` keeps its slash.
    fn slash_join_context(&self, idx: usize) -> bool {
        if self.quoted_name_before_separator().is_some() && self.separator_after(idx + 1) {
            return true;
        }
        if self.current_word.is_empty() {
            return false;
        }
        let (right_word, _right_first, _after) = self.right_fragments(idx + 1, true);
        if self.join_action_for(&self.current_word, &right_word) == 1
            && (_right_first == right_word || self.inside_quoted_key_tail())
            && self.shape_after_fragments(idx + 1)
            && !((is_scheme_word(&self.current_word.to_lowercase())
                || self.current_word.to_lowercase() == "authorization")
                && !self.inside_quoted_key_tail())
            && !(is_secret_assignment_name(&right_word)
                && right_word.to_lowercase() != "key"
                && !self.inside_quoted_key_tail())
        {
            return true;
        }
        (is_secret_assignment_name(&self.current_word)
            || is_scheme_word(&self.current_word.to_lowercase()))
            && right_word.is_empty()
            && (self.separator_after(idx + 1) || self.json_key_separator_after(idx + 1))
    }

    /// Join adjacency beyond a split name: scheme word, credential
    /// value, known token prefix or private-key dashes split by an
    /// invisible joins; benign prose adjacency does not.
    fn secret_join_adjacency(&self, next_idx: usize, newline_run: bool) -> bool {
        let Some(&prev) = self.out.last() else {
            return false;
        };
        let (right_word, right_first, after) = self.right_fragments(next_idx, false);
        let (spaced_word, _spaced_first, _spaced_after) = self.right_fragments(next_idx, true);
        let j = self.skip_invisible(next_idx);
        let next_char = self.runes.get(j).copied();
        let j_space = self.skip_space_invisible(next_idx);
        let next_char_space = self.runes.get(j_space).copied();
        // Invisible inside a JSON quoted key, alone or mixed
        // with real spaces in every position: before the slash
        // form, before the closing quote, after the opening
        // quote or brace, inside the name, or between closing
        // quote and separator. Benign note keys and prose keep
        // their invisible.
        if self.quoted_name_before_separator().is_some()
            && (matches!(next_char_space, Some(0x3A | 0x3D))
                || self.slash_escape_end(j_space).is_some())
        {
            return true;
        }
        if let Some(slash_end) = self.slash_escape_end(j_space) {
            if !self.current_word.is_empty() {
                let (slash_right, _first, _slash_after) = self.right_fragments(slash_end, true);
                if self.join_action_for(&self.current_word, &slash_right) != 0
                    && self.shape_after_fragments(slash_end)
                {
                    return true;
                }
                if (is_secret_assignment_name(&self.current_word)
                    || is_scheme_word(&self.current_word.to_lowercase()))
                    && slash_right.is_empty()
                    && (self.separator_after(slash_end) || self.json_key_separator_after(slash_end))
                {
                    return true;
                }
            }
        }
        if next_char_space.is_some_and(is_quote_rune)
            && self.separator_after(j_space + 1)
            && (is_secret_assignment_name(&self.current_word)
                || self.current_word.to_lowercase() == "authorization")
        {
            return true;
        }
        if matches!(prev, 0x7B | 0x2C) || is_quote_rune(prev) {
            let key_start = if next_char_space.is_some_and(is_quote_rune) {
                j_space + 1
            } else {
                j_space
            };
            let (key_word, key_first, _key_after) = self.right_fragments(key_start, true);
            if (self.is_joined_secret_word(&key_word) || is_secret_assignment_name(&key_first))
                && self.shape_after_fragments(key_start)
            {
                return true;
            }
        }
        if prev == 0x2D || next_char == Some(0x2D) {
            let look: String = self.runes[j..(j + 40).min(self.runes.len())]
                .iter()
                .filter_map(|r| char::from_u32(*r))
                .collect::<String>()
                .to_uppercase();
            let tail_upper = self.tail().to_uppercase();
            if look.contains("BEGIN")
                || look.contains("END")
                || tail_upper.contains("BEGIN")
                || tail_upper.contains("PRIVATE")
                || tail_upper.contains("PGP")
            {
                return true;
            }
        }
        let combined = format!("{}{}", self.current_word, right_word);
        let combined_lower = combined.to_lowercase();
        let after_is_separator = after.is_none()
            || matches!(after, Some(0x20 | 0x09 | 0x0A | 0x0D | 0x3A | 0x3D | 0x2D))
            || after.is_some_and(is_quote_rune);
        if !self.current_word.is_empty() && !spaced_word.is_empty() {
            // Split secret name across invisibles and/or real
            // spaces. A direct join before a whole secret name
            // outside a quoted key is a real separator, not a
            // joiner; underscore joins and quoted-key splits join.
            let join_action = self.join_action_for(&self.current_word, &spaced_word);
            if join_action != 0
                && (_spaced_first == spaced_word || self.inside_quoted_key_tail())
                && !((is_scheme_word(&self.current_word.to_lowercase())
                    || self.current_word.to_lowercase() == "authorization")
                    && join_action != 2
                    && !self.inside_quoted_key_tail())
                && self.shape_after_fragments(next_idx)
                && !self.comparison_benign_after(next_idx)
                && (join_action == 2
                    || spaced_word.starts_with('_')
                    || spaced_word.starts_with('-')
                    || spaced_word.to_lowercase() == "key"
                    || !is_secret_assignment_name(&spaced_word)
                    || self.inside_quoted_key_tail())
            {
                return true;
            }
        }
        if !self.current_word.is_empty() && !right_word.is_empty() {
            if (is_scheme_word(&combined_lower)
                || matches!(
                    combined_lower.as_str(),
                    "authorization"
                        | "begin"
                        | "end"
                        | "private"
                        | "pgp"
                        | "block"
                        | "digest"
                        | "cookie"
                ))
                && after_is_separator
            {
                return true;
            }
            if let Ok(Some(prefix)) = prefix_start_re().find(&combined) {
                if prefix.end() > self.current_word.len()
                    || self.current_word.ends_with('-')
                    || self.current_word.ends_with('_')
                    || self.current_word.ends_with('.')
                    || token_like(&right_first)
                {
                    return true;
                }
            }
        }
        if !right_first.is_empty() {
            let value_like = if newline_run {
                token_like(&right_first)
            } else {
                token_like(&self.current_word) || token_like(&right_first)
            };
            if value_like && self.in_scheme_value {
                return true;
            }
            if value_like
                && scheme_value_tail_re()
                    .is_match(&self.tail())
                    .unwrap_or(false)
            {
                return true;
            }
            if after == Some(0x40)
                && url_value_tail_re().is_match(&self.tail()).unwrap_or(false)
                && (token_like(&self.current_word)
                    || token_like(&right_first)
                    || combined.len() >= 16)
            {
                return true;
            }
        }
        self.secret_shape_adjacency(next_idx)
    }

    /// A complete assignment/header label right after an
    /// invisible run (`Custom<LF>api_key=...`,
    /// `Bearer<NBSP>note: ...`): the invisible is a real
    /// separator before that label, not a joiner splitting a
    /// secret shape, so joining would merge the previous word
    /// into the label and swallow it. A split name
    /// (`api<LF>_key=...`, `access<NBSP>token=...`), a split
    /// scheme word (`Bea<NBSP>rer:`) and a split token-shaped
    /// value (`abc123<NBSP>def=ghi`) still join.
    fn complete_label_after(&self, idx: usize) -> bool {
        if !self.current_word.is_empty() && self.inside_quoted_key_tail() {
            return false;
        }
        if self.current_word.is_empty() {
            // After a complete value
            // (`os.environ["X"]<LF>api_key=...`,
            // `api_key=***<LF>api_key=...`) the label still
            // starts a new assignment; after an opening quote
            // (`{"<ZWSP>api_key":...}`) it is the quoted key
            // itself.
            if self.out.is_empty() {
                return false;
            }
            let last = *self.out.last().unwrap();
            let closed_value = matches!(last, 0x5D | 0x29 | 0x7D | 0x2A | 0x3D | 0x3A)
                || (is_quote_rune(last)
                    && self.out.len() > 1
                    && (is_word_rune(self.out[self.out.len() - 2])
                        || self.out[self.out.len() - 2] == 0x2A));
            if !closed_value {
                return false;
            }
        }
        let mut j = self.skip_space_invisible(idx);
        if j < self.runes.len() && matches!(self.runes[j], 0x7B | 0x28 | 0x5B) {
            j = self.skip_space_invisible(j + 1);
        }
        let mut quoted = false;
        while j < self.runes.len() && is_quote_rune(self.runes[j]) {
            quoted = true;
            j += 1;
        }
        if quoted {
            j = self.skip_space_invisible(j);
        }
        let start = j;
        while j < self.runes.len() && is_word_rune(self.runes[j]) && j - start <= 64 {
            j += 1;
        }
        if j == start {
            return false;
        }
        // A fragment (`_key`, `-token`) is a split name, not a label.
        let first = self.runes[start];
        if !((0x41..=0x5A).contains(&first) || (0x61..=0x7A).contains(&first)) {
            return false;
        }
        let word: String = self.runes[start..j]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        let mut k = self.skip_space_invisible(j);
        if quoted && k < self.runes.len() && is_quote_rune(self.runes[k]) {
            k = self.skip_space_invisible(k + 1);
        }
        if k >= self.runes.len()
            || (!matches!(self.runes[k], 0x3A | 0x3D) && !self.is_comparison_op_at(k))
        {
            return false;
        }
        if self.runes[k] == 0x3A && !quoted && word.chars().any(|c| c.is_ascii_digit()) {
            // Token-shaped colon tail (`abc123:def456`), not a label.
            return false;
        }
        if self.runes[k] == 0x3D && k + 1 < self.runes.len() && self.runes[k + 1] == 0x3D {
            // Base64 padding (`abc123==`) is a value, not a
            // label; a comparison label (`api_key == ready`)
            // has a value after.
            let v = self.skip_space_invisible(k + 2);
            if v >= self.runes.len()
                || (!is_word_rune(self.runes[v]) && !is_quote_rune(self.runes[v]))
            {
                return false;
            }
        }
        // A right word that is already a whole secret name is a
        // complete label even when the joined form also ends in
        // a secret suffix (`Custom` + `api_key`); a fragment
        // that only joins into a name (`secret` + `key`) still
        // joins.
        if self.join_action_for(&self.current_word, &word) != 0 && !is_secret_assignment_name(&word)
        {
            return false;
        }
        let combined = format!("{}{}", self.current_word, word).to_lowercase();
        if is_scheme_word(&combined)
            || matches!(
                combined.as_str(),
                "authorization"
                    | "begin"
                    | "end"
                    | "private"
                    | "pgp"
                    | "block"
                    | "digest"
                    | "cookie"
            )
        {
            return false;
        }
        is_secret_assignment_name(&word) || !token_like(&self.current_word)
    }

    /// Decide one invisible run as a unit: a cluster is one
    /// decision with lookahead after the whole run, never a
    /// rescan per rune (quadratic on clusters).
    fn emit_invisible_run(
        &mut self,
        segment: &[u32],
        next_idx: usize,
        decoded_space: bool,
        force: bool,
    ) {
        let has_newline = segment.iter().any(|r| matches!(r, 0x0A | 0x0D));
        if self.complete_label_after(next_idx) {
            // Separator before a complete label: keep the
            // original separator runes (line break, tab, NBSP),
            // never join into the label; a control-only run
            // becomes one space.
            let mut emitted = false;
            for &r in segment {
                if preserve_eligible(r) {
                    self.emit(r);
                    emitted = true;
                }
            }
            if !emitted {
                self.emit(0x20);
            }
            return;
        }
        if has_newline {
            if self.underscore_join_adjacency(next_idx) {
                self.emit(0x5F);
                return;
            }
            if self.secret_join_adjacency(next_idx, true) {
                return;
            }
            for &r in segment {
                if preserve_eligible(r) {
                    self.emit(r);
                }
            }
            return;
        }
        if self.in_secret_value || self.value_pending {
            return;
        }
        // An invisible splitting `==` after a scheme or secret
        // name (`Bearer=<ZWSP>= <secret>`) joins the two equals.
        let mut prev_non_space = self.out.len();
        while prev_non_space > 0 && matches!(self.out[prev_non_space - 1], 0x20 | 0x09) {
            prev_non_space -= 1;
        }
        if prev_non_space > 0 && self.out[prev_non_space - 1] == 0x3D {
            let j = self.skip_space_invisible(next_idx);
            if j < self.runes.len()
                && self.runes[j] == 0x3D
                && (self.scheme_value_pending
                    || is_scheme_word(&self.word_before_separator.to_lowercase())
                    || is_secret_assignment_name(&self.word_before_separator)
                    || self.word_before_separator.to_lowercase() == "authorization")
            {
                return;
            }
        }
        if self.quote_context_tail() {
            return;
        }
        // Join before spacing: a scheme word inside a JSON key
        // must join, not become `token \/`; a bare scheme does
        // not join and still gets its separator space below. A
        // two-word name joins with its underscore instead.
        if self.underscore_join_adjacency(next_idx) {
            self.emit(0x5F);
            return;
        }
        if self.secret_join_adjacency(next_idx, false) {
            return;
        }
        if self.needs_space_tail() {
            self.emit(0x20);
            return;
        }
        if decoded_space {
            self.emit(0x20);
            return;
        }
        if force {
            return;
        }
        for &r in segment {
            if preserve_eligible(r) {
                self.emit(r);
            }
        }
    }

    fn emit_invisible(&mut self, original: u32, next_idx: usize, decoded_space: bool, force: bool) {
        self.emit_invisible_run(&[original], next_idx, decoded_space, force);
    }

    fn emit_decoded(&mut self, code: u32, next_idx: usize, from_percent: bool) {
        if code == 0x2F {
            // Decoded slash (JSON \/, %2f, \u002f) only reaches here
            // in a secret-shape context: separator after a scheme word
            // (`Bearer\/<secret>`), joiner inside or before a secret
            // name (`api\/_key=`, `api_key\/=`, `{"api\/_key":...}`,
            // `{"token\/":...}`, `{"api_key"\/:...}`). Before a
            // quote or `:`/`=` it joins instead of spacing, so the
            // quoted JSON key stays one name. Benign `path\/to`
            // never decodes (decode_context), so it stays literal.
            if (is_secret_assignment_name(&self.current_word)
                || self.current_word.to_lowercase() == "authorization"
                || self.secret_name_before_separator().is_some())
                && (self.separator_after(self.separator_run_end(next_idx, false))
                    || self.json_quote_separator_after(self.separator_run_end(next_idx, false)))
            {
                // Trailing mixed separator run (`api_key\/\_=`,
                // `{"api_key"\/-:...}`): drop the slash like the
                // rest of the run, never a separator space.
                return;
            }
            if self.underscore_join_adjacency(next_idx) {
                self.emit(0x5F);
            } else if self.needs_space_tail() && !self.separator_or_quote_after(next_idx) {
                self.emit(0x20);
            } else if self.strong_value_punct_drop(next_idx) {
                self.emit(0x3D);
            }
            return;
        }
        if matches!(code, 0x20 | 0x09 | 0x0A | 0x0D) {
            self.emit_invisible(0xA0, next_idx, true, false);
            return;
        }
        if is_invisible(code) {
            self.emit_invisible(code, next_idx, false, true);
            return;
        }
        if is_quote_rune(code) && self.in_secret_value && self.value_quote.is_some() {
            // Escaped quote inside a quoted secret value separates
            // head and tail like a space, so the quoted value
            // redacts whole instead of leaking the tail. A
            // benign/short remainder keeps the decoded quote.
            // Wrapped punctuation inside the quoted value
            // (`{"api_key":"Custom\"!\" <secret>"}`) separates
            // head and tail the same way; without this the
            // decoded quote closed the value at the head and
            // leaked the tail.
            if let Some(quoted_wrapped_end) = self.wrapped_punct_run_end(next_idx, Some(code)) {
                self.wrapped_remainder_end = quoted_wrapped_end;
                self.emit(0x20);
                return;
            }
            let (right_word, _first, _after) = self.right_fragments(next_idx, false);
            if right_word.len() >= 4
                && !matches!(
                    right_word.to_lowercase().as_str(),
                    "none" | "null" | "nil" | "undefined" | "true" | "false"
                )
            {
                self.emit(0x20);
                return;
            }
        }
        if is_fullwidth_separator(code) {
            // Encoded fullwidth separator in secret context
            // (`api_key\uFF1D<secret>`): the ASCII separator itself.
            self.emit(if code == 0xFF1D { 0x3D } else { 0x3A });
            return;
        }
        if matches!(code, 0x3A | 0x3D)
            && ((is_secret_assignment_name(&self.current_word)
                && self.name_preceded_by_quote()
                && self.json_quote_separator_after(next_idx))
                || (self.quoted_secret_name_tail()
                    && next_idx < self.runes.len()
                    && ((code == 0x3D && self.runes[next_idx] == 0x3A)
                        || (code == 0x3A && self.runes[next_idx] == 0x3D)
                        || (code == 0x3A && self.runes[next_idx] == 0x3A))))
        {
            // Encoded separator char trailing inside/after a quoted
            // secret key (`{"api_key\u003a":"..."}`, `{"api_key"\u003d:"..."}`):
            // drop it, the real separator follows.
            return;
        }
        if matches!(code, 0x24 | 0x3C | 0x7B | 0x25) && self.benign_var_tail(code, next_idx) {
            // Decoded leading punctuation of a benign variable
            // form (`Bearer \$TOKEN`, `Bearer %24TOKEN`): keep
            // it, so the benign marker survives normalisation.
            self.emit(code);
            return;
        }
        if matches!(code, 0x5F | 0x2D | 0x25 | 0x5C) || is_trailing_punct(code) {
            // Trailing escaped separator/punctuation run after a
            // whole secret name (`api_key\_\_=`,
            // `{"api_key\_":...}`, `api_key\.=`, `api_key\!=`,
            // `{"api_key"\_:"..."}` -- escape after the closing
            // quote, where the quote cleared `current_word`, so the
            // quoted tail is scanned too; also after a space before
            // the escape, `api_key \%21=...`, where `tail_word`
            // carries the context): drop it, so the plain
            // assignment shape reaches the rules instead of
            // splitting name from separator. A separator before a
            // word fragment (`api_key\_key=`) is kept. After a
            // scheme name the run before the value drops too
            // (`Bearer\. <secret>`, `Bearer\!<secret>`), with one
            // separator space when the value is glued; a strong name
            // takes `=` instead (`password\!<secret>`). The closing
            // quote of a quoted key (`{"api_key\":...}`) is never
            // dropped.
            // Escaped/encoded wrapped punctuation (`Bearer\"!\"
            // <secret>`, `Bearer%22!%22 <secret>`,
            // `api_key=Custom\"!\" <secret>`) drops like the
            // plain form; the remaining raw units drop in the
            // main loop.
            let wrapped = self.wrapped_punct_action(next_idx, Some(code));
            if wrapped != 0 {
                self.wrapped_remainder_end = self
                    .wrapped_punct_run_end(next_idx, Some(code))
                    .unwrap_or(0);
                if wrapped == 3 {
                    self.emit(0x3D);
                } else if self.out.is_empty() || !matches!(self.out.last(), Some(0x20 | 0x09)) {
                    self.emit(0x20);
                }
                return;
            }
            // An escaped quote after an unknown-scheme head in a
            // secret value (`api_key=Custom\"<secret>\"`) is the
            // tail delimiter, like after a known scheme word.
            if is_quote_rune(code)
                && self.in_secret_value
                && self.value_quote.is_none()
                && is_plain_head(&self.current_word)
            {
                let j = self.skip_space_invisible(next_idx);
                if j < self.runes.len() && is_word_rune(self.runes[j]) {
                    self.emit(0x20);
                    return;
                }
            }
            let secret_context = is_secret_assignment_name(&self.tail_word())
                || self.tail_word().to_lowercase() == "authorization"
                || self.quoted_secret_name_tail();
            if secret_context && !(is_quote_rune(code) && self.name_preceded_by_quote()) {
                let run_end = self.separator_run_end(next_idx, true);
                if self.separator_after(run_end) || self.json_quote_separator_after(run_end) {
                    return;
                }
            }
            if (is_trailing_punct(code) || matches!(code, 0x25 | 0x5C))
                && self.scheme_trailing_punct_drop(next_idx)
            {
                let run_end = self.separator_run_end(next_idx, false);
                let j = self.skip_space_invisible(run_end);
                if j < self.runes.len()
                    && is_word_rune(self.runes[j])
                    && j == run_end
                    && !self.runes[next_idx..run_end]
                        .iter()
                        .any(|r| matches!(r, 0x20 | 0x09) || is_invisible(*r))
                    && (self.out.is_empty() || !matches!(self.out.last(), Some(0x20 | 0x09)))
                {
                    self.emit(0x20);
                } else if j < self.runes.len()
                    && is_quote_rune(self.runes[j])
                    && !self.name_preceded_by_quote()
                    && j > run_end
                    && (self.out.is_empty() || !matches!(self.out.last(), Some(0x20 | 0x09)))
                {
                    // `Bearer\. "<secret>"`: keep the separator
                    // space before the quote.
                    self.emit(0x20);
                }
                return;
            }
            if (is_trailing_punct(code) || matches!(code, 0x25 | 0x5C))
                && !(is_quote_rune(code) && self.name_preceded_by_quote())
                && self.strong_value_punct_drop(next_idx)
            {
                self.emit(0x3D);
                return;
            }
        }
        if from_percent && code >= 0x80 {
            self.emit(0x25);
            for unit in format!("{code:02X}").chars() {
                self.emit(unit as u32);
            }
            return;
        }
        self.emit(code);
    }

    fn parse_hex(&self, idx: usize, digits: usize) -> Option<(u32, usize)> {
        let mut value = 0u32;
        let mut j = idx;
        for _ in 0..digits {
            j = self.skip_invisible(j);
            let h = hex_value(*self.runes.get(j)?)?;
            value = value * 16 + h;
            j += 1;
        }
        Some((value, j))
    }

    fn resolve_percent(&self, idx: usize) -> Option<(u32, usize)> {
        let (mut code, mut end) = self.parse_hex(idx + 1, 2)?;
        while code == 0x25 {
            let Some((next_code, next_end)) = self.parse_hex(end, 2) else {
                break;
            };
            code = next_code;
            end = next_end;
        }
        Some((code, end))
    }

    /// Resolve one escape chain: backslash/percent, JSON escapes
    /// (`\n`, `\t`, `\r`, `\b`, `\f`), `\u{...}`, repeated encoding.
    /// Returns (code, end, from_percent) or None if not an escape.
    fn resolve_chain(&self, intro: u32, start: usize) -> Option<(u32, usize, bool)> {
        let mut current_intro = intro;
        let mut idx = start;
        loop {
            if current_intro == 0x5C {
                let mut j = idx;
                loop {
                    let k = self.skip_invisible(j);
                    if k < self.runes.len() && self.runes[k] == 0x5C {
                        j = k + 1;
                        continue;
                    }
                    j = k;
                    break;
                }
                if j >= self.runes.len() {
                    return None;
                }
                let f = self.runes[j];
                let (code, end) = if f == 0x75 {
                    let brace = self.skip_invisible(j + 1);
                    let (code, end) = if brace < self.runes.len() && self.runes[brace] == 0x7B {
                        let mut value = 0u32;
                        let mut digits = 0;
                        let mut k = brace + 1;
                        while digits < 6 {
                            k = self.skip_invisible(k);
                            let Some(h) = self.runes.get(k).and_then(|r| hex_value(*r)) else {
                                break;
                            };
                            value = value * 16 + h;
                            digits += 1;
                            k += 1;
                        }
                        k = self.skip_invisible(k);
                        if digits == 0
                            || k >= self.runes.len()
                            || self.runes[k] != 0x7D
                            || value > 0x10FFFF
                        {
                            return None;
                        }
                        (value, k + 1)
                    } else {
                        self.parse_hex(j + 1, 4)?
                    };
                    if code > 0xFF
                        && !is_invisible(code)
                        && !is_quote_rune(code)
                        && !is_fullwidth_punct(code)
                        && !matches!(code, 0x2026 | 0x2014 | 0x2013)
                    {
                        return None;
                    }
                    (code, end)
                } else if f == 0x78 {
                    self.parse_hex(j + 1, 2)?
                } else if matches!(f, 0x6E | 0x74 | 0x72) {
                    (
                        match f {
                            0x6E => 0x0A,
                            0x74 => 0x09,
                            _ => 0x0D,
                        },
                        j + 1,
                    )
                } else if matches!(f, 0x62 | 0x66) {
                    (if f == 0x62 { 0x08 } else { 0x0C }, j + 1)
                } else if is_escapable(f) {
                    (f, j + 1)
                } else if f == 0x25 {
                    let (percent_code, percent_end) = self.resolve_percent(j)?;
                    if !is_escapable(percent_code)
                        && percent_code != 0x20
                        && !is_invisible(percent_code)
                        && percent_code != 0x5C
                        && percent_code != 0x25
                    {
                        return None;
                    }
                    if percent_code != 0x5C && percent_code != 0x25 {
                        return Some((percent_code, percent_end, true));
                    }
                    (percent_code, percent_end)
                } else {
                    return None;
                };
                if code == 0x5C || code == 0x25 {
                    current_intro = code;
                    idx = end;
                    continue;
                }
                return Some((code, end, false));
            } else {
                // A decoded `%` with no hex after it is the trailing
                // percent itself (`api_key\%=...`, `api_key\u0025=...`),
                // not a failed escape.
                let Some((mut code, mut end)) = self.parse_hex(idx, 2) else {
                    return Some((0x25, idx, false));
                };
                while code == 0x25 {
                    let Some((next_code, next_end)) = self.parse_hex(end, 2) else {
                        break;
                    };
                    code = next_code;
                    end = next_end;
                }
                if code == 0x5C {
                    current_intro = 0x5C;
                    idx = end;
                    continue;
                }
                return Some((code, end, true));
            }
        }
    }

    /// End of a mixed trailing separator run at `idx`: plain,
    /// escaped, percent/unicode-encoded separator and trailing
    /// punctuation units in any mix (every ASCII/fullwidth
    /// punctuation, quote/bracket when `allow_quotes`), with
    /// invisibles or spaces between them (`\_-`, `_\_`, `\/_`,
    /// `%5f-`, `- %5f`, `...\_`, `\&...`, `!#%21`). Quotes are
    /// excluded unless `allow_quotes`, so the closing quote of a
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
    fn separator_run_end(&self, idx: usize, allow_quotes: bool) -> usize {
        let mut j = idx;
        while j < self.runes.len() {
            j = self.skip_invisible(j);
            while j < self.runes.len() && matches!(self.runes[j], 0x20 | 0x09) {
                j += 1;
            }
            j = self.skip_invisible(j);
            if j >= self.runes.len() {
                break;
            }
            let r = self.runes[j];
            if matches!(r, 0x5F | 0x2D | 0x2F)
                || (is_trailing_punct(r) && (allow_quotes || !is_quote_rune(r)))
            {
                j += 1;
                continue;
            }
            if matches!(r, 0x5C | 0x25) {
                match self.resolve_chain(r, j + 1) {
                    Some((resolved, resolved_end, _)) => {
                        if matches!(resolved, 0x5F | 0x2D | 0x2F | 0x25 | 0x5C)
                            || (is_trailing_punct(resolved)
                                && (allow_quotes || !is_quote_rune(resolved)))
                        {
                            j = resolved_end;
                            continue;
                        }
                    }
                    None => {
                        if r == 0x25 {
                            j += 1;
                            continue;
                        }
                    }
                }
            }
            break;
        }
        j
    }

    /// Whether a decoded escape sits in a secret-shape context.
    /// Benign percent/quote/JSON escapes in prose stay literal.
    fn decode_context(&self, code: u32, end: usize) -> bool {
        if self.in_secret_value || self.value_pending || self.scheme_value_pending {
            return true;
        }
        if self.quote_context_tail() || self.needs_space_tail() {
            return true;
        }
        let cur = self.current_word.to_lowercase();
        let is_scheme = is_scheme_word(&cur);
        let is_secret_name = is_secret_assignment_name(&self.current_word);
        let code_is_separator = code == 0x20
            || is_invisible(code)
            || is_quote_rune(code)
            || matches!(code, 0x3D | 0x3A | 0x2D | 0x2F | 0x25 | 0x5C)
            || is_fullwidth_separator(code)
            || is_trailing_punct(code);
        // `{"api_key"\/:"..."}`: escaped slash between the closing
        // quote of a secret key and its separator. The quote
        // cleared current_word, so scan the tail for the quoted
        // name (quoted_name_before_separator).
        if (code_is_separator || code == 0x5F)
            && self.quoted_secret_name_tail()
            && (is_fullwidth_separator(code)
                || self.separator_after(self.separator_run_end(end, true)))
        {
            // Includes a trailing escape after the closing quote
            // (`{"api_key"\_:"..."}`, `{"api_key"\-:"..."}`).
            return true;
        }
        if matches!(code, 0x5F | 0x2D) {
            // Escaped separator run inside a secret name
            // (`api\_\_key=`, `pass\_\_word=`, `{"api\_\_key":...}`):
            // scan through the whole run and the name fragments
            // after it before judging the shape. Benign
            // `path\_to\_file` forms no secret name and stays
            // literal. A trailing run after a whole secret name
            // decodes too and is dropped in emit_decoded.
            let mut j = end;
            let mut collected = String::new();
            if let Some(c) = char::from_u32(code) {
                collected.push(c);
            }
            for _ in 0..64 {
                if j >= self.runes.len() {
                    break;
                }
                j = self.skip_invisible(j);
                if j >= self.runes.len() {
                    break;
                }
                let r = self.runes[j];
                if is_word_rune(r) {
                    if let Some(c) = char::from_u32(r) {
                        collected.push(c);
                    }
                    j += 1;
                    continue;
                }
                if matches!(r, 0x5C | 0x25) {
                    if let Some((resolved, resolved_end, _)) = self.resolve_chain(r, j + 1) {
                        if matches!(resolved, 0x5F | 0x2D) {
                            if let Some(c) = char::from_u32(resolved) {
                                collected.push(c);
                            }
                            j = resolved_end;
                            continue;
                        }
                    }
                }
                break;
            }
            if is_secret_assignment_name(&format!("{}{}", self.current_word, collected))
                && self.shape_after_fragments(j)
            {
                return true;
            }
            if is_secret_name || cur == "authorization" {
                let run_end = self.separator_run_end(end, true);
                if self.separator_after(run_end) || self.json_quote_separator_after(run_end) {
                    return true;
                }
            }
        }
        if code_is_separator
            && self.current_word.is_empty()
            && (is_secret_assignment_name(&self.tail_word())
                || self.tail_word().to_lowercase() == "authorization"
                || self.scheme_name_tail())
            && (self.separator_after(self.separator_run_end(end, true))
                || self.json_quote_separator_after(self.separator_run_end(end, true))
                || self.scheme_trailing_punct_drop(end)
                || self.strong_value_punct_drop(end)
                || is_fullwidth_separator(code))
        {
            // Space/invisible before an encoded trailing unit
            // (`api_key %21=...`, `password %21<secret>`,
            // `Bearer %21 <secret>`): the space cleared
            // `current_word`, `tail_word` still carries the
            // secret/scheme context.
            return true;
        }
        if (is_scheme
            || is_secret_name
            || matches!(
                cur.as_str(),
                "authorization"
                    | "begin"
                    | "private"
                    | "end"
                    | "pgp"
                    | "block"
                    | "digest"
                    | "cookie"
                    | "key"
            ))
            && code_is_separator
        {
            return true;
        }
        if let Some(&last) = self.out.last() {
            if matches!(last, 0x3D | 0x3A)
                && (is_secret_assignment_name(&self.word_before_separator)
                    || matches!(
                        self.word_before_separator.to_lowercase().as_str(),
                        "authorization" | "cookie"
                    ))
            {
                return true;
            }
        }
        if is_quote_rune(code) && self.quoted_name_before_separator().is_some() {
            // {"api_key":\"***\"} — quote opening the value. The
            // separator is already emitted, so scan the tail for a
            // quoted secret name before it.
            let tail = self.tail();
            let trimmed = tail.trim_end_matches([':', '=', ' ', '\t']);
            if trimmed.ends_with(['"', '\'']) {
                return true;
            }
        }
        if self.in_scheme_value && is_word_rune(code) {
            return true;
        }
        if prefix_start_re()
            .is_match(&self.current_word)
            .unwrap_or(false)
            && (is_word_rune(code) || code_is_separator)
        {
            return true;
        }
        let (right_word, _right_first, after) = self.right_fragments(end, false);
        let (spaced_word, _spaced_first, _spaced_after) = self.right_fragments(end, true);
        let right_lower = right_word.to_lowercase();
        let code_char = if is_word_rune(code) {
            char::from_u32(code)
                .map(|c| c.to_string())
                .unwrap_or_default()
        } else {
            String::new()
        };
        let combined = format!("{}{}{}", self.current_word, code_char, right_word);
        let combined_lower = combined.to_lowercase();
        let decode_join = if _spaced_first == spaced_word || self.inside_quoted_key_tail() {
            self.join_action_for(&format!("{}{}", self.current_word, code_char), &spaced_word)
        } else {
            0
        };
        if (is_secret_assignment_name(&combined) || decode_join != 0)
            && !((is_scheme || cur == "authorization") && !self.inside_quoted_key_tail())
            && self.shape_after_fragments(end)
            && !(decode_join == 1
                && is_secret_assignment_name(&spaced_word)
                && spaced_word.to_lowercase() != "key"
                && !self.inside_quoted_key_tail())
        {
            // Guard keeps benign slash prose literal:
            // `path\/to api_key=...` is not a split secret name.
            return true;
        }
        if (is_scheme_word(&combined_lower)
            || matches!(
                combined_lower.as_str(),
                "authorization" | "begin" | "private" | "pgp" | "block"
            ))
            && (after.is_none()
                || matches!(after, Some(0x20 | 0x09 | 0x3A | 0x3D | 0x2D))
                || after.is_some_and(is_quote_rune))
        {
            return true;
        }
        if (code == 0x20 || is_invisible(code) || is_quote_rune(code))
            && (is_secret_assignment_name(&right_word)
                || is_scheme_word(&right_lower)
                || matches!(right_lower.as_str(), "authorization" | "begin" | "private"))
        {
            return true;
        }
        if let Ok(Some(prefix)) = prefix_start_re().find(&combined) {
            if prefix.end() > self.current_word.len() {
                return true;
            }
        }
        if code == 0x2D
            && (right_lower.starts_with("begin")
                || right_lower.starts_with("end")
                || self.tail().to_uppercase().contains("PRIVATE"))
        {
            return true;
        }
        if after == Some(0x40) && url_value_tail_re().is_match(&self.tail()).unwrap_or(false) {
            return true;
        }
        self.secret_join_adjacency(end, false)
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
    fn trailing_separator_action(&self, idx: usize) -> u8 {
        if idx < self.wrapped_remainder_end {
            return 1;
        }
        // A comparison operator is a separator, never trailing
        // punctuation (`api_key != ready` stays a benign state
        // check, `api_key != <secret>` redacts with the operator
        // preserved).
        if self.is_comparison_op_at(idx) {
            return 0;
        }
        if is_quote_rune(self.runes[idx]) {
            // Bounded quote run: rescanning a long delimiter
            // run at every quote is quadratic (must-fix5 perf).
            let mut j = idx;
            let mut quotes = 0usize;
            while j < self.runes.len() && is_quote_rune(self.runes[j]) && quotes <= 16 {
                j = self.skip_whitespace_invisible(j + 1);
                quotes += 1;
            }
            if quotes <= 16 && self.comparison_benign_operator_at(j) {
                return 0;
            }
        }
        if is_quote_rune(self.runes[idx]) && self.name_preceded_by_quote() {
            // A wrapped segment after the closing quote
            // (`{"api_key";" <secret>"}`) is a separator
            // substitute; the plain closing quote stays.
            return self.wrapped_punct_action(idx, None);
        }
        // An already-redacted value is not trailing punctuation
        // (`Bearer [redacted]`, `Bearer <redacted>` stay idempotent).
        let rest: String = self.runes[idx..(idx + 10).min(self.runes.len())]
            .iter()
            .filter_map(|r| char::from_u32(*r))
            .collect();
        if rest.starts_with("[redacted]") || rest.starts_with("<redacted>") {
            return 0;
        }
        // A benign variable form is not trailing punctuation
        // (`Bearer $TOKEN`, `Bearer ${TOKEN}`, `Bearer <TOKEN>`,
        // `Bearer {{TOKEN}}`, `Bearer %TOKEN%` stay
        // byte-identical; dropping the leading punctuation
        // destroyed the benign marker and the Authorization
        // rule redacted the name). Punctuation before the form
        // (`Bearer !$TOKEN`, `Bearer ... $TOKEN`) is part of
        // the same benign shape; the scan is bounded so a huge
        // punctuation run stays linear work.
        if self.benign_var_form_at(idx) || self.benign_var_in_progress(idx) {
            return 0;
        }
        if matches!(self.runes[idx], 0x25 | 0x5C) {
            // Encoded form (`Bearer %24TOKEN`): the decoded
            // leading punctuation is part of the benign form.
            if let Some((code, end, _)) = self.resolve_chain(self.runes[idx], idx + 1) {
                if self.benign_var_tail(code, end) {
                    return 0;
                }
            }
        }
        if self.scheme_name_tail() && !self.name_preceded_by_quote() {
            let mut k = idx;
            while k < self.runes.len()
                && k - idx < 16
                && (is_trailing_punct(self.runes[k])
                    || matches!(self.runes[k], 0x25 | 0x20 | 0x09)
                    || is_invisible(self.runes[k]))
            {
                k += 1;
                if self.benign_var_form_at(k) {
                    return 0;
                }
            }
        }
        // A benign masked head (`Bearer ***"`, `Bearer ..."`)
        // before a closing quote/end is the value itself, not
        // trailing punctuation hiding a secret.
        if self.scheme_name_tail()
            && !self.name_preceded_by_quote()
            && matches!(self.runes[idx], 0x2A | 0x2E | 0x2026)
        {
            let mut j = idx;
            while j < self.runes.len() && self.runes[j] == self.runes[idx] {
                j += 1;
            }
            let masked = if self.runes[idx] == 0x2026 {
                j > idx
            } else {
                j - idx >= 2
            };
            let k = self.skip_space_invisible(j);
            if masked && k >= self.runes.len() {
                return 0;
            }
            if masked && is_quote_rune(self.runes[k]) {
                // A token-shaped word after the quote is a quoted
                // value (`api_key... "<secret>"`), not a closing
                // quote.
                let mut m = self.skip_space_invisible(k + 1);
                let start = m;
                while m < self.runes.len()
                    && (is_word_rune(self.runes[m])
                        || matches!(self.runes[m], 0x2E | 0x7E | 0x2B | 0x2F))
                {
                    m += 1;
                }
                let after: String = self.runes[start..m]
                    .iter()
                    .filter_map(|r| char::from_u32(*r))
                    .collect();
                if after.is_empty() || !token_like(&after) {
                    return 0;
                }
            }
        }
        // Wrapped punctuation after a scheme/head/separator
        // (`Bearer"!" <secret>`, `api_key=Custom"!" <secret>`,
        // `Bearer: "!" <secret>`) is a separator substitute; the
        // plain-word form stays prose through the fidelity
        // return.
        let wrapped = self.wrapped_punct_action(idx, None);
        if wrapped != 0 {
            return wrapped;
        }
        let word = self.tail_word();
        let context = is_secret_assignment_name(&word)
            || word.to_lowercase() == "authorization"
            || self.quoted_secret_name_tail()
            || self.scheme_name_tail();
        if !context {
            // Plain punctuation after a separator awaiting its
            // value (`Bearer: ! <secret>`, `api_key= ! <secret>`)
            // is the same separator substitute; a quote alone
            // there is the value delimiter the rules already own.
            // Only a `!` run drops there: other punctuation is
            // a benign form lead/closer or marker
            // (`api_key=*** <secret>`, `api_key=$<secret>`,
            // `Authorization: [redacted] && [redacted]` stay
            // intact).
            if (self.scheme_value_pending || self.value_pending)
                && matches!(self.runes[idx], 0x21 | 0xFF01)
            {
                let run_end = self.separator_run_end(idx, true);
                let j = self.skip_space_invisible(run_end);
                if run_end > idx
                    && j < self.runes.len()
                    && (is_word_rune(self.runes[j]) || is_quote_rune(self.runes[j]))
                {
                    return 2;
                }
            }
            return 0;
        }
        let run_end_quotes = self.separator_run_end(idx, true);
        if run_end_quotes == idx {
            return 0;
        }
        if self.separator_after(run_end_quotes) || self.json_quote_separator_after(run_end_quotes) {
            return 1;
        }
        if is_quote_rune(self.runes[idx]) && self.scheme_name_tail() {
            // `Bearer"<secret>` / `Bearer" <secret>`: the quote is
            // the value delimiter the scheme rules already own.
            return 0;
        }
        if self.scheme_trailing_punct_drop(idx) {
            let run_end = self.separator_run_end(idx, false);
            let j = self.skip_space_invisible(run_end);
            return if j < self.runes.len() && is_quote_rune(self.runes[j]) {
                1
            } else {
                2
            };
        }
        if self.strong_value_punct_drop(run_end_quotes) {
            return 3;
        }
        0
    }

    /// End of the run `trailing_separator_action` drops at `idx`:
    /// with quotes when the whole quote run goes before a
    /// separator or a strong value (`api_key""=`,
    /// `password!"<secret>"`), without when only the punctuation
    /// before a quote goes (`Bearer("<secret>")` keeps its quote).
    fn trailing_run_end(&self, idx: usize, action: u8) -> usize {
        if idx < self.wrapped_remainder_end {
            return self.skip_space_invisible(self.wrapped_remainder_end);
        }
        // A wrapped segment drops exactly to its own end (plus
        // following spaces), so a benign form right after it
        // (`Bearer"!"$TOKEN`, `Bearer"!" ***`) is not swallowed
        // into the run.
        if let Some(wrapped_end) = self.wrapped_punct_run_end(idx, None) {
            if self.wrapped_punct_action(idx, None) != 0 {
                return self.skip_space_invisible(wrapped_end);
            }
        }
        if self.name_preceded_by_quote() {
            return self.separator_run_end(idx, false);
        }
        if action == 2 || action == 3 {
            return self.separator_run_end(idx, true);
        }
        let run_end_quotes = self.separator_run_end(idx, true);
        if self.separator_after(run_end_quotes) || self.json_quote_separator_after(run_end_quotes) {
            return run_end_quotes;
        }
        self.separator_run_end(idx, false)
    }

    /// Space/invisible before a trailing punctuation run after a
    /// scheme/secret name (`Bearer ... <secret>`,
    /// `Bearer<ZWSP>! <secret>`, `{"api_key ...":"..."}`,
    /// `Authorization<ZWSP>...: <secret>`, `password ! <secret>`):
    /// the space and the run drop together, keeping one separator
    /// space for a scheme value or `=` for a strong value. Benign
    /// forms (`Bearer ! certificate`, `api_key ! == ready`) stay
    /// byte-identical through the fidelity return.
    fn space_trailing_run(&self, idx: usize, invisible: bool) -> Option<(u8, usize)> {
        if self.in_secret_value || self.value_pending || self.in_scheme_value {
            return None;
        }
        let j = self.skip_space_invisible(idx);
        if j >= self.runes.len() {
            return None;
        }
        let r = self.runes[j];
        if !is_trailing_punct(r) && r != 0x25 && r != 0x5C {
            return None;
        }
        if r == 0x5C || r == 0x25 {
            match self.resolve_chain(r, j + 1) {
                None => {
                    if r == 0x5C {
                        return None;
                    }
                }
                Some((resolved, end, _)) => {
                    // An encoded benign variable form
                    // (`Bearer %24TOKEN`, `Bearer \$TOKEN`) is
                    // the value itself, not a trailing
                    // punctuation run hiding a secret.
                    if self.benign_var_tail(resolved, end) {
                        return None;
                    }
                    if resolved != 0x25
                        && !is_trailing_punct(resolved)
                        && !matches!(resolved, 0x5F | 0x2D | 0x2F)
                    {
                        return None;
                    }
                }
            }
        }
        let action = self.trailing_separator_action(j);
        if action == 0 {
            return None;
        }
        // Only intercept where the space itself hides the shape:
        // a scheme value (`Bearer ... <secret>`), inside a quoted
        // key (`{"api_key ...":"..."}`) or a strong value
        // (`password ! <secret>`). A secret name before a separator
        // (`api_key - = <secret>`, `{"api_key" ! :...}`) already
        // redacts through the trailing drop after the space, with
        // its original spacing preserved.
        if !self.scheme_name_tail()
            && !self.name_preceded_by_quote()
            && action != 3
            && !(invisible && self.tail_word().to_lowercase() == "authorization")
        {
            return None;
        }
        if action == 1
            && !self.name_preceded_by_quote()
            && !(invisible && self.tail_word().to_lowercase() == "authorization")
            && !matches!(
                collapse_sep(&self.tail_word().to_lowercase(), '-').as_str(),
                "bearer" | "basic" | "token" | "apikey"
            )
        {
            // `api_key & = <secret>` / `x-api-key & : <secret>`
            // already redact after the space with spacing preserved.
            return None;
        }
        Some((action, self.trailing_run_end(j, action)))
    }

    /// A fullwidth separator in secret context is the ASCII
    /// separator (`api_key＝<secret>`, `Authorization：<secret>`,
    /// `{"api_key"：...}`, `api_key＝＝ready`); benign fullwidth
    /// prose (`note： hello`) keeps its bytes.
    fn fullwidth_separator_context(&self) -> bool {
        // A fullwidth comparison (`api_key！＝ready`) keeps its
        // operator; the rules own the fullwidth form.
        if self
            .out
            .last()
            .is_some_and(|last| matches!(last, 0x21 | 0x3E | 0x3C | 0xFF01 | 0xFF1E | 0xFF1C))
        {
            return false;
        }
        let word = self.tail_word();
        if is_secret_assignment_name(&word)
            || word.to_lowercase() == "authorization"
            || self.quoted_secret_name_tail()
            || self.scheme_name_tail()
        {
            return true;
        }
        self.out
            .last()
            .is_some_and(|last| matches!(last, 0x3D | 0x3A))
            && (is_secret_assignment_name(&self.word_before_separator)
                || self.word_before_separator.to_lowercase() == "authorization"
                || is_scheme_word(&self.word_before_separator.to_lowercase()))
    }

    fn parse_chain(&mut self, intro: u32, start: usize) {
        let Some((code, end, from_percent)) = self.resolve_chain(intro, start) else {
            self.emit(intro);
            self.i = start;
            return;
        };
        if !self.decode_context(code, end) {
            let literal: Vec<u32> = self.runes[self.i..end].to_vec();
            for r in literal {
                self.emit(r);
            }
            self.i = end;
            return;
        }
        if (is_trailing_punct(code) || code == 0x25) && code != 0x2F {
            // A trailing escaped run after a whole secret name,
            // after the closing quote of a JSON secret key, or
            // after a scheme name drops WHOLE in one scan
            // (`api_key\.\.\.=`, `{"api_key"\_\_:"..."}`,
            // `Bearer\.\. <secret>`), so a huge escape run stays
            // linear instead of rescanning the remainder at
            // every unit. Small runs keep the per-unit path,
            // which preserves the original spacing.
            let secret_context = is_secret_assignment_name(&self.tail_word())
                || self.tail_word().to_lowercase() == "authorization"
                || self.quoted_secret_name_tail();
            if secret_context || self.scheme_name_tail() {
                let run_end = self.separator_run_end(end, true);
                if run_end - self.i > 256 {
                    if secret_context
                        && (self.separator_after(run_end)
                            || self.json_quote_separator_after(run_end))
                    {
                        self.i = run_end;
                        return;
                    }
                    if self.scheme_trailing_punct_drop(end) {
                        let j = self.skip_space_invisible(run_end);
                        self.i = run_end;
                        if j < self.runes.len()
                            && is_word_rune(self.runes[j])
                            && (self.out.is_empty()
                                || !matches!(self.out.last(), Some(0x20 | 0x09)))
                        {
                            self.emit(0x20);
                        }
                        return;
                    }
                }
            }
        }
        self.emit_decoded(code, end, from_percent);
        self.i = end;
    }
}

fn normalize_redaction_input(input: &str) -> String {
    let mut normalizer = Normalizer {
        runes: input.chars().map(|c| c as u32).collect(),
        out: Vec::new(),
        i: 0,
        current_word: String::new(),
        word_before_separator: String::new(),
        value_pending: false,
        in_secret_value: false,
        value_quote: None,
        scheme_value_pending: false,
        in_scheme_value: false,
        wrapped_remainder_end: 0,
    };
    while normalizer.i < normalizer.runes.len() {
        let r = normalizer.runes[normalizer.i];
        let trailing_action = if is_trailing_punct(r) || r == 0x25 {
            normalizer.trailing_separator_action(normalizer.i)
        } else {
            0
        };
        if trailing_action != 0 {
            normalizer.i = normalizer.trailing_run_end(normalizer.i, trailing_action);
            if trailing_action == 1
                && normalizer.i < normalizer.runes.len()
                && is_quote_rune(normalizer.runes[normalizer.i])
                && normalizer.scheme_name_tail()
                && !normalizer.name_preceded_by_quote()
                && (normalizer.out.is_empty()
                    || !matches!(normalizer.out.last(), Some(0x20 | 0x09)))
            {
                // `api_key... "<secret>"`: keep the separator space.
                normalizer.emit(0x20);
            } else if trailing_action == 2
                && (normalizer.out.is_empty()
                    || !matches!(normalizer.out.last(), Some(0x20 | 0x09)))
            {
                normalizer.emit(0x20);
            } else if trailing_action == 3 {
                normalizer.emit(0x3D);
            }
        } else if r == 0x5C || r == 0x25 {
            let start = normalizer.i + 1;
            normalizer.parse_chain(r, start);
        } else if (matches!(r, 0x3A | 0x3D) || is_fullwidth_separator(r))
            && ((is_secret_assignment_name(&normalizer.current_word)
                && normalizer.name_preceded_by_quote()
                && normalizer.json_quote_separator_after(normalizer.i + 1))
                || (normalizer.quoted_secret_name_tail()
                    && normalizer.i + 1 < normalizer.runes.len()
                    && ((r == 0x3D && normalizer.runes[normalizer.i + 1] == 0x3A)
                        || (r == 0x3A && normalizer.runes[normalizer.i + 1] == 0x3D)
                        || (r == 0x3A && normalizer.runes[normalizer.i + 1] == 0x3A)
                        || (r == 0xFF1D && normalizer.runes[normalizer.i + 1] == 0x3A)
                        || (r == 0xFF1A && normalizer.runes[normalizer.i + 1] == 0x3D)
                        || (r == 0xFF1A && normalizer.runes[normalizer.i + 1] == 0x3A))))
        {
            // Separator char trailing inside a quoted secret key
            // (`{"api_key:":"..."}`, `{"api_key=":"..."}`, fullwidth
            // `{"api_key：":"..."}`) or glued before the real
            // separator after the closing quote
            // (`{"api_key"=:"..."}`): drop it. A split comparison
            // (`{"api_key" = = ...}`, `== ready`) is a real
            // separator and stays.
            normalizer.i += 1;
        } else if is_fullwidth_separator(r) && normalizer.fullwidth_separator_context() {
            normalizer.emit(if r == 0xFF1D { 0x3D } else { 0x3A });
            normalizer.i += 1;
        } else if r == 0x20 {
            if let Some((action, run_end)) = normalizer.space_trailing_run(normalizer.i, false) {
                normalizer.i = run_end;
                if action == 1
                    && normalizer.i < normalizer.runes.len()
                    && is_quote_rune(normalizer.runes[normalizer.i])
                    && normalizer.scheme_name_tail()
                    && !normalizer.name_preceded_by_quote()
                    && (normalizer.out.is_empty()
                        || !matches!(normalizer.out.last(), Some(0x20 | 0x09)))
                {
                    normalizer.emit(0x20);
                } else if action == 2
                    && (normalizer.out.is_empty()
                        || !matches!(normalizer.out.last(), Some(0x20 | 0x09)))
                {
                    normalizer.emit(0x20);
                } else if action == 3 {
                    normalizer.emit(0x3D);
                }
                continue;
            }
            // A real space splitting a JSON quoted key name drops
            // (or becomes the two-word name's underscore); every
            // other space is ordinary text.
            match normalizer.json_key_space_action(normalizer.i) {
                1 => normalizer.i = normalizer.skip_space_invisible(normalizer.i),
                2 => {
                    normalizer.emit(0x5F);
                    normalizer.i = normalizer.skip_space_invisible(normalizer.i);
                }
                _ => {
                    normalizer.emit(r);
                    normalizer.i += 1;
                }
            }
        } else if r == 0x2F && normalizer.underscore_join_adjacency(normalizer.i + 1) {
            normalizer.emit(0x5F);
            normalizer.i += 1;
        } else if r == 0x2F && normalizer.slash_join_context(normalizer.i) {
            normalizer.i += 1;
        } else if is_invisible(r) {
            if let Some((action, run_end)) = normalizer.space_trailing_run(normalizer.i, true) {
                normalizer.i = run_end;
                if action == 1
                    && normalizer.i < normalizer.runes.len()
                    && is_quote_rune(normalizer.runes[normalizer.i])
                    && normalizer.scheme_name_tail()
                    && !normalizer.name_preceded_by_quote()
                    && (normalizer.out.is_empty()
                        || !matches!(normalizer.out.last(), Some(0x20 | 0x09)))
                {
                    normalizer.emit(0x20);
                } else if action == 2
                    && (normalizer.out.is_empty()
                        || !matches!(normalizer.out.last(), Some(0x20 | 0x09)))
                {
                    normalizer.emit(0x20);
                } else if action == 3 {
                    normalizer.emit(0x3D);
                }
                continue;
            }
            let mut j = normalizer.i;
            while j < normalizer.runes.len() && is_invisible(normalizer.runes[j]) {
                j += 1;
            }
            let segment: Vec<u32> = normalizer.runes[normalizer.i..j].to_vec();
            normalizer.emit_invisible_run(&segment, j, false, false);
            normalizer.i = j;
        } else {
            normalizer.emit(r);
            normalizer.i += 1;
        }
    }
    normalizer
        .out
        .iter()
        .filter_map(|r| char::from_u32(*r))
        .collect()
}

fn token_like(value: &str) -> bool {
    let core = value.trim_end_matches(['.', '_', '~', '+', '/', '-']);
    core.chars()
        .any(|c| c.is_ascii_digit() || "._~+/-".contains(c))
        || core.len() >= 12
}

/// Redact credential-shaped text from a whole transcript export.
///
/// Mirrors Dart `redactSecrets`. Runs on flutter_rust_bridge's thread pool,
/// so the UI isolate never blocks on multi-megabyte input.
pub fn redact_secrets_large(input: String) -> String {
    let rules = rules();
    let encoded_trigger = input.chars().any(|c| {
        c == '%' || c == '\\' || (is_invisible(c as u32) && !matches!(c, '\t' | '\n' | '\r'))
    });
    if !rules.candidate.is_match(&input).unwrap_or(false)
        && !encoded_trigger
        && !rules.json_key_shape.is_match(&input).unwrap_or(false)
    {
        return input;
    }
    let normalized = normalize_redaction_input(&input);
    if !rules.candidate.is_match(&normalized).unwrap_or(false) {
        return input;
    }
    let out = rules
        .private_key
        .replace_all(&normalized, REDACTED)
        .into_owned();
    let out = rules.token.replace_all(&out, REDACTED).into_owned();
    let out = rules
        .cvc
        .replace_all(&out, |caps: &Captures| {
            format!("{}{}{}", group(caps, 1), group(caps, 2), REDACTED)
        })
        .into_owned();
    let out = rules
        .card
        .replace_all(&out, |caps: &Captures| {
            format!("{}{}{}", group(caps, 1), group(caps, 2), REDACTED)
        })
        .into_owned();
    let out = rules
        .authorization_digest
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2).trim()) {
                format!("{}{}", group(caps, 1), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .authorization_unknown
        .replace_all(&out, |caps: &Captures| {
            // Unknown scheme or benign head plus tail: redact the
            // tail, keep the head. Wholly benign remainder stays.
            if is_comparison_sep(group(caps, 1))
                && !quoted_after_comparison(group(caps, 1))
                && (is_plain_word_value(group(caps, 2)) || is_benign_head(rules, group(caps, 2)))
                && group(caps, 4).is_empty()
                && group(caps, 6).is_empty()
                && !group(caps, 3).chars().any(|c| is_quote_rune(c as u32))
                && tail_tokens(group(caps, 5))
                    .iter()
                    .all(|token| is_plain_word_value(token) || is_benign_head(rules, token))
            {
                group(caps, 0).to_string()
            } else if sep_quote_space(group(caps, 3))
                && (ends_with_quote(group(caps, 1)) || is_guarded_benign_head(group(caps, 2)))
            {
                // Closing quote plus prose: judge the head alone.
                let head = group(caps, 2);
                if is_benign_head(rules, head) || !is_secret_value(rules, head) {
                    group(caps, 0).to_string()
                } else {
                    format!(
                        "{}{}{}{}{}{}",
                        group(caps, 1),
                        REDACTED,
                        group(caps, 3),
                        group(caps, 4),
                        group(caps, 5),
                        group(caps, 6)
                    )
                }
            } else if group(caps, 2).len() > 16
                && is_plain_word_value(group(caps, 2))
                && !tail_has_credential_like(rules, group(caps, 5))
            {
                // Long plain head plus plain prose: redact the
                // head alone, as the single-token rule did.
                format!(
                    "{}{}{}{}{}{}",
                    group(caps, 1),
                    REDACTED,
                    group(caps, 3),
                    group(caps, 4),
                    group(caps, 5),
                    group(caps, 6)
                )
            } else if tail_is_secret(rules, group(caps, 5)) {
                format!(
                    "{}{}{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    group(caps, 3),
                    group(caps, 4),
                    redact_tail_span(rules, group(caps, 5)),
                    group(caps, 6)
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .authorization
        .replace_all(&out, |caps: &Captures| {
            if is_comparison_sep(group(caps, 1))
                && !quoted_after_comparison(&format!("{}{}", group(caps, 1), group(caps, 2)))
                && is_plain_word_value(group(caps, 3))
            {
                group(caps, 0).to_string()
            } else if is_secret_value(rules, group(caps, 3)) {
                format!("{}{}{}", group(caps, 1), group(caps, 2), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .bearer
        .replace_all(&out, |caps: &Captures| {
            let value = group(caps, 2);
            if !comparison_plain(caps) && token_like(value) && is_secret_value(rules, value) {
                format!("{}{}{}", group(caps, 1), REDACTED, group(caps, 3))
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .basic
        .replace_all(&out, |caps: &Captures| {
            let value = group(caps, 2);
            let base64_like = value.len() % 4 != 1
                && (value
                    .chars()
                    .any(|c| c.is_ascii_digit() || "+/=".contains(c))
                    || value.len() >= 16);
            if !comparison_plain(caps) && base64_like && is_secret_value(rules, value) {
                format!("{}{}{}", group(caps, 1), REDACTED, group(caps, 3))
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .scheme_standalone
        .replace_all(&out, |caps: &Captures| {
            let value = group(caps, 2);
            if !comparison_plain(caps) && token_like(value) && is_secret_value(rules, value) {
                format!("{}{}{}", group(caps, 1), REDACTED, group(caps, 3))
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .scheme_plain_pipe
        .replace_all(&out, |caps: &Captures| {
            let tail = group(caps, 4);
            if tail_has_credential_like(rules, tail) {
                format!(
                    "{}{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    group(caps, 3),
                    redact_tail_span(rules, tail),
                    group(caps, 5)
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .sensitive_header
        .replace_all(&out, |caps: &Captures| {
            if comparison_benign_value(
                rules,
                caps,
                group(caps, 2),
                3,
                quoted_after_comparison(group(caps, 2)),
            ) {
                return group(caps, 0).to_string();
            }
            let prefix = format!("{}{}", group(caps, 1), group(caps, 2));
            if let Some(done) = value_alt_dispatch(rules, caps, prefix.clone(), 3, false) {
                done
            } else if is_secret_value(rules, group(caps, 13)) {
                format!("{}{}", prefix, REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .cookie_header
        .replace_all(&out, |caps: &Captures| {
            format!("{}{}{}", group(caps, 1), group(caps, 2), REDACTED)
        })
        .into_owned();
    let assigned = |caps: &Captures| {
        if comparison_benign_value(rules, caps, group(caps, 2), 4, !group(caps, 3).is_empty()) {
            return group(caps, 0).to_string();
        }
        let prefix = format!("{}{}{}", group(caps, 1), group(caps, 2), group(caps, 3));
        if let Some(done) = value_alt_dispatch(rules, caps, prefix.clone(), 4, false) {
            done
        } else if is_secret_value(rules, group(caps, 14)) {
            format!("{}{}", prefix, REDACTED)
        } else {
            group(caps, 0).to_string()
        }
    };
    let out = rules
        .quoted_assigned
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 4)) {
                format!(
                    "{}{}{}{}{}",
                    group(caps, 1),
                    group(caps, 2),
                    group(caps, 3),
                    REDACTED,
                    group(caps, 5)
                )
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules.env_assigned.replace_all(&out, assigned).into_owned();
    let out = rules.assigned.replace_all(&out, assigned).into_owned();
    let quoted_keyed = |caps: &Captures| {
        if caps.get(5).is_none() && comparison_benign_value(rules, caps, group(caps, 3), 7, false) {
            return group(caps, 0).to_string();
        }
        let prefix = format!("{}{}{}", group(caps, 1), group(caps, 2), group(caps, 3));
        if let Some(done) = value_alt_dispatch(rules, caps, prefix.clone(), 7, false) {
            done
        } else {
            let value = if caps.get(5).is_some() {
                group(caps, 5)
            } else {
                group(caps, 17)
            };
            if is_secret_value(rules, value) {
                format!("{}{}{}{}", prefix, group(caps, 4), REDACTED, group(caps, 6))
            } else {
                group(caps, 0).to_string()
            }
        }
    };
    let out = rules
        .quoted_key_assigned
        .replace_all(&out, quoted_keyed)
        .into_owned();
    let quoted_keyed_alt = |caps: &Captures| {
        if comparison_benign_value(
            rules,
            caps,
            group(caps, 3),
            4,
            quoted_after_comparison(group(caps, 3)),
        ) {
            return group(caps, 0).to_string();
        }
        let prefix = format!("{}{}{}", group(caps, 1), group(caps, 2), group(caps, 3));
        if let Some(done) = value_alt_dispatch(rules, caps, prefix.clone(), 4, false) {
            done
        } else if is_secret_value(rules, group(caps, 14)) {
            format!("{}{}", prefix, REDACTED)
        } else {
            group(caps, 0).to_string()
        }
    };
    let out = rules
        .quoted_key_assigned_alt
        .replace_all(&out, quoted_keyed_alt)
        .into_owned();
    let out = rules
        .keyed_inline
        .replace_all(&out, quoted_keyed)
        .into_owned();
    let out = rules
        .quoted_key_colon
        .replace_all(&out, quoted_keyed)
        .into_owned();
    let out = rules
        .keyed
        .replace_all(&out, |caps: &Captures| {
            let prefix = format!(
                "{}{}{}{}",
                group(caps, 1),
                group(caps, 2),
                group(caps, 3),
                group(caps, 4)
            );
            if let Some(done) = value_alt_dispatch(rules, caps, prefix.clone(), 5, false) {
                done
            } else if is_secret_value(rules, group(caps, 15)) {
                format!("{}{}", prefix, REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .aws_params
        .replace_all(&out, |caps: &Captures| {
            if comparison_benign_value(rules, caps, group(caps, 2), 3, false) {
                return group(caps, 0).to_string();
            }
            let prefix = format!("{}{}", group(caps, 1), group(caps, 2));
            if let Some(done) = value_alt_dispatch(rules, caps, prefix.clone(), 3, false) {
                done
            } else if is_secret_value(rules, group(caps, 13)) {
                format!("{}{}", prefix, REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .keyed_mid_line
        .replace_all(&out, |caps: &Captures| {
            let prefix = format!("{}{}{}", group(caps, 1), group(caps, 2), group(caps, 3));
            let name = collapse_sep(&group(caps, 1).to_lowercase(), '_');
            let strong_key = [
                "api_key",
                "api-key",
                "apikey",
                "private",
                "signing",
                "encryption",
                "access_key",
                "access-key",
                "api_secret",
                "api-secret",
                "bearer_token",
                "bearer-token",
                "master_key",
                "master-key",
                "pass-word",
                "pass_word",
                "password",
                "passwd",
                "passphrase",
                "pwd",
                "token",
                "credential",
                "client_secret",
                "client-secret",
                "secret_key",
                "secret-key",
                "session_id",
                "session-id",
                "sessionid",
                "jwt",
                "otp",
                "pin",
                "cvc",
                "cvv",
                "card",
            ]
            .iter()
            .any(|k| name.contains(k));
            if let Some(done) = value_alt_dispatch(rules, caps, prefix.clone(), 4, !strong_key) {
                return done;
            }
            let value = group(caps, 14);
            let token_like = strong_key || value.chars().any(|c| c.is_ascii_digit());
            if token_like && is_secret_value(rules, value) {
                format!("{}{}", prefix, REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    // Plain words after a scheme/secret name cannot shield a
    // credential tail (`Bearer ready <secret>`,
    // `password ready <secret>`); plain prose stays, only the
    // tail redacts. Percent-encoded prose (`hello%20world`) is
    // not a credential tail. Runs late so assignment/header
    // forms keep their established output.
    let plain_tail = |caps: &Captures| {
        let tail = group(caps, 4);
        if tail_token_like(tail) {
            format!(
                "{}{}{}{}{}",
                group(caps, 1),
                group(caps, 2),
                group(caps, 3),
                redact_tail_span(rules, tail),
                group(caps, 5)
            )
        } else {
            group(caps, 0).to_string()
        }
    };
    let out = rules
        .scheme_plain_tail
        .replace_all(&out, plain_tail)
        .into_owned();
    let out = rules
        .name_plain_tail
        .replace_all(&out, plain_tail)
        .into_owned();
    let out = rules
        .url_password
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2)) {
                format!("{}{}{}", group(caps, 1), REDACTED, group(caps, 3))
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .url_token
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2))
                && group(caps, 2)
                    .chars()
                    .any(|c| c.is_ascii_digit() || c == '-' || c == '_')
            {
                format!("{}{}{}", group(caps, 1), REDACTED, group(caps, 3))
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .query_param
        .replace_all(&out, |caps: &Captures| {
            if comparison_benign_value(rules, caps, group(caps, 1), 2, false) {
                return group(caps, 0).to_string();
            }
            if let Some(done) =
                value_alt_dispatch(rules, caps, group(caps, 1).to_string(), 2, false)
            {
                done
            } else if is_secret_value(rules, group(caps, 12)) {
                format!("{}{}", group(caps, 1), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    let out = rules
        .query_long_param
        .replace_all(&out, |caps: &Captures| {
            if is_secret_value(rules, group(caps, 2)) {
                format!("{}{}", group(caps, 1), REDACTED)
            } else {
                group(caps, 0).to_string()
            }
        })
        .into_owned();
    // Fidelity: when nothing was secret, the original bytes stand.
    if out == normalized {
        input
    } else {
        out
    }
}

#[cfg(test)]
mod tests {
    use super::redact_secrets_large;

    fn redact(input: &str) -> String {
        redact_secrets_large(input.to_string())
    }

    #[test]
    fn ordinary_prose_is_untouched() {
        let text = "The secret: rotate it weekly. Tokens are discussed here.";
        assert_eq!(redact(text), text);
    }

    #[test]
    fn already_redacted_and_lookups_are_benign() {
        for text in [
            "api_key=[redacted]",
            "api_key = os.environ[\"OPENAI_API_KEY\"]",
            "token: none",
            "password: ***",
        ] {
            assert_eq!(redact(text), text, "{text}");
        }
    }

    #[test]
    fn assignments_and_headers_are_redacted() {
        assert_eq!(redact("api_key=abcd1234efgh"), "api_key=[redacted]");
        assert_eq!(
            redact("OPENAI_API_KEY=abcd1234efgh"),
            "OPENAI_API_KEY=[redacted]"
        );
        assert_eq!(
            redact("Authorization: Bearer abcdefgh12345678"),
            "Authorization: Bearer [redacted]"
        );
        assert_eq!(
            redact("see https://user:hunter2pass@example.com/x"),
            "see https://user:[redacted]@example.com/x"
        );
        assert_eq!(
            redact("https://example.com/?access_token=abcd1234&ok=1"),
            "https://example.com/?access_token=[redacted]"
        );
    }

    #[test]
    fn redacted_output_never_still_holds_a_secret() {
        let once = redact("api_key=abcd1234efgh and Bearer abcdefgh12345678");
        assert_eq!(redact(&once), once);
    }

    #[test]
    fn strengthened_shapes_match_dart() {
        for (input, expected) in [
            (
                "Authorization: Basic dXNlcjpwYXNzd29yZA==",
                "Authorization: Basic [redacted]",
            ),
            ("bearer S3cr3tValue12345", "bearer [redacted]"),
            (
                "{\"a\":1,\"api_key\":\"S3cr3tValue12345\"}",
                "{\"a\":1,\"api_key\":\"[redacted]\"}",
            ),
            (
                "Cookie: session=S3cr3tValue12345; theme=dark",
                "Cookie: [redacted]",
            ),
            ("password=noneOfYourBusiness1", "password=[redacted]"),
            (
                "the bearer certificate is ready",
                "the bearer certificate is ready",
            ),
            ("password=none", "password=none"),
        ] {
            assert_eq!(redact(input), expected, "{input}");
        }
        assert!(
            !redact("Authorization: Digest username=\"u\", response=\"S3cr3tValue12345\"")
                .contains("S3cr3tValue12345")
        );
    }

    #[test]
    fn must_fix_shapes_match_dart() {
        let secret = "S3cr3tValue12345";
        for input in [
            format!("Authorization:\" {secret}"),
            format!("Authorization:\" Token {secret}"),
            format!("Bearer\" {secret}"),
            format!("Bearer:{secret}"),
            format!("Bearer={secret}"),
            "Bearer: abc123".to_string(),
            format!("api_key=Token {secret}"),
            format!("password=ApiKey {secret}"),
            "api_key=Bearer ab12".to_string(),
            "api_key=Basic ab12".to_string(),
            format!("api_key=***{secret}"),
            format!("password=none-{secret}"),
            format!("api_key=os.environ-{secret}"),
            format!("api%5fkey={secret}"),
            format!("Bearer%20{secret}"),
            format!("api%20_key={secret}"),
            format!("Authorization:%22{secret}%22"),
            format!("api%00_key={secret}"),
            format!("Bearer%2520{secret}"),
            format!("api\\x5fkey={secret}"),
            format!("api\\\u{0}_key={secret}"),
            format!("api\u{1680}_key={secret}"),
            format!("Bearer\u{fe0f}{secret}"),
            format!("-----BEGINPRIVATEKEY-----\n{secret}"),
            format!("-----BEGIN\u{0}RSA PRIVATE KEY-----\n{secret}"),
        ] {
            let out = redact(&input);
            assert!(out.contains("[redacted]"), "{input} -> {out}");
            assert!(!out.contains(secret), "{input} -> {out}");
            assert!(!out.contains("ab12"), "{input} -> {out}");
            assert!(!out.contains("abc123"), "{input} -> {out}");
        }
        for text in [
            "api_key=***",
            "api_key=[redacted]",
            "password=none",
            "api_key=Bearer ***",
            "api_key=Token [redacted]",
            "hello%20world",
            "the secret\u{a0}plan is ready",
            "Set the password in Settings, then pick a token budget.",
        ] {
            assert_eq!(redact(text), text, "{text}");
        }
    }

    #[test]
    fn revise2_shapes_match_dart() {
        let secret = "S3cr3tValue12345";
        // 1: unknown scheme / benign head + tail, whole span.
        for (input, expected) in [
            (
                format!("api_key=Custom {secret}"),
                "api_key=Custom [redacted]".to_string(),
            ),
            (
                "api_key=Custom ab12".to_string(),
                "api_key=Custom [redacted]".to_string(),
            ),
            (
                format!("api_key=*** {secret}"),
                "api_key=*** [redacted]".to_string(),
            ),
            (
                format!("password=none {secret}"),
                "password=none [redacted]".to_string(),
            ),
            (
                format!("https://x/?token=Custom {secret}&ok=1"),
                "https://x/?token=Custom [redacted]&ok=1".to_string(),
            ),
            (
                format!("https://x/?token=*** {secret}&ok=1"),
                "https://x/?token=*** [redacted]&ok=1".to_string(),
            ),
            (
                format!("Credential=Custom {secret}, Signature=abc123"),
                "Credential=Custom [redacted], Signature=[redacted]".to_string(),
            ),
            (
                format!("Credential=*** {secret}, x=1"),
                "Credential=*** [redacted], x=1".to_string(),
            ),
            (
                format!("Signature=none {secret}"),
                "Signature=none [redacted]".to_string(),
            ),
            // 3: PGP private key block.
            (
                format!(
                    "-----BEGIN PGP PRIVATE KEY BLOCK-----\n{secret}\n-----END PGP PRIVATE KEY BLOCK-----"
                ),
                "[redacted]".to_string(),
            ),
            // 5: non-ASCII quote after scheme.
            (
                format!("Bearer\u{201c}{secret}\u{201d}"),
                "Bearer\u{201c}[redacted]\u{201d}".to_string(),
            ),
            (
                format!("Bearer \u{201c}{secret}\u{201d}"),
                "Bearer \u{201c}[redacted]\u{201d}".to_string(),
            ),
            (
                format!("Bearer`{secret}`"),
                "Bearer`[redacted]`".to_string(),
            ),
            (
                format!("Bearer\u{ab}{secret}\u{bb}"),
                "Bearer\u{ab}[redacted]\u{bb}".to_string(),
            ),
            (
                format!("Token\u{2018}{secret}\u{2019}"),
                "Token\u{2018}[redacted]\u{2019}".to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        // 2/4: invisible joins, new invisible codes, JSON escapes.
        for input in [
            format!("Bea\u{a0}rer {secret}"),
            format!("Tok\u{200b}en {secret}"),
            format!("Auth\u{a0}orization: {secret}"),
            "Bearer abc123\u{a0}tail456".to_string(),
            format!("Bearer super\u{200b}{secret}"),
            "Authorization: abc123\u{a0}tail456".to_string(),
            "sk\u{a0}-proj1234abcdefghij".to_string(),
            "ghp\u{200b}_abcdefgh12345678".to_string(),
            "AK\u{a0}IAIOSFODNN7EXAMPLE".to_string(),
            format!("--\u{a0}---BEGIN RSA PRIVATE KEY-----\n{secret}"),
            format!("-----BEGIN RSA PRIVATE KEY--\u{a0}---\n{secret}"),
            format!("api\u{70f}_key={secret}"),
            format!("api\u{8e2}_key={secret}"),
            format!("api\u{fffc}_key={secret}"),
            format!("Bearer\u{70f}{secret}"),
            format!("Bearer\u{8e2}{secret}"),
            format!("Bearer\u{fffc}{secret}"),
            format!("-----BEGIN PGP PRIVATE KEY BLOCK-----\n{secret}"),
            format!(r"Bearer\n{secret}"),
            format!(r"Bearer\t{secret}"),
            format!(r"Token\r{secret}"),
            format!(r"pass\tword={secret}"),
            format!(r"api_key\n={secret}"),
            format!(r"password\b={secret}"),
            format!(r"api_key:\f{secret}"),
            format!(r"Bearer\f{secret}"),
            format!(r"api_key=\b{secret}"),
            format!(r"Authorization:\n{secret}"),
            format!(r"api\u{{5f}}key={secret}"),
            format!(r"Bearer\u{{20}}{secret}"),
            format!(r"api\u{{0}}_key={secret}"),
            format!("Basic\u{201e}{secret}\u{201c}"),
            format!("api_key=Bearer \u{201c}{secret}\u{201d}"),
            format!("Authorization: Custom \u{201c}{secret}\u{201d}"),
        ] {
            let out = redact(&input);
            assert!(out.contains("[redacted]"), "{input} -> {out}");
            assert!(!out.contains(secret), "{input} -> {out}");
            assert!(!out.contains("tail456"), "{input} -> {out}");
            assert_eq!(redact(&out), out, "idempotent {input} -> {out}");
        }
        // 6: invisible clusters are one decision, not quadratic.
        let bearer_run = format!("Bearer{}{secret}", "\u{0}".repeat(50000));
        assert!(!redact(&bearer_run).contains(secret));
        let nbsp_cluster = format!("api{}_key={secret}", "\u{a0}".repeat(50000));
        assert!(!redact(&nbsp_cluster).contains(secret));
        let benign_cluster = format!("the secret{}plan is ready", "\u{a0}".repeat(50000));
        assert_eq!(redact(&benign_cluster), benign_cluster);
        // 7 + benign whole remainder: byte-faithful.
        for text in [
            "api_key=*** ***",
            "api_key=*** [redacted]",
            "password=none none",
            "api_key=Custom ***",
            "https://x/?token=*** ***&ok=1",
            "Credential=*** ***, x=1",
            "api_key=[redacted] denied",
            "api_key=*** is set",
            "hello%20world",
            "api_key=%2A%2A%2A",
            r#"{\"api_key\":\"***\"}"#,
            r#"{"api_key":"***","note":"hi%20there"}"#,
            r"line1\nline2 api_key=***",
            "the bearer certificate\u{a0}is ready",
            "Bearer \u{201c}certificate\u{201d} is ready",
        ] {
            assert_eq!(redact(text), text, "{text}");
        }
        assert_eq!(
            redact(&format!("api_key={secret} hello%20world")),
            "api_key=[redacted] hello%20world"
        );
    }

    #[test]
    fn must_fix_slash_escape_and_quote_runes() {
        let secret = "S3cr3tValue12345";
        for (input, expected) in [
            (
                format!(r"Bearer\/{secret}"),
                "Bearer [redacted]".to_string(),
            ),
            (format!(r"Token\/{secret}"), "Token [redacted]".to_string()),
            (
                format!(r"api_key\/={secret}"),
                "api_key=[redacted]".to_string(),
            ),
            (
                format!(r"api\/_key={secret}"),
                "api_key=[redacted]".to_string(),
            ),
            // JSON quoted-key forms: slash inside the key name,
            // slash before the closing quote (scheme name token
            // must join, not space), slash between closing quote
            // and colon.
            (
                format!(r#"{{"api\/_key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"token\/":"{secret}"}}"#),
                r#"{"token":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_key"\/:"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            // Benign JSON slash forms stay byte-faithful.
            (
                r#"{"note":"path\/to/file"}"#.to_string(),
                r#"{"note":"path\/to/file"}"#.to_string(),
            ),
            (
                r#"{"note"\/:"path\/to"}"#.to_string(),
                r#"{"note"\/:"path\/to"}"#.to_string(),
            ),
            (
                r"path\/to/file is ready".to_string(),
                r"path\/to/file is ready".to_string(),
            ),
            (
                format!(r"path\/to api_key={secret}"),
                r"path\/to api_key=[redacted]".to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        for q in [
            '\u{201b}', '\u{ff40}', '\u{b4}', '\u{2032}', '\u{2bc}', '\u{2033}', '\u{2b9}',
            '\u{2bb}', '\u{2bd}', '\u{2035}', '\u{275b}', '\u{201f}', '\u{301d}',
        ] {
            assert_eq!(
                redact(&format!("Bearer{q}{secret}{q}")),
                format!("Bearer{q}[redacted]{q}"),
                "{q}"
            );
            assert_eq!(
                redact(&format!("Bearer {q}{secret}{q}")),
                format!("Bearer {q}[redacted]{q}"),
                "{q}"
            );
            assert!(
                !redact(&format!("Authorization: Bearer{q}{secret}{q}")).contains(secret),
                "{q}"
            );
            assert!(
                !redact(&format!("api_key=Custom {q}{secret}{q}")).contains(secret),
                "{q}"
            );
        }
        assert_eq!(
            redact("Bearer \u{201b}certificate\u{201b} is ready"),
            "Bearer \u{201b}certificate\u{201b} is ready"
        );
        // Benign prose with the new quote runes stays whole.
        for q in [
            '\u{2033}', '\u{2b9}', '\u{2bb}', '\u{2bd}', '\u{2035}', '\u{275b}', '\u{201f}',
            '\u{301d}',
        ] {
            let benign = format!("Bearer {q}certificate{q} is ready");
            assert_eq!(redact(&benign), benign, "{q}");
        }
    }

    #[test]
    fn must_fix2_scheme_quote_json_key_and_quote_runes() {
        let secret = "S3cr3tValue12345";
        let inv = '\u{200b}';
        let nbsp = '\u{a0}';
        for (input, expected) in [
            // 1. Unknown scheme, quote attached to the scheme word.
            (
                format!(r#"api_key=Custom"{secret}""#),
                r#"api_key=Custom"[redacted]""#.to_string(),
            ),
            (
                format!("api_key=Custom\u{201c}{secret}\u{201d}"),
                "api_key=Custom\u{201c}[redacted]\u{201d}".to_string(),
            ),
            (
                format!(r#"Authorization: Custom"{secret}""#),
                r#"Authorization: Custom"[redacted]""#.to_string(),
            ),
            (
                format!(r#"OPENAI_API_KEY=Custom"{secret}""#),
                r#"OPENAI_API_KEY=Custom"[redacted]""#.to_string(),
            ),
            (
                format!(r#"Credential=Custom"{secret}", Signature=abc123"#),
                r#"Credential=Custom"[redacted]", Signature=[redacted]"#.to_string(),
            ),
            (
                format!(r#"https://x/?token=Custom"{secret}"&ok=1"#),
                r#"https://x/?token=Custom"[redacted]"&ok=1"#.to_string(),
            ),
            (
                format!(r#"api_key=***"{secret}""#),
                r#"api_key=***"[redacted]""#.to_string(),
            ),
            (
                r#"api_key="***" denied"#.to_string(),
                r#"api_key="***" denied"#.to_string(),
            ),
            (
                r#"Authorization: "***" denied"#.to_string(),
                r#"Authorization: "***" denied"#.to_string(),
            ),
            // 2. Invisible before the slash form / in the JSON key.
            (
                format!(r#"{{"api{inv}\/_key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"token{nbsp}\/":"{secret}"}}"#),
                r#"{"token":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_key"{inv}\/:"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_key{inv}":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{{inv}"api_key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"note{inv}\/:"path\/to"}}"#),
                format!(r#"{{"note{inv}\/:"path\/to"}}"#),
            ),
            // 3. JSON key delimited by non-ASCII quotes.
            (
                format!("{{\u{301e}api_key\u{301f}:\"{secret}\"}}"),
                "{\u{301e}api_key\u{301f}:\"[redacted]\"}".to_string(),
            ),
            (
                format!("{{\u{201c}api_key\u{201d}:{secret}}}"),
                "{\u{201c}api_key\u{201d}:[redacted]}".to_string(),
            ),
            (
                format!(r#"{{`api_key`:"{secret}"}}"#),
                r#"{`api_key`:"[redacted]"}"#.to_string(),
            ),
            // 4. Quoted key with `=` separator.
            (
                format!(r#"{{"api_key"="{secret}"}}"#),
                r#"{"api_key"="[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_key" = Custom"{secret}"}}"#),
                r#"{"api_key" = Custom"[redacted]"}"#.to_string(),
            ),
            (
                format!("{{\u{301e}api_key\u{301f}=\u{301e}{secret}\u{301f}}}"),
                "{\u{301e}api_key\u{301f}=\u{301e}[redacted]\u{301f}}".to_string(),
            ),
            (
                r#""password"="correct horse battery""#.to_string(),
                r#""password"="[redacted]""#.to_string(),
            ),
            (
                "password=\u{201c}correct horse battery\u{201d}".to_string(),
                "password=\u{201c}[redacted]\u{201d}".to_string(),
            ),
            (
                r#"{"note"="path\/to"}"#.to_string(),
                r#"{"note"="path\/to"}"#.to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        // 5. Extra quote runes.
        for q in [
            '\u{2036}', '\u{2037}', '\u{275c}', '\u{275d}', '\u{275e}', '\u{301e}', '\u{301f}',
            '\u{300a}', '\u{300b}', '\u{276e}', '\u{276f}', '\u{a78c}', '\u{a78d}', '\u{2c8}',
            '\u{2ca}', '\u{2cb}',
        ] {
            assert_eq!(
                redact(&format!("Bearer{q}{secret}{q}")),
                format!("Bearer{q}[redacted]{q}"),
                "{q}"
            );
            assert_eq!(
                redact(&format!("api_key=Custom{q}{secret}{q}")),
                format!("api_key=Custom{q}[redacted]{q}"),
                "{q}"
            );
            let benign = format!("Bearer {q}certificate{q} is ready");
            assert_eq!(redact(&benign), benign, "{q}");
        }
    }

    #[test]
    fn must_fix3_json_key_space_brackets_and_double_equals() {
        let secret = "S3cr3tValue12345";
        let inv = '\u{200b}';
        let nbsp = '\u{a0}';
        for (input, expected) in [
            // 1. Invisible and/or real space in a JSON quoted key,
            // every position; two-word names join with underscore.
            (
                format!(r#"{{"api{inv} _key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api {inv}_key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"pass{nbsp} word":"{secret}"}}"#),
                r#"{"password":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"{inv} api_key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{ {inv}"api_key":"{secret}"}}"#),
                format!(r#"{{ {inv}"api_key":"[redacted]"}}"#),
            ),
            (
                format!(r#"{{{inv} "api_key":"{secret}"}}"#),
                r#"{ "api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_key{inv} ":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_key"{inv} :"{secret}"}}"#),
                r#"{"api_key" :"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api{inv} \/_key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api _key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{" api_key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_key ":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"access token":"{secret}"}}"#),
                r#"{"access_token":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"secret key":"{secret}"}}"#),
                r#"{"secret_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"client secret":"{secret}"}}"#),
                r#"{"client_secret":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api_ke y":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"tok en":"{secret}"}}"#),
                r#"{"token":"[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api \/ _key":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#.to_string(),
            ),
            (
                format!("x \"api _key\":\"{secret}\""),
                "x \"api_key\":\"[redacted]\"".to_string(),
            ),
            (
                format!("access token={secret}"),
                "access_token=[redacted]".to_string(),
            ),
            // Benign spaced keys/prose stay byte-identical.
            (
                r#"{"my note":"hello world"}"#.to_string(),
                r#"{"my note":"hello world"}"#.to_string(),
            ),
            (
                r#"{"token budget":"hello world"}"#.to_string(),
                r#"{"token budget":"hello world"}"#.to_string(),
            ),
            (
                "the access token is ready".to_string(),
                "the access token is ready".to_string(),
            ),
            (
                format!(r#"path\/to api_key={secret}"#),
                r#"path\/to api_key=[redacted]"#.to_string(),
            ),
            // 4. `==` assignment in every position.
            (
                format!("api_key=={secret}"),
                "api_key==[redacted]".to_string(),
            ),
            (
                format!("api_key == \"{secret}\""),
                "api_key == \"[redacted]\"".to_string(),
            ),
            (
                format!("OPENAI_API_KEY=={secret}"),
                "OPENAI_API_KEY==[redacted]".to_string(),
            ),
            (
                "password==\"correct horse battery\"".to_string(),
                "password==\"[redacted]\"".to_string(),
            ),
            (
                format!(r#"{{"api_key"=="{secret}"}}"#),
                r#"{"api_key"=="[redacted]"}"#.to_string(),
            ),
            (
                format!(r#"{{"api _key"=="{secret}"}}"#),
                r#"{"api_key"=="[redacted]"}"#.to_string(),
            ),
            (
                format!("api_key==Custom \"{secret}\""),
                "api_key==Custom \"[redacted]\"".to_string(),
            ),
            (
                format!("Bearer=={secret}"),
                "Bearer==[redacted]".to_string(),
            ),
            (
                format!("Authorization==Bearer {secret}"),
                "Authorization==Bearer [redacted]".to_string(),
            ),
            (
                format!("X-Api-Key=={secret}"),
                "X-Api-Key==[redacted]".to_string(),
            ),
            (
                format!("Credential==Custom\"{secret}\""),
                "Credential==Custom\"[redacted]\"".to_string(),
            ),
            ("api_key==***".to_string(), "api_key==***".to_string()),
            ("api_key == null".to_string(), "api_key == null".to_string()),
            ("note==hello".to_string(), "note==hello".to_string()),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        // 2. Bracket pairs delimit keys, values, scheme credentials.
        for (open, close) in [
            ('\u{27e8}', '\u{27e9}'),
            ('\u{27ea}', '\u{27eb}'),
            ('\u{3014}', '\u{3015}'),
            ('\u{3010}', '\u{3011}'),
            ('\u{ff3b}', '\u{ff3d}'),
        ] {
            assert_eq!(
                redact(&format!("Bearer{open}{secret}{close}")),
                format!("Bearer{open}[redacted]{close}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("api_key=Custom{open}{secret}{close}")),
                format!("api_key=Custom{open}[redacted]{close}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("{{{open}api_key{close}:\"{secret}\"}}")),
                format!("{{{open}api_key{close}:\"[redacted]\"}}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("{{\"api_key\":{open}{secret}{close}}}")),
                format!("{{\"api_key\":{open}[redacted]{close}}}"),
                "{open}"
            );
            let benign = format!("Bearer {open}certificate{close} is ready");
            assert_eq!(redact(&benign), benign, "{open}");
            let benign = format!("{{{open}note{close}:\"path/to\"}}");
            assert_eq!(redact(&benign), benign, "{open}");
        }
        // 3. Extra quote runes U+275F/U+2760 plus bracket
        // closers/openers used as quote delimiters.
        for q in ['\u{275f}', '\u{2760}', '\u{3011}', '\u{3015}', '\u{ff3b}'] {
            assert_eq!(
                redact(&format!("Bearer{q}{secret}{q}")),
                format!("Bearer{q}[redacted]{q}"),
                "{q}"
            );
            assert_eq!(
                redact(&format!("api_key=Custom{q}{secret}{q}")),
                format!("api_key=Custom{q}[redacted]{q}"),
                "{q}"
            );
            let benign = format!("Bearer {q}certificate{q} is ready");
            assert_eq!(redact(&benign), benign, "{q}");
        }
    }

    #[test]
    fn must_fix4_nested_split_eq_two_word_names() {
        let secret = "S3cr3tValue12345";
        // 1. Bracket+quote nested after a standalone scheme.
        for input in [
            format!("Bearer\u{27e8}\"{secret}\"\u{27e9}"),
            format!("Bearer \u{27e8}\"{secret}\"\u{27e9}"),
            format!("Bearer\u{27e8}'{secret}'\u{27e9}"),
            format!("Bearer\"\u{27e8}{secret}\u{27e9}\""),
            format!("Token\u{27e8}\"{secret}\"\u{27e9}"),
            format!("Basic\u{27e8}\"{secret}\"\u{27e9}"),
            format!("ApiKey\u{27e8}\"{secret}\"\u{27e9}"),
            format!("Bearer\u{27e8}\u{27e8}{secret}\u{27e9}\u{27e9}"),
            format!("Bearer\"\"{secret}\"\""),
            format!("Authorization: Bearer\u{27e8}\"{secret}\"\u{27e9}"),
            format!("api_key=Bearer\u{27e8}\"{secret}\"\u{27e9}"),
        ] {
            let out = redact(&input);
            assert!(!out.contains(secret), "{input} -> {out}");
            assert!(out.contains("[redacted]"), "{input} -> {out}");
            assert_eq!(redact(&out), out, "idempotent {input}");
        }
        assert_eq!(
            redact(&format!("Bearer\u{27e8}\"{secret}\"\u{27e9}")),
            "Bearer\u{27e8}\"[redacted]\"\u{27e9}"
        );
        for benign in [
            "Bearer \u{27e8}\"certificate\"\u{27e9} is ready",
            "Bearer\u{27e8}\"certificate\"\u{27e9} is ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // 2. `==` split by space/invisible, quoted and bare.
        for (input, expected) in [
            (
                format!("api_key = = \"{secret}\""),
                "api_key = = \"[redacted]\"".to_string(),
            ),
            (
                format!("api_key= = \"{secret}\""),
                "api_key= = \"[redacted]\"".to_string(),
            ),
            (
                format!("api_key =\u{200b}= \"{secret}\""),
                "api_key == \"[redacted]\"".to_string(),
            ),
            (
                format!("api_key = = {secret}"),
                "api_key = = [redacted]".to_string(),
            ),
            (
                format!("{{\"api_key\" = = \"{secret}\"}}"),
                "{\"api_key\" = = \"[redacted]\"}".to_string(),
            ),
            (
                format!("Bearer = = {secret}"),
                "Bearer = = [redacted]".to_string(),
            ),
            (
                format!("Bearer=\u{200b}= {secret}"),
                "Bearer== [redacted]".to_string(),
            ),
            (
                format!("Authorization = = {secret}"),
                "Authorization = = [redacted]".to_string(),
            ),
            (
                format!("token = = \"{secret}\""),
                "token = = \"[redacted]\"".to_string(),
            ),
            (
                "password = = \"correct horse battery\"".to_string(),
                "password = = \"[redacted]\"".to_string(),
            ),
            ("cvc = = 123".to_string(), "cvc = = [redacted]".to_string()),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        for benign in [
            "api_key = = \"***\"",
            "api_key = = null",
            "note = = hello",
            "Bearer = = certificate is ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // 3. Two-word bare names, any capitalisation.
        for (input, expected) in [
            (
                format!("Access Token={secret}"),
                "Access_Token=[redacted]".to_string(),
            ),
            (
                format!("ACCESS TOKEN={secret}"),
                "ACCESS_TOKEN=[redacted]".to_string(),
            ),
            (format!("Api Key={secret}"), "ApiKey=[redacted]".to_string()),
            (format!("API KEY={secret}"), "APIKEY=[redacted]".to_string()),
            (
                format!("Secret Key={secret}"),
                "Secret_Key=[redacted]".to_string(),
            ),
            (
                format!("Client Secret={secret}"),
                "Client_Secret=[redacted]".to_string(),
            ),
            (
                format!("Private Key={secret}"),
                "Private_Key=[redacted]".to_string(),
            ),
            (
                format!("Token Value={secret}"),
                "Token_Value=[redacted]".to_string(),
            ),
            (
                format!("Master Key={secret}"),
                "Master_Key=[redacted]".to_string(),
            ),
            (
                format!("Secret Key: {secret}"),
                "Secret_Key: [redacted]".to_string(),
            ),
            (
                format!("Access Token == {secret}"),
                "Access_Token == [redacted]".to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        for benign in [
            "the Access Token is ready",
            "the secret key is ready",
            "api key is ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // 4. JSON api secret / bearer token, pass-word, api__key,
        // api--key (bare forms too).
        for (input, expected) in [
            (
                format!("{{\"api secret\":\"{secret}\"}}"),
                "{\"api_secret\":\"[redacted]\"}".to_string(),
            ),
            (
                format!("{{\"bearer token\":\"{secret}\"}}"),
                "{\"bearer_token\":\"[redacted]\"}".to_string(),
            ),
            (
                format!("{{\"pass-word\":\"{secret}\"}}"),
                "{\"pass-word\":\"[redacted]\"}".to_string(),
            ),
            (
                format!("{{\"api__key\":\"{secret}\"}}"),
                "{\"api__key\":\"[redacted]\"}".to_string(),
            ),
            (
                format!("{{\"api--key\":\"{secret}\"}}"),
                "{\"api--key\":\"[redacted]\"}".to_string(),
            ),
            (
                format!("api secret={secret}"),
                "api_secret=[redacted]".to_string(),
            ),
            (
                format!("bearer token={secret}"),
                "bearer_token=[redacted]".to_string(),
            ),
            (
                format!("pass-word={secret}"),
                "pass-word=[redacted]".to_string(),
            ),
            (
                format!("api__key={secret}"),
                "api__key=[redacted]".to_string(),
            ),
            (
                format!("api--key={secret}"),
                "api--key=[redacted]".to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        for benign in [
            "{\"note\":\"hello world\"}",
            "{\"api note\":\"hello world\"}",
            "{\"api secret recipe\":\"hello world\"}",
            "{\"pass-word\":\"***\"}",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // 5. Sibling brackets and extra quote runes.
        for (open, close) in [
            ('\u{3008}', '\u{3009}'),
            ('\u{3016}', '\u{3017}'),
            ('\u{3018}', '\u{3019}'),
            ('\u{301a}', '\u{301b}'),
            ('\u{27e6}', '\u{27e7}'),
            ('\u{ff08}', '\u{ff09}'),
            ('\u{ff5b}', '\u{ff5d}'),
        ] {
            assert_eq!(
                redact(&format!("Bearer{open}{secret}{close}")),
                format!("Bearer{open}[redacted]{close}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("Bearer {open}{secret}{close}")),
                format!("Bearer {open}[redacted]{close}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("Token{open}{secret}{close}")),
                format!("Token{open}[redacted]{close}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("api_key={open}{secret}{close}")),
                format!("api_key={open}[redacted]{close}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("{{{open}api_key{close}:\"{secret}\"}}")),
                format!("{{{open}api_key{close}:\"[redacted]\"}}"),
                "{open}"
            );
            assert_eq!(
                redact(&format!("{{\"api_key\":{open}{secret}{close}}}")),
                format!("{{\"api_key\":{open}[redacted]{close}}}"),
                "{open}"
            );
            let benign = format!("Bearer {open}certificate{close} is ready");
            assert_eq!(redact(&benign), benign, "{benign}");
            let note = format!("{{{open}note{close}:\"path/to\"}}");
            assert_eq!(redact(&note), note, "{note}");
        }
        for q in [
            '\u{ff62}', '\u{ff63}', '\u{fe41}', '\u{fe43}', '\u{2034}', '\u{2017}',
        ] {
            assert_eq!(
                redact(&format!("Bearer{q}{secret}{q}")),
                format!("Bearer{q}[redacted]{q}"),
                "{q}"
            );
            assert_eq!(
                redact(&format!("Bearer {q}{secret}{q}")),
                format!("Bearer {q}[redacted]{q}"),
                "{q}"
            );
            assert_eq!(
                redact(&format!("api_key={q}{secret}{q}")),
                format!("api_key={q}[redacted]{q}"),
                "{q}"
            );
            let benign = format!("Bearer {q}certificate{q} is ready");
            assert_eq!(redact(&benign), benign, "{benign}");
        }

        // 6. Benign comparisons stay byte-identical.
        for benign in [
            "access token == ready",
            "api key == null",
            "Access Token == ready",
            "Api Key == null",
            "secret key == ready",
            "client secret == null",
            "api_key == ready",
            "access token == ***",
            "{\"access token\" == ready}",
            "{\"api key\" == null}",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }
    }

    #[test]
    fn must_fix5_benign_continuation_separator_runs_perf() {
        let secret = "S3cr3tValue12345";
        // 1. Benign comparison plus following plain words stays
        // byte-identical for every secret name, bare and quoted-key.
        for name in [
            "api_key",
            "apikey",
            "api-key",
            "token",
            "secret",
            "password",
            "passwd",
            "passphrase",
            "access_token",
            "refresh_token",
            "client_secret",
            "private_key",
            "secret_key",
            "master_key",
            "api_secret",
            "bearer_token",
            "session",
            "session_id",
            "auth",
            "jwt",
            "credential",
            "otp",
            "pin",
            "cvc",
            "card_number",
            "signature",
            "pwd",
            "OPENAI_API_KEY",
            "access token",
            "api key",
            "secret key",
            "client secret",
            "Access Token",
            "Api Key",
            "tokenValue",
            "apiKey",
            "my_secret",
            "x-api-key",
            "Authorization",
            "Token",
            "Credential",
            "Signature",
        ] {
            for benign in [
                format!("{name} == ready"),
                format!("{name} == ready now please"),
                format!("{name} == null now"),
                format!("{{\"{name}\" == ready}}"),
                format!("{{\"{name}\" == ready now please}}"),
            ] {
                assert_eq!(redact(&benign), benign, "{benign}");
            }
        }
        for benign in [
            "api_key == ready.",
            "(api_key == ready)",
            "api_key == ready, now please",
            "api_key == ready; token == ready now",
            "password == correct horse battery",
            "secret == rotate weekly please",
            "api_key == *** ready now",
            "api_key == Bearer certificate is ready",
            "Authorization == Bearer ready now",
            "Authorization == Custom ready now",
            "https://x/?token == ready now",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }
        // Token-shaped or quoted comparison values still redact.
        for (input, expected) in [
            (
                format!("api_key == ready {secret}"),
                "api_key == ready [redacted]".to_string(),
            ),
            (
                format!("api_key == Custom {secret}"),
                "api_key == Custom [redacted]".to_string(),
            ),
            (
                format!("Authorization == Custom {secret}"),
                "Authorization == Custom [redacted]".to_string(),
            ),
            (
                "api_key == \"ready\"".to_string(),
                "api_key == \"[redacted]\"".to_string(),
            ),
            (
                "{\"api_key\" == \"ready\"}".to_string(),
                "{\"api_key\" == \"[redacted]\"}".to_string(),
            ),
            (
                "{\"api_key\" == \u{27e8}ready\u{27e9}}".to_string(),
                "{\"api_key\" == \u{27e8}[redacted]\u{27e9}}".to_string(),
            ),
            (
                "Authorization == \"ready\"".to_string(),
                "Authorization == \"[redacted]\"".to_string(),
            ),
            (
                format!("api_key == Bearer {secret}"),
                "api_key == Bearer [redacted]".to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }

        // 2. Separator runs of three or more in secret names.
        for (input, expected) in [
            (
                format!("api___key={secret}"),
                "api___key=[redacted]".to_string(),
            ),
            (
                format!("api---key={secret}"),
                "api---key=[redacted]".to_string(),
            ),
            (
                format!("api_-_key={secret}"),
                "api_-_key=[redacted]".to_string(),
            ),
            (
                format!("api____key={secret}"),
                "api____key=[redacted]".to_string(),
            ),
            (
                format!("pass___word={secret}"),
                "pass___word=[redacted]".to_string(),
            ),
            (
                format!("pass---word={secret}"),
                "pass---word=[redacted]".to_string(),
            ),
            (
                format!("access___token={secret}"),
                "access___token=[redacted]".to_string(),
            ),
            (
                format!("secret___key={secret}"),
                "secret___key=[redacted]".to_string(),
            ),
            (
                format!("api___secret={secret}"),
                "api___secret=[redacted]".to_string(),
            ),
            (
                format!("bearer___token={secret}"),
                "bearer___token=[redacted]".to_string(),
            ),
            (
                format!("session___id={secret}"),
                "session___id=[redacted]".to_string(),
            ),
            (
                format!("session___cookie={secret}"),
                "session___cookie=[redacted]".to_string(),
            ),
            (
                format!("client___secret={secret}"),
                "client___secret=[redacted]".to_string(),
            ),
            (
                format!("token___value={secret}"),
                "token___value=[redacted]".to_string(),
            ),
            (
                format!("access_token___value={secret}"),
                "access_token___value=[redacted]".to_string(),
            ),
            (
                format!("my___key={secret}"),
                "my___key=[redacted]".to_string(),
            ),
            (
                format!("my___pass={secret}"),
                "my___pass=[redacted]".to_string(),
            ),
            (
                format!("OPENAI_API___KEY={secret}"),
                "OPENAI_API___KEY=[redacted]".to_string(),
            ),
            (
                format!("API___KEY={secret}"),
                "API___KEY=[redacted]".to_string(),
            ),
            (
                format!("PASS___WORD={secret}"),
                "PASS___WORD=[redacted]".to_string(),
            ),
            (
                format!("{{\"api___key\":\"{secret}\"}}"),
                "{\"api___key\":\"[redacted]\"}".to_string(),
            ),
            (
                format!("{{\"pass___word\":\"{secret}\"}}"),
                "{\"pass___word\":\"[redacted]\"}".to_string(),
            ),
            (
                format!("api___key: {secret}"),
                "api___key: [redacted]".to_string(),
            ),
            (
                format!("x---api---key={secret}"),
                "x---api---key=[redacted]".to_string(),
            ),
            (
                format!("x---api---key: {secret}"),
                "x---api---key: [redacted]".to_string(),
            ),
            (
                format!("Api---Key {secret}"),
                "Api---Key [redacted]".to_string(),
            ),
            (
                format!("set---cookie: session={secret}"),
                "set---cookie: [redacted]".to_string(),
            ),
            (
                "card___number=4111 1111 1111 1111".to_string(),
                "card___number=[redacted]".to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(&expected), expected, "idempotent {expected}");
        }
        assert!(!redact(&format!("https://x/?access___token={secret}&ok=1")).contains(secret));
        assert!(!redact(&format!("https://x/?api___key={secret}&ok=1")).contains(secret));
        for benign in [
            "api___key == ready now",
            "pass___word == ready now",
            "{\"api___key\" == ready now}",
            "{\"note___x\":\"hello world\"}",
            "Api---Key certificate is ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // 3. Nested delimiter run after Bearer stays linear.
        let run = "\u{27e8}\"".repeat(4000);
        let started = std::time::Instant::now();
        let out = redact(&format!("Bearer {run}{secret}"));
        assert!(!out.contains(secret));
        assert!(out.contains("[redacted]"));
        assert!(started.elapsed().as_millis() < 2000);
        let benign_run = format!("Bearer {run}certificate is ready");
        assert_eq!(redact(&benign_run), benign_run);
        assert!(!redact(&format!("Authorization: {run}{secret}")).contains(secret));
        assert!(!redact(&format!("Authorization{run}: {secret}")).contains(secret));
    }

    #[test]
    fn must_fix6_plain_shield_escape_runs_punctuation() {
        let secret = "S3cr3tValue12345";
        // 1. Benign == plus several plain words must not shield a
        // secret behind them, in every form, assignment and header
        // included.
        for input in [
            format!("api_key == ready now please {secret}"),
            format!("password == correct horse battery {secret}"),
            format!("{{\"api_key\" == ready now please {secret}}}"),
            format!("Authorization == ready now please {secret}"),
            format!("Authorization == Custom ready now {secret}"),
            format!("api_key == Bearer ready now {secret}"),
            format!("api_key == *** ready now {secret}"),
            format!("OPENAI_API_KEY == ready now please {secret}"),
            format!("https://x/?token == ready now please {secret}"),
            format!("Credential == ready now please {secret}"),
            format!("x-api-key == ready now please {secret}"),
            format!("api_key == ready, {secret}"),
            format!("api_key == ready! {secret}"),
            format!("api_key == ready now, please {secret}"),
            format!("api_key = ready now please {secret}"),
            format!("note api_key: ready now please {secret}"),
            format!("X-Api-Key: ready now please {secret}"),
            format!("Authorization: ready now please {secret}"),
            format!("https://x/?token=ready now please {secret}"),
            format!("Credential=ready now please {secret}"),
            format!("note secret: rotate weekly please {secret}"),
        ] {
            let out = redact(&input);
            assert!(!out.contains(secret), "{input} -> {out}");
            assert!(out.contains("[redacted]"), "{input} -> {out}");
            assert_eq!(redact(&out), out, "idempotent {input}");
        }
        assert_eq!(
            redact(&format!("api_key == ready now please {secret} denied")),
            "api_key == ready [redacted] denied"
        );
        assert_eq!(
            redact(&format!("OPENAI_API_KEY=Custom {secret} denied")),
            "OPENAI_API_KEY=Custom [redacted] denied"
        );

        // 2. Escaped separator runs in secret names.
        for (input, expected) in [
            (format!(r"api\_\_key={secret}"), "api__key=[redacted]"),
            (format!(r"api\_\_\_key={secret}"), "api___key=[redacted]"),
            (format!(r"api\-\-key={secret}"), "api--key=[redacted]"),
            (format!(r"api\_\-key={secret}"), "api_-key=[redacted]"),
            (format!(r"api\\_\\_key={secret}"), "api__key=[redacted]"),
            (format!(r"pass\_\_word={secret}"), "pass__word=[redacted]"),
            (
                format!(r"access\_\_token={secret}"),
                "access__token=[redacted]",
            ),
            (
                format!(r#"{{"api\_\_key":"{secret}"}}"#),
                r#"{"api__key":"[redacted]"}"#,
            ),
            (format!(r"api\_\_key: {secret}"), "api__key: [redacted]"),
            (
                format!(r"OPENAI_API\_\_KEY={secret}"),
                "OPENAI_API__KEY=[redacted]",
            ),
            (
                format!(r"x\-\-api\-\-key: {secret}"),
                "x--api--key: [redacted]",
            ),
            (format!(r"api%5f%5fkey={secret}"), "api__key=[redacted]"),
            (
                format!(r"api\u005f\u005fkey={secret}"),
                "api__key=[redacted]",
            ),
            (format!(r"api_key\_\_={secret}"), "api_key=[redacted]"),
            (
                format!(r#"{{"api_key\_":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#,
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(expected), expected, "idempotent {expected}");
        }
        for benign in [
            r"api\_\_key == ready now please",
            r"path\_to\_file is ready",
            r"note\_\_x hello world",
            r"secret\_plan is ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // Minor: benign sentence punctuation around plain words.
        for benign in [
            "api_key == ready!",
            "api_key == ready?",
            "api_key == ready:",
            "api_key == ready…",
            "api_key == (ready)",
            "api_key == ready now!",
            "password == correct horse!",
            "{\"api_key\" == ready!}",
            "Authorization == ready!",
            "api_key == ready-now please",
            "api_key == pending-review now",
            "api_key=[redacted] denied access now please",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // Perf: long plain-word tail stays linear.
        let plain_run = "ready now please ".repeat(7000);
        let started = std::time::Instant::now();
        let out = redact(&format!("api_key == {plain_run}{secret}"));
        assert!(!out.contains(secret));
        assert!(started.elapsed().as_millis() < 2000);
        let benign_run = format!("api_key == {plain_run}");
        assert_eq!(redact(&benign_run), benign_run);
    }

    #[test]
    fn must_fix8_ellipsis_ampersand_trailing_mixed_newline() {
        let secret = "S3cr3tValue12345";
        // 1. Ellipsis/dot runs and &/&& between plain words and a
        // secret are one span, in every form.
        for input in [
            format!("api_key == ready... {secret}"),
            format!("api_key == ready.. {secret}"),
            format!("api_key == ready.... {secret}"),
            format!("api_key == ready…… {secret}"),
            format!("api_key == ready & {secret}"),
            format!("api_key == ready && {secret}"),
            format!("api_key == ready & now {secret}"),
            format!("api_key == ready && now please {secret}"),
            format!("api_key == ready now & {secret}"),
            format!("password == correct... horse {secret}"),
            format!("{{\"api_key\" == ready... {secret}}}"),
            format!("{{\"api_key\" == ready && {secret}}}"),
            format!("Authorization == ready... {secret}"),
            format!("Authorization: ready... {secret}"),
            format!("Authorization: ready && now {secret}"),
            format!("api_key = ready... {secret}"),
            format!("api_key=ready & {secret}"),
            format!("X-Api-Key: ready && {secret}"),
            format!("https://x/?token == ready && {secret}"),
            format!("Credential == ready... {secret}"),
            format!("api_key == ready... denied {secret}"),
        ] {
            let out = redact(&input);
            assert!(!out.contains(secret), "{input} -> {out}");
            assert!(out.contains("[redacted]"), "{input} -> {out}");
            assert_eq!(redact(&out), out, "idempotent {input}");
        }
        assert_eq!(
            redact(&format!("api_key == ready... {secret}")),
            "api_key == ready... [redacted]"
        );
        assert_eq!(
            redact(&format!("api_key == ready && now {secret} denied")),
            "api_key == ready && [redacted] denied"
        );
        for benign in [
            "api_key == ready... denied",
            "api_key == ready.. denied now",
            "api_key == ready…… denied",
            "api_key == ready & denied",
            "api_key == ready && denied now",
            "password == correct... horse battery",
            "token=process.env.GITHUB_TOKEN",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }

        // 2. Trailing mixed separator runs after a whole secret
        // name drop whole.
        for (input, expected) in [
            (format!(r"api_key\_-={secret}"), "api_key=[redacted]"),
            (format!(r"api_key-\_={secret}"), "api_key=[redacted]"),
            (format!(r"api_key_\_={secret}"), "api_key=[redacted]"),
            (format!(r"api_key\-_={secret}"), "api_key=[redacted]"),
            (format!(r"api_key\/\_={secret}"), "api_key=[redacted]"),
            (format!(r"api_key\_\/={secret}"), "api_key=[redacted]"),
            (format!(r"api_key%5f-={secret}"), "api_key=[redacted]"),
            (format!(r"api_key-%5f={secret}"), "api_key=[redacted]"),
            (format!(r"api_key\u005f-={secret}"), "api_key=[redacted]"),
            (format!(r"api_key--={secret}"), "api_key=[redacted]"),
            (format!(r"api_key__={secret}"), "api_key=[redacted]"),
            (format!(r"api_key-_={secret}"), "api_key=[redacted]"),
            (format!(r"api_key_-={secret}"), "api_key=[redacted]"),
            (format!(r"api_key - = {secret}"), "api_key = [redacted]"),
            (format!(r"api_key\- - = {secret}"), "api_key = [redacted]"),
            (format!(r"password\_-={secret}"), "password=[redacted]"),
            (format!(r"x-api-key--: {secret}"), "x-api-key: [redacted]"),
            (
                format!(r"OPENAI_API_KEY--={secret}"),
                "OPENAI_API_KEY=[redacted]",
            ),
            (
                format!(r#"{{"api_key\_-":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#,
            ),
            (
                format!(r#"{{"api_key-\_":"{secret}"}}"#),
                r#"{"api_key":"[redacted]"}"#,
            ),
            (
                format!(r#"{{"api_key" - : "{secret}"}}"#),
                r#"{"api_key" : "[redacted]"}"#,
            ),
            (
                format!(r"Authorization\_-: {secret}"),
                "Authorization: [redacted]",
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input}");
            assert_eq!(redact(expected), expected, "idempotent {expected}");
        }
        for benign in [
            r"api_key\_- == ready now please",
            r"api_key-- == ready now",
            r"api_key--denied is ready",
            r"note\_-x hello world",
            r"path\_-to file is ready",
            "token- budget is ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }
        assert_eq!(
            redact(&format!("secret-key={secret}")),
            "secret-key=[redacted]"
        );
        assert_eq!(
            redact(&format!("{{\"pass-word\":\"{secret}\"}}")),
            "{\"pass-word\":\"[redacted]\"}"
        );

        // 3. Plain shield across a transcript newline is one
        // span; plain prose across it stays byte-identical and a
        // following label is never swallowed.
        for input in [
            format!("api_key == ready\nnow please {secret}"),
            format!("api_key == ready now\nplease {secret}"),
            format!("api_key == ready\n\nnow {secret}"),
            format!("api_key == ready\r\nnow {secret}"),
            format!("api_key = ready\nnow {secret}"),
            format!("note api_key: ready\nnow {secret}"),
            format!("api_key: ready\nnow {secret}"),
            format!("X-Api-Key: ready\nnow {secret}"),
            format!("Authorization: ready\nnow {secret}"),
            format!("{{\"api_key\" == ready\nnow {secret}}}"),
            format!("api_key == ready &\n{secret}"),
            format!("api_key == ready\n& {secret}"),
            format!("api_key == ready...\nnow {secret}"),
        ] {
            let out = redact(&input);
            assert!(!out.contains(secret), "{input:?} -> {out:?}");
            assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
            assert_eq!(redact(&out), out, "idempotent {input:?}");
        }
        for benign in [
            "api_key == ready\nnow please denied",
            "password == correct horse\nbattery staple",
            "api_key == ready\nnote: hello world",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }

        // Minor: benign em-dash, slash, plus, apostrophe and
        // accented plain words stay; behind them a secret
        // redacts.
        for benign in [
            "api_key == ready—now please",
            "api_key == ready — now please",
            "api_key == ready/now please",
            "api_key == ready / now please",
            "api_key == ready+now please",
            "api_key == ready + now please",
            "api_key == don't worry now",
            "api_key == don’t worry now",
            "api_key == café résumé naïve",
            "api_key == über ready",
            "password == correct—horse battery",
            "api_key == internationalization is ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign}");
        }
        for input in [
            format!("api_key == ready—now {secret}"),
            format!("api_key == ready/now {secret}"),
            format!("api_key == ready+now {secret}"),
            format!("api_key == don't worry {secret}"),
            format!("api_key == ready don’t worry {secret}"),
            format!("api_key == café résumé {secret}"),
            format!("api_key == ready — {secret}"),
            format!("api_key == ready / {secret}"),
            format!("api_key == ready + {secret}"),
            format!("api_key == internationalization now {secret}"),
        ] {
            let out = redact(&input);
            assert!(!out.contains(secret), "{input} -> {out}");
            assert!(out.contains("[redacted]"), "{input} -> {out}");
            assert_eq!(redact(&out), out, "idempotent {input}");
        }

        // Perf: long ellipsis/ampersand/newline plain runs
        // linear.
        let started = std::time::Instant::now();
        let dots = redact(&format!("api_key == ready{} {secret}", ".".repeat(4000)));
        let amps = redact(&format!("api_key == ready{} {secret}", " &".repeat(2000)));
        let lines = redact(&format!(
            "api_key == {}{secret}",
            "ready now\n".repeat(2000)
        ));
        assert!(!dots.contains(secret));
        assert!(!amps.contains(secret));
        assert!(!lines.contains(secret));
        assert!(started.elapsed().as_millis() < 2000);
    }

    #[test]
    fn must_fix9_following_label_never_swallowed() {
        let secret = "S3cr3tValue12345";
        // Benign head at the end of a line plus the next line's
        // assignment (session-history R2 export shape) stays
        // byte-identical.
        let r2 =
            "# Chat\n\n```python\napi_key = os.environ[\"OPENAI_API_KEY\"]\n```\napi_key=***\n";
        assert_eq!(redact(r2), r2);
        for benign in [
            "api_key = os.environ[\"X\"]\nhello world\n",
            "api_key=*** note: hello\n",
            "api_key=***\napi_key=***\n",
            "OPENAI_API_KEY=***\napi_key=***\n",
            "X-Api-Key: ***\napi_key=***\n",
            "https://x/?api_key=***\napi_key=***\n",
            "api_key=*** \"api_key\": \"***\"\n",
            "api_key=*** {\"api_key\": \"***\"}\n",
            "Bearer\napi_key=***\n",
            "Token\napi_key=***\n",
            "hello\u{a0}api_key=***\n",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
        // The following label still gets its own match.
        for (input, expected) in [
            (
                format!("api_key = os.environ[\"X\"]\napi_key={secret}\n"),
                "api_key = os.environ[\"X\"]\napi_key=[redacted]\n".to_string(),
            ),
            (
                "Authorization: Custom\napi_key=***\n".to_string(),
                "Authorization: [redacted]\napi_key=***\n".to_string(),
            ),
            (
                format!("Authorization: Custom\napi_key={secret}\n"),
                "Authorization: [redacted]\napi_key=[redacted]\n".to_string(),
            ),
            (
                "Authorization: Custom\u{a0}api_key=***\n".to_string(),
                "Authorization: [redacted]\u{a0}api_key=***\n".to_string(),
            ),
            (
                "api_key=Bearer\napi_key=***\n".to_string(),
                "api_key=[redacted]\napi_key=***\n".to_string(),
            ),
            (
                "Authorization: Bearer\napi_key=***\n".to_string(),
                "Authorization: [redacted]\napi_key=***\n".to_string(),
            ),
            (
                "api_key=Custom Signature=abc123\n".to_string(),
                "api_key=[redacted] Signature=[redacted]\n".to_string(),
            ),
            (
                format!("Credential=Custom {secret}, Signature=abc123\n"),
                "Credential=Custom [redacted], Signature=[redacted]\n".to_string(),
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(&expected), expected, "idempotent {expected:?}");
        }
        // Token-shaped tails and split shapes still redact/join.
        for input in [
            "api_key=*** abc123:def456".to_string(),
            "api_key=*** abc123==".to_string(),
            "api_key=Custom \"abc:def123\"".to_string(),
            "Bearer abc123:def456".to_string(),
            format!("api\n_key={secret}"),
            "Bearer abc123\ntail456".to_string(),
            format!("{{\"api\n_key\": \"{secret}\"}}"),
            format!("api_key = ready\nnow {secret}"),
        ] {
            let out = redact(&input);
            assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
            assert!(!out.contains(secret), "{input:?} -> {out:?}");
            assert_eq!(redact(&out), out, "idempotent {input:?}");
        }
    }

    #[test]
    fn must_fix10_trailing_punct_closing_quote_escape_pipe() {
        let secret = "S3cr3tValue12345";
        // 1. Trailing ellipsis/dot/&/dash (and |) after a whole
        // secret name, inside/after a quoted key, after a scheme.
        for (input, expected) in [
            (format!("api_key...={secret}"), "api_key=[redacted]"),
            (format!("api_key.={secret}"), "api_key=[redacted]"),
            (format!("api_key…={secret}"), "api_key=[redacted]"),
            (format!("api_key&={secret}"), "api_key=[redacted]"),
            (format!("api_key&&={secret}"), "api_key=[redacted]"),
            (format!("api_key—={secret}"), "api_key=[redacted]"),
            (format!("api_key–={secret}"), "api_key=[redacted]"),
            (format!("api_key|={secret}"), "api_key=[redacted]"),
            (format!("api_key...: {secret}"), "api_key: [redacted]"),
            (format!("password...={secret}"), "password=[redacted]"),
            (
                format!("Authorization...: {secret}"),
                "Authorization: [redacted]",
            ),
            (
                format!("Authorization& : {secret}"),
                "Authorization: [redacted]",
            ),
            (format!("x-api-key...: {secret}"), "x-api-key: [redacted]"),
            (
                format!("OPENAI_API_KEY...={secret}"),
                "OPENAI_API_KEY=[redacted]",
            ),
            (
                format!("{{\"api_key...\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key&\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\"...:\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\"—:\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (format!("Bearer... {secret}"), "Bearer [redacted]"),
            (format!("Bearer& {secret}"), "Bearer [redacted]"),
            (format!("Bearer— {secret}"), "Bearer [redacted]"),
            (format!("Bearer- {secret}"), "Bearer [redacted]"),
            (format!("Token... {secret}"), "Token [redacted]"),
            (format!("api_key... {secret}"), "api_key [redacted]"),
            (format!(r"api_key\.={secret}"), "api_key=[redacted]"),
            (format!(r"api_key\&={secret}"), "api_key=[redacted]"),
            (format!("api_key%2e={secret}"), "api_key=[redacted]"),
            (format!(r"api_key\u2014={secret}"), "api_key=[redacted]"),
            (format!(r"api_key...\_={secret}"), "api_key=[redacted]"),
            // 2. Trailing escape after the closing quote.
            (
                format!(r#"{{"api_key"\_:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"\-:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"\.:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"\&:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"\_-:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"-\_:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"%5f:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"\u005f:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!(r#"{{"api_key"\_...:"{secret}"}}"#),
                "{\"api_key\":\"[redacted]\"}",
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        // Benign trailing punct / closing-quote escape stays.
        for benign in [
            "api_key... == ready now",
            "api_key& == ready now",
            "api_key— == ready",
            "{\"api_key\"... == ready}",
            "note...: hello",
            "hello... world",
            "Bearer... certificate is ready",
            "token- budget is ready",
            r#"{"note"\_:"path/to"}"#,
            r#"{"note"\.:"hello"}"#,
            // 3. Benign | / || in a comparison stays whole.
            "api_key == ready | denied",
            "api_key == ready || denied now",
            "api_key == ready|denied",
            "api_key == ready||denied",
            "api_key == ready | denied | now",
            "api_key == ready |",
            "api_key == ready|",
            "api_key == |ready",
            "password == correct | horse battery",
            "Authorization == ready | denied",
            "{\"api_key\" == ready || denied}",
            "https://x/?token == ready | denied",
            "note | denied",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
        for input in [
            format!("api_key == ready | {secret}"),
            format!("api_key == ready || {secret}"),
            format!("api_key == |ready {secret}"),
            format!("Authorization: ready | {secret}"),
        ] {
            let out = redact(&input);
            assert!(!out.contains(secret), "{input:?} -> {out:?}");
            assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
            assert_eq!(redact(&out), out, "idempotent {input:?}");
        }
        // Perf: long trailing plain/escape runs are one scan.
        let started = std::time::Instant::now();
        let dots = redact(&format!("api_key{}={secret}", ".".repeat(4000)));
        let escapes = redact(&format!("api_key{}={secret}", r"\.".repeat(4000)));
        let quoted = redact(&format!(
            "{{\"api_key\"{}:\"{secret}\"}}",
            r"\_".repeat(4000)
        ));
        let pipes = redact(&format!("api_key == ready{} {secret}", " |".repeat(2000)));
        assert!(!dots.contains(secret));
        assert!(!escapes.contains(secret));
        assert!(!quoted.contains(secret));
        assert!(!pipes.contains(secret));
        assert!(started.elapsed().as_millis() < 2000);
    }

    #[test]
    fn must_fix11_all_trailing_punct_encoded_scheme_space_pipe_fullwidth() {
        let secret = "S3cr3tValue12345";
        // 1. Every ASCII punctuation/symbol trailing a whole secret
        // name before its separator, a scheme name before its
        // value, inside a quoted key and after its closing quote
        // (quote/bracket delimiters included).
        for ch in "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".chars() {
            for input in [
                format!("api_key{ch}={secret}"),
                format!("Bearer{ch} {secret}"),
                format!("{{\"api_key{ch}\":\"{secret}\"}}"),
                format!("{{\"api_key\"{ch}:\"{secret}\"}}"),
            ] {
                let out = redact(&input);
                assert!(!out.contains(secret), "{input:?} -> {out:?}");
                assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
                assert_eq!(redact(&out), out, "idempotent {input:?}");
            }
        }
        for (input, expected) in [
            (format!("api_key!={secret}"), "api_key!=[redacted]"),
            (format!("api_key#={secret}"), "api_key=[redacted]"),
            (format!("api_key(={secret}"), "api_key=[redacted]"),
            (format!("api_key[={secret}"), "api_key=[redacted]"),
            (format!("api_key{{={secret}"), "api_key=[redacted]"),
            (format!("api_key<={secret}"), "api_key<=[redacted]"),
            (format!("api_key\"={secret}"), "api_key=[redacted]"),
            (format!("api_key'={secret}"), "api_key=[redacted]"),
            (format!("api_key`={secret}"), "api_key=[redacted]"),
            (format!("api_key@={secret}"), "api_key=[redacted]"),
            (format!("api_key~={secret}"), "api_key=[redacted]"),
            (format!("api_key%={secret}"), "api_key=[redacted]"),
            (
                format!("{{\"api_key!\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\"!: \"{secret}\"}}"),
                "{\"api_key\": \"[redacted]\"}",
            ),
            (
                format!("{{\"api_key(\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\"(\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key:\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key=\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\"=:\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\"\" :\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (format!("api_key\"\"={secret}"), "api_key=[redacted]"),
            (format!("Bearer! {secret}"), "Bearer [redacted]"),
            (format!("Bearer({secret})"), "Bearer [redacted])"),
            (format!("api_key({secret})"), "api_key [redacted])"),
            (format!("password!{secret}"), "password=[redacted]"),
            (
                format!("Authorization!{secret}"),
                "Authorization=[redacted]",
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        for benign in [
            "api_key! == ready",
            "note!: hello",
            "Bearer! certificate is ready",
            "{\"note!\":\"hello\"}",
            "password! certificate",
            "bearer___token == ready",
            "Bearer [redacted]",
            "Bearer <redacted>",
            "curl -H \"Authorization: Bearer ***\"",
            "curl -H \"Authorization: Bearer ...\"",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }

        // 2. Escaped/encoded trailing forms of the same set.
        for e in [
            r"\!", r"\#", r"\(", r"\[", r"\@", r"\~", r"\%", r"\'", r#"\""#, "%21", "%23", "%28",
            "%5b", "%40", "%7e", "%25", "%2521", r"\u0021", r"\u0023", r"\u0028", r"\u0025",
            r"\x21", r"\\!", r"\\u0021", r"\uFF01",
        ] {
            for input in [
                format!("api_key{e}={secret}"),
                format!("Bearer{e} {secret}"),
                format!("{{\"api_key\"{e}:\"{secret}\"}}"),
                format!("{{\"api_key{e}\":\"{secret}\"}}"),
            ] {
                let out = redact(&input);
                assert!(!out.contains(secret), "{input:?} -> {out:?}");
                assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
                assert_eq!(redact(&out), out, "idempotent {input:?}");
            }
        }
        assert_eq!(redact(&format!(r"Bearer\! {secret}")), "Bearer [redacted]");
        assert_eq!(
            redact(&format!(r"api_key\!= {secret}")),
            "api_key= [redacted]"
        );

        // 3. Space/invisible before the trailing run.
        for (input, expected) in [
            (format!("Bearer ... {secret}"), "Bearer [redacted]"),
            (format!("Bearer ! {secret}"), "Bearer [redacted]"),
            (format!("Bearer\u{200b}... {secret}"), "Bearer [redacted]"),
            (format!("Bearer ...\u{200b}{secret}"), "Bearer [redacted]"),
            (format!("Bearer \u{200b}... {secret}"), "Bearer [redacted]"),
            (format!("Bearer\u{a0}! {secret}"), "Bearer [redacted]"),
            (format!("Token ... {secret}"), "Token [redacted]"),
            (format!("Basic ! {secret}"), "Basic [redacted]"),
            (format!("ApiKey ... {secret}"), "ApiKey [redacted]"),
            (
                format!("Authorization\u{200b}...: {secret}"),
                "Authorization: [redacted]",
            ),
            (
                format!("{{\"api_key ...\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key !\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (format!("password ! {secret}"), "password=[redacted]"),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        for benign in [
            "Bearer ... certificate",
            "Bearer ! certificate is ready",
            "api_key ! == ready",
            "{\"api_key !\":\"***\"}",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }

        // 4. Secret behind a pipe after scheme+plain / plain words:
        // the plain clause stays, the secret redacts.
        for (input, expected) in [
            (
                format!("Bearer certificate | {secret}"),
                "Bearer certificate | [redacted]",
            ),
            (
                format!("Bearer certificate || {secret}"),
                "Bearer certificate || [redacted]",
            ),
            (
                format!("Token certificate | plain {secret}"),
                "Token certificate | [redacted]",
            ),
            (
                format!("Basic certificate | {secret}"),
                "Basic certificate | [redacted]",
            ),
            (
                format!("ApiKey certificate | {secret}"),
                "ApiKey certificate | [redacted]",
            ),
            (
                format!("Bearer certificate ready | {secret}"),
                "Bearer certificate ready | [redacted]",
            ),
            (
                format!("api_key=Bearer certificate | {secret}"),
                "api_key=Bearer certificate | [redacted]",
            ),
            (
                format!("Authorization: Custom certificate | {secret}"),
                "Authorization: Custom certificate | [redacted]",
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        for benign in [
            "Bearer certificate | denied",
            "Bearer certificate | ready now",
            "api_key == ready | Bearer certificate denied",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }

        // 5. Fullwidth punctuation and separators.
        for ch in "！＂＃＄％＆＇（）＊＋，－．／：；＜＝＞？＠［＼］＾＿｀｛｜｝～".chars()
        {
            for input in [
                format!("api_key{ch}={secret}"),
                format!("Bearer{ch} {secret}"),
                format!("{{\"api_key{ch}\":\"{secret}\"}}"),
                format!("{{\"api_key\"{ch}:\"{secret}\"}}"),
            ] {
                let out = redact(&input);
                assert!(!out.contains(secret), "{input:?} -> {out:?}");
                assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
            }
        }
        for (input, expected) in [
            (format!("api_key！={secret}"), "api_key！=[redacted]"),
            (format!("Bearer！ {secret}"), "Bearer [redacted]"),
            (
                format!("{{\"api_key！\":\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\"！:\"{secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (format!("api_key＝{secret}"), "api_key=[redacted]"),
            (format!("api_key：{secret}"), "api_key:[redacted]"),
            (
                format!("Authorization：{secret}"),
                "Authorization:[redacted]",
            ),
            (
                format!("{{\"api_key\"： \"{secret}\"}}"),
                "{\"api_key\": \"[redacted]\"}",
            ),
            (
                format!("api_key == ready｜{secret}"),
                "api_key == ready｜[redacted]",
            ),
            (
                format!("Bearer certificate｜{secret}"),
                "Bearer certificate｜[redacted]",
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        for benign in [
            "note： hello",
            "api_key！ == ready",
            "Bearer！ certificate",
            "{\"note！\":\"hello\"}",
            "hello！ world",
            "api_key＝＝ready",
            "api_key == ready｜denied",
            "password == correct｜horse",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }

        // Perf: long all-punct trailing runs stay one scan.
        let started = std::time::Instant::now();
        let bangs = redact(&format!("api_key{}={secret}", "!".repeat(4000)));
        let escapes = redact(&format!("api_key{}={secret}", r"\!".repeat(4000)));
        let spaced = redact(&format!("Bearer {} {secret}", "!".repeat(4000)));
        let pipes = redact(&format!("Bearer certificate{} {secret}", " |".repeat(2000)));
        assert!(!bangs.contains(secret));
        assert!(!escapes.contains(secret));
        assert!(!spaced.contains(secret));
        assert!(!pipes.contains(secret));
        assert!(started.elapsed().as_millis() < 2000);
    }

    #[test]
    fn must_fix12_benign_var_form_after_scheme() {
        // The trailing-punctuation drop ate the leading
        // punctuation of a benign variable form after a scheme
        // word (`Bearer $TOKEN` -> `Bearer TOKEN`), destroying
        // the benign marker so the Authorization rule redacted
        // the name; the gateway perf test caught it on CI
        // shard 0 (Dart parity).
        let secret = "S3cr3tValue12345";
        for benign in [
            r#"curl -H "Authorization: Bearer $TOKEN""#,
            "Authorization: Bearer $TOKEN",
            "Authorization: Bearer ${TOKEN}",
            "Authorization: Bearer {{TOKEN}}",
            "Authorization: Bearer <TOKEN>",
            "Authorization: Bearer %TOKEN%",
            "Authorization: Bearer $TOKEN_VALUE",
            "Authorization: Bearer $TOKEN_1A",
            "Authorization: Bearer ${TOKEN_1A}",
            "Authorization: Bearer {{TOKEN.PATH1}}",
            "Authorization: Bearer <TOKEN-1A>",
            "Authorization: Bearer %TOKEN_1A%",
            "Authorization: Bearer $MY_TOKEN_2",
            "Authorization: Token $TOKEN",
            "Authorization: Basic $CREDS",
            "Bearer $TOKEN_VALUE",
            "api_key=Bearer $TOKEN",
            "Authorization: Bearer !$TOKEN",
            "Authorization: Bearer ...$TOKEN",
            "Authorization: Bearer ($TOKEN)",
            r"Authorization: Bearer \$TOKEN",
            "Authorization: Bearer %24TOKEN",
            "Authorization: Bearer $TOKEN!",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
        // A costume, a glued lowercase tail and a secret behind
        // the benign form still redact.
        for input in [
            "Authorization: Bearer $abc123secret456".to_string(),
            "Authorization: Bearer $TOKENabc123secret".to_string(),
            "Authorization: Bearer !$abc123secret456".to_string(),
            format!("Authorization: Bearer $TOKEN {secret}"),
            format!("Bearer $TOKEN {secret}"),
        ] {
            let out = redact(&input);
            assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
            assert!(!out.contains(secret), "{input:?} -> {out:?}");
            assert!(!out.contains("abc123secret456"), "{input:?} -> {out:?}");
            assert_eq!(redact(&out), out, "idempotent {input:?}");
        }
    }

    #[test]
    fn must_fix13_comparison_ops_and_wrapped_scheme_punct() {
        // 1. `!=`/`>=`/`<=` are comparisons like `==`: a plain
        // value stays byte-identical for every secret name/form,
        // a token-shaped or quoted value redacts with the
        // operator preserved (Dart parity).
        let secret = "S3cr3tValue12345";
        for benign in [
            "api_key != ready",
            "api_key != ready now please",
            "password != correct horse",
            "api_key >= ready",
            "api_key <= ready now",
            "access token != ready",
            "access token >= ready",
            "{\"api_key\" != ready}",
            "api_key!=ready",
            "api_key != Bearer certificate",
            "api_key != Custom certificate",
            "Authorization != ready",
            "Authorization >= Custom certificate",
            "x-api-key != ready",
            "API_KEY != ready",
            "Credential != ready",
            "cvc != ready",
            "api_key != ready | denied",
            "api_key != ready.",
            "(api_key != ready)",
            "Bearer != certificate",
            "Token >= certificate",
            "api_key !== ready",
            "api_key ! = ready",
            "api_key！＝ready",
            "api_key≠ready",
            "api_key≥ready",
            "api_key != ***",
            "api_key != $TOKEN",
            "?api_key!=ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
        for (input, expected) in [
            (format!("api_key != {secret}"), "api_key != [redacted]"),
            (format!("api_key >= {secret}"), "api_key >= [redacted]"),
            (format!("api_key <= {secret}"), "api_key <= [redacted]"),
            (
                format!("api_key != ready {secret}"),
                "api_key != ready [redacted]",
            ),
            (
                "api_key != \"ready\"".to_string(),
                "api_key != \"[redacted]\"",
            ),
            (
                format!("api_key != Bearer {secret}"),
                "api_key != Bearer [redacted]",
            ),
            (
                format!("api_key != Custom {secret}"),
                "api_key != Custom [redacted]",
            ),
            (
                format!("Authorization != {secret}"),
                "Authorization != [redacted]",
            ),
            (format!("x-api-key >= {secret}"), "x-api-key >= [redacted]"),
            (format!("API_KEY >= {secret}"), "API_KEY >= [redacted]"),
            (format!("Signature >= {secret}"), "Signature >= [redacted]"),
            ("cvc != 123".to_string(), "cvc != [redacted]"),
            (
                format!("api_key != ready | {secret}"),
                "api_key != ready | [redacted]",
            ),
            (format!("Bearer != {secret}"), "Bearer != [redacted]"),
            (format!("Basic <= {secret}"), "Basic <= [redacted]"),
            (format!("api_key !== {secret}"), "api_key !== [redacted]"),
            (format!("api_key > = {secret}"), "api_key > = [redacted]"),
            (format!("api_key！＝{secret}"), "api_key！＝[redacted]"),
            (format!("api_key≠{secret}"), "api_key≠[redacted]"),
            (format!("api_key≤{secret}"), "api_key≤[redacted]"),
            (format!("?api_key!={secret}"), "?api_key!=[redacted]"),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }

        // 2. Punctuation wrapped in quotes/brackets after a
        // scheme word is a separator substitute: the secret
        // redacts, the benign plain word stays byte-identical.
        for (input, expected) in [
            (format!("Bearer\"!\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer'!' {secret}"), "Bearer [redacted]"),
            (format!("Bearer⟨!⟩ {secret}"), "Bearer [redacted]"),
            (format!("Bearer(\"!\") {secret}"), "Bearer [redacted]"),
            (format!("Bearer[\"!\"] {secret}"), "Bearer [redacted]"),
            (format!("Bearer{{\"!\"}} {secret}"), "Bearer [redacted]"),
            (format!("Bearer \"!\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"!\"{secret}"), "Bearer [redacted]"),
            (format!("Token\"!\" {secret}"), "Token [redacted]"),
            (format!("Basic\"!\" {secret}"), "Basic [redacted]"),
            (format!("ApiKey\"!\" {secret}"), "ApiKey [redacted]"),
            (format!("Bearer\"...\" {secret}"), "Bearer [redacted]"),
            (
                "Bearer\"!\" abcdefghijklmnop".to_string(),
                "Bearer [redacted]",
            ),
            (
                format!("Authorization: Bearer\"!\" {secret}"),
                "Authorization: Bearer [redacted]",
            ),
            (
                format!("api_key=Bearer\"!\" {secret}"),
                "api_key=Bearer [redacted]",
            ),
            (
                format!("api_key=Custom\"!\" {secret}"),
                "api_key=Custom [redacted]",
            ),
            (
                format!("Authorization: Custom\"!\" {secret}"),
                "Authorization: Custom [redacted]",
            ),
            (format!("Bearer: \"!\" {secret}"), "Bearer: [redacted]"),
            (
                format!("Authorization: \"!\" {secret}"),
                "Authorization: [redacted]",
            ),
            (format!("api_key=\"!\" {secret}"), "api_key= [redacted]"),
            (
                format!("api_key=Custom \"!\" {secret}"),
                "api_key=Custom [redacted]",
            ),
            (format!("Bearer != \"!\" {secret}"), "Bearer != [redacted]"),
            (format!("password\"!\" {secret}"), "password=[redacted]"),
            (format!("secret\"!\" {secret}"), "secret=[redacted]"),
            (format!("api_key\"!\" {secret}"), "api_key [redacted]"),
            (
                format!("{{\"api_key\":\"Custom\\\"!\\\" {secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        for input in [
            format!("Bearer\\\"!\\\" {secret}"),
            format!("Bearer%22!%22 {secret}"),
            format!("Bearer\"\\!\" {secret}"),
        ] {
            let out = redact(&input);
            assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
            assert!(!out.contains(secret), "{input:?} -> {out:?}");
            assert_eq!(redact(&out), out, "idempotent {input:?}");
        }
        for benign in [
            "Bearer\"!\" certificate",
            "Bearer\"!\" certificate is ready",
            "Bearer⟨!⟩ certificate",
            "Bearer(\"!\") certificate",
            "Bearer \"!\" certificate",
            "Bearer\"!\"certificate",
            "Token\"!\" certificate",
            "Bearer\"...\" certificate",
            "Bearer\"!\" ready now please",
            "Bearer\"!\" abc",
            "Bearer\"!\" ***",
            "Bearer\"!\" $TOKEN",
            "Bearer\"!\" [redacted]",
            "Bearer: \"!\" certificate",
            "password\"!\" certificate",
            "secret\"!\" certificate",
            "api_key\"!\" ready",
            "note\"!\" hello",
            "Bearer\"!certificate\"",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }

        // Perf: a long wrapped/delimiter run stays one bounded
        // scan.
        let started = std::time::Instant::now();
        let wrapped = redact(&format!("Bearer\"{}\" {secret}", "!".repeat(4000)));
        let quoted = redact(&format!("Bearer{}{secret}", "\"".repeat(4000)));
        assert!(!wrapped.contains(secret));
        assert!(!quoted.contains(secret));
        assert!(started.elapsed().as_millis() < 2000);
    }

    #[test]
    fn must_fix14_wrapped_structural_and_split_comparison() {
        // 1. Structural (`;`, `,`, `:`, `=`) and wrapper-only
        // (ASCII bracket/angle) interiors are wrapped separator
        // substitutes in scheme/head/separator context; the
        // benign plain word and the JSON masked form stay
        // byte-identical (Dart parity).
        let secret = "S3cr3tValue12345";
        for (input, expected) in [
            (format!("Bearer\";\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\":\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\",\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"=\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer';' {secret}"), "Bearer [redacted]"),
            (format!("Bearer⟨;⟩ {secret}"), "Bearer [redacted]"),
            (format!("Bearer\";\"{secret}"), "Bearer [redacted]"),
            (format!("Token\";\" {secret}"), "Token [redacted]"),
            (format!("Basic\":\" {secret}"), "Basic [redacted]"),
            (format!("ApiKey\",\" {secret}"), "ApiKey [redacted]"),
            (
                format!("Authorization: Bearer\";\" {secret}"),
                "Authorization: Bearer [redacted]",
            ),
            (
                format!("api_key=Bearer\";\" {secret}"),
                "api_key=Bearer [redacted]",
            ),
            (
                format!("api_key=Custom\";\" {secret}"),
                "api_key=Custom [redacted]",
            ),
            (
                format!("Authorization: Custom\";\" {secret}"),
                "Authorization: Custom [redacted]",
            ),
            (format!("Bearer: \";\" {secret}"), "Bearer: [redacted]"),
            (
                format!("Authorization: \";\" {secret}"),
                "Authorization: [redacted]",
            ),
            (format!("api_key=\";\" {secret}"), "api_key= [redacted]"),
            (format!("password\";\" {secret}"), "password=[redacted]"),
            (format!("api_key\";\" {secret}"), "api_key [redacted]"),
            (format!("Bearer\"<\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\">\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"(\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\")\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"[\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"]\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"{{\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"}}\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"<>\" {secret}"), "Bearer [redacted]"),
            (format!("Bearer\"()\" {secret}"), "Bearer [redacted]"),
            (format!("Token\"<\" {secret}"), "Token [redacted]"),
            (
                format!("api_key=Custom\"<\" {secret}"),
                "api_key=Custom [redacted]",
            ),
            (format!("password\"<\" {secret}"), "password=[redacted]"),
            (
                format!("{{\"api_key\":\"Custom\\\";\\\" {secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\":\"Custom\\\"<\\\" {secret}\"}}"),
                "{\"api_key\":\"[redacted]\"}",
            ),
            (
                format!("{{\"api_key\";\" {secret}}}"),
                "{\"api_key=[redacted]}",
            ),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        for input in [
            format!("Bearer\\\";\\\" {secret}"),
            format!("Bearer%22;%22 {secret}"),
        ] {
            let out = redact(&input);
            assert!(out.contains("[redacted]"), "{input:?} -> {out:?}");
            assert!(!out.contains(secret), "{input:?} -> {out:?}");
            assert_eq!(redact(&out), out, "idempotent {input:?}");
        }
        for benign in [
            "Bearer\";\" certificate",
            "Bearer\":\" certificate",
            "Bearer\",\" certificate",
            "Bearer\"=\" certificate",
            "Bearer\"<\" certificate",
            "Bearer\"(\" certificate",
            "Bearer<> certificate",
            "Bearer() certificate",
            "Bearer\";\" ***",
            "Bearer\";\" $TOKEN",
            "Bearer\";\" [redacted]",
            "Bearer: \";\" certificate",
            "note\";\" hello",
            "{\"note\":\";\"}",
            "{\"note\":\"<\"}",
            "{\"api_key\":\"***\"}",
            "{\"api_key\": \"***\"}",
            "{\"a\":1,\"api_key\":\"***\"}",
            "{\"api_key\":\";\"}",
            "{\"api_key\":\"<\"}",
            "api_key=\"***\"",
            "Bearer \"***\"",
            "Authorization: Bearer ***",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
        assert_eq!(
            redact(&format!("{{\"api_key\":\"{secret}\"}}")),
            "{\"api_key\":\"[redacted]\"}"
        );

        // 2. Split comparisons with multi-space/tab/newline and
        // mixed ASCII/fullwidth operator chars are benign state
        // checks; a token-shaped value redacts, operator kept.
        for benign in [
            "api_key !  = ready",
            "api_key !\t= ready",
            "api_key !\n= ready",
            "api_key ! \t = ready",
            "api_key ！ = ready",
            "api_key ! ＝ ready",
            "api_key ！\t= ready",
            "api_key !\t＝ ready",
            "api_key >  = ready",
            "api_key >\t= ready",
            "api_key >\n= ready",
            "api_key ＜ ＝ ready",
            "api_key <\t＝ ready",
            "api_key ＞ = ready",
            "api_key > ＝ ready",
            "api_key ! ! = ready",
            "api_key !  !  = ready",
            "api_key ！ ！ ＝ ready",
            "api_key ! ！ = ready",
            "api_key ！ ! ＝ ready",
            "api_key !\n! = ready",
            "api_key !!= ready",
            "access token !  = ready",
            "access token !\n= ready",
            "{\"api_key\" !  = ready}",
            "{\"access token\" != ready}",
            "{\"access token\" !  = ready}",
            "{\"access token\" !\t= ready}",
            "{\"access token\" ！ = ready}",
            "Authorization !  = ready",
            "Authorization !  = Custom certificate",
            "x-api-key !\t= ready",
            "API_KEY !  = ready",
            "cvc !  = ready",
            "password !\n= correct horse",
            "Bearer !  = certificate",
            "api_key !  = Bearer certificate",
            "api_key !  = ***",
            "api_key ＝ ＝ ready",
            "api_key = ＝ ready",
            "api_key ＝ = ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
        for (input, expected) in [
            (format!("api_key !  = {secret}"), "api_key !  = [redacted]"),
            (format!("api_key !\t= {secret}"), "api_key !\t= [redacted]"),
            (format!("api_key !\n= {secret}"), "api_key !\n= [redacted]"),
            (
                format!("api_key ！  ＝ {secret}"),
                "api_key ！  ＝ [redacted]",
            ),
            (format!("api_key >  = {secret}"), "api_key >  = [redacted]"),
            (format!("api_key <\n= {secret}"), "api_key <\n= [redacted]"),
            (
                format!("api_key ! ! = {secret}"),
                "api_key ! ! = [redacted]",
            ),
            (
                format!("api_key ! = = {secret}"),
                "api_key ! = = [redacted]",
            ),
            (
                format!("api_key !  = ready {secret}"),
                "api_key !  = ready [redacted]",
            ),
            (
                "api_key !  = \"ready\"".to_string(),
                "api_key !  = \"[redacted]\"",
            ),
            (format!("api_key ＝ ＝ {secret}"), "api_key = ＝ [redacted]"),
            (format!("api_key = ＝ {secret}"), "api_key = ＝ [redacted]"),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
    }

    #[test]
    fn must_fix15_wrapped_plain_shield_and_split_comparison_gaps() {
        // 1. Wrapped structural segment plus plain words cannot
        // shield a secret; plain words stay, tail redacts. The
        // unwrapped scheme/name + plain form is the same shape
        // (Dart parity).
        let secret = "S3cr3tValue12345";
        for (input, expected) in [
            (
                format!("Bearer\";\" ready {secret}"),
                "Bearer ready [redacted]",
            ),
            (
                format!("Bearer\";\" certificate {secret}"),
                "Bearer certificate [redacted]",
            ),
            (
                format!("Bearer\"<\" ready {secret}"),
                "Bearer ready [redacted]",
            ),
            (
                format!("Token\";\" ready {secret}"),
                "Token ready [redacted]",
            ),
            (
                format!("Bearer: \";\" ready {secret}"),
                "Bearer: ready [redacted]",
            ),
            (
                format!("api_key=Custom\";\" ready {secret}"),
                "api_key=Custom [redacted]",
            ),
            (
                format!("Authorization: Custom\";\" ready {secret}"),
                "Authorization: Custom [redacted]",
            ),
            (
                format!("api_key=\";\" ready {secret}"),
                "api_key= ready [redacted]",
            ),
            (
                format!("Authorization: \";\" ready {secret}"),
                "Authorization: ready [redacted]",
            ),
            (
                format!("password\";\" ready {secret}"),
                "password=ready [redacted]",
            ),
            (
                format!("api_key\";\" ready {secret}"),
                "api_key ready [redacted]",
            ),
            (
                format!("{{\"api_key\";\" ready {secret}}}"),
                "{\"api_key=ready [redacted]}",
            ),
            (
                format!("Bearer\";\" ready now please {secret}"),
                "Bearer ready now please [redacted]",
            ),
            (
                format!("Bearer\";\" ready, {secret}"),
                "Bearer ready, [redacted]",
            ),
            (
                format!("api_key=\"***\" ready {secret}"),
                "api_key= ready [redacted]",
            ),
            (format!("Bearer ready {secret}"), "Bearer ready [redacted]"),
            (
                format!("password ready {secret}"),
                "password ready [redacted]",
            ),
            ("Bearer ready abc123".to_string(), "Bearer ready [redacted]"),
        ] {
            assert_eq!(redact(&input), expected, "{input:?}");
            assert_eq!(redact(expected), expected, "idempotent {expected:?}");
        }
        for benign in [
            "Bearer\";\" ready denied",
            "Bearer\";\" certificate",
            "password\";\" ready denied",
            "api_key=\";\" certificate",
            "Authorization: \";\" certificate",
            "Bearer ready denied",
            "the bearer certificate is ready",
            "password correct horse battery",
            "Bearer ready hello%20world",
            "{\"api_key\":\";\"}",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }

        // 2. Invisible runes between comparison operator chars:
        // benign plain byte-identical, secret redacts with the
        // operator bytes preserved.
        for inv in [
            "\u{200b}",
            "\u{200c}",
            "\u{200d}",
            "\u{feff}",
            "\u{ad}",
            "\u{2060}",
            "\u{34f}",
            "\u{61c}",
            "\u{e0020}",
        ] {
            let benign = format!("api_key !{inv}= ready");
            assert_eq!(redact(&benign), benign, "{benign:?}");
            assert_eq!(
                redact(&format!("api_key !{inv}= {secret}")),
                format!("api_key !{inv}= [redacted]"),
                "secret {inv:?}"
            );
            assert_eq!(
                redact(&format!("api_key !{inv}= ready {secret}")),
                format!("api_key !{inv}= ready [redacted]"),
                "shield {inv:?}"
            );
        }
        for benign in [
            "access token !\u{200b}= ready",
            "{\"api_key\" !\u{200b}= ready}",
            "Authorization !\u{200b}= ready",
            "API_KEY !\u{200b}= ready",
            "x-api-key !\u{200b}= ready",
            "cvc !\u{200b}= ready",
            "api_key !\u{200b}! = ready",
            "api_key ！\u{200b}＝ ready",
            "api_key =\u{200b}= ready",
            "api_key !\0= ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
        assert_eq!(
            redact(&format!("api_key >\u{200b}= {secret}")),
            "api_key >\u{200b}= [redacted]"
        );
        assert_eq!(
            redact("api_key !\u{200b}= \"ready\""),
            "api_key !\u{200b}= \"[redacted]\""
        );
        assert_eq!(
            redact(&format!("api_key !\0= {secret}")),
            "api_key != [redacted]"
        );

        // 3. Unicode spaces between comparison operator chars:
        // benign plain byte-identical, secret redacts, operator
        // preserved.
        for sp in [
            "\u{a0}", "\u{1680}", "\u{2002}", "\u{2003}", "\u{2009}", "\u{200a}", "\u{202f}",
            "\u{205f}", "\u{3000}",
        ] {
            let benign = format!("api_key !{sp}= ready");
            assert_eq!(redact(&benign), benign, "{benign:?}");
            assert_eq!(
                redact(&format!("api_key !{sp}= {secret}")),
                format!("api_key !{sp}= [redacted]"),
                "secret {sp:?}"
            );
            assert_eq!(
                redact(&format!("api_key !{sp}= ready {secret}")),
                format!("api_key !{sp}= ready [redacted]"),
                "shield {sp:?}"
            );
        }
        for benign in [
            "access token !\u{a0}= ready",
            "{\"api_key\" !\u{a0}= ready}",
            "Authorization !\u{a0}= ready",
            "api_key >\u{a0}= ready",
            "api_key =\u{a0}= ready",
            "api_key !\u{a0} = ready",
            "api_key ! \u{a0}= ready",
        ] {
            assert_eq!(redact(benign), benign, "{benign:?}");
        }
    }

    #[test]
    fn two_mib_export_is_redacted() {
        let mut big = "ordinary transcript line\n".repeat(80_000);
        big.push_str("api_key=abcd1234efgh\n");
        let out = redact(&big);
        assert!(out.ends_with("api_key=[redacted]\n"));
        assert_eq!(
            out.len(),
            big.len() - "abcd1234efgh".len() + "[redacted]".len()
        );
    }
}
