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
/// passives done by someone else ("Bisa dicek oleh dia?"). An explicit
/// non-reader subject makes `bisa` + active verb / `haruskah` /
/// `apakah harus` silent: a role noun with a noun modifier ("tim IT
/// bisa cek?", "pimpinan perusahaan bisa setujui?"), a `-mu` subject
/// ("atasanmu bisa setujui?"), or a person's name ("Budi bisa cek?",
/// "haruskah Budi kirim?", "apakah Budi bisa cek?"). The same ask
/// without a subject, with a reader subject, or after a time adverb
/// still counts ("Bisa cek log-nya?", "Bisa kamu cek?", "Nanti bisa
/// kirim?"). Waits on another party stay silent too, whether the
/// possessor is a name, a phrase, a `-mu` noun, or a lowercase
/// department/organisation noun ("menunggu konfirmasi Budi",
/// "perlu izin kepala tim", "konfirmasi atasanmu", "menunggu
/// konfirmasi legal", "ditunggu persetujuan direksi"), while a
/// bare topic noun is not a possessor and still counts
/// ("menunggu konfirmasi jadwal/anggaran/deploy/pembayaran"),
/// and `dulu` before the source does not hide it
/// ("ditunggu konfirmasi dulu dari sistem"), while a bare or reader
/// wait still counts ("ditunggu konfirmasi ya/untuk lanjut/dari
/// kamu"). Negations
/// strip their phrase instead of killing the sentence: a question tag
/// right after one stays silent ("Tidak perlu tindakan, setuju?"), but
/// an ask after a contrast (`tapi|namun|but`, ...) still counts, as
/// does a distinct Tier A imperative.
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

// Explicit non-reader subject / other party: pronouns plus the nouns
// that show up as the actor or the awaited source, including
// lowercase department/organisation nouns used as shorthand for the
// people in them ("konfirmasi legal", "persetujuan direksi").
// Topic nouns (jadwal, anggaran, deploy, pembayaran, ...) are absent
// on purpose: "menunggu konfirmasi jadwal" is a bare wait on the
// reader, not on a department. Reader pronouns (kamu|anda|lo|lu) and
// speaker pronouns (saya|aku|gue) are absent too: asks aimed at, or
// permission from, them still count.
const _otherSubject =
    r'(?:dia|ia|mereka|beliau|sistem|tim|server|admin|atasan|pimpinan'
    r'|manajer|manager|supervisor|kepala|bos|direktur|ketua|lead|rekan'
    r'|teman|kolega|mitra|partner|kakak|adik|ibu|ayah|bapak|abang|guru'
    r'|dosen|dokter|aplikasi|proses|layanan|backend'
    r'|database|jaringan|operator|teknisi|developer|vendor|klien'
    r'|pelanggan|bot|agen|pengguna|pihak\s+(?:lain|ketiga)'
    r'|legal|finance|direksi|manajemen|keuangan|hrd|sdm|operasional'
    r'|akuntansi|pemasaran|marketing|produksi|logistik|pengadaan'
    r'|procurement|audit|humas|sekretariat|komisaris|divisi|departemen'
    r'|direktorat|biro|perusahaan|instansi|lembaga|organisasi'
    r'|pemerintah|kementerian'
    r'|bagian\s+(?:keuangan|legal|operasional|akuntansi|pemasaran'
    r'|logistik|pengadaan|humas|produksi))';
// Noun modifier after a subject/possessor: tim IT, pimpinan perusahaan,
// kepala tim, Budi Santoso. Modals, verbs, prepositions, adverbs and
// reader/speaker pronouns stop the phrase, so "tim bisa kirim",
// "konfirmasi tim untuk lanjut" and "konfirmasi atasan dulu" keep the
// word after the subject outside it.
const _modifierWord =
    r'(?!(?:bisa|harus|mau|perlu|boleh|yang|untuk|dari|oleh|dengan|dan'
    r'|atau|di|ke|pada|sebelum|sesudah|setelah|kalau|jika|tapi|tetapi'
    r'|namun|ya|kan|dulu|sekarang|nanti|besok|kemarin|sudah|juga|lagi'
    r'|masih|akan|tidak|bukan|tolong|mohon|kamu|anda|lo|lu|saya|aku|gue'
    r'|(?:di)?(?:konfirmasi|cek|periksa|pilih|jawab|balas|kirim|bantu'
    r'|lihat|baca|lanjut|putus|setuju|kabar)\w*)\b)[a-z][a-z0-9-]*';
