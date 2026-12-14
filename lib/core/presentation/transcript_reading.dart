import 'package:flutter/material.dart';

import '../theme/hermes_theme.dart';
import 'inline_embeds.dart';
import 'reading_controls.dart';

import '../../src/rust/api/intake_reading.dart' as rust_ir;

/// Rust transcript-reading plan failed or was malformed.
final class TranscriptReadingPlanError extends StateError {
  TranscriptReadingPlanError(super.message);
}

T _irPlan<T>(T Function() call) {
  try {
    return call();
  } on TranscriptReadingPlanError {
    rethrow;
  } catch (e) {
    throw TranscriptReadingPlanError('transcript reading plan failure: $e');
  }
}

/// Chat face for prose. Missing scope keeps the surrounding theme.
TextStyle? chatTypeface(BuildContext context, TextStyle? style) {
  final family = ReadingControls.maybeOf(context)?.chatFont.family;
  if (family == null || style == null) return style;
  return style.copyWith(fontFamily: family);
}

/// Monospace face for code. Missing scope keeps the token face.
TextStyle terminalTypeface(BuildContext context, TextStyle style) {
  final family = ReadingControls.maybeOf(context)?.terminalFont.family;
  if (family == null) return style;
  return style.copyWith(fontFamily: family);
}

/// User bubbles fade toward the surface. Assistant bubbles stay opaque so
/// body text keeps the contrast the palette already measured.
Color userBubbleFill(BuildContext context, Color color) {
  final opacity = ReadingControls.maybeOf(context)?.bubbleOpacity;
  try {
    final code = _irPlan(
      () => rust_ir.readingBubbleCode(
        hasOpacity: opacity != null,
        opacity: opacity ?? 0,
      ),
    );
    final want = opacity != null && !(opacity >= 1) ? 1 : 0;
    if (code != want) {
      throw TranscriptReadingPlanError('bubble code plan malformed');
    }
    return code == 1 ? color.withValues(alpha: opacity!) : color;
  } on TranscriptReadingPlanError {
    return color;
  }
}

/// Wraps a transcript when the reader has forced a direction.
Widget transcriptDirection(BuildContext context, Widget child) {
  final direction = ReadingControls.maybeOf(context)?.direction.textDirection;
  if (direction == null) return child;
  return Directionality(textDirection: direction, child: child);
}

/// The transcript's Markdown image hook, shared by both layouts. Inline
/// Embeds decides: Off keeps a link to the image, Ask shows a placeholder
/// naming the host until Load or Always allow, Always shows the image.
/// Only https images are ever downloaded; other sources stay [blocked].
/// [linkColor] is the prose's own link colour, for the links drawn in it.
Widget externalEmbed(
  BuildContext context, {
  required String? uri,
  required String? alt,
  required Widget blocked,
  Color? linkColor,
}) => inlineImageEmbed(
  context,
  uri: uri,
  alt: alt,
  blocked: blocked,
  linkColor: linkColor,
);

/// The transcript's provider-link hook, shared by both layouts: previews
/// for the bare YouTube, X, TikTok, Spotify, Maps… links in [markdown],
/// under its rendered [body]. The links in [body] stay tappable.
Widget transcriptEmbeds(
  BuildContext context,
  String markdown,
  Widget body, {
  required bool complete,
}) => withProviderEmbeds(context, markdown, body, complete: complete);

/// The chat a transcript's reactions belong to. Message ids are only unique
/// inside one chat (NextGen numbers every chat's rows from the same
/// sequence), so reactions are kept per chat, never in one shared map.
///
/// [chat] is either a string that names a stored chat on one connection and
/// profile (Classic), or the object that owns one visit to a chat (NextGen's
/// chat controller): those reactions last as long as that object.
class ReactionScope extends InheritedWidget {
  const ReactionScope({super.key, required this.chat, required super.child});

  final Object chat;

  static Object? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReactionScope>()?.chat;

  @override
  bool updateShouldNotify(ReactionScope oldWidget) => oldWidget.chat != chat;
}

abstract final class _ReactionStore {
  /// Most recently used stored chats; an old chat's reactions age out.
  static const maxChats = 64;
  static final _byName = <String, Map<String, String>>{};
  static final _byOwner = Expando<Map<String, String>>('message reactions');

