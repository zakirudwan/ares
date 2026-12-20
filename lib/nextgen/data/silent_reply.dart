// Leaf ported from Ares v5.5.0 (nextgen/data/silent_reply.dart).
// Wired display-only in chat_view.dart (row suppression when
// tools+reasoning are empty, transcript entries, auto-read, live voice
// feed, voice-history seed) and, since upstream 91891a41, in the turn
// notification/unread guards; chat.items data is never removed.
// MIT, Sam Russell and contributors (see upstream LICENSE).
// ngTurnEndedSilently/ngKeepSilentTurnSeen ported verbatim from Ares
// v5.5.2 (upstream 91891a41); the fork's cap-after-trim above is kept.
import '../../core/models/session.dart';
import 'chat_controller.dart';
import 'seen_chats.dart';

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

/// Whether the turn that just finished in [chat] answered only with the
/// control token, so it must not notify the user.
bool ngTurnEndedSilently(NgChatController chat) {
  if (chat.lastTurnFailed) return false;
  final reply = chat.items.whereType<NgAssistantItem>().lastOrNull;
  return reply != null && !reply.open && ngIsSilentText(reply.text);
}

/// Keeps a chat whose turn ended silently from turning unread on this
/// device: records a local look at the turn's end unless the chat already
/// had unseen progress ([wasUnread]). Local only; no gateway write.
void ngKeepSilentTurnSeen(
  NgSeenStore seen,
  String id, {
  Session? row,
  required bool wasUnread,
}) {
  if (wasUnread) return;
  final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
  final activity = row == null
      ? 0.0
      : (row.lastActive > 0 ? row.lastActive : row.startedAt);
  seen.markLooked(id, activity > now ? activity : now);
}
