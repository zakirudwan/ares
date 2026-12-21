// Dormant leaf ported from Ares v5.5.2 (lib/nextgen/ui/markdown_prose.dart), no callers wired.
// WIRING GATE (a11y, pre-wiring) -- do not wire until ALL hold,
// each proven by a semantics test written at wiring time:
// (a) Mentions: interactive only when BOTH isAgentMention and
//     onAgentMention are supplied. isAgentMention alone must
//     render plain text (today the builder is installed with a
//     no-op onTap: an accented GestureDetector that does nothing);
//     onAgentMention alone is a caller error, not silently dead.
//     An interactive mention is a button, not plain text:
//     Semantics(button: true, label: '@handle, agent', hint:
//     opens agent card), a tap action, keyboard/switch focus and
//     activation, and a non-colour affordance (underline or chip),
//     not primary+w500 alone. A non-interactive mention is plain
//     text: no button/link semantics, no recognizer, no accent
//     that implies tappability. Mentions are a
//     GestureDetector+Text in AgentMentionBuilder, not a
//     recognizer span -- the fix lives in the mention builder.
// (b) Links: label algorithm, in order -- visible link text
//     (trimmed; if empty, the title; if both empty, the host for
//     http/https or the address/number for mailto/tel), then the
//     title in parentheses when present and different from the
//     text, then the destination kind ('link, example.com, opens
//     in browser' / 'email link' / 'phone link'). Link text and
//     title are never discarded. Semantics(link: true) with that
//     label, underline (not accent colour alone), keyboard/switch
//     focus and activation. Non-openable hrefs render as plain
//     text -- no link style, recognizer, or link semantics. The
//     non-openable set is exactly what openMarkdownWebLink
//     refuses today: null/unparseable href; any scheme other than
//     http/https/mailto/tel; http/https with an empty host or
//     with userinfo; mailto/tel with an authority part or an
//     empty address/number; relative hrefs. If an onTapLink
//     caller contractually handles every href, that contract must
//     be stated at the call site and the label algorithm still
//     applies; otherwise non-openable stays plain text.
// (c) Headings: flutter_markdown 0.7.7+1 (pubspec.lock) emits NO
//     header semantics -- there is no Semantics(header: true) /
//     isHeader anywhere in its builder; h1..h6 are styled text
//     only, so screen-reader heading navigation sees nothing.
//     Wiring must add header semantics per level (custom builder
//     or Semantics wrapper), explicit distinguishable h1..h6
//     styles (today only h1/h2/h3 are styled here; h4/h5/h6 fall
//     back to bodyLarge 15sp, identical to each other), and demote
//     message headings below the screen title so a bubble cannot
//     mint page-level h1s or skip levels in the semantics tree.
// (d) Localisation: every label/hint string this gate requires
//     -- mention label and hint, the link label algorithm's
//     destination-kind wording ('link, {host}, opens in
//     browser' / 'email link' / 'phone link'), heading level
//     announcements -- must be an l10n key in the ARB files
//     (lib/l10n/app_*.arb; ng_ keys for NextGen), present under
//     the same key in every locale file -- all 15, including
//     the pt_BR/zh_Hans/zh_Hant variants -- with identical
//     placeholder names (types from the app_en.arb template
//     @meta), identical ICU select options, and plural
//     categories as each locale requires (other always
//     present). A composed label (handle, link
//     text, title, host/address) is ONE ARB message with
//     placeholders, never string concatenation of fragments and
//     never hardcoded English in the widget or semantics tree;
//     the English examples above are illustrative, not literals
//     to ship. User/server content itself (link text, title,
//     handle) passes through untranslated as a placeholder
//     value, never spliced into a translated fragment.
// Until then markdown_prose_test.dart pins rendering/tap
// behaviour only and proves nothing about semantics, focus, or
// link purpose.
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