// Subject/possessor with optional -nya/-mu and noun modifiers:
// timnya, atasanmu, tim IT, pimpinan perusahaan, kepala tim IT.
const _otherSubjectFull =
    '$_otherSubject(?:nya|mu)?(?:\\s+$_modifierWord){0,3}';
// Any other subject word in a modal construction is a third party: a
// person's name ("Budi bisa cek?", "haruskah Budi kirim?") or an
// unlisted noun ("kakakmu bisa bantu?"). Reader/speaker pronouns,
// question words, time adverbs ("nanti bisa kirim?"), verb forms
// ("haruskah dilanjutkan?") and -nya objects ("log-nya bisa dicek?")
// are not subjects, so those asks still count.
const _genericSubject =
    r'(?!(?:kamu|anda|lo|lu|saya|aku|gue|kita|kami|apakah|bisakah'
    r'|maukah|bolehkah|setujukah|perlukah|haruskah|bisa|harus|mau|perlu'
    r'|boleh|tolong|mohon|nanti|sekarang|besok|kemarin|dulu|kemudian'
    r'|lalu|terus|juga|masih|sudah|belum|akan|lagi|segera|langsung'
    r'|memang|jadi|akhirnya|awalnya|biasanya|kadang|sering|selalu'
    r'|pernah|mungkin|barangkali|seharusnya|sebaiknya|lebih|paling'
    r'|sangat|terlalu|cukup|hampir|nyaris|tetap|tetapi|tapi|namun|dan'
    r'|atau|kalau|jika|bila|apabila|ketika|saat|setelah|sebelum'
    r'|sesudah|untuk|dari|oleh|dengan|yang|ini|itu|tersebut|siap'
    r'|selesai|beres|aman|oke|ok|ya|kan|tidak|nggak|gak|bukan|jangan'
    r'|ayo|mari|silakan|silahkan|coba|nya|mu|lah|kah|pun|ku|menurutmu'
    r'|punyamu|milikmu|maumu|giliranmu|terserahmu|darimu|untukmu'
    r'|(?:keputusan|persetujuan|jawaban|pilihan|konfirmasi|izin'
    r'|pendapat)mu'
    r'|(?:di)?(?:konfirmasi|cek|periksa|pilih|jawab|balas|kirim|bantu'
    r'|lihat|baca|lanjut|putus|setuju|kabar|datang|pergi|masuk|keluar'
    r'|restart|deploy|update|jalan|mulai|berhenti)\w*)\b)'
    r'(?![a-z]+-?nya\b)[a-z][a-z-]*';
// A -mu noun as possessor is someone else's ("konfirmasi kakakmu"),
// except the reader phrases (menurutmu, keputusanmu, darimu, ...).
const _otherMuSubject =
    r'(?!(?:menurut|punya|milik|mau|keputusan|persetujuan|jawaban'
    r'|pilihan|konfirmasi|izin|pendapat|giliran|terserah|dari|untuk'
    r'|kepada|bagi)mu\b)[a-z]+mu';
// Subject in a modal construction: known role/name/-mu phrase, or any
// other subject word with its modifiers (Budi Santoso, Pak Budi).
const _otherPartySubject =
    '(?:$_otherSubjectFull|$_genericSubject(?:\\s+$_modifierWord){0,2})';
// Possessor after a wait noun: role phrase or -mu noun. A bare topic
// noun ("konfirmasi jadwal") is not a possessor; a person's name is
// handled by its own case-sensitive guard below.
const _otherPossessor =
    '(?:$_otherSubjectFull|$_otherMuSubject(?:\\s+$_modifierWord){0,2})';
// Adverb that can sit between subject and modal/verb: Budi nanti bisa,
// haruskah Budi besok kirim.
const _adverb =
    r'(?:sekarang|nanti|dulu|sudah|juga|besok|kemarin|lagi|masih'
    r'|segera|langsung)';

