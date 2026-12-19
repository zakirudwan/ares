import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 48dp tap-target pins (integrate6 a11y batch). The audit found theme
/// button styles at 40/44dp defaults and explicit 32/36/40dp targets in
/// banner/code-block/kanban controls; these pins keep them at the
/// project 48dp floor. TalkBack/device proof remains open.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('button themes keep a 48dp minimum height', () {
    final ng = read('lib/nextgen/theme/nextgen_theme.dart');
    expect(ng, isNot(contains('Size(0, 44)')));
    // filled + outlined + text
    expect('minimumSize: const Size(0, 48)'.allMatches(ng).length, 3);
    final hermes = read('lib/core/theme/hermes_theme.dart');
    // filled + elevated + outlined + text
    expect('minimumSize: const Size(0, 48)'.allMatches(hermes).length, 4);
  });

  test('banner, code block and kanban controls are 48dp targets', () {
    final banner = read('lib/nextgen/ui/transcript_history_banner.dart');
    expect(banner, isNot(contains('Size(0, 32)')));
    expect(banner, isNot(contains('shrinkWrap')));
    expect('minimumSize: const Size(0, 48)'.allMatches(banner).length, 2);
    // liveRegion must wrap the error text, not just exist in the file.
    expect(
      banner,
      contains(
        'Semantics(\n              liveRegion: true,\n              child: Text(\n                error!,',
      ),
    );
    final code = read('lib/core/widgets/markdown_code_block.dart');
    expect(code, isNot(contains('width: 40')));
    expect(code, isNot(contains('height: 40')));
    // Paired width+height, so a height-only mutant cannot survive.
    expect(RegExp(r'width: 48,\s*height: 48').allMatches(code).length, 3);
    final dock = read('lib/core/widgets/kanban_dock.dart');
    expect(dock, contains('tightFor(width: 48, height: 48)'));
    expect(dock, isNot(contains('width: 36')));
  });
}
