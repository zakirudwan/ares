// Dormant-leaf import scan shared by the leaf contract tests.
//
// The scan must see through comments: `/* x */ import 'leaf.dart';`
// does not start with `import`, and `import /* ; */ 'leaf.dart';`
// truncates a naive `[^;]*;` directive match at the semicolon inside
// the comment, before the URI. Both spellings import the leaf just
// as surely as a plain import, so comments are stripped (replaced
// with spaces, newlines kept) before directives are matched.
// Commented-out imports must NOT offend, and comment markers inside
// string literals must not start a comment that hides a real import
// after them, so the stripper tracks string state (single/double,
// raw, triple-quoted) and `${}` interpolation nesting. Dart block
// comments nest, so block depth is counted, not just the first `*/`.
import 'dart:io';

/// [source] with every `//` and `/* */` comment blanked to spaces.
/// String literals are copied verbatim; newlines are preserved so
/// line-anchored directive matching still works.
String stripDartComments(String source) {
  final out = StringBuffer();
  var i = 0;
  // Interpolation: inside a string, `${` re-enters code (where
  // comments and nested strings live) until its matching `}`.
  // Each frame is the brace depth at which code mode ends, plus the
  // string quote/raw/triple state to resume.
  final interpStack = <({int braceDepth, String quote, bool raw})>[];
  var braceDepth = 0;
  String? quote; // non-null while inside a string literal
  var raw = false;

  bool startsWith(String s, [int at = -1]) =>
      source.startsWith(s, at < 0 ? i : at);

  while (i < source.length) {
    final ch = source[i];
    if (quote != null) {
      // Inside a string literal: copy verbatim.
      if (!raw && ch == r'\') {
        out.write(
          source.substring(i, i + 2 > source.length ? source.length : i + 2),
        );
        i += 2;
        continue;
      }
      if (!raw && startsWith(r'${')) {
        interpStack.add((braceDepth: braceDepth, quote: quote, raw: raw));
        braceDepth++;
        quote = null;
        out.write(r'${');
        i += 2;
        continue;
      }
      if (startsWith(quote)) {
        out.write(quote);
        i += quote.length;
        quote = null;
        continue;
      }
      out.write(ch);
      i++;
      continue;
    }
    // Code mode.
    if (startsWith('//')) {
      while (i < source.length && source[i] != '\n') {
        out.write(' ');
        i++;
      }
      continue;
    }
    if (startsWith('/*')) {
      var depth = 0;
      while (i < source.length) {
        if (startsWith('/*')) {
          depth++;
          out.write('  ');
          i += 2;
        } else if (startsWith('*/')) {
          depth--;
          out.write('  ');
          i += 2;
          if (depth == 0) break;
        } else {
          out.write(source[i] == '\n' ? '\n' : ' ');
          i++;
        }
      }
      continue;
    }
    if (ch == '{') braceDepth++;
    if (ch == '}') {
      braceDepth--;
      if (interpStack.isNotEmpty && braceDepth == interpStack.last.braceDepth) {
        final frame = interpStack.removeLast();
        quote = frame.quote;
        raw = frame.raw;
      }
    }
    // String start, raw or plain, triple or single quote.
    final rawStart =
        ch == 'r' &&
        i + 1 < source.length &&
        (source[i + 1] == "'" || source[i + 1] == '"');
    if (rawStart || ch == "'" || ch == '"') {
      final q = rawStart ? source[i + 1] : ch;
      final triple = startsWith(q * 3, rawStart ? i + 1 : i);
      quote = triple ? q * 3 : q;
      raw = rawStart;
      out.write(rawStart ? 'r$quote' : quote);
      i += (rawStart ? 1 : 0) + quote.length;
      continue;
    }
    out.write(ch);
    i++;
  }
  return out.toString();
}

/// Offenders importing a dormant leaf from outside the adopted set:
/// `path -> uri` for every import/export/part directive in lib/
/// whose URI basename is in [leafBasenames], skipping files in
/// [adopted] and per-path allowances in [allowedByPath] (basenames
/// that one wired importer may import). Whole-directive scan, not
/// per line: a URI on the next line, a conditional import's second
/// URI, double-quoted URIs, and comment-obscured spellings (see
/// [stripDartComments]) all import just as surely.
List<String> dormantImportOffenders({
  required Set<String> adopted,
  required Set<String> leafBasenames,
  Map<String, Set<String>> allowedByPath = const {},
}) {
  final offenders = <String>[];
  for (final entity in Directory('lib').listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    if (adopted.contains(entity.path)) continue;
    final allowed = allowedByPath[entity.path] ?? const <String>{};
    final content = stripDartComments(entity.readAsStringSync());
    for (final directive in RegExp(
      r'^\s*(?:import|export|part)\s+[^;]*;',
      multiLine: true,
    ).allMatches(content)) {
      for (final uri in RegExp(
        r'''["']([^"']+)["']''',
      ).allMatches(directive.group(0)!)) {
        final target = uri.group(1)!.split('/').last;
        if (leafBasenames.contains(target) && !allowed.contains(target)) {
          offenders.add('${entity.path} -> ${uri.group(1)}');
        }
      }
    }
  }
  return offenders;
}
