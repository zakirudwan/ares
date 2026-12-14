import 'package:flutter/services.dart';

import '../../src/rust/api/composer_snippet.dart' as rust_snippet;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class SnippetPlanError extends StateError {
  SnippetPlanError(super.message);
}

T _snippetPlan<T>(T Function() call) {
  try {
    return call();
  } on SnippetPlanError {
    rethrow;
  } catch (err) {
    throw SnippetPlanError('plan failed: $err');
  }
}

/// Insert [snippet] at the caret, replacing a selection.
String insertSnippet(String current, TextSelection selection, String snippet) {
  final plan = _snippetPlan(
    () => rust_snippet.insertSnippetPlan(
      current: current,
      selectionValid: selection.isValid,
      start: selection.start,
      end: selection.end,
      snippet: snippet,
    ),
  );
  final reversed =
      selection.isValid &&
      selection.start >= 0 &&
      selection.end <= current.length &&
      selection.end < selection.start;
  // Decline sah: non-ASCII or reversed selection keeps Dart plain
  // (reversed keeps Dart RangeError).
  if (plan == null) {
    if (!reversed &&
        '$current$snippet'.codeUnits.every((unit) => unit <= 127)) {
      throw SnippetPlanError('insert declined plain input');
    }
    return _dartInsertSnippet(current, selection, snippet);
  }
  if (plan != _dartInsertSnippet(current, selection, snippet)) {
    throw SnippetPlanError('insert plan mismatch');
  }
  return plan;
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
