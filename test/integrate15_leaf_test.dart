// Integrate15 dormant leaves tier-B (Ares v5.5.2 verbatim + 5-line
// header gate, no callers wired): model_booster,
// in_memory_audio_player, agent_bubbles_platform.
// Lib missing vs v5.5.2: 96 -> 93. (tailnet_l10n is a legitimate
// fork deletion, deliberately NOT restored.)
// Unit checks pilah from upstream in_memory_audio_player_test /
// nextgen_model_booster_test shapes that need no missing l10n.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bubbles/agent_bubbles_platform.dart';
import 'package:hermes_android/core/services/in_memory_audio_player.dart';
import 'package:hermes_android/nextgen/data/model_booster.dart';

void main() {
  test('leaf bodies are byte-identical to v5.5.2 below the header', () {
    const expected = {
      'lib/nextgen/data/model_booster.dart':
          '89e9560b58d7b2899d5a5cfc89487e61f5275ad31001cf4d53a9410c002199ca',
      'lib/core/services/in_memory_audio_player.dart':
          '5dc5fc09486c433ffae37594fd2b09f129c0afda5d66616bba78008692aa7b7a',
      'lib/core/bubbles/agent_bubbles_platform.dart':
          'bb6c88ab845e32aa3ad1eed963aed7803316822550e8a86a390ba0373377a5ff',
    };
    for (final entry in expected.entries) {
      final text = File(entry.key).readAsStringSync();
      final lines = text.split('\n');
      expect(
        lines.first,
        startsWith(
          entry.key == 'lib/nextgen/data/model_booster.dart'
              ? '// Mounted leaf ported from Ares v5.5.2'
              : '// Dormant leaf ported from Ares v5.5.2',
        ),
        reason: entry.key,
      );
      // Integrate27 mounts model_booster in Models; the other
      // leaves stay dormant with no callers.
      if (entry.key == 'lib/nextgen/data/model_booster.dart') {
        expect(lines[1], contains('mounted in NextGen Models'));
      } else {
        expect(lines[1], '// no callers wired.', reason: entry.key);
        expect(lines[2], startsWith('// WIRING GATE'), reason: entry.key);
      }
      final body = lines.skip(5).join('\n');
      expect(
        sha256.convert(utf8.encode(body)).toString(),
        entry.value,
        reason: entry.key,
      );
    }
  });

  test('no lib caller imports the new leaves (dormant whole-content scan)', () {
    const leaves = {
      'model_booster.dart',
      'in_memory_audio_player.dart',
      'agent_bubbles_platform.dart',
    };
    // Dormant-on-dormant importers, exact path -> exact basenames
    // only; dormant-on-dormant is not wiring. Integrate18 dormant
    // bubbles leaves import the dormant platform leaf verbatim,
    // the integrate19 dormant model-booster section imports
    // model_booster, and the integrate22 dormant streaming TTS
    // speaker leaf imports in_memory_audio_player (hash-pinned in
    // integrate22_test, no wired caller). No whole-path skip: an
    // exempt path naming any other leaf still offends.
    const allowedByPath = {
      'lib/core/bubbles/agent_bubbles_settings_card.dart': {
        'agent_bubbles_platform.dart',
      },
      'lib/core/bubbles/agent_bubbles_controller.dart': {
        'agent_bubbles_platform.dart',
      },
      'lib/nextgen/ui/model_booster_section.dart': {'model_booster.dart'},
      // Integrate27 mount: models_page imports the booster
      // controller + section; only that leaf may be imported.
      'lib/nextgen/ui/models_page.dart': {'model_booster.dart'},
      'lib/core/services/streaming_tts_speaker.dart': {
        'in_memory_audio_player.dart',
      },
    };
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (leaves.contains(entity.path.split('/').last)) continue;
      final allowed = allowedByPath[entity.path] ?? const <String>{};
      final content = entity.readAsStringSync();
      for (final leaf in leaves) {
        if (!allowed.contains(leaf) && content.contains(leaf)) {
          offenders.add('${entity.path}: $leaf');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('buildPcmWavBytes wraps PCM in a RIFF header, clamping rate', () {
    final wav = buildPcmWavBytes(
      Uint8List.fromList([1, 2, 3, 4]),
      sampleRate: 1000,
    );
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(wav.length, 48);
    // Rate clamped up to the 8000 floor (little-endian at offset 24).
    expect(ByteData.sublistView(wav).getUint32(24, Endian.little), 8000);
    expect(wav.sublist(44), [1, 2, 3, 4]);
  });

  test('NgBoosterStatus parses plugin shape, rejects foreign shape', () {
    final status = NgBoosterStatus.fromJson({
      'installed': true,
      'paused': false,
      'status': {
        'mode': 'observe',
        'horizon_hours': 12,
        'main_model': 'm1',
        'updated_at': '2026-12-22T00:00:00Z',
        'usage': {'fresh': true},
      },
      'events': <Object?>[],
    });
    expect(status.state, NgBoosterState.observing);
    expect(status.horizonHours, 12);
    expect(status.mainModel, 'm1');
    expect(status.hasRun, isTrue);
    expect(
      () => NgBoosterStatus.fromJson({'installed': false}),
      throwsFormatException,
    );
  });

  test('AndroidBubblesStatus.unsupported is the closed default', () {
    expect(AndroidBubblesStatus.unsupported.supported, isFalse);
    expect(AndroidBubblesStatus.unsupported.bubblesAllowed, isFalse);
    expect(AndroidBubblesStatus.unsupported.sdkInt, 0);
  });
}
