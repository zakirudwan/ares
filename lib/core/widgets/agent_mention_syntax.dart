// Dormant leaf from Ares v5.5.2, grammar aligned to agent_mentions.dart;
// no caller yet — not wired
// into markdown prose or chat. MIT, Sam Russell and contributors (see
// upstream LICENSE).
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

/// Highlights a roster `@handle` the way the composer does: accent ink,
/// medium weight, no underline. Unknown tags and emails stay plain text.
/// [isAgent] must be case-insensitive and alias-aware (default<->hermes),
/// matching the composer resolver; display keeps the typed case.
class AgentMentionSyntax extends md.InlineSyntax {
  AgentMentionSyntax(this.isAgent)
    : super(r'@([A-Za-z0-9][A-Za-z0-9_-]{0,63})');

  final bool Function(String handle) isAgent;

  @override
  bool tryMatch(md.InlineParser parser, [int? startMatchPos]) {
    startMatchPos ??= parser.pos;
    final match = pattern.matchAsPrefix(parser.source, startMatchPos);
    if (match == null) return false;
    if (match.start > 0) {
      final prev = parser.source[match.start - 1];
      if (!RegExp(r'[\s(\[{]').hasMatch(prev)) return false;
    }
    if (match.end < parser.source.length &&
        RegExp(r'[@a-zA-Z0-9_-]').hasMatch(parser.source[match.end])) {
      return false;
    }
    var handle = match[1]!;
    while (handle.length > 1 &&
        (handle.endsWith('-') || handle.endsWith('_'))) {
      handle = handle.substring(0, handle.length - 1);
    }
    if (!isAgent(handle)) return false;
    parser.writeText();
    parser.addNode(
      md.Element.text('agentmention', '@$handle')
        ..attributes['handle'] = handle,
    );
    parser.consume(1 + handle.length);
    return true;
  }

  @override
  bool onMatch(md.InlineParser parser, Match match) => true;
}

/// Tappable accent `@handle` inside Markdown prose.
class AgentMentionBuilder extends MarkdownElementBuilder {
  AgentMentionBuilder(this.onTap);

  final void Function(String handle) onTap;

  @override
  bool isBlockElement() => false;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    final handle = element.attributes['handle'] ?? '';
    if (handle.isEmpty) return null;
    final style = (parentStyle ?? preferredStyle ?? const TextStyle()).copyWith(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w500,
      decoration: TextDecoration.none,
    );
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Semantics(
              container: true,
              button: true,
              label: '@$handle',
              onTap: () => onTap(handle),
              child: GestureDetector(
                excludeFromSemantics: true,
                key: ValueKey('agent-mention-$handle'),
                onTap: () => onTap(handle),
                child: ExcludeSemantics(child: Text('@$handle', style: style)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
