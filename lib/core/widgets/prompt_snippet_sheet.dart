import 'package:flutter/material.dart';

import '../../src/rust/api/prompt_snippet_sheet.dart' as rust_pss;
import '../l10n/l10n.dart';
import '../composer/prompt_snippets.dart';

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
final class _PssPlanError extends StateError {
  _PssPlanError(super.message);
}

int _pssCode(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _PssPlanError('_pssCode plan failed: $e');
  }
  if (code < 0) throw _PssPlanError('_pssCode plan decline: $code');
  return code;
}

class PromptSnippet {
  const PromptSnippet(this.label, this.description, this.text);

  final String label;
  final String description;
  final String text;
}

List<PromptSnippet> promptSnippets(AppLocalizations l10n) => [
  PromptSnippet(
    l10n.composer_snippet_review,
    l10n.composer_snippet_review_body,
    l10n.composer_snippet_review_text,
  ),
  PromptSnippet(
    l10n.composer_snippet_plan,
    l10n.composer_snippet_plan_body,
    l10n.composer_snippet_plan_text,
  ),
  PromptSnippet(
    l10n.composer_snippet_explain,
    l10n.composer_snippet_explain_body,
    l10n.composer_snippet_explain_text,
  ),
];

Future<void> showPromptSnippets({
  required BuildContext context,
  required TextEditingController editor,
}) {
  final l10n = context.sharedL10n;
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheet) {
      final strings = sheet.sharedL10n;
      return SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(strings.composer_snippets),
              subtitle: Text(strings.composer_snippets_description),
            ),
            for (final snippet in promptSnippets(l10n))
              ListTile(
                key: ValueKey('snippet-${snippet.label}'),
                title: Text(snippet.label),
                subtitle: Text(snippet.description),
                onTap: () {
                  final selection = editor.selection;
                  final next = insertSnippet(
                    editor.text,
                    selection,
                    snippet.text,
                  );
                  // Only the valid flag and UTF-16 counts cross to
                  // Rust; the valid-but-out-of-range asymmetry
                  // (start + snippet length, clamped) is pinned.
                  final offset = _pssCode(
                    () => rust_pss
                        .pssCaretOffset(
                          selectionValid: selection.isValid,
                          selectionStart: selection.start,
                          snippetLen: snippet.text.length,
                          nextLen: next.length,
                        )
                        .toInt(),
                  );
                  editor.value = TextEditingValue(
                    text: next,
                    selection: TextSelection.collapsed(offset: offset),
                  );
                  Navigator.pop(sheet);
                },
              ),
          ],
        ),
      );
    },
  );
}
