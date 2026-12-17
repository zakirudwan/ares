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
library;

import 'agent_mentions.dart';

final _codeFence = RegExp(r'```[\s\S]*?```');
final _inlineCode = RegExp(r'`[^`\n]*`');
final _agentTag = RegExp(r'(^|[\s(\[{])@[A-Za-z0-9]');
final _asksReader = RegExp(
  "\\b(you|your|yours|yourself|you're|you’re|you'd|you’d|you'll|you’ll|should i|shall i|can i|may i|want me to"
  // Indonesian: reader pronouns and permission/choice verbs aimed at them.
  // Tier B (question-gated): apakah/-kah/bisa only count with a reader
  // verb right after them, so status questions ("Apakah server sudah
  // jalan?", "Apakah dia setuju?") stay silent. Bare setuju/lanjut no
  // longer count for the same reason.
  "|kamu|anda|lo|lu|boleh(?:kah)? (?:saya|aku|gue)|mau (?:saya|aku|gue)"
  "|(?:kamu|anda|lo|lu) setuju|lanjutkan|pilih yang mana|yang mana"
  "|apakah (?:mau|boleh|bisa|perlu|setuju|lanjut)"
  "|(?:bisakah|maukah|bolehkah|setujukah|perlukah)(?!\\s+(?:dia|ia|mereka)\\b)"
  "|bisa (?:tolong|dicek|dikonfirmasi|dilanjutkan|dibantu)"
  "|menurutmu|punyamu|milikmu|maumu"
  "|(?:keputusan|persetujuan|jawaban|pilihan|konfirmasi|izin|pendapat)mu)\\b",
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
  r"|menunggu (?:jawaban|keputusan|persetujuan)(?:mu| kamu| anda| lo| lu)"
  r"|perlu (?:persetujuan|keputusan|jawaban)(?:mu| kamu| anda| lo| lu)"
  r"|giliran (?:kamu|anda|lo|lu)"
  r"|pilih salah satu"
  // Tier A: polite imperative to the reader, and -mu decision nouns.
  // Specific stems only: ilmu/tamu/bertemu must not match.
  r"|(?:tolong|mohon) (?:konfirmasi|cek|periksa|pilih|jawab|balas|putuskan|setujui|kirim|lanjutkan|bantu)"
  r"|(?:keputusan|persetujuan|jawaban|pilihan|konfirmasi)mu"
  r")\b",
  caseSensitive: false,
);

/// The agent already chose, or is telling the reader they can ignore it.
final _notARequest = RegExp(
  r"\b(?:"
  r"(?:made|make|making|makes) (?:the |a |an )?decision for you"
  r"|no action needed"
  r"|don'?t need|don’t need"
  r"|doesn'?t need|doesn’t need"
  r"|didn'?t need|didn’t need"
  r"|tidak perlu (?:tindakan|dijawab|dibalas)"
  r"|sudah (?:saya|aku|gue) putuskan"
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

bool messageAsksTheUser(String text) {
  final prose = publicAgentMentionText(
    text.replaceAll(_codeFence, ' ').replaceAll(_inlineCode, ' '),
  );
  for (final raw in prose.split(RegExp(r'(?<=[.!?？])\s+|\n+'))) {
    final sentence = raw.trim();
    if (sentence.isEmpty) continue;
    if (_agentTag.hasMatch(sentence)) continue;
    final question = sentence.contains('?') || sentence.contains('？');
    if (!question && _notARequest.hasMatch(sentence)) continue;
    final asks = question && _asksReader.hasMatch(sentence);
    if (asks ||
        _needsReader.hasMatch(sentence) ||
        _yourCall.hasMatch(sentence)) {
      return true;
    }
  }
  return false;
}
