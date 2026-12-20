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
// URIs are then normalised (adjacent literals concatenated,
// Dart escapes decoded, percent-decoded) and symlinks under
// lib/ are rejected, so no spelling or link smuggles a leaf in.
// Directive matching is token-aware, not line-anchored regex:
// a second directive on the same line after `;` (`import 'a';
// import 'leaf.dart';`) counts, while directive text inside a
// string literal (`const s = "; import 'leaf.dart';";`, or an
// import line inside a triple-quoted string) does not. A
// metadata-annotated directive (`@Meta('x;y') import
// 'leaf.dart';`, likewise export/part) counts too: the
// annotation sequence is parsed token-wise (qualified/generic
// names, balanced multi-argument lists) so directive text in
// its string arguments never counts, yet the real directive
// after it does. A byte-order mark is whitespace, so
// `\uFEFFimport 'leaf.dart';` and `import\uFEFF'leaf.dart';`
// count as surely as the plain spelling (a BOM inside a
// string literal stays string content).
import 'dart:convert';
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

/// One string literal starting at [start] in [source], or null.
/// Handles raw prefixes and triple quotes. [value] is the Dart
/// string value: escapes decoded for plain strings, verbatim
/// for raw strings.
({int end, String value})? _stringLiteralAt(String source, int start) {
  var i = start;
  var raw = false;
  if (i + 1 < source.length &&
      source[i] == 'r' &&
      (source[i + 1] == "'" || source[i + 1] == '"')) {
    raw = true;
    i++;
  }
  if (i >= source.length || (source[i] != "'" && source[i] != '"')) {
    return null;
  }
  final quote = source[i];
  final triple = source.startsWith(quote * 3, i);
  final delim = triple ? quote * 3 : quote;
  final bodyStart = i + delim.length;
  var j = bodyStart;
  while (j < source.length) {
    if (!raw && source[j] == r'\') {
      j += 2;
      continue;
    }
    if (!raw && source.startsWith(r'${', j)) {
      // Interpolation re-enters code: a quote inside it (a nested
      // string) must not end this literal early, or directive
      // text inside the nested string would leak into code mode.
      var depth = 1;
      j += 2;
      while (j < source.length && depth > 0) {
        final nested = _stringLiteralAt(source, j);
        if (nested != null) {
          j = nested.end;
          continue;
        }
        if (source[j] == '{') depth++;
        if (source[j] == '}') depth--;
        j++;
      }
      continue;
    }
    if (source.startsWith(delim, j)) {
      final body = source.substring(bodyStart, j);
      return (
        end: j + delim.length,
        value: raw ? body : _decodeDartEscapes(body),
      );
    }
    if (!triple && source[j] == '\n') return null;
    j++;
  }
  return null;
}

/// Dart escape decoding: `\xHH`, `\uHHHH`, `\u{...}`, the named
/// control escapes, and any other escaped char as itself
/// (`\'`, `\"`, `\\`, `\$`, `\s` -> `s`). A spelling like
/// `'\x73pace_fill.dart'` is the leaf URI, so the scan must
/// decode before matching basenames.
String _decodeDartEscapes(String body) {
  final out = StringBuffer();
  var i = 0;
  while (i < body.length) {
    final ch = body[i];
    if (ch != r'\' || i + 1 >= body.length) {
      out.write(ch);
      i++;
      continue;
    }
    final esc = body[i + 1];
    int? hexAt(int at, int count) {
      if (at + count > body.length) return null;
      return int.tryParse(body.substring(at, at + count), radix: 16);
    }

    if (esc == 'x') {
      final code = hexAt(i + 2, 2);
      if (code != null) {
        out.writeCharCode(code);
        i += 4;
        continue;
      }
    } else if (esc == 'u') {
      if (i + 2 < body.length && body[i + 2] == '{') {
        final close = body.indexOf('}', i + 3);
        if (close > i + 3) {
          final code = int.tryParse(body.substring(i + 3, close), radix: 16);
          if (code != null && code <= 0x10FFFF) {
            out.writeCharCode(code);
            i = close + 1;
            continue;
          }
        }
      } else {
        final code = hexAt(i + 2, 4);
        if (code != null) {
          out.writeCharCode(code);
          i += 6;
          continue;
        }
      }
    }
    out.write(switch (esc) {
      'n' => '\n',
      'r' => '\r',
      'f' => '\f',
      'b' => '\b',
      't' => '\t',
      'v' => '\v',
      _ => esc,
    });
    i += 2;
  }
  return out.toString();
}

