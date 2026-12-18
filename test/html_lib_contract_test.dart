// Contract tests for the html 0.15.8 dependency through the two lib
// surfaces that consume untrusted markup: ReaderDocument (remote pages)
// and parseSandboxedHtml (agent HTML). html is a parser, not a sanitizer;
// these pins prove the projections stay inert and bounded on the shapes
// that historically break naive walkers: deep/wide nesting, foreign
// content (SVG/MathML) breakout and integration points, mXSS nesting,
// RCDATA title, template content, and title spoofing.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/preview/reader_document.dart';
import 'package:hermes_android/core/render/rich_blocks.dart';

final _url = Uri.parse('https://site.example/page');

ReaderDocument _read(String source) => ReaderDocument.parse(_url, source);

String _readerText(String source) =>
    _read(source).blocks.map((b) => b.text).join(' | ');

void main() {
  group('reader nesting and bounds', () {
    test('depth cap: text at depth 48 kept, depth 49 cut', () {
      String nested(int depth) =>
          '<body>${'<div>' * depth}deeptext${'</div>' * depth}</body>';
      expect(_readerText(nested(48)), contains('deeptext'));
      expect(_readerText(nested(49)), isNot(contains('deeptext')));
    });

    test('deep nesting parses in background isolate and completes', () async {
      final source =
          '<body>${'<div>' * 2000}buried${'</div>' * 2000}'
          '<p>after</p></body>';
      final doc = await ReaderDocument.parseInBackground(
        _url,
        source,
      ).timeout(const Duration(seconds: 10));
      // Buried text is beyond the depth cap; the sibling still projects.
      expect(doc.blocks.map((b) => b.text).join(' '), contains('after'));
      expect(
        doc.blocks.map((b) => b.text).join(' '),
        isNot(contains('buried')),
      );
    });

    test('wide page is capped at 480 blocks', () {
      final source =
          '<body>${List.generate(700, (i) => '<p>item $i</p>').join()}</body>';
      final doc = _read(source);
      expect(doc.blocks.length, 480);
      expect(doc.blocks.first.text, 'item 0');
    });

    test('source over the byte limit is refused before parsing', () {
      expect(
        () => ReaderDocument.parse(_url, 'x' * 100, limit: 99),
        throwsA(
          isA<PreviewError>().having(
            (e) => e.reason,
            'reason',
            PreviewFailure.pageLimit,
          ),
        ),
      );
    });

    test('title and block text are truncated to their caps', () {
      final doc = _read(
        '<html><head><title>${'t' * 300}</title></head>'
        '<body><p>${'b' * 6000}</p></body></html>',
      );
      expect(doc.title.length, 160);
      expect(doc.blocks.single.text.length, 4096);
    });
  });

  group('reader foreign content stays inert', () {
    test('svg script/handler/title never project', () {
      final text = _readerText(
        '<body><p>visible</p>'
        '<svg><script>alert(1)</script>'
        '<a xlink:href="javascript:alert(1)"><text>svglink</text></a>'
        '<desc onload="alert(1)">svgdesc</desc></svg>'
        '<p>tail</p></body>',
      );
      expect(text, contains('visible'));
      expect(text, contains('tail'));
      expect(text, isNot(contains('alert')));
      expect(text, isNot(contains('svglink')));
      expect(text, isNot(contains('svgdesc')));
    });

    test('math annotation-xml integration point does not project', () {
      final text = _readerText(
        '<body><math><annotation-xml encoding="text/html">'
        '<p>mathp</p></annotation-xml><mi>x</mi></math>'
        '<p>real</p></body>',
      );
      expect(text, contains('real'));
      expect(text, isNot(contains('mathp')));
    });

    test('svg foreignObject HTML integration point does not project', () {
      final text = _readerText(
        '<body><svg><foreignObject><div><p>fo-text</p></div>'
        '</foreignObject></svg><p>real</p></body>',
      );
      expect(text, contains('real'));
      expect(text, isNot(contains('fo-text')));
    });

    test('mXSS-shaped math/style nesting projects no active text', () {
      final text = _readerText(
        '<body><math><mtext><table><mglyph><style><!--</style>'
        '<img title="--><img src=1 onerror=alert(1)>">'
        '</mglyph></table></mtext></math><p>real</p></body>',
      );
      expect(text, contains('real'));
      expect(text, isNot(contains('onerror')));
      expect(text, isNot(contains('alert')));
    });

    test('breakout formatting element cannot smuggle a block', () {
      // <p> inside svg is a breakout element in HTML parsing: the
      // parser pops the svg and the <p> becomes an ordinary body
      // paragraph. Pin the exact projection: both paragraphs project
      // as inert p blocks, nothing from inside the svg does.
      final doc = _read(
        '<body><svg><p>breakout</p><circle/></svg><p>real</p></body>',
      );
      expect(doc.blocks.map((b) => '${b.tag}:${b.text}').toList(), [
        'p:breakout',
        'p:real',
      ]);
    });
  });

  group('reader title', () {
    test('head title with entity decodes once', () {
      final doc = _read(
        '<html><head><title>Fish &amp; Chips</title></head>'
        '<body><p>x</p></body></html>',
      );
      expect(doc.title, 'Fish & Chips');
    });

    test('RCDATA title keeps markup-looking text literal', () {
      final doc = _read(
        '<html><head><title>a<b>c</title></head><body><p>x</p></body></html>',
      );
      expect(doc.title, 'a<b>c');
    });

    test('body title cannot spoof a missing head title', () {
      final doc = _read('<body><title>Spoof</title><p>x</p></body>');
      expect(doc.title, '');
    });

    test('svg title cannot spoof a missing head title', () {
      final doc = _read(
        '<body><svg><title>svgtitle</title></svg><p>x</p></body>',
      );
      expect(doc.title, '');
    });

    test('template content never projects', () {
      final text = _readerText(
        '<body><p>before</p><template><p>tmpl</p>'
        '<script>alert(1)</script></template><p>after</p></body>',
      );
      expect(text, contains('before'));
      expect(text, contains('after'));
      expect(text, isNot(contains('tmpl')));
      expect(text, isNot(contains('alert')));
    });

    test('javascript: link resolves but preview policy refuses it', () {
      final doc = _read(
        '<body><p><a href="javascript:alert(1)">click</a></p></body>',
      );
      final link = doc.blocks.firstWhere((b) => b.link != null).link!;
      expect(link.scheme, 'javascript');
      final policy = PreviewPolicy(Uri.parse('https://gateway.invalid'));
      expect(
        () => policy.accept(link.toString()),
        throwsA(isA<PreviewError>()),
      );
    });
  });

  group('sandboxed html', () {
    test('script, on* handler and javascript: href are dropped', () {
      final doc = parseSandboxedHtml(
        '<p onclick="alert(1)">Safe</p><script>alert(2)</script>'
        '<a href="javascript:alert(3)">linktext</a>',
      )!;
      expect(doc.text, contains('Safe'));
      expect(doc.text, contains('linktext'));
      expect(doc.text, isNot(contains('alert')));
      expect(doc.droppedActiveContent, isTrue);
      expect(doc.controls, isEmpty);
    });

    test('template content is dropped like a browser', () {
      final doc = parseSandboxedHtml(
        '<p>shown</p><template><p>hidden-tmpl</p></template>',
      )!;
      expect(doc.text, contains('shown'));
      expect(doc.text, isNot(contains('hidden-tmpl')));
      expect(doc.droppedActiveContent, isTrue);
    });

    test('html control works; foreign-content control is refused', () {
      final doc = parseSandboxedHtml(
        '<p>Body</p><button data-hermes-send="run report">Go</button>'
        '<svg><g data-hermes-send="evil"><text>svglabel</text></g></svg>'
        '<math><annotation-xml encoding="text/html">'
        '<button data-hermes-send="evil2">MathGo</button>'
        '</annotation-xml></math>',
      )!;
      expect(doc.controls.length, 1);
      expect(doc.controls.single.prompt, 'run report');
      expect(doc.controls.single.label, 'Go');
      expect(doc.droppedActiveContent, isTrue);
    });

    test('deep nesting completes iteratively and truncates past cap', () {
      final shallow = parseSandboxedHtml(
        '${'<div>' * 100}shallowtext${'</div>' * 100}',
      )!;
      expect(shallow.text, contains('shallowtext'));

      final deep = parseSandboxedHtml(
        '<p>top</p>${'<div>' * 5000}buried${'</div>' * 5000}'
        '<p>after-deep</p>',
      )!;
      expect(deep.text, contains('top'));
      expect(deep.text, isNot(contains('buried')));
      // A sibling after the deep subtree still projects: truncating
      // the deep branch must not swallow the rest of the document.
      expect(deep.text, contains('after-deep'));
      expect(deep.droppedActiveContent, isTrue);
    });

    test('wide markup completes and keeps order', () {
      final doc = parseSandboxedHtml(
        List.generate(2000, (i) => '<p>row $i</p>').join(),
      )!;
      expect(doc.text, contains('row 0'));
      expect(doc.text, contains('row 1999'));
      expect(doc.text.indexOf('row 0'), lessThan(doc.text.indexOf('row 1999')));
    });

    test('wide markup above the visited budget truncates the tail', () {
      // 60000 wide siblings exceed the 50000 visited budget: the
      // iterator-frame walk projects the head in order, drops and
      // reports the tail, and completes with stack bounded by depth
      // instead of enqueueing every sibling.
      final doc = parseSandboxedHtml(
        List.generate(60000, (i) => '<p>row $i</p>').join(),
      )!;
      expect(doc.text, contains('row 0'));
      expect(doc.text, isNot(contains('row 59999')));
      expect(doc.droppedActiveContent, isTrue);
    });

    test('controls are capped in the tens, excess dropped', () {
      final doc = parseSandboxedHtml(
        List.generate(
          200,
          (i) => '<button data-hermes-send="prompt $i">Go $i</button>',
        ).join(),
      )!;
      expect(doc.controls.length, 64);
      expect(doc.controls.first.prompt, 'prompt 0');
      expect(doc.controls.last.prompt, 'prompt 63');
      expect(doc.droppedActiveContent, isTrue);
    });

    test('control label never bypasses the gate via nested content', () {
      // element.text would concatenate script/style/template/SVG text
      // into the label; the label walk must apply the same gates as
      // the document walk and report what it discarded.
      final doc = parseSandboxedHtml(
        '<button data-hermes-send="go">Run'
        '<script>alert(1)</script><style>.x{color:red}</style>'
        '<template>tmpltext</template>'
        '<svg><text>svglabel</text><title>svgtitle</title></svg>'
        '<span onclick="alert(2)"> now</span></button>',
      )!;
      expect(doc.controls.single.prompt, 'go');
      expect(doc.controls.single.label, 'Run now');
      expect(doc.droppedActiveContent, isTrue);
    });

    test('control label is capped, over-long prompt is refused', () {
      final longLabel = parseSandboxedHtml(
        '<button data-hermes-send="go">${'a' * 500}</button>',
      )!;
      expect(longLabel.controls.single.label.length, 200);
      expect(longLabel.droppedActiveContent, isTrue);

      final longPrompt = parseSandboxedHtml(
        '<button data-hermes-send="${'p' * 2001}">Go</button>',
      )!;
      expect(longPrompt.controls, isEmpty);
      expect(longPrompt.droppedActiveContent, isTrue);
    });

    test('svg/math text is inert prose, never a control or script', () {
      final doc = parseSandboxedHtml(
        '<p>hi</p><svg><script>alert(1)</script>'
        '<text onload="alert(2)">svgtext</text></svg>',
      )!;
      expect(doc.text, contains('hi'));
      // Explicit pin: svg <text> is allowed inert prose.
      expect(doc.text, contains('svgtext'));
      expect(doc.text, isNot(contains('alert')));
      expect(doc.controls, isEmpty);
      expect(doc.droppedActiveContent, isTrue);
    });

    test('foreign title/desc metadata never projects as prose', () {
      final doc = parseSandboxedHtml(
        '<p>hi</p><svg><title>svgtitle</title><desc>svgdesc</desc>'
        '<text>svgtext</text></svg>'
        '<math><annotation-xml encoding="text/html">'
        '<title>mathtitle</title></annotation-xml></math>',
      )!;
      expect(doc.text, contains('hi'));
      expect(doc.text, contains('svgtext'));
      expect(doc.text, isNot(contains('svgtitle')));
      expect(doc.text, isNot(contains('svgdesc')));
      expect(doc.text, isNot(contains('mathtitle')));
      expect(doc.droppedActiveContent, isTrue);
    });
  });
}
