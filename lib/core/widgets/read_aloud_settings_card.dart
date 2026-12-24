// Dormant leaf ported from Ares v5.5.2; mounted in NextGen
// Settings > Voice in integrate25 (consumer still dormant).
// MIT, Sam Russell and
// contributors (see upstream LICENSE).
// Settings > Voice: how provider-direct read aloud speaks a reply.
import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/read_aloud_preference.dart';
import 'a11y_controls.dart';

class ReadAloudSettingsCard extends StatelessWidget {
  const ReadAloudSettingsCard({super.key});

  static const segmentsSwitchKey = ValueKey('settings-read-aloud-segments');
  static const highlightSwitchKey = ValueKey('settings-read-aloud-highlight');

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge([
        readAloudSegmentsEnabled,
        readAloudHighlightEnabled,
      ]),
      builder: (context, _) => Card(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            A11ySwitchTile(
              child: SwitchListTile(
                key: segmentsSwitchKey,
                secondary: const Icon(Icons.graphic_eq_rounded),
                title: Text(l.ng_voice_stream_segments_title),
                subtitle: Text(l.ng_voice_stream_segments_subtitle),
                value: readAloudSegmentsEnabled.value,
                onChanged: (on) =>
                    unawaited(ReadAloudPreferenceStore.setSegmentsEnabled(on)),
              ),
            ),
            A11ySwitchTile(
              child: SwitchListTile(
                key: highlightSwitchKey,
                secondary: const Icon(Icons.format_color_text_rounded),
                title: Text(l.ng_voice_highlight_title),
                subtitle: Text(l.ng_voice_highlight_subtitle),
                value: readAloudHighlightEnabled.value,
                onChanged: (on) =>
                    unawaited(ReadAloudPreferenceStore.setHighlightEnabled(on)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
