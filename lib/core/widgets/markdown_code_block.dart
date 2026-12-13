import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:highlight/highlight.dart' as syntax;

import '../theme/hermes_theme.dart';
import '../presentation/transcript_reading.dart';
import 'transcript_body.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/markdown_code_block.dart' as rust_mcb;

final class _McbPlanError extends StateError {
  _McbPlanError(super.message);
}

/// Rust-only plan code validated to min..max; native failure throws
/// fail-loud, no Dart fallback.
int _mcbPlan(int Function() c, int max, {int min = 0}) {
  final int code;
  try {
    code = c();
  } on _McbPlanError {
    rethrow;
  } catch (e) {
    throw _McbPlanError('markdown_code_block.dart plan failed: $e');
  }
  if (code < min || code > max) {
    throw _McbPlanError(
      'markdown_code_block.dart plan decline: $code (min $min max $max)',
    );
  }
  return code;
}

/// Splits raw markdown into text segments and fenced code blocks.
///
/// Returns a list of [String] (regular markdown, rendered by MarkdownBody)
/// and [MarkdownCodeBlock] (rendered with copy/wrap controls). The fenced
/// blocks are removed from the surrounding markdown so they render once,
/// with full fidelity, instead of relying on flutter_markdown's `pre`
/// builder (which leaves its internal inline state unbalanced).
///
/// With [openTail], a fence opened at the start of a line after the last
/// closed one and never closed (a reply still streaming, or one cut off at
/// its token limit) is a code block too, as NextGen draws it, so its copy
/// control and artefact card use the reply's own final text.
List<Object> splitMarkdownCodeBlocks(
  String content, {
  bool selectable = true,
  bool openTail = false,
}) {
  final result = <Object>[];
  final regex = RegExp(
    r'```([\w+-]*)[ \t]*\r?\n([\s\S]*?)```',
    multiLine: true,
  );
  var cursor = 0;

  for (final match in regex.allMatches(content)) {
    if (_mcbPlan(
          () =>
              rust_mcb.mcbSegmentBeforeCode(start: match.start, cursor: cursor),
          1,
        ) ==
        1) {
      result.add(content.substring(cursor, match.start));
    }
    result.add(
      MarkdownCodeBlock(
        code: match.group(2)!,
        language:
            _mcbPlan(
                  () => rust_mcb.mcbLanguagePresentCode(
                    hasLanguage: match.group(1) != null,
                    isEmpty: match.group(1)?.isEmpty ?? true,
                  ),
                  1,
                ) ==
                1
            ? match.group(1)
            : null,
        selectable: selectable,
      ),
    );
    cursor = match.end;
  }

  final open = cursor < content.length && openTail
      ? _openFence(content, cursor)
      : null;
  final tail = _mcbPlan(
    () => rust_mcb.mcbTailCode(
      cursor: cursor,
      contentLength: content.length,
      openTail: openTail,
      hasOpen: open != null,
    ),
    2,
  );
  if (tail == 1) {
    result.add(content.substring(cursor));
  } else if (tail == 2) {
    if (_mcbPlan(
          () =>
              rust_mcb.mcbSegmentBeforeCode(start: open!.start, cursor: cursor),
          1,
        ) ==
        1) {
      result.add(content.substring(cursor, open!.start));
    }
    result.add(
      MarkdownCodeBlock(
        code: open!.code,
        language:
            _mcbPlan(
                  () => rust_mcb.mcbLanguagePresentCode(
                    hasLanguage: open.language != null,
                    isEmpty: open.language?.isEmpty ?? true,
                  ),
                  1,
                ) ==
                1
            ? open.language
            : null,
        selectable: selectable,
      ),
    );
  }
  return result;
}

bool _fenceLanguageChar(int c) =>
    _mcbPlan(() => rust_mcb.mcbFenceLanguageCharCode(codeUnit: c), 1) == 1;