final _asksReader = RegExp(
  "\\b(you|your|yours|yourself|you're|you’re|you'd|you’d|you'll|you’ll|should i|shall i|can i|may i|want me to"
  // Indonesian: reader pronouns and permission/choice verbs aimed at them.
  "|kamu|anda|lo|lu|(?:boleh|bisa)(?:kah)? (?:saya|aku|gue)"
  "|mau (?:saya|aku|gue)"
  "|(?:kamu|anda|lo|lu) setuju|lanjutkan|pilih yang mana|yang mana"
  "|apakah (?:mau|boleh|bisa|perlu|setuju|lanjut|harus)"
  "|apakah (?:saya|aku|gue) (?:boleh|bisa|perlu)"
  "|(?:bisakah|maukah|bolehkah|setujukah|perlukah|haruskah)"
  "(?![\\s,]+$_otherPartySubject\\b)"
  "|bisa (?:tolong $_verb|$_passiveVerb|$_activeVerb)"
  "|bisa(?:kah)? (?:nanti|sekarang|besok|dulu) "
  "(?:tolong $_verb|$_passiveVerb|$_activeVerb)"
  "|menurutmu|punyamu|milikmu|maumu|untukmu"
  "|bagaimana kalau (?:kita )?(?:lanjut|pakai|pilih|ganti)"
  "|apa yang (?:harus|perlu|boleh) (?:saya|aku|gue)"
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
  // it is explicitly someone else's ("menunggu konfirmasi dari sistem",
  // "ditunggu jawaban dari server", "perlu izin atasan").
  "|(?:menunggu|perlu) (?:konfirmasi|izin)(?:nya|mu)?"
  "(?!\\s+(?:(?:dulu|segera|nanti|besok|sekarang)\\s+)?"
  "(?:dari\\s+(?!kamu\\b|anda\\b|lo\\b|lu\\b|mu\\b)"
  "|oleh\\s+(?!mu\\b|kamu\\b|anda\\b|lo\\b|lu\\b)"
  "|$_otherPossessor\\b))"
  "|ditunggu (?:konfirmasi|izin|jawaban|keputusan|persetujuan)(?:nya|mu)?"
  "(?!\\s+(?:(?:dulu|segera|nanti|besok|sekarang)\\s+)?"
  "(?:dari\\s+(?!kamu\\b|anda\\b|lo\\b|lu\\b|mu\\b)"
  "|oleh\\s+(?!mu\\b|kamu\\b|anda\\b|lo\\b|lu\\b)"
  "|$_otherPossessor\\b))"
  r"|giliran (?:kamu|anda|lo|lu)"
  r"|pilih salah satu(?:nya)?"
  "|(?:silakan|silahkan) (?:$_verb|tentukan(?:lah|nya)?)"
  // Tier A: polite imperative to the reader, and -mu decision nouns.
  // Specific stems only: ilmu/tamu/bertemu must not match.
  "|(?:tolong|mohon) $_verb"
  "|$_decisionMu"
  r"|giliranmu|terserahmu"
  r")\b",
  caseSensitive: false,
);

/// The agent already chose, or is telling the reader they can ignore it.
/// The phrase is stripped, not the whole sentence: a question tag right
/// after it stays silent ("Tidak perlu tindakan, setuju?"), but an ask
/// after a contrast still counts ("..., tapi bisa cek log-nya?"), as
/// does a distinct Tier A imperative ("..., tolong konfirmasi jadwal").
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

/// Negation phrase plus its reader complement, for stripping:
/// "tidak perlu tindakan dari kamu", "no action needed from you".
final _notARequestPhrase = RegExp(
  _notARequest.pattern +
      r'(?:\s+(?:dari|untuk|from|for)\s+(?:kamu|anda|lo|lu|you))?',
  caseSensitive: false,
);

/// Contrast marker: what follows it is a fresh clause, so an ask there
/// survives a negation before it.
final _contrast = RegExp(
  r'\b(?:tapi|tetapi|namun|melainkan|but|however)\b|;|—|–',
  caseSensitive: false,
);

/// Distinct polite imperative: counts even in a negated sentence with
/// no contrast ("Tidak perlu konfirmasi, tolong cek log-nya."). Decision
/// phrases do not get this pass ("I don't need your approval.").
final _politeImperative = RegExp(
  '(?:tolong|mohon) $_verb\\b',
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
  r'^(?:(?:setuju|lanjut|mau lanjut)(?:\s+(?:ya|kan))?\s*\?+|pilih (?:opsi \S+(?: atau \S+)?|[A-Za-z] atau [A-Za-z])\.?)$',
  caseSensitive: false,
);

