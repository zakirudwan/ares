/// Whether [text] is an agent message that needs the reader to respond.
///
/// A sentence counts when it is a question and addresses the reader
/// (`you`, `your`, `should I`, `can I`, and the same), or when it is a
/// decision or wait aimed at the reader (`your decision`, `decisions for
/// you`, `up to you`, `waiting on you`, `need your answer`, `your call`).
/// A sentence that tags another agent with `@` is for that agent, so it
/// does not count. "I made the decision for you" and "no action needed
/// from you" do not count. Code spans are ignored, and so are the legacy
/// mention annotations Ares used to append to saved prompts.
///
/// Indonesian follows the same split. Tier A (no question mark needed):
/// polite imperatives (`tolong|mohon` + verb, incl. `-kan/-lah/-nya`,
/// `di-` passives, `lihat|baca|kabari`), `-mu` decision nouns
/// (`keputusanmu`, `izinmu`, `pendapatmu`, ...), `giliranmu|terserahmu`,
/// and waits (`menunggu|perlu|ditunggu konfirmasi|izin`). Tier B
/// (question-gated): `apakah`/`-kah`/`bisa` only with a reader verb, so
/// status and third-person questions ("Apakah server sudah jalan?",
/// "Apakah mau dia lanjut?", "Maukah beliau datang?") stay silent, as do
/// passives done by someone else ("Bisa dicek oleh dia?"). Negations win
/// even inside a question sentence ("Tidak perlu tindakan, setuju?").
library;

import 'agent_mentions.dart';

final _codeFence = RegExp(r'```[\s\S]*?```');
final _inlineCode = RegExp(r'`[^`\n]*`');
final _agentTag = RegExp(r'(^|[\s(\[{])@[A-Za-z0-9]');

// Reader verbs for `tolong|mohon` and active `bisa`: stems take the
// imperative suffixes -kan/-lah/-nya, `di-` passives count for tolong,
// and putus/lanjut/setuju/kabar need their -kan/-i form.
const _verb =
    r'(?:(?:di)?(?:konfirmasi|cek|periksa|pilih|jawab|balas|kirim|bantu'
    r'|lihat|baca|lanjut)(?:kan|lah|annya|nya)?'
    r'|(?:di)?putuskan(?:lah|nya)?'
    r'|(?:di)?setuju(?:i|lah|nya)?'
    r'|(?:di)?kabari(?:lah|nya)?)';
const _activeVerb =
    r'(?:(?:konfirmasi|cek|periksa|pilih|jawab|balas|kirim|bantu'
    r'|lihat|baca|lanjut)(?:kan|lah|annya|nya)?'
    r'|putuskan(?:lah|nya)?|setuju(?:i|lah|nya)?|kabari(?:lah|nya)?)';
const _passiveVerb =
    r'(?:di(?:konfirmasi|cek|periksa|pilih|jawab|balas|kirim|bantu'
    r'|lihat|baca|lanjut)(?:kan|lah|annya|nya)?'
    r'|diputuskan(?:lah|nya)?|disetujui(?:lah|nya)?|dikabari(?:lah|nya)?)';
const _decisionMu =
    r'(?:keputusan|persetujuan|jawaban|pilihan|konfirmasi|izin|pendapat)mu';

final _asksReader = RegExp(
  "\\b(you|your|yours|yourself|you're|you’re|you'd|you’d|you'll|you’ll|should i|shall i|can i|may i|want me to"
  // Indonesian: reader pronouns and permission/choice verbs aimed at them.
  "|kamu|anda|lo|lu|(?:boleh|bisa)(?:kah)? (?:saya|aku|gue)"
  "|mau (?:saya|aku|gue)"
  "|(?:kamu|anda|lo|lu) setuju|lanjutkan|pilih yang mana|yang mana"
  "|apakah (?:mau|boleh|bisa|perlu|setuju|lanjut|harus)"
  "|apakah (?:saya|aku|gue) (?:boleh|bisa|perlu)"
  "|(?:bisakah|maukah|bolehkah|setujukah|perlukah|haruskah)"
  "(?![\\s,]+(?:dia|ia|mereka|beliau)\\b)"
  "|bisa (?:tolong $_verb|$_passiveVerb|$_activeVerb)"
  "|menurutmu|punyamu|milikmu|maumu"
  "|$_decisionMu)\\b",
  caseSensitive: false,
);

