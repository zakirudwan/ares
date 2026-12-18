// Contract tests for the markdown 7.4 dependency in the exact shape lib
// consumes it: Document(extensionSet: gitHubFlavored, encodeHtml: false)
// parsed to an AST (inline_embeds), plus markdownToHtml for the alt-text
// entity regression. Pins are the actual 7.4 behaviour observed on
// 2026-12-18, including the negative space (no emoji shortcodes, no
// GitHub alert callouts) so a future bump that changes rendering fails
// here first instead of silently changing chat rendering.
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;

List<md.Node> _parse(String source) => md.Document(
  extensionSet: md.ExtensionSet.gitHubFlavored,
  encodeHtml: false,
).parse(source);

Iterable<md.Element> _elements(List<md.Node> nodes) sync* {
  for (final node in nodes) {
    if (node is md.Element) {
      yield node;
      yield* _elements(node.children ?? const []);
    }
  }
}

String _text(List<md.Node> nodes) => nodes
    .map(
      (node) => switch (node) {
        md.Text() => node.text,
        md.Element() => _text(node.children ?? const []),
        _ => '',
      },
    )
    .join();

void main() {
  test('image alt text keeps entities readable (regression #2996 guard)', () {
    final html = md.markdownToHtml('![a &amp; b](https://example.com/x.png)');
    expect(html, contains('alt="a &amp; b"'));
    expect(html, isNot(contains('&amp;amp;')));
  });

  test('alt entity decodes exactly once in the AST (no double-encode)', () {
    final img = _elements(
      _parse('![a &amp; b](https://example.com/x.png)'),
    ).singleWhere((e) => e.tag == 'img');
    expect(img.attributes['alt'], 'a & b');
    expect(img.attributes['src'], 'https://example.com/x.png');
  });

  test('latex-like math text passes through unmangled', () {
    final html = md.markdownToHtml(r'Energy $E = mc^2$ and $$x_1 + y_2$$');
    expect(html, contains(r'$E = mc^2$'));
    expect(html, contains(r'$$x_1 + y_2$$'));
  });

  test('GFM table AST carries header/body and column alignment', () {
    final nodes = _parse('| A | B | C |\n|:--|:-:|--:|\n| 1 | 2 | 3 |');
    final table = _elements(nodes).singleWhere((e) => e.tag == 'table');
    final headers = _elements([table]).where((e) => e.tag == 'th').toList();
    final cells = _elements([table]).where((e) => e.tag == 'td').toList();
    expect(headers.map((e) => _text([e])), ['A', 'B', 'C']);
    expect(headers.map((e) => e.attributes['align']), [
      'left',
      'center',
      'right',
    ]);
    expect(cells.map((e) => _text([e])), ['1', '2', '3']);
    expect(cells.map((e) => e.attributes['align']), [
      'left',
      'center',
      'right',
    ]);
  });

  test('strikethrough parses to del', () {
    final del = _elements(
      _parse('keep ~~gone~~ keep'),
    ).singleWhere((e) => e.tag == 'del');
    expect(_text([del]), 'gone');
  });

  test('bare www and https autolinks linkify, trailing period excluded', () {
    final links = _elements(
      _parse('see www.example.com and https://x.dev/a_(b) end.'),
    ).where((e) => e.tag == 'a').toList();
    expect(links.map((e) => e.attributes['href']), [
      'http://www.example.com',
      'https://x.dev/a_(b)',
    ]);
    expect(_text(_parse('see www.example.com.')), contains('example.com.'));
  });

  test('task list items carry checkbox state', () {
    final nodes = _parse('- [x] done\n- [ ] todo');
    final list = _elements(nodes).singleWhere((e) => e.tag == 'ul');
    expect(list.attributes['class'], 'contains-task-list');
    final boxes = _elements(nodes).where((e) => e.tag == 'input').toList();
    expect(boxes.length, 2);
    expect(boxes[0].attributes['type'], 'checkbox');
    expect(boxes[0].attributes['checked'], 'true');
    expect(boxes[1].attributes.containsKey('checked'), isFalse);
    expect(_text(nodes), contains('done'));
    expect(_text(nodes), contains('todo'));
  });

  test('footnote reference and definition resolve (7.4 GFM behaviour)', () {
    final nodes = _parse('text[^1]\n\n[^1]: note body');
    final ref = _elements(
      nodes,
    ).singleWhere((e) => e.tag == 'a' && e.attributes['href'] == '#fn-1');
    expect(_text([ref]), '1');
    final section = _elements(nodes).singleWhere((e) => e.tag == 'section');
    expect(section.attributes['class'], 'footnotes');
    expect(_text([section]), contains('note body'));
  });

  test('emoji shortcodes are NOT expanded (negative pin)', () {
    final nodes = _parse(':smile: :+1:');
    expect(_text(nodes), ':smile: :+1:');
    expect(_elements(nodes).where((e) => e.tag == 'img'), isEmpty);
  });

  test('GitHub alert callout is plain blockquote text (negative pin)', () {
    final nodes = _parse('> [!NOTE]\n> hi');
    final quote = _elements(nodes).singleWhere((e) => e.tag == 'blockquote');
    expect(_text([quote]), contains('[!NOTE]'));
    expect(_text([quote]), contains('hi'));
  });

  test('raw HTML stays literal text in the AST, never an element', () {
    // markdown is a parser, not a sanitizer. With encodeHtml: false
    // the raw markup survives verbatim as a Text node: it renders as
    // visible text downstream, and no script/img element exists for
    // a renderer to execute or load. If a future bump (or a switch
    // to HTML rendering) turns this into elements, this pin fails
    // first and the downstream gate must be re-audited.
    final nodes = _parse(
      'hi <script>alert(1)</script> and '
      '<img src=x onerror=alert(2)> end',
    );
    expect(_text(nodes), contains('<script>alert(1)</script>'));
    expect(_text(nodes), contains('onerror=alert(2)'));
    expect(
      _elements(nodes).where((e) => e.tag == 'script' || e.tag == 'img'),
      isEmpty,
    );
    final block = _parse('<div onclick="x()">rawblock</div>');
    expect(_text(block), '<div onclick="x()">rawblock</div>');
    expect(_elements(block), isEmpty);
  });

  test('javascript: href survives in the AST; downstream must gate', () {
    // The AST keeps the href exactly as written — markdown does no
    // scheme filtering. Safety therefore lives downstream: link and
    // embed handling (https-only embed fetch in inline_embeds,
    // PreviewPolicy for preview navigation) must refuse non-https
    // schemes. This pin records that the AST alone is not the gate.
    final links = _elements(
      _parse('[click](javascript:alert(1)) and [ok](https://example.com)'),
    ).where((e) => e.tag == 'a').toList();
    expect(links.map((e) => e.attributes['href']), [
      'javascript:alert(1)',
      'https://example.com',
    ]);
  });

  test('streaming partial markdown does not crash and stays literal', () {
    for (final src in [
      '# ',
      '**bo',
      '[li](ht',
      '```dart\nvoid',
      '| a |',
      '| a |\n| -',
      '- [',
      '~~x',
      '[^',
      '[a](',
      '> [!NO',
    ]) {
      expect(() => _parse(src), returnsNormally, reason: src);
      expect(() => md.markdownToHtml(src), returnsNormally, reason: src);
    }
    // A half-typed table is a paragraph, not a broken table element.
    expect(_elements(_parse('| a |')).where((e) => e.tag == 'table'), isEmpty);
    expect(_text(_parse('~~x')), '~~x');
  });
}
