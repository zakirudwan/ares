// Integrate32: H12 unmounts ReadAloudSettingsCard from Settings > Voice.
// The leaf stays dormant and its segments/highlight l10n keys stay in the ARB.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

List<String> _libDartFiles() => [
  for (final entity in Directory('lib').listSync(recursive: true))
    if (entity is File && entity.path.endsWith('.dart'))
      entity.path.replaceAll('\\', '/'),
]..sort();

Set<String> _libFilesContaining(String needle) => {
  for (final path in _libDartFiles())
    if (_src(path).contains(needle)) path,
};

int _libMatches(RegExp pattern) => _libDartFiles().fold(
  0,
  (sum, path) => sum + pattern.allMatches(_src(path)).length,
);

void main() {
  test('H12: settings page does not mount ReadAloudSettingsCard', () {
    final settings = _src('lib/nextgen/ui/settings_page.dart');
    expect(_count(settings, 'ReadAloudSettingsCard('), 0);
    expect(
      _count(
        settings,
        "import '../../core/widgets/read_aloud_settings_card.dart';",
      ),
      0,
    );
    expect(_count(settings, "id: 'ng.voice.readAloud'"), 0);
    final leaf = _src('lib/core/widgets/read_aloud_settings_card.dart');
    expect(
      leaf,
      contains('class ReadAloudSettingsCard extends StatelessWidget'),
    );
  });

  test('H12: read-aloud segments and highlight ARB keys remain', () {
    final arb = _src('lib/l10n/app_en.arb');
    for (final key in const [
      'ng_voice_stream_segments_title',
      'ng_voice_stream_segments_subtitle',
      'ng_voice_highlight_title',
      'ng_voice_highlight_subtitle',
    ]) {
      expect(_count(arb, '"$key":'), 1, reason: key);
    }
  });

  test('H12: read-aloud leaf, readers, caption mount and guard stay pinned', () {
    const leaf = 'lib/core/widgets/read_aloud_settings_card.dart';
    const preference = 'lib/core/services/read_aloud_preference.dart';
    const caption = 'lib/nextgen/ui/read_aloud_segment_caption.dart';
    const chatView = 'lib/nextgen/ui/chat_view.dart';
    const readAloud = 'lib/nextgen/data/read_aloud.dart';

    // Exactly one ReadAloudSettingsCard definition/mount in lib, in the leaf.
    expect(_libMatches(RegExp(r'ReadAloudSettingsCard\(')), 1);
    expect(_count(_src(leaf), 'ReadAloudSettingsCard('), 1);

    // Segments readers: preference + card. Highlight readers: preference +
    // card + caption.
    expect(_libFilesContaining('readAloudSegmentsEnabled'), {
      preference,
      leaf,
    });
    expect(_libFilesContaining('readAloudHighlightEnabled'), {
      preference,
      leaf,
      caption,
    });

    // Caption is mounted once in chat_view; the onSegment producer is single;
    // the caption keeps its segmentCount < 2 guard.
    expect(_count(_src(chatView), 'NgReadAloudSegmentCaption('), 1);
    expect(_libMatches(RegExp(r'\bonSegment\s*:')), 1);
    expect(_count(_src(readAloud), 'onSegment:'), 1);
    expect(_count(_src(caption), 'readAloud.segmentCount < 2'), 1);
  });
}
