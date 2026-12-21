// Dormant leaf ported from Ares v5.5.2 (lib/nextgen/ui/markdown_prose.dart), no callers wired.
// WIRING GATE (a11y, pre-wiring) -- do not wire until ALL hold, each
// proven by a semantics test written at wiring time:
// (a) Mentions: interactive only when BOTH isAgentMention and
//     onAgentMention are supplied; isAgentMention alone renders plain
//     text (never an accented tap target wired to a no-op), and
//     onAgentMention alone is a caller error, not silently dead.
//     Interactive mentions carry Semantics(button/link, label
//     '@handle, agent', hint opens agent card), a tap action, and
//     keyboard/switch focus; interactivity is shown without colour
//     alone (underline or chip), not primary+w500 only. Mentions are a
//     GestureDetector+Text, not a recognizer span -- the fix lives in
//     the mention builder, not link handling.
// (b) Links: Semantics(link) with purpose in the label (visible text
//     + title if present, else host/scheme action, e.g. 'docs, link,
//     example.com, opens in browser'; mailto/tel named as such),
//     underline (not accent colour alone), keyboard/switch focus and
//     activation. Non-openable hrefs (non-http/mailto/tel, userinfo,
//     relative) render as plain text -- no link style, recognizer, or
//     link semantics -- unless the onTapLink caller contractually
//     handles every href. Link text/title must not be discarded.
// (c) Headings: every heading level exposes header semantics, styles
//     are explicit and distinguishable h1..h6 (today only h1/h2/h3 are
//     styled here; h4/h5/h6 fall back to bodyLarge 15sp, identical to
//     each other), and message headings are demoted
//     below the screen title so a bubble cannot mint page-level h1s
//     or skip levels in the semantics tree.
// Until then markdown_prose_test.dart pins rendering/tap behaviour
// only and proves nothing about semantics, focus, or link purpose.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

import '../../core/render/latex_math.dart';
import '../../core/presentation/transcript_reading.dart';
import '../../core/widgets/agent_mention_syntax.dart';
import '../../core/widgets/markdown_link_handler.dart';
import '../theme/nextgen_theme.dart';

/// The same safe Markdown prose in regular and group chats. No files client,
/// arbitrary host reads, raw HTML, session intents or executable embed reader.
class NgMarkdownProse extends StatelessWidget {
  const NgMarkdownProse({
    super.key,
    required this.text,
    this.inlineSyntaxes = const [],
    this.onTapLink,
    this.isAgentMention,
    this.onAgentMention,
  });
  final String text;
  final List<md.InlineSyntax> inlineSyntaxes;
  final void Function(String? href)? onTapLink;

  /// Known roster handles. Only those `@` tags are accented and tappable.
  final bool Function(String handle)? isAgentMention;

  /// Opens the agent card for a tag [isAgentMention] accepted.
  final void Function(String handle)? onAgentMention;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    // Settings > Typeset maths: re-parse when it flips either way.
    valueListenable: latexMathTypesetting,
    builder: (context, typeset, _) => _body(context, typeset),
  );

  Widget _body(BuildContext context, bool typeset) {
    final c = NgColors.of(context);
    final theme = Theme.of(context);
    final mentions = isAgentMention;
    return MarkdownBody(
      // MarkdownBody re-parses only when its data changes: a new key makes
      // the switch take effect at once.
      key: ValueKey(typeset),
      data: text,
      blockSyntaxes: latexMarkdownBlockSyntaxes(),
      inlineSyntaxes: [
        ...inlineSyntaxes,
        if (mentions != null) AgentMentionSyntax(mentions),
        ...latexMarkdownInlineSyntaxes(),
      ],
      builders: {
        ...latexMarkdownBuilders(),
        if (mentions != null)
          'agentmention': AgentMentionBuilder(onAgentMention ?? (_) {}),
      },
      selectable: false,
      sizedImageBuilder: (image) => externalEmbed(
        context,
        uri: '${image.uri}',
        alt: image.alt ?? image.title,
        blocked: Text(
          image.alt ?? image.title ?? '',
          style: NgType.body.copyWith(color: c.text3),
        ),
        linkColor: c.accentText,
      ),
      onTapLink: (_, href, _) {
        if (onTapLink case final open?) {
          open(href);
        } else {
          unawaited(openMarkdownWebLink(context, href));
        }
      },
      styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
        p: chatTypeface(context, NgType.body.copyWith(color: c.text)),
        listBullet: NgType.body.copyWith(color: c.text),
        h1: NgType.title.copyWith(color: c.text),
        h2: NgType.heading.copyWith(color: c.text, fontSize: 18),
        h3: NgType.heading.copyWith(color: c.text),
        code: terminalTypeface(
          context,
          NgType.code.copyWith(color: c.text, backgroundColor: c.well),
        ),
        codeblockDecoration: BoxDecoration(
          color: c.well,
          borderRadius: BorderRadius.circular(NgRadii.md),
          border: Border.all(color: c.stroke),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: c.strokeStrong, width: 3)),
        ),
        a: NgType.body.copyWith(color: c.accentText),
        tableBorder: TableBorder.all(color: c.stroke),
      ),
    );
  }
}
