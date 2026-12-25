// Integrate32: H12 unmounts ReadAloudSettingsCard from Settings > Voice.
// The leaf stays dormant and its segments/highlight l10n keys stay in the ARB.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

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
}