/// Phrases that look like reader asks but are aimed elsewhere or already
/// settled. Stripped before matching so a real ask elsewhere in the same
/// sentence still counts ("Bukan keputusanmu, tolong konfirmasi.").
final _guardedPhrases = <RegExp>[
  // Third-person status, not a reader ask: "Sudah dipilih yang mana
  // oleh tim?", "Yang mana yang dipilih Budi?", "Tim sudah lanjutkan?"
  RegExp(
    r'\b(?:sudah )?(?:dipilih|ditentukan) yang mana\b(?:(?!\b(?:dan|tapi|tetapi|namun|tolong|mohon|apakah)\b)[^?,])*',
    caseSensitive: false,
  ),
  RegExp(
    r'\byang mana yang (?:dipilih|ditentukan)\b(?:(?!\b(?:dan|tapi|tetapi|namun|tolong|mohon|apakah)\b)[^?,])*',
    caseSensitive: false,
  ),
  // Past statement dressed as imperative: "Tolong konfirmasinya sudah
  // masuk." / "Tolong jawabannya sudah ada."
  RegExp(
    r'\b(?:tolong|mohon) \w+nya sudah (?:masuk|ada|diterima|terbit)\b',
    caseSensitive: false,
  ),
  // Explicit non-reader subject after apakah + modal / -kah (+ optional
  // comma), consuming the verb so "apakah bisa sistem lanjutkan?" does
  // not leave a bare "lanjutkan?" behind: "apakah harus server restart?",
  // "haruskah tim IT kirim?", "bisakah Budi lanjutkan?", "apakah bisa
  // atasanmu setujui?". Without a subject the same ask counts ("apakah
  // harus dilanjutkan?", "bisa cek?", "nanti bisa kirim?").
  RegExp(
    '\\bapakah (?:mau|boleh|bisa|perlu|setuju|lanjut|harus) '
    '$_otherPartySubject'
    '(?:\\s+(?:yang|$_adverb))?'
    '(?:\\s+(?:yang\\s+)?(?:tolong $_verb|$_passiveVerb|$_activeVerb'
    '|lanjutkan))?\\b',
    caseSensitive: false,
  ),
  // Subject first after apakah: "apakah sistem bisa cek?", "apakah
  // pimpinan perusahaan bisa setujui?", "apakah Budi mau lanjutkan?",
  // "apakah atasanmu bisa cek?".
  RegExp(
    '\\bapakah $_otherPartySubject(?:\\s+(?:yang|$_adverb))? '
    '(?:(?:mau|boleh|bisa|perlu|setuju|lanjut|harus)'
    '(?:\\s+(?:yang|$_adverb))?'
    '(?:\\s+(?:yang\\s+)?(?:tolong $_verb|$_passiveVerb|$_activeVerb'
    '|lanjutkan))?'
    '|tolong $_verb|$_passiveVerb|$_activeVerb|lanjutkan)\\b',
    caseSensitive: false,
  ),
  RegExp(
    '\\b(?:bisakah|maukah|bolehkah|setujukah|perlukah|haruskah)'
    '[\\s,]+$_otherPartySubject'
    '(?:\\s+(?:yang|$_adverb))?'
    '(?:\\s+(?:yang\\s+)?(?:tolong $_verb|$_passiveVerb|$_activeVerb'
    '|lanjutkan))?\\b',
    caseSensitive: false,
  ),
  // Non-reader subject doing it: "tim IT bisa cek log-nya?",
  // "pimpinan perusahaan bisa setujui itu?", "atasanmu bisa cek?",
  // "Budi bisa kirim file-nya?", "tim harus lanjutkan?". A time adverb
  // or reader subject is not stripped ("nanti bisa kirim?",
  // "kamu bisa cek?").
  RegExp(
    '\\b$_otherPartySubject(?:\\s+(?:yang|$_adverb))? '
    '(?:bisa(?:kah)?|harus|mau|perlu|boleh) '
    '(?:tolong $_verb|$_passiveVerb|$_activeVerb|lanjutkan)\\b',
    caseSensitive: false,
  ),
  // Inverted modal + subject + active verb: "bisa tim IT cek log-nya?",
  // "bisa Budi cek?", "harus atasanmu kirim sekarang?".
  RegExp(
    '\\b(?:bisa(?:kah)?|harus|mau|perlu|boleh) $_otherPartySubject'
    '(?:\\s+(?:yang|$_adverb))? '
    '(?:tolong $_verb|$_activeVerb|lanjutkan)\\b',
    caseSensitive: false,
  ),
  // Wait on another party: "ditunggu konfirmasi dari sistem",
  // "menunggu jawaban dari server", "perlu izin dari atasan", with
  // "dulu" before the source too ("ditunggu konfirmasi dulu dari
  // Budi"). A reader source still counts ("ditunggu konfirmasi dulu
  // dari kamu").
  RegExp(
    '\\b(?:menunggu|perlu|ditunggu) '
    '(?:konfirmasi|izin|jawaban|keputusan|persetujuan)(?:nya)?'
    '(?:\\s+(?:dulu|segera|nanti|besok|sekarang))? '
    '(?:dari|oleh) (?!(?:kamu|anda|lo|lu|mu)\\b)\\w+'
    '(?:\\s+$_modifierWord){0,2}',
    caseSensitive: false,
  ),
  // Other party as possessor, role phrase or -mu noun: "menunggu
  // konfirmasi kepala tim", "perlu izin atasanmu", "ditunggu
  // konfirmasi tim IT", "menunggu persetujuan pimpinan perusahaan".
  RegExp(
    '\\b(?:menunggu|perlu|ditunggu) '
    '(?:konfirmasi|izin|jawaban|keputusan|persetujuan)(?:nya)? '
    '$_otherPossessor\\b',
    caseSensitive: false,
  ),
  // A person's name as possessor (case-sensitive, so a topic noun
  // stays): "menunggu konfirmasi Budi", "perlu izin Budi dulu",
  // "ditunggu jawaban Budi Santoso".
  RegExp(
    r'\b(?:[Mm]enunggu|[Pp]erlu|[Dd]itunggu) '
    r'(?:konfirmasi|izin|jawaban|keputusan|persetujuan)(?:nya)? '
    r'(?!(?:Ya|Untuk|Dari|Dulu|Besok|Nanti|Sekarang|Segera)\b)'
    r'(?:[A-Z][a-z]+|[A-Z]{2,})'
    r'(?:\s+(?:[A-Z][a-z]+|[A-Z]{2,}))?\b',
  ),
  // Passive done by someone else, "dulu" before oleh too: "bisa dicek
  // dulu oleh dia" (olehmu/kamu counts).
  RegExp(
    r'\bbisa(?:kah)? (?:tolong )?di\w+ '
    r'(?:(?:dulu|nanti|segera|sekarang) )?oleh'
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
    // Negation strips its phrase, not the whole sentence.
    final negated = _notARequest.hasMatch(sentence);
    final hasContrast = _contrast.hasMatch(sentence);
    if (negated) {
      sentence = sentence.replaceAll(_notARequestPhrase, ' x ');
    }
    for (final guard in _guardedPhrases) {
      // Placeholder word, not blank: "apakah mau dia lanjut?" must not
      // collapse into the anchored bare ask "lanjut?".
      sentence = sentence.replaceAll(guard, ' x ');
    }
    sentence = sentence.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (sentence.isEmpty) continue;
    if (negated && !hasContrast) {
      // No contrast: a question tag after the negation stays silent
      // ("Tidak perlu tindakan, setuju?", "Sudah diputuskan,
      // lanjutkan?"), but a distinct polite imperative in the same
      // sentence still counts.
      if (_politeImperative.hasMatch(sentence)) return true;
      continue;
    }
    final question = sentence.contains('?') || sentence.contains('？');
    final asks = question && _asksReader.hasMatch(sentence);
    if (asks ||
        _needsReader.hasMatch(sentence) ||
        _yourCall.hasMatch(sentence) ||
        _anchoredAsk.hasMatch(sentence)) {
      return true;
    }
    if (negated && hasContrast) {
      // Bare ask as the post-contrast clause: "..., tapi setuju?".
      final segment = sentence
          .split(_contrast)
          .last
          .replaceAll(RegExp(r'^[\s,;]+'), '')
          .trim();
      if (_anchoredAsk.hasMatch(segment)) return true;
    }
  }
  return false;
}
