// Leaf ported from Ares v5.5.0 (nextgen/data/silent_reply.dart), pure
// predicates only. Wired display-only in chat_view.dart (row suppression
// when tools+reasoning are empty, transcript entries, auto-read, live
// voice feed, voice-history seed); the NgItem/NgChatController/seen-store
// seams are deliberately not ported, and chat.items data is never removed.
// MIT, Sam Russell and contributors (see upstream LICENSE).

/// The literal control token, matched exactly after trimming.
const ngSilentToken = '[SILENT]';

/// Longer trimmed texts can never be the token. The cap applies after
/// trimming so a token padded with whitespace/newlines stays silent
/// instead of leaking to the bubble and TTS.
const _maxSilentChars = 64;

/// Whether a finished assistant text is exactly the control token.
bool ngIsSilentText(String text) {
  final trimmed = text.trim();
  return trimmed.length <= _maxSilentChars && trimmed == ngSilentToken;
}

/// Whether a reply text must not be shown: it is exactly the token, or,
/// while the reply still streams ([open]), everything so far is a non-empty
/// prefix of it (so a `[SILENT]` bubble never flashes up mid-stream).
bool ngIsSilentStreamingText(String text, {required bool open}) {
  if (text.isEmpty) return false;
  final trimmed = text.trim();
  if (trimmed.length > _maxSilentChars) return false;
  if (trimmed == ngSilentToken) return true;
  return open && trimmed.isNotEmpty && ngSilentToken.startsWith(trimmed);
}