/// The last ``` in [content] after [from] when it opens a fence at a line
/// start (up to three spaces) with a `[\w+-]*` language and no closer.
({int start, String? language, String code})? _openFence(
  String content,
  int from,
) {
  final at = content.lastIndexOf('```');
  var lineStart = at;
  while (lineStart > from && content.codeUnitAt(lineStart - 1) == 0x20) {
    lineStart--;
  }
  if (_mcbPlan(
        () => rust_mcb.mcbOpenFenceHeadCode(
          at: at,
          from: from,
          indentCount: at - lineStart,
          lineStart: lineStart,
          prevIsNewline:
              lineStart > 0 && content.codeUnitAt(lineStart - 1) == 0x0a,
        ),
        1,
      ) !=
      1) {
    return null;
  }
  var i = at + 3;
  final languageStart = i;
  while (i < content.length && _fenceLanguageChar(content.codeUnitAt(i))) {
    i++;
  }
  final language = content.substring(languageStart, i);
  while (i < content.length &&
      (content.codeUnitAt(i) == 0x20 || content.codeUnitAt(i) == 0x09)) {
    i++;
  }
  if (i < content.length && content.codeUnitAt(i) == 0x0d) i++;
  if (_mcbPlan(
        () => rust_mcb.mcbOpenFenceNewlineCode(
          atEnd: i >= content.length,
          nextIsNewline: i < content.length && content.codeUnitAt(i) == 0x0a,
        ),
        1,
      ) !=
      1) {
    return null;
  }
  return (
    start: lineStart,
    language: language.isEmpty ? null : language,
    code: content.substring(i + 1),
  );
}

/// Renders a fenced code block with a language label, copy, and wrap controls.
///
/// [selectable] defaults to true so the block owns its selection in a message
/// bubble. Set it to false inside a [SelectionArea] (the select-text dialog):
/// the code then renders as plain [Text.rich] and joins the surrounding prose
/// in one continuous selection, so a drag can span the whole message.
///
/// [showCopyLabel] renders the copy control as a labelled button instead of
/// a bare icon: NextGen uses it so copying one block is an obvious single tap
/// on a phone (#288). Classic keeps the compact icon-only header.
class MarkdownCodeBlock extends StatefulWidget {
  final String code;
  final String? language;
  final bool selectable;
  final bool showCopyLabel;

  const MarkdownCodeBlock({
    super.key,
    required this.code,
    this.language,
    this.selectable = true,
    this.showCopyLabel = false,
  });

  @override
  State<MarkdownCodeBlock> createState() => _MarkdownCodeBlockState();
}

class _MarkdownCodeBlockState extends State<MarkdownCodeBlock> {
  bool _wrap = false;

  // Cache the parser tree, never its TextStyles: a live palette change must
  // recolour an already-mounted block without reparsing its source.
  late List<syntax.Node>? _nodes = _parseCode();

  List<syntax.Node>? _parseCode() {
    final language = widget.language;
    if (_mcbPlan(
          () => rust_mcb.mcbParseCodeCode(
            hasLanguage: language != null,
            codeLength: widget.code.length,
          ),
          1,
        ) !=
        1) {
      return null;
    }
    try {
      return syntax.highlight.parse(widget.code, language: language).nodes;
    } catch (_) {
      // Unknown fence languages and malformed snippets remain selectable.
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant MarkdownCodeBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_mcbPlan(
          () => rust_mcb.mcbReparseCode(
            codeChanged: oldWidget.code != widget.code,
            languageChanged: oldWidget.language != widget.language,
          ),
          1,
        ) ==
        1) {
      _nodes = _parseCode();
    }
  }

  Color _readable(Color candidate, Color background) {
    if (contrastRatio(candidate, background) >= 4.5) return candidate;
    final foreground = foregroundFor(background);
    for (var step = 1; step <= 20; step++) {
      final adjusted = Color.lerp(candidate, foreground, step / 20)!;
      if (contrastRatio(adjusted, background) >= 4.5) return adjusted;
    }
    return foreground;
  }

