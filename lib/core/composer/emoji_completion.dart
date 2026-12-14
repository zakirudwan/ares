/// A short built-in `:shortcode` list. A picked row inserts the character.
/// The OS emoji keyboard still inserts anything else; this is not a claim
/// that the full emojibase index is bundled.
library;

import '../../src/rust/api/emoji.dart' as rust_emoji;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class EmojiPlanError extends StateError {
  EmojiPlanError(super.message);
}

T _emojiPlan<T>(T Function() call) {
  try {
    return call();
  } on EmojiPlanError {
    rethrow;
  } catch (err) {
    throw EmojiPlanError('plan failed: $err');
  }
}

ActiveToken? activeTrigger(String text, int caret, String trigger) {
  final plan = _emojiPlan(
    () => rust_emoji.emojiActiveTriggerPlan(
      text: text,
      caret: caret,
      trigger: trigger,
    ),
  );
  // Decline sah: non-ASCII text/trigger keeps plain Dart semantics.
  if (plan.isEmpty) {
    if ('$text$trigger'.codeUnits.every((unit) => unit <= 127)) {
      throw EmojiPlanError('active trigger declined plain input');
    }
    return _dartActiveTrigger(text, caret, trigger);
  }
  if (plan.length == 1) {
    if (plan.single != -1) {
      throw EmojiPlanError('active trigger plan malformed: $plan');
    }
    return null;
  }
  if (plan.length != 2 ||
      plan[1] != caret ||
      plan[0] < 0 ||
      plan[0] + trigger.length > caret ||
      caret > text.length ||
      !text.startsWith(trigger, plan[0])) {
    throw EmojiPlanError('active trigger plan mismatch: $plan');
  }
  return ActiveToken(
    plan[0],
    plan[1],
    text.substring(plan[0] + trigger.length, plan[1]),
  );
}

List<EmojiHit> emojiMatches(String query) {
  final codes = _emojiPlan(() => rust_emoji.emojiMatchCodes(query: query));
  // Decline sah: non-ASCII query keeps plain Dart semantics.
  if (codes.length == 1 && codes.single.isEmpty) {
    if (query.codeUnits.every((unit) => unit <= 127)) {
      throw EmojiPlanError('emoji matches declined plain input');
    }
    return _dartEmojiMatches(query);
  }
  final want = [for (final hit in _dartEmojiMatches(query)) hit.code];
  if (codes.length != want.length) {
    throw EmojiPlanError('emoji matches length mismatch');
  }
  for (var i = 0; i < want.length; i++) {
    if (codes[i] != want[i]) {
      throw EmojiPlanError('emoji matches mismatch');
    }
  }
  return [for (final code in codes) EmojiHit(code, kComposerEmoji[code]!)];
}

String applyInsert(String text, int start, int end, String insert) {
  final plan = _emojiPlan(
    () => rust_emoji.emojiInsertSpacePlan(text: text, end: end),
  );
  // Decline sah: non-ASCII or out-of-range end keeps plain Dart semantics.
  if (plan == -1) {
    if (end >= 0 &&
        end <= text.length &&
        text.codeUnits.every((unit) => unit <= 127)) {
      throw EmojiPlanError('insert plan declined plain input');
    }
    return _dartApplyInsert(text, start, end, insert);
  }
  final want = (end < text.length && text[end] != ' ' && text[end] != '\n')
      ? 1
      : 0;
  if (plan != want) throw EmojiPlanError('insert plan mismatch: $plan');
  return text.replaceRange(start, end, plan == 1 ? '$insert ' : insert);
}

const Map<String, String> kComposerEmoji = {
  'smile': '☺',
  'joy': '😂',
  'thumbsup': '👍',
  'thumbsdown': '👎',
  'heart': '❤',
  'fire': '🔥',
  'rocket': '🚀',
  'bug': '🐛',
  'white_check_mark': '✅',
  'x': '❌',
  'warning': '⚠',
  'eyes': '👀',
  'tada': '🎉',
  'wave': '👋',
  'thinking': '🤔',
  'memo': '📝',
  'bulb': '💡',
  'star': '⭐',
  'lock': '🔒',
  'wrench': '🔧',
};

class EmojiHit {
  const EmojiHit(this.code, this.character);

  final String code;
  final String character;
}

class ActiveToken {
  const ActiveToken(this.start, this.end, this.query);

  final int start;
  final int end;
  final String query;
}

/// The `:query` touching [caret], or null when the token does not start with
/// the trigger (so `12:30` is not an emoji).
ActiveToken? _dartActiveTrigger(String text, int caret, String trigger) {
  if (trigger.isEmpty || caret < 0 || caret > text.length) return null;
  var start = caret;
  while (start > 0) {
    final previous = text[start - 1];
    if (previous == ' ' || previous == '\n' || previous == '\t') break;
    start--;
  }
  if (start >= text.length || !text.startsWith(trigger, start)) return null;
  if (caret < start + trigger.length) return null;
  return ActiveToken(
    start,
    caret,
    text.substring(start + trigger.length, caret),
  );
}

List<EmojiHit> _dartEmojiMatches(String query) {
  final needle = query.toLowerCase();
  final hits = <EmojiHit>[];
  for (final entry in kComposerEmoji.entries) {
    if (needle.isEmpty || entry.key.startsWith(needle)) {
      hits.add(EmojiHit(entry.key, entry.value));
    }
  }
  return hits;
}

String _dartApplyInsert(String text, int start, int end, String insert) {
  final needsSpace = end < text.length && text[end] != ' ' && text[end] != '\n';
  return text.replaceRange(start, end, needsSpace ? '$insert ' : insert);
}
