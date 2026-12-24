// Integrate24: wiring NgTypesetMaths mount + loadEnterKeyPreference
// hydration, parse tier10 (F1 toString-spoof decline, F2
// multi_select, F3 finite insight/audio/wake, F4 project), a11y
// plain loading labels + 48dp maintenance, CI rust toolchain
// 1.100.1 pins, l10n long-identical ratchet 623. Leaf: none
// added, 58 lib files still missing vs Ares v5.5.2 (honest).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/gateway_approval.dart';
import 'package:hermes_android/core/models/gateway_clarify.dart';
import 'package:hermes_android/core/models/gateway_insight.dart';
import 'package:hermes_android/core/models/gateway_sensitive_prompt.dart';
import 'package:hermes_android/core/models/hermes_project.dart';
import 'package:hermes_android/core/services/canonical_wire.dart';
import 'package:hermes_android/core/services/gateway_wake_word.dart';
import 'package:hermes_android/core/widgets/desktop_shortcuts.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

class _Spoof {
  _Spoof(this.value);
  final String value;
  @override
  String toString() => value;
}

void main() {
  test('wiring: typeset maths mounted, enter-key hydrated', () async {
    final settings = _src('lib/nextgen/ui/settings_page.dart');
    expect(settings, contains("id: 'ng.chat.typesetMaths'"));
    expect(_count(settings, 'NgTypesetMathsSetting(prefs: scope.prefs)'), 1);
    // Enter-key hydration lives in main._initialize, right after
    // NextGenPreferences.load: nextgen_preferences must stay free
    // of the desktop widget layer (no desktop_shortcuts import,
    // no loadEnterKeyPreference call there).
    final ngPrefs = _src('lib/nextgen/nextgen_preferences.dart');
    expect(ngPrefs, isNot(contains('desktop_shortcuts')));
    expect(ngPrefs, isNot(contains('loadEnterKeyPreference')));
    final mainSrc = _src('lib/main.dart');
    expect(_count(mainSrc, 'loadEnterKeyPreference(prefs);'), 1);
    expect(
      mainSrc.indexOf('NextGenPreferences.load(prefs);'),
      lessThan(mainSrc.indexOf('loadEnterKeyPreference(prefs);')),
    );
    // Behaviour: NextGenPreferences.load alone does not hydrate
    // enter; loadEnterKeyPreference (the main call) does, and the
    // default stays false.
    SharedPreferences.setMockInitialValues({enterInsertsNewlinePrefKey: true});
    final prefs = await SharedPreferences.getInstance();
    enterInsertsNewline.value = false;
    NextGenPreferences.load(prefs);
    expect(enterInsertsNewline.value, isFalse);
    loadEnterKeyPreference(prefs);
    expect(enterInsertsNewline.value, isTrue);
    SharedPreferences.setMockInitialValues({});
    final empty = await SharedPreferences.getInstance();
    loadEnterKeyPreference(empty);
    expect(enterInsertsNewline.value, isFalse);
  });

  test('parse tier10 F1: toString-spoof decline', () {
    // Approval: spoofed kind/access/prompt fields decline.
    for (final field in const [
      'kind',
      'access',
      'command',
      'description',
      'reason',
      'path',
      'host',
    ]) {
      expect(
        () => GatewayApprovalRequest.fromEventData({
          'command': 'ls',
          'choices': ['once', 'deny'],
          field: _Spoof(field == 'kind' ? 'access' : 'read'),
        }),
        throwsA(isA<GatewayApprovalPlanError>()),
        reason: field,
      );
    }
    // Clarify: spoofed identity/qid/question decline.
    for (final data in <Map<String, dynamic>>[
      {'prompt_id': _Spoof('p1'), 'question': 'Q?'},
      {'request_id': _Spoof('r1'), 'question': 'Q?'},
      {
        'request_id': 'r1',
        'questions': [
          {'qid': _Spoof('a'), 'question': 'Q?'},
        ],
      },
      {
        'request_id': 'r1',
        'questions': [
          {'qid': 'a', 'question': _Spoof('Q?')},
        ],
      },
      {'request_id': 'r1', 'question': _Spoof('Q?')},
    ]) {
      expect(
        () => GatewayClarifyRequest.fromEventDataList(data),
        throwsA(isA<GatewayClarifyPlanError>()),
        reason: '$data',
      );
    }
    // Sensitive: spoofed identity/env/prompt decline.
    for (final field in const ['request_id', 'env_var', 'prompt']) {
      expect(
        () => GatewaySensitivePromptRequest.fromEventData(
          kind: GatewaySensitivePromptKind.secret,
          data: {'request_id': 'r1', field: _Spoof('x')},
        ),
        throwsA(isA<SensitivePromptPlanError>()),
        reason: field,
      );
    }
    // Exact strings still parse.
    expect(
      GatewayApprovalRequest.fromEventData({
        'command': 'ls',
        'kind': 'access',
        'access': 'read',
        'path': '/tmp',
        'choices': ['once', 'deny'],
      }).kind,
      GatewayApprovalKind.access,
    );
    expect(
      GatewayClarifyRequest.fromEventData({
        'request_id': 'r1',
        'question': 'Q?',
      })?.question,
      'Q?',
    );
  });

  test('parse tier10 F2: multi_select present non-bool declines', () {
    for (final bad in ['true', 1, 0]) {
      expect(
        () => GatewayClarifyRequest.fromEventData({
          'request_id': 'r1',
          'question': 'Q?',
          'choices': ['a', 'b'],
          'multi_select': bad,
        }),
        throwsA(isA<GatewayClarifyPlanError>()),
        reason: '$bad',
      );
      expect(
        () => GatewayClarifyRequest.fromEventDataList({
          'request_id': 'r1',
          'questions': [
            {
              'qid': 'a',
              'question': 'Q?',
              'choices': ['a', 'b'],
              'multi_select': bad,
            },
          ],
        }),
        throwsA(isA<GatewayClarifyPlanError>()),
        reason: '$bad',
      );
    }
    // Canonical shaping preserves the raw value so the nextgen
    // judge declines it instead of reading it as false.
    final params = CanonicalWire.promptRequestParams('clarify', 's1', {
      'prompt_id': 'p1',
      'question': 'Q?',
      'choices': ['a', 'b'],
      'multi_select': 'true',
    });
    expect(
      ngServerRequestParseable(method: 'clarify', id: '1', params: params),
      isFalse,
    );
    final good = CanonicalWire.promptRequestParams('clarify', 's1', {
      'prompt_id': 'p1',
      'question': 'Q?',
      'choices': ['a', 'b'],
      'multi_select': true,
    });
    expect(
      ngServerRequestParseable(method: 'clarify', id: '1', params: good),
      isTrue,
    );
    expect(
      GatewayClarifyRequest.fromEventData({
        'request_id': 'r1',
        'question': 'Q?',
        'choices': ['a', 'b'],
        'multi_select': true,
      })?.multiSelect,
      isTrue,
    );
  });

  test('parse tier10 F3: finite insight/audio/wake', () {
    for (final bad in [double.infinity, double.nan, 9007199254740992.0]) {
      final notification = GatewayNotification.fromEventData({
        'key': 'k',
        'text': 'hi',
        'ttl_ms': bad,
      });
      expect(notification?.ttl, isNull, reason: '$bad');
      final activity = GatewaySubagentActivity.fromGatewayEvent(
        'subagent.start',
        {
          'subagent_id': 'c1',
          'goal': 'g',
          'task_index': bad,
          'task_count': 'two',
        },
      );
      expect(activity?.taskIndex, isNull, reason: '$bad');
      expect(activity?.taskCount, isNull, reason: '$bad');
      final device = WakeServerInputDevice.fromJson({
        'max_input_channels': bad,
        'default_samplerate': bad,
      });
      expect(device.maxInputChannels, isNull, reason: '$bad');
      expect(device.defaultSampleRate, isNull, reason: '$bad');
    }
    // In-range values still parse exactly.
    expect(
      GatewayNotification.fromEventData({
        'key': 'k',
        'text': 'hi',
        'ttl_ms': 2500,
      })?.ttl,
      const Duration(milliseconds: 2500),
    );
    final device = WakeServerInputDevice.fromJson({
      'max_input_channels': 2,
      'default_samplerate': 16000,
    });
    expect(device.maxInputChannels, 2);
    expect(device.defaultSampleRate, 16000);
    // Audio/wake frame guards are source-pinned (private frame
    // handlers): finite check before every wire toInt.
    final audio = _src('lib/core/services/gateway_audio_stream.dart');
    expect(_count(audio, '.isFinite'), greaterThanOrEqualTo(2));
    final wake = _src('lib/core/services/gateway_wake_word.dart');
    expect(_count(wake, '_gwSafeInt('), 5);
  });

  test('parse tier10 F4: project finite/flag/shape', () {
    for (final bad in [double.infinity, double.nan, 9007199254740992.0]) {
      final project = HermesProject.fromJson({
        'id': 'p1',
        'created_at': bad,
        'folders': [
          {'path': '/tmp', 'added_at': bad},
        ],
      });
      expect(project.createdAt, isNull, reason: '$bad');
      expect(project.folders.single.addedAt, isNull, reason: '$bad');
    }
    expect(HermesProject.fromJson({'id': 'p1', 'created_at': 7}).createdAt, 7);
    for (final data in <Map<String, dynamic>>[
      {'id': 'p1', 'archived': 'true'},
      {
        'id': 'p1',
        'folders': [
          {'path': '/tmp', 'is_primary': 1},
        ],
      },
      {'id': 'p1', 'folders': 'nope'},
      {
        'id': 'p1',
        'folders': ['/tmp'],
      },
    ]) {
      expect(
        () => HermesProject.fromJson(data),
        throwsA(isA<FormatException>()),
        reason: '$data',
      );
    }
    expect(
      () => ProjectsSnapshot.fromJson({'projects': 'nope'}),
      throwsA(isA<FormatException>()),
    );
    expect(
      HermesProject.fromJson({'id': 'p1', 'archived': true}).archived,
      isTrue,
    );
  });

  test('a11y plain loading labels + 48dp maintenance', () {
    // Selected standalone plain indicators (no labelled sibling,
    // not inside a labelled button/row): EXACT per-file counts
    // [semanticsLabel, liveRegion], never >=, so a duplicate or
    // dropped label turns this red. gateway_html_preview_pane:
    // the Linear bar carries NO semanticsLabel -- the specific
    // liveRegion (attachment_loading) below it wins, a generic
    // second announcement would double-speak.
    const sites = <String, List<int>>{
      'lib/core/screens/fleet_managed_ssh_screen.dart': [1, 1],
      'lib/nextgen/ui/gateway_html_preview_pane.dart': [0, 2],
      // integrate25 added 2 liveRegion error states here;
      // integrate26 added the conditional install-error one.
      'lib/nextgen/ui/host_browser_page.dart': [3, 3],
      'lib/nextgen/ui/model_booster_section.dart': [1, 0],
      'lib/core/workspace/popout_bootstrap.dart': [1, 0],
    };
    for (final entry in sites.entries) {
      final src = _src(entry.key);
      expect(
        _count(src, 'semanticsLabel:'),
        entry.value[0],
        reason: '${entry.key} semanticsLabel',
      );
      expect(
        _count(src, 'liveRegion:'),
        entry.value[1],
        reason: '${entry.key} liveRegion',
      );
      expect(src, contains('loading'), reason: entry.key);
    }
    expect(
      _src('lib/nextgen/ui/gateway_html_preview_pane.dart'),
      contains('label: l.attachment_loading'),
    );
    final host = _src('lib/core/screens/host_operations_screen.dart');
    expect(host, contains('minimumSize: WidgetStatePropertyAll(Size(0, 48))'));
    expect(_count(host, 'style: _maintenanceButtonStyle'), 10);
  });

  test('CI rust toolchain 1.100.1 pin hash, all rust jobs', () {
    const pin =
        'dtolnay/rust-toolchain@be52e43a62bf64eb2a436df752ae83cd2f34e88b'
        ' # 1.100.1';
    const expected = <String, int>{
      '.github/workflows/apple-typecheck.yml': 1,
      '.github/workflows/build-apk-rust.yml': 1,
      '.github/workflows/release-apk-rust.yml': 1,
      '.github/workflows/pr-quality.yml': 1,
      '.github/workflows/native-server.yml': 1,
      // build + linux + automotive-build.
      '.github/workflows/release.yml': 3,
    };
    var total = 0;
    for (final entry in expected.entries) {
      final workflow = _src(entry.key);
      expect(_count(workflow, pin), entry.value, reason: entry.key);
      expect(
        _count(workflow, "grep -F 'rustc 1.100.1 '"),
        entry.value,
        reason: entry.key,
      );
      total += entry.value;
    }
    expect(total, 8);
  });

  test('l10n long-identical ceiling ratchet 623, leaf none', () {
    // Long (>20 chars) strings still identical to English across
    // the 14 non-en locales: untranslated debt may only shrink.
    // Ceiling measured at integrate24 (no ARB change this round).
    const ceiling = 623;
    Map<String, dynamic> arb(String locale) =>
        jsonDecode(_src('lib/l10n/app_$locale.arb')) as Map<String, dynamic>;
    final en = arb('en');
    var total = 0;
    for (final locale in const [
      'ar',
      'de',
      'es',
      'fr',
      'ja',
      'ko',
      'pl',
      'pt',
      'pt_BR',
      'ru',
      'uk',
      'zh',
      'zh_Hans',
      'zh_Hant',
    ]) {
      for (final entry in arb(locale).entries) {
        if (entry.key.startsWith('@')) continue;
        final english = en[entry.key];
        if (english is String &&
            entry.value == english &&
            english.length > 20) {
          total++;
        }
      }
    }
    expect(total, lessThanOrEqualTo(ceiling));
    expect(total, greaterThan(0));
  });
}
