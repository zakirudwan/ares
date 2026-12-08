import 'package:flutter/services.dart';

import '../../src/rust/api/composer_snippet.dart' as rust_snippet;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustSnippetInitStarted = false;

void _noteRustSnippetFailure() {
  if (!_rustSnippetInitStarted) {
    _rustSnippetInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Insert [snippet] at the caret, replacing a selection.
String insertSnippet(String current, TextSelection selection, String snippet) {
  try {
    final plan = rust_snippet.insertSnippetPlan(
      current: current,
      selectionValid: selection.isValid,
      start: selection.start,
      end: selection.end,
      snippet: snippet,
    );
    if (plan != null) return plan;
  } catch (_) {
    _noteRustSnippetFailure();
  }
  return _dartInsertSnippet(current, selection, snippet);
}

String _dartInsertSnippet(
  String current,
  TextSelection selection,
  String snippet,
) {
  if (!selection.isValid ||
      selection.start < 0 ||
      selection.end > current.length) {
    if (current.trim().isEmpty) return snippet;
    return '${current.trimRight()}\n\n$snippet';
  }
  return current.replaceRange(selection.start, selection.end, snippet);
}