/// Statements that hand a decision to the reader, or say the agent is waiting
/// on them. These usually have no question mark. Phrases are ones that showed
/// up in the Pantheon room as well as the short forms (`waiting on you`).
final _needsReader = RegExp(
  r"\b("
  r"wait(?:ing|s)? (?:on|for) you"
  r"|decisions? for you"
  r"|your (?:decision|choice|approval|go-ahead|sign-off|say-so)"
  r"|up to you"
  r"|over to you"
  r"|(?:need|needs|needed) you to (?:decide|choose|pick|approve|confirm)"
  r"|(?:need|needs) your (?:decision|choice|approval|go-ahead|answer|input)"
  r"|for you to (?:decide|choose|pick|approve|confirm)"
  r"|yours to decide"
  r"|(?:holding|blocked|paused) (?:on|for) you"
  r"|need from you"
  r"|until you (?:answer|choose|decide|pick|confirm)"
  r"|the (?:choice|question|decision) is yours"
  r"|(?:can(?:not|'t)|cannot) be finished without you"
  r"|deferred to you"
  // Indonesian decision/wait phrases aimed at the reader.
  r"|keputusan (?:kamu|anda|lo|lu)"
  r"|terserah (?:kamu|anda|lo|lu)"
  r"|menunggu (?:jawaban|keputusan|persetujuan|konfirmasi|izin)"
  r"(?:mu| kamu| anda| lo| lu)"
  r"|perlu (?:persetujuan|keputusan|jawaban|konfirmasi|izin)"
  r"(?:mu| kamu| anda| lo| lu)"
  // Bare waits: the agent is blocked on a confirmation/permission, unless
  // it is explicitly someone else's ("menunggu konfirmasi dari sistem").
  r"|(?:menunggu|perlu) (?:konfirmasi|izin)(?:nya|mu)?"
  r"(?!\s+(?:dari\s+(?!kamu\b|anda\b|lo\b|lu\b)|admin\b|server\b|sistem\b))"
  r"|ditunggu (?:konfirmasi|izin|jawaban|keputusan|persetujuan)(?:nya|mu)?"
  r"|giliran (?:kamu|anda|lo|lu)"
  r"|pilih salah satu"
  // Tier A: polite imperative to the reader, and -mu decision nouns.
  // Specific stems only: ilmu/tamu/bertemu must not match.
  "|(?:tolong|mohon) $_verb"
  "|$_decisionMu"
  r"|giliranmu|terserahmu"
  r")\b",
  caseSensitive: false,
);

/// The agent already chose, or is telling the reader they can ignore it.
/// Wins over every ask in the same sentence, question mark or not.
final _notARequest = RegExp(
  r"\b(?:"
  r"(?:made|make|making|makes) (?:the |a |an )?decision for you"
  r"|no action needed"
  r"|don'?t need|don’t need"
  r"|doesn'?t need|doesn’t need"
  r"|didn'?t need|didn’t need"
  r"|(?:tidak|nggak|ngak|gak|tak) perlu "
  r"(?:tindakan|dijawab|dibalas|konfirmasi|izin|jawaban|persetujuan|keputusan)"
  r"|sudah (?:saya|aku|gue) putuskan"
  r"|sudah (?:diputuskan|ditentukan)"
  r"|minta tolong"
  r")\b",
  caseSensitive: false,
);

