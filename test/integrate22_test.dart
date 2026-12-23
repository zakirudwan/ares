// Integrate22: dormant leaves TierA11 (lib missing 75 -> 64),
// parse tier8, a11y liveRegion/loading/48dp, exact deps
// (Cargo 7 + rust_builder 2 + build_tool dev 2, locks unchanged).
// Linux split / l10n ratchet deferred. Annotate-strip dismiss /
// pin-chip 48dp skipped: that file is a hash-pinned verbatim
// dormant leaf, so it stays byte-identical until wiring.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/session.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/data/routines_inbox.dart';
import 'package:hermes_android/nextgen/data/session_control.dart';
import 'package:hermes_android/nextgen/ui/scheduled_page.dart';
import 'package:hermes_android/nextgen/ui/sessions_sidebar.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

void main() {
  test('dormant leaves verbatim below header, no callers (75 -> 64)', () {
    const expected = {
      'lib/core/services/gateway_audio_stream.dart':
          '40d5ac1d694adc0c40eb96a947ca429e4cf1da5757758372ac35cba70fce85a0',
      'lib/core/services/streaming_stt_voice_adapter.dart':
          'b45b007a061b8a5a54097f773916a1b71aa90ba7a51d1e4f37eaac2e4af07645',
      'lib/core/services/streaming_tts_speaker.dart':
          '3ce9295b5e379ed6fefa70b583e3f9677e3eee223be5316d916bb8702e509941',
      'lib/nextgen/ui/host_browser_image_viewer.dart':
          '403b2f3fd6934c8c902c89ffece8af6abdeb37cc8fbd0f35297b471a96b3cdb3',
      'lib/nextgen/ui/host_browser_page.dart':
          '155d3a315ed11a13fb3441629f329302917a80ecf4c45c3d38288613e682fa42',
      'lib/core/services/browser_view_dashboard_transport.dart':
          'd39544d15f04cf37dc2be2407e95ce4bf790f6aacdf4406837ad462ec096ab22',
      'lib/core/services/genui_dashboard_transport.dart':
          'f85ba4358287906c0f0f0b37ed49ade818197139a917a47b23ca1ab2a455b61b',
      'lib/nextgen/data/discover/directory_clients.dart':
          'c1e8362b9ae553e5c15897bef7b9588cbbe50d48864861663af50232f3855ea6',
      'lib/nextgen/data/discover/discover_hub_client.dart':
          '9ef815762e370bb99f3977e02dbf8bbed4819dfc6160571d6e305ecc5d6e8945',
      'lib/nextgen/data/discover/plugin_catalog_client.dart':
          '6743ec28e848b63c708a833b20e56ddd65d6fc0914f8a5e0746bff5468e5f6a7',
      'lib/nextgen/ui/agent_browser_annotate_strip.dart':
          'd8cd799dd4a776a364537f2d523cbabb3ab78e1ecc6ec0f7ca194b7b6fb6c426',
    };
    expect(expected, hasLength(11));
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsStringSync().split('\n');
      expect(
        lines[0],
        '// Dormant leaf ported from Ares v5.5.2 (${entry.key}),',
      );
      expect(lines[1], '// no callers wired.');
      expect(lines[2], startsWith('// WIRING GATE: dormant'));
      expect(
        sha256.convert(utf8.encode(lines.skip(5).join('\n'))).toString(),
        entry.value,
        reason: entry.key,
      );
    }
    // No caller outside the leaves themselves (dormant-on-dormant
    // imports verbatim). The two transport leaves are `part of`
    // connection_manager, so a wired caller need not name their
    // files at all: importing connection_manager and calling an
    // extension method (hostBrowserStatus, readGenUiBoard, ...)
    // or naming a leaf type wires them just as surely. Pin every
    // public symbol those parts declare, word-boundary matched,
    // not just the basenames.
    const leafSymbols = {
      // browser_view_dashboard_transport.dart
      'HostBrowserStatus',
      'HostBrowserTab',
      'HostBrowserFrame',
      'HostBrowserInput',
      'HostBrowserClick',
      'HostBrowserType',
      'HostBrowserPress',
      'HostBrowserScroll',
      'HostBrowserNavigate',
      'HostBrowserHistory',
      'HostBrowserHistoryMove',
      'HostBrowserException',
      'BrowserViewDashboardTransport',
      'hostBrowserStatus',
      'hostBrowserTabs',
      'hostBrowserFrame',
      'hostBrowserInput',
      // genui_dashboard_transport.dart
      'genUiBoardResponseLimit',
      'GenUiDashboardTransport',
      'readGenUiBoard',
      'readGenUiBoardMarkdown',
    };
    // Every pinned symbol must really be declared by a part leaf,
    // so a typo cannot silently pin nothing.
    final partSources =
        _src('lib/core/services/browser_view_dashboard_transport.dart') +
        _src('lib/core/services/genui_dashboard_transport.dart');
    for (final symbol in leafSymbols) {
      expect(
        RegExp('\\b$symbol\\b').hasMatch(partSources),
        isTrue,
        reason: 'leafSymbols entry not declared by a part leaf: $symbol',
      );
    }
    final basenames = expected.keys.map((p) => p.split('/').last).toSet();
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (expected.containsKey(entity.path)) continue;
      if (entity.path.startsWith('lib/l10n/')) continue;
      var content = entity.readAsStringSync();
      if (entity.path == 'lib/core/services/connection_manager.dart') {
        // No blanket exemption for the part host: strip exactly
        // the two part directives that make the transport parts
        // compile, then scan the rest like any other file. Any
        // other mention of a leaf file or symbol there offends.
        for (final directive in const [
          "part 'browser_view_dashboard_transport.dart';",
          "part 'genui_dashboard_transport.dart';",
        ]) {
          expect(
            _count(content, directive),
            1,
            reason: 'connection_manager part directive: $directive',
          );
          content = content.replaceFirst(directive, '');
        }
      }
      for (final basename in basenames) {
        if (content.contains(basename)) {
          offenders.add('${entity.path}: $basename');
        }
      }
      for (final symbol in leafSymbols) {
        if (RegExp('\\b$symbol\\b').hasMatch(content)) {
          offenders.add('${entity.path}: $symbol');
        }
      }
    }
    expect(offenders, isEmpty);
    final manager = _src('lib/core/services/connection_manager.dart');
    expect(manager, contains("part 'browser_view_dashboard_transport.dart';"));
    expect(manager, contains("part 'genui_dashboard_transport.dart';"));
    // Prerequisites: sttStreaming field/parse, DiscoverKind typedef.
    final voice = _src('lib/core/services/client_direct_voice.dart');
    expect(voice, contains('this.sttStreaming = false,'));
    expect(voice, contains('final bool sttStreaming;'));
    expect(
      _src('lib/nextgen/data/discover/discover_models.dart'),
      contains('typedef DiscoverKind = DiscoverDirectoryKind;'),
    );
  });

  test('leaf ARB key-sets verbatim in all 15 locales', () {
    // Host-browser leaves use 42 ng_host_browser_* keys (the
    // 43rd candidate in the brief is not referenced by either
    // leaf; counted from the verbatim sources, not invented).
    const expectedHost = {
      'ng_host_browser_address_hint',
      'ng_host_browser_address_refused',
      'ng_host_browser_back',
      'ng_host_browser_click',
      'ng_host_browser_control',
      'ng_host_browser_control_off',
      'ng_host_browser_control_on',
      'ng_host_browser_error_title',
      'ng_host_browser_forward',
      'ng_host_browser_go',
      'ng_host_browser_input_refused',
      'ng_host_browser_install',
      'ng_host_browser_install_confirm_body',
      'ng_host_browser_install_confirm_title',
      'ng_host_browser_install_failed',
      'ng_host_browser_installing',
      'ng_host_browser_no_tabs_body',
      'ng_host_browser_no_tabs_title',
      'ng_host_browser_not_configured_body',
      'ng_host_browser_not_configured_title',
      'ng_host_browser_not_installed_body',
      'ng_host_browser_not_installed_title',
      'ng_host_browser_open_guide',
      'ng_host_browser_open_host',
      'ng_host_browser_pages',
      'ng_host_browser_picture_of',
      'ng_host_browser_press_key',
      'ng_host_browser_reload',
      'ng_host_browser_restart_body',
      'ng_host_browser_restart_title',
      'ng_host_browser_send_text',
      'ng_host_browser_tab_closed',
      'ng_host_browser_title',
      'ng_host_browser_trackpad',
      'ng_host_browser_trackpad_hint',
      'ng_host_browser_type_hint',
      'ng_host_browser_unreachable_body',
      'ng_host_browser_unreachable_title',
      'ng_host_browser_untitled',
      'ng_host_browser_zoom_in',
      'ng_host_browser_zoom_out',
      'ng_host_browser_zoom_reset',
    };
    const expectedAnnotate = {
      'ng_agent_browser_dismiss',
      'ng_h1ba_annotate_add_to_chat',
      'ng_h1ba_annotate_banner_hint',
      'ng_h1ba_annotate_cap_reached',
      'ng_h1ba_annotate_done',
      'ng_h1ba_annotate_no_screenshot_failed',
      'ng_h1ba_annotate_no_screenshot_platform',
      'ng_h1ba_annotate_no_screenshot_secret',
      'ng_h1ba_annotate_no_screenshot_zoom',
      'ng_h1ba_annotate_note_hint',
      'ng_h1ba_annotate_pin_area',
      'ng_h1ba_annotate_pin_dialog_title',
      'ng_h1ba_annotate_remove_pin',
      'ng_h1ba_annotate_save_note',
    };
    expect(expectedHost, hasLength(42));
    expect(expectedAnnotate, hasLength(14));
    final arbs = Directory('lib/l10n')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.arb'))
        .toList();
    expect(arbs, hasLength(15));
    for (final arb in arbs) {
      final data = jsonDecode(arb.readAsStringSync()) as Map;
      final keys = data.keys.map((k) => '$k').toSet();
      expect(
        keys.where((k) => k.startsWith('ng_host_browser_')).toSet(),
        expectedHost,
        reason: arb.path,
      );
      expect(
        keys.intersection(expectedAnnotate),
        expectedAnnotate,
        reason: arb.path,
      );
    }
  });

  test('parse tier8: choices variant, usage, authority/time finite', () {
    bool p(Map<String, dynamic> params) =>
        ngServerRequestParseable(method: 'approval', id: 'r1', params: params);
    // Non-exact known-choice variants decline; exact and unknown
    // non-variant strings still parse (forward compatibility).
    for (final variant in [' Always ', 'SESSION', 'once ', ' Deny']) {
      expect(
        p({
          'command': 'ls',
          'choices': [variant],
        }),
        isFalse,
        reason: variant,
      );
      expect(
        p({
          'command': 'ls',
          'choices': ['once', variant],
        }),
        isFalse,
        reason: variant,
      );
    }
    expect(
      p({
        'command': 'ls',
        'choices': ['once', 'deny'],
      }),
      isTrue,
    );
    expect(
      p({
        'command': 'ls',
        'choices': ['later'],
      }),
      isTrue,
    );
    // Clarify choices are free text: variants are judgeable picks.
    expect(
      ngServerRequestParseable(
        method: 'clarify',
        id: 'r1',
        params: {
          'question': 'Which?',
          'choices': [' Always '],
        },
      ),
      isTrue,
    );
    // NgUsage non-finite degrade, finite values unchanged.
    final usage = NgUsage.parse({
      'input_tokens': double.infinity,
      'output_tokens': double.nan,
      'reasoning_tokens': 5,
      'cache_read_tokens': 1e30,
      'api_calls': 3,
      'estimated_cost_usd': double.infinity,
      'cache_hit_pct': double.nan,
      'avg_tps': 'Infinity',
      'compressions': double.infinity,
    })!;
    expect(usage.input, 0);
    expect(usage.output, 0);
    expect(usage.reasoning, 5);
    expect(usage.cacheRead, 0);
    expect(usage.calls, 3);
    expect(usage.cost, isNull);
    expect(usage.cacheHitPct, isNull);
    expect(usage.avgTps, isNull);
    expect(usage.compressions, isNull);
    final finite = NgUsage.parse({
      'input_tokens': 10,
      'estimated_cost_usd': 1.5,
      'cache_hit_pct': 42.0,
      'avg_tps': 12.5,
      'compressions': 2,
    })!;
    expect(finite.input, 10);
    expect(finite.cost, 1.5);
    expect(finite.cacheHitPct, 42.0);
    expect(finite.avgTps, 12.5);
    expect(finite.compressions, 2);
    // Authority int finite cap is source-pinned (private helper).
    final controller = _src('lib/nextgen/data/chat_controller.dart');
    expect(
      controller,
      contains('value.isFinite && value.abs() <= 9007199254740991'),
    );
    // Time finite caps.
    expect(ngParseTime(double.infinity), isNull);
    expect(ngParseTime(double.nan), isNull);
    expect(ngParseTime(1e30), isNull);
    expect(ngParseTime(1700000000), isNotNull);
    expect(ngParseTime(1700000000000), isNotNull);
    Session session(double started, double last) => Session(
      id: 's',
      title: 't',
      model: '',
      source: 'test',
      messageCount: 0,
      isActive: false,
      preview: '',
      startedAt: started,
      lastActive: last,
    );
    expect(ngSessionTime(session(1700000000, double.infinity)), isNotNull);
    expect(ngSessionTime(session(double.infinity, double.nan)), isNull);
    expect(ngSessionTime(session(1e30, 0)), isNull);
    expect(ngSessionTime(session(1700000000, 0)), isNotNull);
  });

  test('parse tier8: session_control finite, routines fallback', () {
    final control = NgSessionControl.parse({
      'goal': {
        'title': 'g',
        'turns_used': double.infinity,
        'max_turns': double.nan,
        'subgoals': ['ok', double.infinity, 7],
      },
      'loop': {
        'prompt': 'p',
        'interval_seconds': double.infinity,
        'times': double.nan,
        'next_due_at': double.infinity,
      },
      'heartbeat': {
        'prompt': 'h',
        'interval_seconds': double.infinity,
        'last_fired_at': double.nan,
        'fire_count': double.infinity,
      },
    })!;
    expect(control.goal!.turnsUsed, 0);
    expect(control.goal!.maxTurns, 0);
    expect(control.goal!.subgoals, ['ok', '7']);
    expect(control.loop!.intervalSeconds, 0);
    expect(control.loop!.times, 0);
    expect(control.loop!.nextDueAt, 0);
    expect(control.heartbeat!.intervalSeconds, 0);
    expect(control.heartbeat!.lastFiredAt, 0);
    expect(control.heartbeat!.fireCount, 0);
    // Routines: non-finite count falls back to counting items;
    // non-finite delivery epoch falls back to undated.
    final result = RoutinesInboxListResult.fromJson({
      'unread_count': double.infinity,
      'items': [
        {
          'session_id': 'a',
          'job_id': 'j',
          'delivered_at': double.infinity,
          'unread': true,
        },
        {
          'session_id': 'b',
          'job_id': 'j',
          'delivered_at': 'NaN',
          'unread': false,
        },
      ],
    });
    expect(result.unreadCount, 1);
    expect(result.items[0].deliveredAt, 0);
    expect(result.items[1].deliveredAt, 0);
    final finite = RoutinesInboxListResult.fromJson({
      'unread_count': 9,
      'items': [
        {'session_id': 'a', 'job_id': 'j', 'delivered_at': 1700000000},
      ],
    });
    expect(finite.unreadCount, 9);
    expect(finite.items.single.deliveredAt, 1700000000);
  });

  test('a11y liveRegion7 + loading4 + 48dp dismiss/tone chip', () {
    const liveRegions = {
      'lib/core/widgets/mobile_push_settings.dart': 2,
      'lib/nextgen/ui/local_runtime_screen.dart': 4,
      'lib/core/widgets/git_review_pane.dart': 1,
      'lib/core/widgets/session_files_view.dart': 1,
      'lib/core/widgets/session_history_page.dart': 2,
    };
    // Totals include pre-existing liveRegions in the same files
    // (history error, local-runtime status x2); 7 are new here.
    var total = 0;
    for (final entry in liveRegions.entries) {
      expect(
        _count(_src(entry.key), 'liveRegion: true'),
        entry.value,
        reason: entry.key,
      );
      total += entry.value;
    }
    expect(total, 10); // 7 new + 3 pre-existing in these files
    const loading = {
      'lib/nextgen/ui/cloud_providers_page.dart': 'semanticsLabel: ngL.loading',
      'lib/core/widgets/gateway_approval_dialog.dart':
          'semanticsLabel: context.l10n.loading',
      'lib/core/widgets/gateway_clarify_dialog.dart':
          'semanticsLabel: context.l10n.loading',
      'lib/core/widgets/gateway_sensitive_prompt_dialog.dart':
          'semanticsLabel: context.l10n.loading',
    };
    for (final entry in loading.entries) {
      expect(_src(entry.key), contains(entry.value), reason: entry.key);
    }
    // Tappable tone pill is at least 48dp both ways; failure-card
    // dismiss is a tight 48x48 target.
    final widgets = _src('lib/nextgen/ui/widgets.dart');
    expect(widgets, contains('minWidth: onTap != null ? 48 : 0'));
    expect(widgets, contains('minHeight: onTap != null ? 48 : 0'));
    expect(
      _src('lib/core/widgets/failure_recovery_card.dart'),
      contains(
        'BoxConstraints.tightFor(\n                          width: 48,',
      ),
    );
  });

  test('exact deps: Cargo7 + rust_builder2 + build_tool dev2', () {
    final cargo = _src('rust/Cargo.toml');
    for (final pin in const [
      'fancy-regex = "=0.14.0"',
      'image = { version = "=0.25.10"',
      'flutter_rust_bridge = "=2.13.0"',
      'serde_json = { version = "=1.0.157"',
      'unicode-normalization = "=0.1.26"',
      'unicode_categories = "=0.1.1"',
      'pbkdf2 = { version = "=0.12.2"',
      'sha2 = "=0.10.9"',
    ]) {
      expect(cargo, contains(pin), reason: pin);
    }
    final builder = _src('rust_builder/pubspec.yaml');
    expect(builder, contains('plugin_platform_interface: 2.1.8'));
    expect(builder, contains('ffi: 2.2.0'));
    final buildTool = _src('rust_builder/cargokit/build_tool/pubspec.yaml');
    expect(buildTool, contains('lints: 2.1.1'));
    expect(buildTool, contains('test: 1.24.6'));
    // Locks byte-identical to the base (exact pins match the
    // already-locked versions, so nothing re-resolves).
    String sha(String path) =>
        sha256.convert(File(path).readAsBytesSync()).toString();
    expect(
      sha('pubspec.lock'),
      '10679bd9b2bbb077a8e1fb396a9b2186de8a1da86751f7d09a20f3e9513666ac',
    );
    expect(
      sha('rust/Cargo.lock'),
      '9a421f3cef0e9cb5072abc4984435bb6d9ce8eb022bb8b8efdda58ef7fa27a64',
    );
    expect(
      sha('rust_builder/cargokit/build_tool/pubspec.lock'),
      'd16c36cbd3089b521fab03a8ced72e46f768021438486835233a1f655913372a',
    );
  });
}