/// Percent-decode a URI path once, as the resolver does:
/// `space%5ffill.dart` and `%73pace_fill%2edart` name the leaf.
/// Query/fragment delimiters are cut before decoding, so an
/// encoded `%3F` stays a filename character. Backslashes are
/// normalised to separators (conservative on every platform).
String _normalizeUri(String uri) {
  var path = uri;
  final cut = path.indexOf(RegExp(r'[?#]'));
  if (cut >= 0) path = path.substring(0, cut);
  final bytes = <int>[];
  final runes = path.runes.toList();
  for (var i = 0; i < runes.length; i++) {
    if (runes[i] == 0x25 && i + 2 < runes.length) {
      final hex = String.fromCharCodes(runes.sublist(i + 1, i + 3));
      final byte = int.tryParse(hex, radix: 16);
      if (byte != null) {
        bytes.add(byte);
        i += 2;
        continue;
      }
    }
    bytes.addAll(utf8.encode(String.fromCharCode(runes[i])));
  }
  return utf8.decode(bytes, allowMalformed: true).replaceAll(r'\', '/');
}

/// One lexical token of comment-stripped Dart [content]: an
/// identifier/keyword, a string literal (its decoded value), or
/// a single punctuation character. [lineStart] marks a token
/// preceded only by whitespace since the last newline. String
/// literals are single tokens, so directive text inside one
/// (`"; import 'leaf.dart';"` or an import line inside a
/// triple-quoted string) never reaches directive matching.
typedef _Token = ({String kind, String text, bool lineStart});

List<_Token> _tokenizeDart(String content) {
  final tokens = <_Token>[];
  var i = 0;
  var lineStart = true;
  bool isIdentStart(String ch) =>
      ch == '_' ||
      ch == r'$' ||
      (ch.codeUnitAt(0) >= 0x41 && ch.codeUnitAt(0) <= 0x5A) ||
      (ch.codeUnitAt(0) >= 0x61 && ch.codeUnitAt(0) <= 0x7A);
  bool isIdentPart(String ch) =>
      isIdentStart(ch) ||
      (ch.codeUnitAt(0) >= 0x30 && ch.codeUnitAt(0) <= 0x39);
  while (i < content.length) {
    final ch = content[i];
    if (ch == '\n') {
      lineStart = true;
      i++;
      continue;
    }
    // A byte-order mark is whitespace wherever it appears
    // between tokens (file start, after `;`, between a
    // directive keyword and its URI, around an annotation):
    // it must not break line-start eligibility or hide the
    // URI string. Inside a string literal it is content,
    // because the literal is consumed as one token first.
    if (' \t\r\f\v\uFEFF'.contains(ch)) {
      i++;
      continue;
    }
    final literal = _stringLiteralAt(content, i);
    if (literal != null) {
      tokens.add((kind: 'string', text: literal.value, lineStart: lineStart));
      i = literal.end;
    } else if (isIdentStart(ch)) {
      var j = i + 1;
      while (j < content.length && isIdentPart(content[j])) {
        j++;
      }
      tokens.add((
        kind: 'ident',
        text: content.substring(i, j),
        lineStart: lineStart,
      ));
      i = j;
    } else {
      tokens.add((kind: 'punct', text: ch, lineStart: lineStart));
      i++;
    }
    lineStart = false;
  }
  return tokens;
}

bool _isDirectiveKeyword(_Token token) =>
    token.kind == 'ident' &&
    (token.text == 'import' || token.text == 'export' || token.text == 'part');

/// Index just past the metadata annotation sequence starting
/// at the `@` token [start], or null if it is not a well-formed
/// sequence. Each annotation is `@` + a qualified/generic name
/// (`@meta`, `@prefix.Meta`, `@Meta.named`, `@Meta<int>()`,
/// `@prefix.Meta<List<int>>.named(...)`) plus an optional
/// argument list. Argument lists are skipped by balanced
/// delimiters, so multi-argument annotations whose strings,
/// collections or nested calls contain `;` or directive text
/// (`@Meta('; import x;', b: [1, {2: 3}])`) end exactly at
/// their closing paren -- string literals are single tokens,
/// so delimiters inside them never unbalance the skip. A
/// directive keyword is never swallowed as a qualified-name
/// segment (`@meta.import 'leaf.dart';` must not hide the
/// directive behind the dot), so the sequence ends before
/// such a dot and the caller still sees the keyword.
int? _metadataSequenceEnd(List<_Token> tokens, int start) {
  bool isPunct(int at, String text) =>
      at < tokens.length &&
      tokens[at].kind == 'punct' &&
      tokens[at].text == text;
  var i = start;
  while (isPunct(i, '@')) {
    i++;
    if (i >= tokens.length || tokens[i].kind != 'ident') return null;
    i++;
    // Qualified segments and type arguments, in any order the
    // grammar allows: `.name`, `<...>`, `.named`, `<...>`...
    while (true) {
      if (isPunct(i, '.') &&
          i + 1 < tokens.length &&
          tokens[i + 1].kind == 'ident' &&
          !_isDirectiveKeyword(tokens[i + 1])) {
        i += 2;
        continue;
      }
      if (isPunct(i, '<')) {
        var depth = 0;
        while (i < tokens.length) {
          if (isPunct(i, '<')) depth++;
          if (isPunct(i, '>')) {
            depth--;
            if (depth == 0) break;
          }
          i++;
        }
        if (depth != 0) return null;
        i++; // past the closing '>'
        continue;
      }
      break;
    }
    if (isPunct(i, '(')) {
      final stack = <String>[];
      while (i < tokens.length) {
        final t = tokens[i];
        if (t.kind == 'punct') {
          if (t.text == '(' || t.text == '[' || t.text == '{') {
            stack.add(t.text);
          } else if (t.text == ')' || t.text == ']' || t.text == '}') {
            if (stack.isEmpty) return null;
            final open = stack.removeLast();
            final matches =
                (open == '(' && t.text == ')') ||
                (open == '[' && t.text == ']') ||
                (open == '{' && t.text == '}');
            if (!matches) return null;
            if (stack.isEmpty) {
              i++;
              break;
            }
          }
        }
        i++;
      }
      if (stack.isNotEmpty) return null;
    }
  }
  return i == start ? null : i;
}

/// Normalised URIs of every import/export/part directive in
/// [source]: comments stripped, adjacent string literals
/// concatenated (`'space_' 'fill.dart'` is one URI, while a
/// conditional import's second URI -- separated by `if (...)`
/// code -- stays its own), Dart escapes decoded, then
/// percent-decoded. Token-aware whole-directive scan, not per
/// line: a URI on the next line, a conditional import's second
/// URI, double-quoted URIs, comment-obscured spellings (see
/// [stripDartComments]), and a second directive on the same
/// line after `;` (`import 'a.dart'; import 'leaf.dart';`,
/// likewise export/part, `library x; import ...`) all import
/// just as surely. A directive keyword counts only at line
/// start, right after a `;` token, or right after a metadata
/// annotation sequence that itself starts at line start or
/// after `;` (`@Meta('x;y') import 'leaf.dart';`, likewise
/// export/part, multi-annotation and multi-argument forms),
/// and only when a string literal follows it (`part of '...'`
/// included), so directive text inside string literals --
/// including annotation argument strings -- and identifiers
/// spelled like directives (`import('...')`,
/// `part = '...'`, an annotated member named `import`) never
/// offend. A byte-order mark is whitespace (see
/// [_tokenizeDart]), so it breaks none of these positions.
List<String> dormantDirectiveUris(String source) {
  final tokens = _tokenizeDart(stripDartComments(source));
  final uris = <String>[];
  // Directive keyword indices made eligible by a preceding
  // metadata annotation sequence.
  final annotated = <int>{};
  bool afterSemicolon(int at) =>
      at > 0 && tokens[at - 1].kind == 'punct' && tokens[at - 1].text == ';';
  for (var idx = 0; idx < tokens.length; idx++) {
    final token = tokens[idx];
    if (token.kind == 'punct' &&
        token.text == '@' &&
        (token.lineStart || afterSemicolon(idx))) {
      final end = _metadataSequenceEnd(tokens, idx);
      if (end != null) {
        // A stray dot before the keyword (the sequence stops
        // before `.import`) must not hide the directive.
        var at = end;
        if (at < tokens.length &&
            tokens[at].kind == 'punct' &&
            tokens[at].text == '.') {
          at++;
        }
        if (at < tokens.length && _isDirectiveKeyword(tokens[at])) {
          annotated.add(at);
        }
      }
      continue;
    }
    if (!_isDirectiveKeyword(token)) continue;
    if (!token.lineStart && !afterSemicolon(idx) && !annotated.contains(idx)) {
      continue;
    }
    var j = idx + 1;
    if (token.text == 'part' &&
        j < tokens.length &&
        tokens[j].kind == 'ident' &&
        tokens[j].text == 'of') {
      j++;
    }
    if (j >= tokens.length || tokens[j].kind != 'string') continue;
    // Collect URI strings up to the terminating `;`. Strings
    // inside parentheses are conditional-import configuration
    // values (`if (x == 'true') 'leaf.dart'`), not URIs; the
    // conditional URI itself follows the closing paren.
    var depth = 0;
    var k = j;
    while (k < tokens.length) {
      final t = tokens[k];
      if (t.kind == 'punct') {
        if (depth == 0 && (t.text == ';' || t.text == '{' || t.text == '}')) {
          break;
        }
        if (t.text == '(' || t.text == '[') depth++;
        if ((t.text == ')' || t.text == ']') && depth > 0) depth--;
        k++;
        continue;
      }
      if (t.kind == 'string' && depth == 0) {
        // Adjacent string literals concatenate into one URI.
        var value = t.text;
        k++;
        while (k < tokens.length && tokens[k].kind == 'string') {
          value += tokens[k].text;
          k++;
        }
        uris.add(_normalizeUri(value));
        continue;
      }
      k++;
    }
    idx = k;
  }
  return uris;
}

/// Offenders importing a dormant leaf from outside the adopted set:
/// `path -> uri` for every import/export/part directive in lib/
/// whose normalised URI basename is in [leafBasenames], skipping
/// files in [adopted] and per-path allowances in [allowedByPath]
/// (basenames that one wired importer may import).
///
/// Symlinks are rejected outright: [libPath] itself, and every
/// link inside it (file, directory or dangling), offends as
/// `path -> symlink` and is never followed -- a linked-in file
/// or directory would otherwise smuggle an unscanned importer
/// (or an alias of a leaf) past the scan. Every scanned file's
/// canonical path must also resolve inside the canonical lib
/// directory.
List<String> dormantImportOffenders({
  required Set<String> adopted,
  required Set<String> leafBasenames,
  Map<String, Set<String>> allowedByPath = const {},
  String libPath = 'lib',
}) {
  if (FileSystemEntity.typeSync(libPath, followLinks: false) ==
      FileSystemEntityType.link) {
    return ['$libPath -> symlink'];
  }
  final canonicalLib = Directory(libPath).resolveSymbolicLinksSync();
  final offenders = <String>[];
  for (final entity in Directory(
    libPath,
  ).listSync(recursive: true, followLinks: false)) {
    if (entity is Link) {
      offenders.add('${entity.path} -> symlink');
      continue;
    }
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final canonical = entity.resolveSymbolicLinksSync();
    if (!canonical.startsWith('$canonicalLib/')) {
      offenders.add('${entity.path} -> $canonical');
      continue;
    }
    if (adopted.contains(entity.path)) continue;
    final allowed = allowedByPath[entity.path] ?? const <String>{};
    for (final uri in dormantDirectiveUris(entity.readAsStringSync())) {
      final target = uri.split('/').last;
      if (leafBasenames.contains(target) && !allowed.contains(target)) {
        offenders.add('${entity.path} -> $uri');
      }
    }
  }
  return offenders;
}
