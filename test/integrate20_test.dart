// Integrate20: signing isolation (keystore never coexists with
// repo code), cargo --locked, dependabot ecosystems, l10n
// format-only filler exemption with tightened ceilings.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/verbose_mode_preference.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _src(String path) => File(path).readAsStringSync();

int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

void main() {
  test('signing isolation: no key.properties/keystore in workspace', () {
    final workflows = Directory('.github/workflows')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml'))
        .toList();
    expect(workflows, hasLength(6));
    for (final workflow in workflows) {
      final text = workflow.readAsStringSync();
      // Signing material must never be written into the workspace
      // where repo code (gradle/flutter/cargo) executes.
      expect(text, isNot(contains('> key.properties')), reason: workflow.path);
      expect(
        text,
        isNot(contains('> release.keystore')),
        reason: workflow.path,
      );
      expect(text, isNot(contains('storeFile=')), reason: workflow.path);
      // Every cargo invocation is lockfile-exact.
      for (final line in text.split('\n')) {
        if ((line.contains('cargo test') || line.contains('cargo build')) &&
            !line.trimLeft().startsWith('#')) {
          expect(line, contains('--locked'), reason: workflow.path);
        }
      }
    }
    // The three signing workflows sign post-build, in isolation,
    // with the key in RUNNER_TEMP behind a trap cleanup.
    for (final name in [
      'build-apk-rust.yml',
      'release-apk-rust.yml',
      'release.yml',
    ]) {
      final text = _src('.github/workflows/$name');
      expect(text, contains('in isolation'), reason: name);
      expect(text, contains('mktemp "\$RUNNER_TEMP/'), reason: name);
      expect(text, contains("trap 'rm -f \"\$key\"' EXIT"), reason: name);
      expect(text, contains('zipalign'), reason: name);
      expect(text, contains('apksigner" sign'), reason: name);
      // Build step precedes the isolated sign step.
      expect(
        text.indexOf('flutter build apk'),
        lessThan(text.indexOf('Sign APK')),
        reason: name,
      );
    }
    // Play bundle: unsigned verify before sign, signed verify after.
    final release = _src('.github/workflows/release.yml');
    expect(_count(release, 'verify_play_bundle.py --allow-unsigned'), 1);
    expect(_count(release, 'jarsigner -keystore'), greaterThanOrEqualTo(1));
    // Signing job cache is exact-key only (no prefix restore).
    expect(release, isNot(contains('restore-keys: flutter-')));
    // Reviewer pins: password never in argv, zipalign 16KB before
    // sign, alignment checked after, secret env only in sign step.
    for (final name in [
      'build-apk-rust.yml',
      'release-apk-rust.yml',
      'release.yml',
    ]) {
      final text = _src('.github/workflows/$name');
      expect(text, contains('--ks-pass env:STORE_PASSWORD'), reason: name);
      expect(text, isNot(contains('pass:\$')), reason: name);
      expect(_count(text, 'zipalign" -f -P 16 4 "'), 1, reason: name);
      expect(_count(text, 'zipalign" -c -P 16 4 "'), 1, reason: name);
      expect(text.indexOf('zipalign" -f -P 16 4'),
          lessThan(text.indexOf('apksigner" sign')),
          reason: name);
    }
    // HAS_RELEASE_KEYSTORE requires all four signing secrets
    // (expression only, nothing materialized), so a partial
    // secret set takes the unsigned/refuse path up front instead
    // of failing inside the sign step after a full build. Every
    // sign step also test -n-validates all four before decoding.
    for (final name in [
      'build-apk-rust.yml',
      'release-apk-rust.yml',
      'release.yml',
    ]) {
      final text = _src('.github/workflows/$name');
      final hasLine = text
          .split('\n')
          .firstWhere((l) => l.contains('HAS_RELEASE_KEYSTORE:'));
      for (final secret in [
        'KEYSTORE_BASE64',
        'STORE_PASSWORD',
        'KEY_PASSWORD',
        'KEY_ALIAS',
      ]) {
        expect(hasLine, contains("secrets.$secret != ''"), reason: name);
      }
      expect(
        _count(
          text,
          'for v in KEYSTORE_BASE64 STORE_PASSWORD KEY_PASSWORD KEY_ALIAS',
        ),
        name == 'release.yml' ? 2 : 1,
        reason: name,
      );
    }
    // Signed Play verify is its own step after signing (no repo
    // code inside the secret-holding sign step).
    expect(_count(release, 'verify_play_bundle.py'), 4);
    expect(release.indexOf('Verify signed Play bundle'),
        greaterThan(release.indexOf('Sign APKs + Play bundle')));
  });

  test('dependabot covers cargo, gomod, pub subdirs', () {
    final text = _src('.github/dependabot.yml');
    for (final eco in [
      'package-ecosystem: "cargo"',
      'package-ecosystem: "gomod"',
      'directory: "/rust_builder"',
      'directory: "/native/tailscale"',
      'directory: "/rust"',
    ]) {
      expect(text, contains(eco), reason: eco);
    }
    // flutter_rust_bridge ignored in both pub and cargo ecosystems.
    expect(_count(text, 'dependency-name: "flutter_rust_bridge"'), 2);
    // build_tool pinned on purpose without lockfile: no dependabot.
    expect(text, isNot(contains('build_tool')));
  });

  test('l10n filler: format-only exempt, ceilings tightened', () {
    final en = jsonDecode(_src('lib/l10n/app_en.arb')) as Map<String, dynamic>;
    final enKeys = [
      for (final k in en.keys)
        if (!k.startsWith('@')) k,
    ];
    // Measured at integrate20: identical-to-en >= 3 words minus
    // format-only values (no letters outside {placeholders},
    // e.g. '{a} · {b}'), which are not untranslated prose.
    const fillerCeiling = {
      'ar': 21,
      'de': 34,
      'es': 60,
      'fr': 60,
      'ja': 54,
      'ko': 55,
      'pl': 9,
      'pt': 63,
      'pt_BR': 63,
      'ru': 57,
      'uk': 28,
      'zh': 53,
      'zh_Hans': 53,
      'zh_Hant': 18,
    };
    bool formatOnly(String value) => !RegExp(
      r'[A-Za-z]',
    ).hasMatch(value.replaceAll(RegExp(r'\{[^{}]*\}'), ''));
    // The exemption is narrow: exactly the 12 known format keys.
    final exempt = [
      for (final key in enKeys)
        if (en[key] is String &&
            (en[key] as String).trim().split(RegExp(r'\s+')).length >= 3 &&
            formatOnly(en[key] as String))
          key,
    ];
    expect(exempt, hasLength(12));
    for (final entry in fillerCeiling.entries) {
      final data =
          jsonDecode(_src('lib/l10n/app_${entry.key}.arb'))
              as Map<String, dynamic>;
      var filler = 0;
      for (final key in enKeys) {
        final enValue = en[key];
        if (enValue is String &&
            data[key] == enValue &&
            enValue.trim().split(RegExp(r'\s+')).length >= 3 &&
            !formatOnly(enValue)) {
          filler++;
        }
      }
      expect(filler, lessThanOrEqualTo(entry.value), reason: entry.key);
    }
  });

  test('verbose mode wiring: default OFF, corrupt pref degrades', () async {
    SharedPreferences.setMockInitialValues({});
    var prefs = await SharedPreferences.getInstance();
    expect(VerboseModePreferenceStore.read(prefs), isFalse);
    expect(verboseModeEnabled.value, isFalse);
    SharedPreferences.setMockInitialValues({'verbose_mode': 'yes'});
    prefs = await SharedPreferences.getInstance();
    expect(VerboseModePreferenceStore.read(prefs), isFalse);
    SharedPreferences.setMockInitialValues({'verbose_mode': true});
    prefs = await SharedPreferences.getInstance();
    expect(VerboseModePreferenceStore.read(prefs), isTrue);
    await VerboseModePreferenceStore.setEnabled(false, prefs: prefs);
    expect(prefs.getBool('verbose_mode'), isFalse);
    // Wired consumers: load + settings + disclosure init.
    expect(
      _src('lib/nextgen/nextgen_preferences.dart'),
      contains('VerboseModePreferenceStore.read(prefs)'),
    );
    expect(
      _src('lib/nextgen/ui/settings_page.dart'),
      contains('ngVerboseModeSettingsItem(scope.prefs)'),
    );
    final chatView = _src('lib/nextgen/ui/chat_view.dart');
    expect(chatView, contains('_showThinking = verboseModeEnabled.value'));
    expect(
      _count(chatView, 'verboseModeEnabled.addListener(_onVerboseChanged)'),
      1,
    );
    expect(
      _count(chatView, 'verboseModeEnabled.removeListener(_onVerboseChanged)'),
      1,
    );
  });

  test('parse tier6: duplicate choices and per-beat suggested decline', () {
    bool p(String m, Map<String, dynamic> params) =>
        ngServerRequestParseable(method: m, id: 'r1', params: params);
    expect(
      p('clarify', {
        'question': 'Pick',
        'choices': ['a', 'a'],
      }),
      isFalse,
    );
    expect(
      p('clarify', {
        'question': 'Pick',
        'choices': ['a', ' a '],
      }),
      isFalse,
    );
    expect(
      p('clarify', {
        'question': 'Pick',
        'choices': ['a', 'b'],
      }),
      isTrue,
    );
    expect(
      p('setup_beat', {
        'beat': 'name',
        'card': {
          'suggested': ['x'],
        },
      }),
      isFalse,
    );
    expect(
      p('setup_beat', {
        'beat': 'connectors',
        'card': {'suggested': 'github'},
      }),
      isFalse,
    );
    expect(
      p('setup_beat', {
        'beat': 'theme',
        'card': {'suggested': 'x'},
      }),
      isFalse,
    );
    expect(
      p('setup_beat', {
        'beat': 'name',
        'card': {'suggested': 'Yur'},
      }),
      isTrue,
    );
    expect(
      p('setup_beat', {
        'beat': 'connectors',
        'card': {
          'suggested': ['github', 'github'],
        },
      }),
      isFalse,
    );
    // Canonical clarify answer never stringifies a fabricated pick.
    final gw = _src('lib/nextgen/data/nextgen_gateway.dart');
    expect(gw, isNot(contains("result['answer']?.toString()")));
  });

  test('kanban/room fromJson: wrong-type fields degrade, not throw', () {
    final card = KanbanTaskCard.fromJson({
      'id': 't1',
      'title': 'T',
      'status': 'todo',
      'tenant': 42,
      'priority': '3',
      'workspace_kind': true,
      'created_at': 'now',
    });
    expect(card.tenant, isNull);
    expect(card.priority, 0);
    expect(card.workspaceKind, isNull);
    final room = RoomSummary.fromJson({
      'room_id': 'r1',
      'name': 42,
      'revision': '2',
      'members': [
        {
          'member_id': 'coder',
          'profile': 'coder',
          'handle': 7,
          'display_name': [],
        },
      ],
    });
    expect(room.members, hasLength(1));
    final caps = RoomCapabilities.fromJson({
      'protocol_version': 1,
      'seatable_profiles': ['a', 42, null, 'b'],
      'max_log_limit': 'many',
    });
    expect(caps.seatableProfiles, ['a', 'b']);
  });

  test('a11y tier1: error liveRegions present', () {
    const liveRegions = {
      'lib/core/widgets/resume_session_picker.dart': 1,
      // Integrate26 added the install-error live region here.
      'lib/core/screens/bots_screen.dart': 5,
      'lib/core/screens/schedule_desk_screen.dart': 2,
      'lib/core/screens/memory_graph_screen.dart': 1,
    };
    for (final entry in liveRegions.entries) {
      expect(_count(_src(entry.key), 'liveRegion: true'),
          entry.value,
          reason: entry.key);
    }
  });
}
