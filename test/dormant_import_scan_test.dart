import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/dormant_import_scan.dart';

// The dormant-leaf scan must see through comments without being
// fooled by them: comment-obscured imports offend, commented-out
// imports do not, and comment markers inside strings hide nothing.
// URI spellings are normalised too -- adjacent string literals,
// Dart escapes and percent-encoding name the same leaf -- and
// symlinks under lib/ are rejected instead of followed. A
// second directive on the same line after `;` counts just as
// surely, while directive text inside a string literal does not.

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
  group('URI normalisation', () {
    test('adjacent string literals concatenate into one URI', () {
      expect(dormantDirectiveUris("import 'space_' 'fill.dart';\n"), [
        'space_fill.dart',
      ]);
      expect(dormantDirectiveUris('import "dir/space_fill" \'.dart\';\n'), [
        'dir/space_fill.dart',
      ]);
      expect(dormantDirectiveUris("import r'space_' 'fill.dart';\n"), [
        'space_fill.dart',
      ]);
    });

    test('conditional import second URI stays separate', () {
      expect(
        dormantDirectiveUris(
          "import 'a.dart' if (dart.library.io) 'space_fill.dart';\n",
        ),
        ['a.dart', 'space_fill.dart'],
      );
    });

    test('Dart escapes decode before matching', () {
      expect(
        dormantDirectiveUris(
          r"import '\x73pace_fill.dart';"
          '\n',
        ),
        ['space_fill.dart'],
      );
      expect(
        dormantDirectiveUris(
          r"import 'space\u005ffill.dart';"
          '\n',
        ),
        ['space_fill.dart'],
      );
      expect(
        dormantDirectiveUris(
          r"import 'space_fill\u{2e}dart';"
          '\n',
        ),
        ['space_fill.dart'],
      );
      // Raw strings do not decode escapes: that names no leaf.
      expect(
        dormantDirectiveUris(
          r"import r'\x73pace_fill.dart';"
          '\n',
        ),
        ['/x73pace_fill.dart'], // backslash normalised, no leaf
      );
    });

    test('percent-encoding decodes once before matching', () {
      expect(dormantDirectiveUris("import 'space%5ffill.dart';\n"), [
        'space_fill.dart',
      ]);
      expect(dormantDirectiveUris("import '%73pace_fill%2edart';\n"), [
        'space_fill.dart',
      ]);
      expect(dormantDirectiveUris("import '..%2fspace_fill.dart';\n"), [
        '../space_fill.dart',
      ]);
      // Double-encoded names a literal %5f file, not the leaf.
      expect(dormantDirectiveUris("import 'space%255ffill.dart';\n"), [
        'space%5ffill.dart',
      ]);
    });
  });

  group('same-line second directive', () {
    test('second import/export/part after semicolon counts', () {
      expect(
        dormantDirectiveUris("import 'a.dart'; import 'space_fill.dart';\n"),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris("import 'a.dart'; export 'space_fill.dart';\n"),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris("import 'a.dart'; part 'space_fill.dart';\n"),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris("import 'a.dart'; part of 'space_fill.dart';\n"),
        ['a.dart', 'space_fill.dart'],
      );
      // After a library directive, with no space, and chained.
      expect(dormantDirectiveUris("library x; import 'space_fill.dart';\n"), [
        'space_fill.dart',
      ]);
      expect(
        dormantDirectiveUris("import 'a.dart';import 'space_fill.dart';\n"),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris(
          "import 'a.dart'; export 'b.dart'; import 'space_fill.dart';\n",
        ),
        ['a.dart', 'b.dart', 'space_fill.dart'],
      );
    });

    test('normalisation applies to the second directive too', () {
      expect(
        dormantDirectiveUris("import 'a.dart'; import 'space_' 'fill.dart';\n"),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris(
          r"import 'a.dart'; import '\x73pace_fill.dart';"
          '\n',
        ),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris("import 'a.dart'; export 'space%5ffill.dart';\n"),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris(
          "import 'a.dart'; /* x ; */ import 'space_fill.dart';\n",
        ),
        ['a.dart', 'space_fill.dart'],
      );
      expect(
        dormantDirectiveUris(
          "import 'a.dart'; import 'b.dart' "
          "if (dart.library.io) 'space_fill.dart';\n",
        ),
        ['a.dart', 'b.dart', 'space_fill.dart'],
      );
    });

    test('directive text inside strings does not count', () {
      expect(
        dormantDirectiveUris("const s = '; import \\'space_fill.dart\\';';\n"),
        isEmpty,
      );
      expect(
        dormantDirectiveUris('const s = "; export \'space_fill.dart\';";\n'),
        isEmpty,
      );
      expect(
        dormantDirectiveUris(
          "const s = '''\nimport 'space_fill.dart';\n''';\n",
        ),
        isEmpty,
      );
      expect(
        dormantDirectiveUris(
          r"const s = '${'; import \'space_fill.dart\';'}';"
          '\n',
        ),
        isEmpty,
      );
      expect(
        dormantDirectiveUris(
          r"const s = r'; part space_fill.dart;';"
          '\n',
        ),
        isEmpty,
      );
    });

    test('string control does not hide a real second directive', () {
      expect(
        dormantDirectiveUris(
          "const s = '; import \\'nope.dart\\';'; "
          "import 'space_fill.dart';\n",
        ),
        ['space_fill.dart'],
      );
    });

    test('directive-spelled identifiers do not count', () {
      expect(dormantDirectiveUris("import('space_fill.dart');\n"), isEmpty);
      expect(dormantDirectiveUris("part = 'space_fill.dart';\n"), isEmpty);
      expect(dormantDirectiveUris("exportx 'space_fill.dart';\n"), isEmpty);
      expect(dormantDirectiveUris("export 'a.dart' show import;\n"), [
        'a.dart',
      ]);
    });
  });

  group('dormantImportOffenders on a temp lib', () {
    late Directory root;
    late Directory lib;

    setUp(() {
      root = Directory.systemTemp.createTempSync('dormant_scan_');
      lib = Directory('${root.path}/lib')..createSync();
      File('${lib.path}/space_fill.dart').writeAsStringSync('// leaf\n');
    });
    tearDown(() => root.deleteSync(recursive: true));

    List<String> scan() => dormantImportOffenders(
      adopted: {'${lib.path}/space_fill.dart'},
      leafBasenames: const {'space_fill.dart'},
      libPath: lib.path,
    );

    void importer(String name, String source) =>
        File('${lib.path}/$name').writeAsStringSync(source);

    test('adjacent-string import of the leaf offends', () {
      importer('zz.dart', "import 'space_' 'fill.dart';\n");
      expect(scan(), ['${lib.path}/zz.dart -> space_fill.dart']);
    });

    test('escaped import of the leaf offends', () {
      importer(
        'zz.dart',
        r"import '\x73pace_fill.dart';"
            '\n',
      );
      expect(scan(), ['${lib.path}/zz.dart -> space_fill.dart']);
    });

    test('percent-encoded import of the leaf offends', () {
      importer('zz.dart', "import 'space%5ffill.dart';\n");
      expect(scan(), ['${lib.path}/zz.dart -> space_fill.dart']);
    });

    test('symlinked importer file is rejected, not followed', () {
      final outside = File('${root.path}/outside.dart')
        ..writeAsStringSync("import 'space_fill.dart';\n");
      Link('${lib.path}/zz.dart').createSync(outside.path);
      expect(scan(), ['${lib.path}/zz.dart -> symlink']);
    });

    test('symlinked directory under lib is rejected', () {
      final outsideDir = Directory('${root.path}/outside')..createSync();
      File(
        '${outsideDir.path}/zz.dart',
      ).writeAsStringSync("import '../lib/space_fill.dart';\n");
      Link('${lib.path}/linked').createSync(outsideDir.path);
      expect(scan(), ['${lib.path}/linked -> symlink']);
    });

    test('symlink alias of the leaf itself is rejected', () {
      Link('${lib.path}/alias.dart').createSync('${lib.path}/space_fill.dart');
      expect(scan(), ['${lib.path}/alias.dart -> symlink']);
    });

    test('lib itself as a symlink is rejected', () {
      final linkPath = '${root.path}/lib_link';
      Link(linkPath).createSync(lib.path);
      expect(
        dormantImportOffenders(
          adopted: const {},
          leafBasenames: const {'space_fill.dart'},
          libPath: linkPath,
        ),
        ['$linkPath -> symlink'],
      );
    });

    test('same-line second import of the leaf offends', () {
      importer('zz.dart', "import 'a.dart'; import 'space_fill.dart';\n");
      expect(scan(), ['${lib.path}/zz.dart -> space_fill.dart']);
    });

    test('same-line second export of the leaf offends', () {
      importer('zz.dart', "import 'a.dart'; export 'space_fill.dart';\n");
      expect(scan(), ['${lib.path}/zz.dart -> space_fill.dart']);
    });

    test('same-line second part of the leaf offends', () {
      importer('zz.dart', "import 'a.dart'; part 'space_fill.dart';\n");
      expect(scan(), ['${lib.path}/zz.dart -> space_fill.dart']);
    });

    test('directive text inside strings stays clean', () {
      importer('zz.dart', "const s = '; import \\'space_fill.dart\\';';\n");
      importer('yy.dart', "const s = '''\nimport 'space_fill.dart';\n''';\n");
      expect(scan(), isEmpty);
    });

    test('plain non-leaf import and commented leaf stay clean', () {
      importer('zz.dart', "import 'dart:async';\n// import 'space_'\n");
      importer('yy.dart', "/* import 'space_' 'fill.dart'; */\n");
      expect(scan(), isEmpty);
    });
  });
}