/// "Your call." / "It's your call." even mid-sentence. "Your call stack"
/// is not a request, because `call` is not followed by punctuation.
final _yourCall = RegExp(
  r"(?:that(?:'s| is) |it(?:'s| is) )?your call[.!]",
  caseSensitive: false,
);

/// Bare anchored asks: the whole sentence is just the ask. Unanchored
/// setuju/lanjut would also match third-person status ("Dia setuju?").
final _anchoredAsk = RegExp(
  r'^(?:setuju|lanjut|mau lanjut)(?:\s+(?:ya|kan))?\s*\?+$',
  caseSensitive: false,
);

/// Phrases that look like reader asks but are aimed elsewhere or already
/// settled. Stripped before matching so a real ask elsewhere in the same
/// sentence still counts ("Bukan keputusanmu, tolong konfirmasi.").
final _guardedPhrases = <RegExp>[
  // Third-person subject after apakah + verb / -kah (+ optional comma).
  RegExp(
    r'\bapakah (?:mau|boleh|bisa|perlu|setuju|lanjut|harus) '
    r'(?:dia|ia|mereka|beliau)\b',
    caseSensitive: false,
  ),
  RegExp(
    r'\b(?:bisakah|maukah|bolehkah|setujukah|perlukah|haruskah)'
    r'[\s,]+(?:dia|ia|mereka|beliau)\b',
    caseSensitive: false,
  ),
  // Third-person subject doing it: "apakah dia bisa kirim?", "dia bisa cek?"
  RegExp(
    '\\b(?:dia|ia|mereka|beliau) bisa(?:kah)? '
    '(?:tolong $_verb|$_passiveVerb|$_activeVerb)\\b',
    caseSensitive: false,
  ),
  // Passive done by someone else: "bisa dicek oleh dia" (olehmu/kamu counts).
  RegExp(
    r'\bbisa(?:kah)? (?:tolong )?di\w+ oleh'
    r'(?!\s*(?:mu\b|kamu\b|anda\b|lo\b|lu\b))\s*\w*',
    caseSensitive: false,
  ),
  // -mu already settled or denied: "bukan keputusanmu",
  // "tidak perlu izinmu", "keputusanmu sudah final", "izinmu tidak perlu".
  RegExp(
    '\\b(?:bukan|tidak perlu|nggak perlu|ngak perlu|gak perlu|tak perlu) '
    '(?:$_decisionMu|giliranmu|terserahmu)\\b',
    caseSensitive: false,
  ),
  RegExp(
    '\\b$_decisionMu (?:sudah|tidak perlu|nggak perlu|ngak perlu|gak perlu'
    '|bukan)\\b',
    caseSensitive: false,
  ),
];

bool messageAsksTheUser(String text) {
  final prose = publicAgentMentionText(
    text.replaceAll(_codeFence, ' ').replaceAll(_inlineCode, ' '),
  );
  for (final raw in prose.split(RegExp(r'(?<=[.!?？])\s+|\n+'))) {
    // Collapse runs of whitespace (spaces, tabs, NBSP) so multi-word
    // phrases match however the agent spaced them.
    var sentence = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (sentence.isEmpty) continue;
    if (_agentTag.hasMatch(sentence)) continue;
    // Negation first, even in a question sentence.
    if (_notARequest.hasMatch(sentence)) continue;
    for (final guard in _guardedPhrases) {
      // Placeholder word, not blank: "apakah mau dia lanjut?" must not
      // collapse into the anchored bare ask "lanjut?".
      sentence = sentence.replaceAll(guard, ' x ');
    }
    sentence = sentence.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (sentence.isEmpty) continue;
    final question = sentence.contains('?') || sentence.contains('？');
    final asks = question && _asksReader.hasMatch(sentence);
    if (asks ||
        _needsReader.hasMatch(sentence) ||
        _yourCall.hasMatch(sentence) ||
        _anchoredAsk.hasMatch(sentence)) {
      return true;
    }
  }
  return false;
}
