part of 'chat_view.dart';

// "Separate bubble for each message" (Settings › Appearance): an assistant
// turn drawn as the messages it sent between tool calls, each in its own
// bubble with its own Copy, and the tool calls between them as rows. The
// turn is still one [NgAssistantItem]; this only projects it
// ([ngReplyParts]), so the switch re-draws a transcript without a reload.

/// The bubbles and tool rows of [item], and the text of its last message
/// (what the turn's own action row copies in this layout).
typedef _ReplyBubbles = ({List<Widget> children, String? lastMessage});

extension _SeparateReplyBubbles on _AssistantBlockState {
  /// [hideText] keeps the tool rows but drops the message bubbles, for a
  /// reply whose text is the `[SILENT]` token. This fork keeps HEAD's
  /// [SILENT] display rule (row suppressed only with no tools/reasoning,
  /// text otherwise shown), so the consumer passes hideText: false --
  /// a recorded deviation from upstream e372d6c7.
  /// Deviation: no per-bubble reactions (upstream ebbdd0ba); the turn's
  /// existing MessageReaction row stays as the only reaction sink.
  /// Deviation: no upstream _separateToolRow -- that helper wires the
  /// tool-expansion seam (isToolOpen/onToggleTool/
  /// toolExpansionListenable) and truncated-row onShowAllTool, none of
  /// which this fork's _ToolRow has; fork rows keep their own _open
  /// state, so bubbles render _ToolRow directly and a truncated tool
  /// row has no Show-all here.
  /// Deviation: plain SelectionArea, not upstream
  /// TranscriptSelectionArea -- this fork's chat_view never adopted
  /// the transcript-selection-to-composer toolbar (the single-bubble
  /// layout uses plain SelectionArea too), so bubbles get no
  /// "Add to chat" selection action; adopting it is a separate batch.
  /// Deviation: per-bubble Copy passes no fullTarget -- fork
  /// _ActionIcon already gives every action icon a 48dp target, so
  /// fullTarget is a kept no-op (see _ActionIcon); upstream's compact
  /// IconButton had no such flag.
  _ReplyBubbles _replyBubbles(
    NgColors c,
    NgAssistantItem item,
    bool sessionLinks, {
    bool hideText = false,
  }) {
    final parts = ngReplyParts(item);
    final keep = <String>{};
    final last = parts.lastIndexWhere((part) => part.isMessage);
    final children = <Widget>[];
    for (final (i, part) in parts.indexed) {
      final text = part.text;
      if (text == null) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SelectionArea(
              child: Column(
                children: [for (final t in part.tools) _ToolRow(tool: t)],
              ),
            ),
          ),
        );
        continue;
      }
      if (hideText) continue;
      children.add(
        Container(
          key: ValueKey('ng-reply-bubble-${part.index}'),
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(NgRadii.md),
            border: Border.all(color: c.stroke),
          ),
          child: SelectionArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: _content(c, item, sessionLinks, text: text, keep: keep),
            ),
          ),
        ),
      );
      // The last message's actions are the turn's own row, under it all.
      if (!item.open && i != last) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _ActionIcon(
                  key: ValueKey('ng-reply-bubble-copy-${part.index}'),
                  icon: Icons.copy_rounded,
                  tooltip: ngL.ng_copy,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: text));
                    ngToast(context, ngL.ng_copied);
                  },
                ),
              ],
            ),
          ),
        );
      }
    }
    _prose.removeWhere((key, _) => !keep.contains(key));
    return (
      children: children,
      lastMessage: last < 0 ? null : parts[last].text,
    );
  }
}

/// The turn's overflow in the separate-bubbles layout: Copy all copies the
/// whole turn, exactly as the single-bubble Copy does.
class _ReplyOverflow extends StatelessWidget {
  const _ReplyOverflow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return PopupMenuButton<String>(
      key: const ValueKey('ng-reply-overflow'),
      tooltip: ngL.ng_bubbles_more_actions,
      icon: Icon(Icons.more_horiz, size: 17, color: c.text3),
      onSelected: (value) {
        if (value != 'copy-all') return;
        Clipboard.setData(ClipboardData(text: text));
        ngToast(context, ngL.ng_copied);
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          key: const ValueKey('ng-reply-copy-all'),
          value: 'copy-all',
          child: Text(ngL.ng_bubbles_copy_all),
        ),
      ],
    );
  }
}