  TextSpan _span(syntax.Node node, HermesTokens tokens, ColorScheme scheme) {
    final color = switch (node.className) {
      'comment' || 'quote' => tokens.muted,
      'keyword' || 'selector-tag' || 'built_in' => tokens.accent,
      'string' || 'regexp' => scheme.tertiary,
      'number' || 'literal' || 'symbol' || 'bullet' => scheme.secondary,
      'title' || 'section' || 'name' || 'attribute' || 'attr' => scheme.primary,
      'addition' => tokens.success,
      'deletion' => tokens.danger,
      _ => null,
    };
    return TextSpan(
      text: node.value,
      style: color == null
          ? null
          : TextStyle(color: _readable(color, tokens.raised)),
      children: node.children
          ?.map((child) => _span(child, tokens, scheme))
          .toList(),
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.code_copied),
          duration: Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final span = TextSpan(
      text:
          _mcbPlan(
                () => rust_mcb.mcbSpanTextCode(hasNodes: _nodes != null),
                1,
              ) ==
              1
          ? null
          : widget.code,
      children: _nodes?.map((node) => _span(node, tokens, scheme)).toList(),
    );
    final style = terminalTypeface(
      context,
      tokens.typography.mono.copyWith(
        fontSize: 13,
        height: 1.45,
        color: _readable(tokens.onSurface, tokens.raised),
      ),
    );
    // Inside a SelectionArea the code must be plain Text so it joins the
    // surrounding prose in one selection; a SelectableText would be its own
    // island and a drag could not cross into it.
    final code = transcriptBody(
      _mcbPlan(
                () => rust_mcb.mcbSelectableCode(selectable: widget.selectable),
                1,
              ) ==
              1
          ? SelectableText.rich(span, style: style)
          : Text.rich(span, style: style),
    );
    final body = _mcbPlan(() => rust_mcb.mcbBodyCode(wrap: _wrap), 1) == 1
        ? code
        : SingleChildScrollView(scrollDirection: Axis.horizontal, child: code);

    return Container(
      key: const Key('markdown-code-block'),
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: tokens.raised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            color: tokens.surface,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _mcbPlan(
                              () => rust_mcb.mcbLanguageLabelCode(
                                hasLanguage: widget.language != null,
                              ),
                              1,
                            ) ==
                            1
                        ? widget.language!
                        : 'code',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.accent,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_mcbPlan(
                      () => rust_mcb.mcbWrapToggleCode(wrap: _wrap),
                      1,
                    ) ==
                    1)
                  Tooltip(
                    message: context.l10n.scroll_horizontally,
                    child: IconButton(
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      onPressed: () => setState(() => _wrap = false),
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                    ),
                  ),
                Tooltip(
                  message: context.l10n.wrap_lines,
                  child: IconButton(
                    icon: const Icon(Icons.wrap_text, size: 18),
                    onPressed: () => setState(() => _wrap = true),
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 40,
                    ),
                  ),
                ),
                // The labelled variant gets Flexible so a long localized
                // label ellipsizes instead of overflowing the header on
                // narrow screens / large text. Classic's icon-only control
                // stays a plain Row child, keeping its exact layout and
                // gesture behaviour.
                if (_mcbPlan(
                      () => rust_mcb.mcbCopyControlCode(
                        showCopyLabel: widget.showCopyLabel,
                      ),
                      1,
                    ) ==
                    1)
                  Flexible(
                    fit: FlexFit.loose,
                    child: Tooltip(
                      message: context.l10n.copy_code,
                      child: TextButton.icon(
                        key: const Key('markdown-code-block-copy'),
                        onPressed: _copy,
                        icon: const Icon(Icons.copy_outlined, size: 18),
                        label: Text(
                          context.l10n.copy_code,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(64, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ),
                  )
                else
                  Tooltip(
                    message: context.l10n.copy_code,
                    child: IconButton(
                      icon: const Icon(Icons.copy_outlined, size: 18),
                      onPressed: _copy,
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: body,
          ),
        ],
      ),
    );
  }
}