  static Map<String, String> of(Object chat) {
    if (chat is! String) return _byOwner[chat] ??= <String, String>{};
    final prospective = _byName.length + (_byName.containsKey(chat) ? 0 : 1);
    final evict = _irPlan(
      () => rust_ir.readingReactionEvictCode(
        chats: prospective,
        maxChats: maxChats,
      ),
    );
    if (evict != (prospective > maxChats ? 1 : 0)) {
      throw TranscriptReadingPlanError('reaction evict plan malformed');
    }
    final bucket = _byName.remove(chat) ?? <String, String>{};
    _byName[chat] = bucket;
    if (evict == 1) {
      _byName.remove(_byName.keys.first);
    }
    return bucket;
  }
}

/// One reaction from a fixed set, kept for the message [messageId] in the
/// surrounding [ReactionScope]. Without a scope or an id it lasts only as
/// long as this widget.
class MessageReaction extends StatefulWidget {
  const MessageReaction({super.key, required this.messageId});

  final String? messageId;

  static const choices = <String>['👍', '👀', '✅'];

  @override
  State<MessageReaction> createState() => _MessageReactionState();
}

class _MessageReactionState extends State<MessageReaction> {
  String? _local;

  @override
  Widget build(BuildContext context) {
    if (!(ReadingControls.maybeOf(context)?.emojiReactions ?? false)) {
      return const SizedBox.shrink();
    }
    final chat = ReactionScope.maybeOf(context);
    final id = widget.messageId;
    final Map<String, String>? saved;
    try {
      saved = chat == null || id == null ? null : _ReactionStore.of(chat);
    } on TranscriptReadingPlanError {
      return const SizedBox.shrink();
    }
    final selected = saved == null ? _local : saved[id];
    return Wrap(
      spacing: 4,
      children: [
        for (final emoji in MessageReaction.choices)
          ChoiceChip(
            label: Text(emoji),
            selected: selected == emoji,
            onSelected: (_) {
              final int tap;
              try {
                tap = _irPlan(
                  () => rust_ir.readingReactionTapCode(
                    hasSaved: saved != null,
                    selectedSame: selected == emoji,
                  ),
                );
              } on TranscriptReadingPlanError {
                return;
              }
              final want = saved != null
                  ? (selected == emoji ? 2 : 3)
                  : (selected == emoji ? 0 : 1);
              if (tap != want) return;
              setState(() {
                switch (tap) {
                  case 0:
                    _local = null;
                  case 1:
                    _local = emoji;
                  case 2:
                    saved!.remove(id);
                  default:
                    saved![id!] = emoji;
                }
              });
            },
          ),
      ],
    );
  }
}

/// A short heart burst when a reply arrived and the reader opted in.
class CelebrationHearts extends StatefulWidget {
  const CelebrationHearts({super.key, required this.play});

  final bool play;

  @override
  State<CelebrationHearts> createState() => _CelebrationHeartsState();
}

class _CelebrationHeartsState extends State<CelebrationHearts>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CelebrationHearts oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final pref = ReadingControls.maybeOf(context)?.celebrationHearts ?? false;
    final disable = MediaQuery.disableAnimationsOf(context);
    final int code;
    try {
      code = _irPlan(
        () => rust_ir.readingCelebrationCode(
          play: widget.play,
          prefEnabled: pref,
          disableAnimations: disable,
          animating: _clock.isAnimating,
          value: _clock.value,
        ),
      );
    } on TranscriptReadingPlanError {
      return;
    }
    final want = !(widget.play && pref)
        ? 0
        : (disable || _clock.isAnimating || _clock.value != 0)
        ? 1
        : 2;
    if (code != want) return;
    if (code == 0) _clock.reset();
    if (code == 2) _clock.forward();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.play ||
        !(ReadingControls.maybeOf(context)?.celebrationHearts ?? false)) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      width: 28,
      height: 28,
      child: AnimatedBuilder(
        animation: _clock,
        // The active theme's danger red; an imported theme's error colour
        // when one is selected.
        builder: (context, _) {
          final double size;
          final double alpha;
          try {
            size = _irPlan(() => rust_ir.readingHeartSize(value: _clock.value));
            alpha = _irPlan(
              () => rust_ir.readingHeartAlpha(value: _clock.value),
            );
          } on TranscriptReadingPlanError {
            return const SizedBox.shrink();
          }
          if (size != 16 + 8 * (1 - _clock.value) ||
              alpha != 1 - _clock.value) {
            return const SizedBox.shrink();
          }
          return Icon(
            Icons.favorite,
            size: size,
            color: HermesTokens.of(context).danger.withValues(alpha: alpha),
          );
        },
      ),
    );
  }
}
