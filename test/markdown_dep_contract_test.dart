import 'package:flutter_test/flutter_test.dart';
import 'package:markdown/markdown.dart' as md;

void main() {
  test('image alt text keeps entities readable (regression #2996 guard)', () {
    final html = md.markdownToHtml('![a &amp; b](https://example.com/x.png)');
    expect(html, contains('alt="a &amp; b"'));
  });

  test('latex-like math text passes through unmangled', () {
    final html = md.markdownToHtml(r'Energy $E = mc^2$ and $$x_1 + y_2$$');
    expect(html, contains(r'$E = mc^2$'));
    expect(html, contains(r'$$x_1 + y_2$$'));
  });

  test('streaming partial markdown does not crash', () {
    for (final src in ['# ', '**bo', '[li](ht', '```dart\nvoid', '| a |']) {
      expect(() => md.markdownToHtml(src), returnsNormally);
    }
  });
}
