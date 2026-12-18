/// Configured @mention behaviour, dormant until the user picks a mode.
///
/// The dispatch mode is a product decision that has not been made yet, so
/// every mode currently plans exactly like [MentionDispatchMode.insertOnly]:
/// the picker inserts `@name` text and nothing is dispatched, annotated, or
/// sent to another agent. This is a dormant scaffold: nothing in lib/
/// reads a stored preference or calls [planMentionSend] on a send path
/// yet. It exists so the future wiring has one fail-closed seam (and
/// tests pinning it) instead of inventing dispatch at a call site.
library;

import 'agent_mentions.dart';

enum MentionDispatchMode {
  /// Picker inserts `@name`; the message goes only to the current chat.
  insertOnly('insert-only'),

  /// Reserved: annotate the prompt so the current agent may contact the
  /// mentioned agent itself. Not wired; plans as insert-only.
  annotate('annotate'),

  /// Reserved: dispatch a turn directly to each mentioned agent.
  /// Not wired; plans as insert-only.
  dispatch('dispatch'),

  /// Reserved: ask the user before dispatching to mentioned agents.
  /// Not wired; plans as insert-only.
  askFirst('ask-first');

  const MentionDispatchMode(this.storageValue);

  static const preferenceKey = 'mention_dispatch_mode';
  static const defaultMode = MentionDispatchMode.insertOnly;

  final String storageValue;

  /// Fail-closed parse: unknown, missing, or malformed stored values are
  /// insert-only, never a dispatch mode.
  static MentionDispatchMode fromStorage(String? value) {
    for (final mode in values) {
      if (mode.storageValue == value) return mode;
    }
    return defaultMode;
  }

  /// Only insert-only is wired today. The rest wait for the user's mode
  /// decision; selecting one must not change send behaviour yet.
  bool get isWired => this == MentionDispatchMode.insertOnly;

  MentionDispatchMode get effective =>
      isWired ? this : MentionDispatchMode.insertOnly;
}

/// What a send containing @mentions will do. [dispatchTargets] is always
/// empty until a dispatch mode is decided and wired; [mentionedTargets]
/// is informational (who the text refers to) and is never acted on here.
class MentionSendPlan {
  const MentionSendPlan({
    required this.requestedMode,
    required this.outgoingText,
    required this.mentionedTargets,
  });

  final MentionDispatchMode requestedMode;

  /// Text to send to the current chat, unchanged in every mode today.
  final String outgoingText;

  /// Resolved local profile names the text mentions, in mention order.
  final List<String> mentionedTargets;

  MentionDispatchMode get effectiveMode => requestedMode.effective;

  /// True when a stored non-default mode is being held at insert-only
  /// pending the user's dispatch-mode decision.
  bool get heldForUserDecision => !requestedMode.isWired;

  /// Agents a dispatch would go to. Empty by construction until wired.
  List<String> get dispatchTargets => const [];
}

/// Plans a send without dispatching anything, in every mode.
///
/// Resolution is read-only roster matching; a malformed roster resolves to
/// no targets rather than blocking the user's message.
MentionSendPlan planMentionSend({
  required MentionDispatchMode mode,
  required String text,
  required Map<String, dynamic> roster,
  String? activeProfile,
}) {
  var targets = const <String>[];
  try {
    targets = [
      for (final row in resolveAgentMentionProfiles(
        text,
        roster,
        activeProfile: activeProfile,
      ))
        if (row['name'] is String) row['name'] as String,
    ];
  } on FormatException {
    targets = const [];
  }
  return MentionSendPlan(
    requestedMode: mode,
    outgoingText: text,
    mentionedTargets: List.unmodifiable(targets),
  );
}
