// The dormant-leaf scan must see through comments without being
// fooled by them: comment-obscured imports offend, commented-out
// imports do not, and comment markers inside strings hide nothing.
import 'package:flutter_test/flutter_test.dart';

import 'support/dormant_import_scan.dart';

void main() {
  group('stripDartComments', () {
    test('block comment before import is blanked', () {
      final stripped = stripDartComments("/* x */ import 'leaf.dart';\n");
      expect(stripped.trim(), "import 'leaf.dart';");
    });

    test('semicolon inside block comment cannot truncate directive', () {
      final stripped = stripDartComments("import /* ; */ 'leaf.dart';\n");
      // The whole directive survives to its real semicolon.
      final directive = RegExp(
        r'^\s*(?:import|export|part)\s+[^;]*;',
        multiLine: true,
      ).firstMatch(stripped);
      expect(directive?.group(0), contains("'leaf.dart'"));
    });

    test('nested block comments need both closers', () {
      final stripped = stripDartComments(
        "/* outer /* inner */ import 'leaf.dart'; */\n"
        "import 'real.dart';\n",
      );
      expect(stripped, isNot(contains('leaf.dart')));
      expect(stripped, contains("import 'real.dart';"));
    });

    test('commented-out imports do not survive stripping', () {
      expect(
        stripDartComments("// import 'leaf.dart';\n"),
        isNot(contains('leaf.dart')),
      );
      expect(
        stripDartComments("/* import 'leaf.dart'; */\n"),
        isNot(contains('leaf.dart')),
      );
    });

    test('line comment semicolon cannot truncate next-line URI', () {
      final stripped = stripDartComments("import // ;\n    'leaf.dart';\n");
      final directive = RegExp(
        r'^\s*(?:import|export|part)\s+[^;]*;',
        multiLine: true,
      ).firstMatch(stripped);
      expect(directive?.group(0), contains("'leaf.dart'"));
    });

    test('comment markers inside strings start no comment', () {
      const source =
          "const s = '/* not a comment */';\n"
          "import 'leaf.dart';\n";
      expect(stripDartComments(source), source);
      const url =
          'const u = "https://example.invalid//x";\n'
          "import 'leaf.dart';\n";
      expect(stripDartComments(url), url);
    });

    test('raw and triple-quoted strings are verbatim', () {
      const source =
          r"const s = r'/* raw */';"
          '\n'
          "const t = '''// triple\n/* still string */''';\n"
          "import 'leaf.dart';\n";
      expect(stripDartComments(source), source);
    });

    test('interpolation re-enters code for comments and strings', () {
      const source =
          r"const s = '${'/* inner string */'}';"
          '\nimport \'leaf.dart\';\n';
      final stripped = stripDartComments(source);
      expect(stripped, contains('/* inner string */'));
      expect(stripped, contains("import 'leaf.dart';"));
    });

    test('newlines inside block comments are preserved', () {
      final stripped = stripDartComments('/* a\nb\nc */x');
      expect(stripped.split('\n'), hasLength(3));
      expect(stripped.trim(), 'x');
    });
  });
}
