// Integrate25: wiring AndroidAuto (hydration+mount gated
// available, default ON) + ReadAloudSettingsCard wiring (Settings>Voice
// mount removed in integrate32; consumers
// dormant, stored choice only), parse tier11 F1-F4, a11y 14
// sites (loading 4, liveRegion 4, 48dp 6, no new ARB), survivor
// lines[2..4] exact pin for all 38 hash-pinned dormant leaves,
// deps/l10n/CI test-only guards. Leaf: none added, 58 lib files
// still missing vs Ares v5.5.2 (honest, not forced).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/agent_browser/agent_browser_annotate_models.dart';
import 'package:hermes_android/core/models/gateway_approval.dart';
import 'package:hermes_android/core/models/gateway_clarify.dart';
import 'package:hermes_android/core/models/project_json_helpers.dart';
import 'package:hermes_android/core/models/session_timeline.dart';
import 'package:hermes_android/core/services/android_auto_notifications.dart';
import 'package:hermes_android/core/services/cloud_machines_service.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/ui/agent_browser_annotate_strip.dart';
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
  test('wiring: android auto gated, read aloud unmounted, sidebar not', () async {
    final settings = _src('lib/nextgen/ui/settings_page.dart');
    // Revise: SidebarShortcuts mount revoked -- its WIRING GATE
    // forbids wiring the setting row until every destination is
    // handled per-destination; no mount, no import, no allowance.
    expect(_count(settings, "id: 'ng.chat.sidebarShortcuts'"), 0);
    expect(_count(settings, 'NgSidebarShortcutsSetting('), 0);
    expect(_count(settings, 'sidebar_shortcuts_ui.dart'), 0);
    final leaf11 = _src('test/leaf_integrate11_test.dart');
    expect(
      _count(leaf11, "'lib/nextgen/ui/settings_page.dart': {"),
      0,
      reason: 'sidebar allowance revoked with the mount',
    );
    // cancelAll scope pin: native handler invalidates with no id
    // filter (every car conversation, all connections), and the
    // Dart doc says so; the switch is global, breadth intended.
    final plugin = _src(
      'android/app/src/main/kotlin/com/hermesagent/hermes_android/'
      'AutoMessagingPlugin.kt',
    );
    expect(
      _count(
        plugin,
        '"cancelAll" -> { HermesAutoNotifications.invalidate(c); null }',
      ),
      1,
    );
    final auto = _src('lib/core/services/android_auto_notifications.dart');
    expect(auto, contains('revokes EVERY posted car conversation'));
    expect(_count(auto, 'on MissingPluginException'), 2);
    expect(_count(settings, "id: 'ng.notifications.androidAuto'"), 1);
    expect(_count(settings, 'AndroidAutoNotificationsSettingsCard('), 1);
    expect(settings, contains('if (AndroidAutoNotifications.available)'));
    expect(_count(settings, "id: 'ng.voice.readAloud'"), 0);
    expect(_count(settings, 'const ReadAloudSettingsCard()'), 0);
    // One mount each across lib (definition files excluded).
    for (final symbol in const {
      'NgSidebarShortcutsSetting(': 1,
      'AndroidAutoNotificationsSettingsCard(': 2,
      'ReadAloudSettingsCard()': 0,
    }.entries) {
      var mounts = 0;
      for (final e in Directory('lib').listSync(recursive: true)) {
        if (e is File && e.path.endsWith('.dart')) {
          mounts += _count(e.readAsStringSync(), symbol.key);
        }
      }
      // Definition constructor + the single settings mount.
      expect(mounts, symbol.value, reason: symbol.key);
    }
    // Hydration gated available, default ON exact.
    final ngPrefs = _src('lib/nextgen/nextgen_preferences.dart');
    expect(
      _count(ngPrefs, 'AndroidAutoNotifications.loadFromPrefs(prefs);'),
      1,
    );
    expect(ngPrefs, contains('if (AndroidAutoNotifications.available)'));
    SharedPreferences.setMockInitialValues({
      AndroidAutoNotifications.storageKey: false,
    });
    final prefs = await SharedPreferences.getInstance();
    androidAutoNotificationsEnabled.value = true;
    AndroidAutoNotifications.debugAvailable = false;
    NextGenPreferences.load(prefs);
    expect(androidAutoNotificationsEnabled.value, isTrue);
    AndroidAutoNotifications.debugAvailable = true;
    NextGenPreferences.load(prefs);
    expect(androidAutoNotificationsEnabled.value, isFalse);
    SharedPreferences.setMockInitialValues({});
    final empty = await SharedPreferences.getInstance();
    NextGenPreferences.load(empty);
    expect(androidAutoNotificationsEnabled.value, isTrue);
    AndroidAutoNotifications.debugAvailable = null;
  });

  test('parse tier11 F1: approval choices non-List + allow_session', () {
    for (final bad in <Object?>[
      'once',
      {'once': true},
      1,
      true,
    ]) {
      expect(
        () => GatewayApprovalRequest.fromEventData({
          'command': 'ls',
          'choices': bad,
        }),
        throwsA(isA<GatewayApprovalPlanError>()),
        reason: '$bad',
      );
    }
    for (final bad in <Object?>['false', 0, null]) {
      expect(
        () => GatewayApprovalRequest.fromEventData({
          'command': 'ls',
          'choices': ['once', 'deny'],
          'allow_session': bad,
        }),
        throwsA(isA<GatewayApprovalPlanError>()),
        reason: '$bad',
      );
    }
    // allow_session false strips session even when offered.
    final stripped = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'choices': ['once', 'session', 'deny'],
      'allow_session': false,
    });
    expect(stripped.choices, [
      GatewayApprovalChoice.once,
      GatewayApprovalChoice.deny,
    ]);
    // Absent/exact controls still parse.
    expect(
      GatewayApprovalRequest.fromEventData({'command': 'ls'}).choices,
      contains(GatewayApprovalChoice.session),
    );
    expect(
      GatewayApprovalRequest.fromEventData({
        'command': 'ls',
        'choices': ['once', 'session', 'deny'],
        'allow_session': true,
      }).choices,
      contains(GatewayApprovalChoice.session),
    );
  });

  test('parse tier11 F2: identity spoof + _run_event non-Map decline', () {
    for (final field in const ['run_id', 'request_id', 'server_request_id']) {
      for (final bad in <Object?>[
        _Spoof('x1'),
        7,
        ['x1'],
      ]) {
        expect(
          () => GatewayApprovalRequest.fromEventData({
            'command': 'ls',
            'choices': ['once', 'deny'],
            field: bad,
          }),
          throwsA(isA<GatewayApprovalPlanError>()),
          reason: '$field $bad',
        );
      }
    }
    for (final bad in <Object?>[
      'run',
      7,
      ['run'],
    ]) {
      expect(
        () => GatewayApprovalRequest.fromEventData({
          'command': 'ls',
          'choices': ['once', 'deny'],
          '_run_event': bad,
        }),
        throwsA(isA<GatewayApprovalPlanError>()),
        reason: '$bad',
      );
    }
    expect(
      () => GatewayApprovalRequest.fromEventData({
        'command': 'ls',
        'choices': ['once', 'deny'],
        '_run_event': {'run_id': _Spoof('r1')},
      }),
      throwsA(isA<GatewayApprovalPlanError>()),
    );
    // Exact identity still parses, _run_event fallback intact.
    final ok = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'choices': ['once', 'deny'],
      '_run_event': {'run_id': 'r1'},
      'request_id': 'q1',
    });
    expect(ok.runId, 'r1');
    expect(ok.requestId, 'q1');
    // prompt_id exempt from the decline: present malformed
    // canonical id fails closed (null, canonical, no legacy
    // substitution) without crashing ingress.
    for (final bad in <Object?>[
      _Spoof('x1'),
      7,
      true,
      ['x1'],
      {'a': 1},
    ]) {
      final malformed = GatewayApprovalRequest.fromEventData({
        'command': 'ls',
        'choices': ['once', 'deny'],
        'prompt_id': bad,
        'request_id': 'unrelated-legacy-id',
        'execution_generation': 7,
      });
      expect(malformed.requestId, isNull, reason: '$bad');
      expect(malformed.canonicalControl, isTrue, reason: '$bad');
    }
  });

  test('parse tier11 F3: clarify questions/choices shape decline', () {
    for (final data in <Map<String, dynamic>>[
      {'request_id': 'r1', 'question': 'Q?', 'choices': 'a'},
      {'request_id': 'r1', 'questions': 'x'},
      {
        'request_id': 'r1',
        'questions': ['x'],
      },
      {
        'request_id': 'r1',
        'questions': [
          {'qid': 'a', 'question': 'Q?', 'choices': 'a'},
        ],
      },
      // multi_select null declines like classic approval flags.
      // Divergence: nextgen judge treats null as absent.
      {'request_id': 'r1', 'question': 'Q?', 'multi_select': null},
      {
        'request_id': 'r1',
        'questions': [
          {'qid': 'a', 'question': 'Q?', 'multi_select': null},
        ],
      },
    ]) {
      expect(
        () => GatewayClarifyRequest.fromEventDataList(data),
        throwsA(isA<GatewayClarifyPlanError>()),
        reason: '$data',
      );
    }
    // Absent/exact controls still parse.
    expect(
      GatewayClarifyRequest.fromEventData({
        'request_id': 'r1',
        'question': 'Q?',
        'choices': ['a', 'b'],
        'multi_select': true,
      })?.multiSelect,
      isTrue,
    );
    expect(
      GatewayClarifyRequest.fromEventDataList({
        'request_id': 'r1',
        'questions': [
          {'qid': 'a', 'question': 'Q?'},
        ],
      }),
      hasLength(1),
    );
  });

  test(
    'parse tier11 F4: non-finite discover/timeline/project + canConnect',
    () {
      for (final bad in [double.infinity, double.nan, 9007199254740992.0]) {
        expect(jsonInt(bad), isNull, reason: '$bad');
        expect(
          jsonDouble(bad == 9007199254740992.0 ? double.infinity : bad),
          isNull,
        );
        final entry = SessionTimelineEntry.fromJson({
          'row_id': bad,
          'preview': 'p',
          'timestamp': bad,
        });
        expect(entry.rowId, 0, reason: '$bad');
        // Huge-but-finite timestamp stays; non-finite declines.
        expect(entry.timestamp, bad.isFinite ? bad : isNull, reason: '$bad');
        final page = SessionTimelinePage.fromJson({
          'session_id': 's1',
          'entries': [],
          'pagination': {
            'limit': bad,
            'after_row_id': bad,
            'returned': bad,
            'total': bad,
            'next_cursor': bad,
          },
        });
        expect(page.limit, ngTimelinePageLimit, reason: '$bad');
        expect(page.afterRowId, 0, reason: '$bad');
        expect(page.nextCursor, isNull, reason: '$bad');
        final around = SessionMessagesAroundPage.fromJson({
          'session_id': 's1',
          'messages': [],
          'pagination': {'row_id': bad, 'limit': bad, 'total': bad},
        });
        expect(around.rowId, 0, reason: '$bad');
        expect(around.limit, ngMessagesAroundLimit, reason: '$bad');
      }
      // Discover _asInt is private: source-pin the finite guard.
      final discover = _src('lib/nextgen/data/discover/directory_clients.dart');
      expect(_count(discover, 'raw.isFinite'), 1);
      expect(discover, contains('9007199254740991'));
      // Exact values still parse.
      expect(jsonInt(7), 7);
      expect(jsonDouble(1.5), 1.5);
      expect(
        SessionTimelineEntry.fromJson({'row_id': 3, 'timestamp': 1.5}).rowId,
        3,
      );
      // canConnect fail-closed == true.
      for (final bad in <Object?>[null, 'true', 1, false]) {
        expect(
          CloudMachineAccount.fromJson({
            'id': 'a',
            'canConnect': bad,
          }).canConnect,
          isFalse,
          reason: '$bad',
        );
      }
      expect(CloudMachineAccount.fromJson({'id': 'a'}).canConnect, isFalse);
      // Constructor default is fail-closed too (revise pin).
      expect(
        const CloudMachineAccount(id: 'a', userId: 'u').canConnect,
        isFalse,
      );
      expect(
        CloudMachineAccount.fromJson({
          'id': 'a',
          'canConnect': true,
        }).canConnect,
        isTrue,
      );
    },
  );

  test('a11y 14 sites exact: loading 4, liveRegion 4, 48dp 6', () {
    // Loading labels (existing ngL.loading, no new ARB).
    final desktop = _src('lib/nextgen/ui/desktop_local_runtime_view.dart');
    expect(_count(desktop, 'semanticsLabel: ngL.loading'), 3);
    expect(_count(desktop, 'CircularProgressIndicator('), 3);
    final plugins = _src('lib/nextgen/ui/server_plugins_page.dart');
    expect(_count(plugins, 'semanticsLabel: ngL.loading'), 1);
    // Integrate26 adds the per-plugin error live region.
    expect(_count(plugins, 'liveRegion: true'), 2);
    // Live regions on async error/empty states.
    final host = _src('lib/nextgen/ui/host_browser_page.dart');
    expect(_count(host, 'liveRegion: true'), 2);
    final scheduled = _src('lib/nextgen/ui/scheduled_page.dart');
    expect(_count(scheduled, 'liveRegion: true'), 3);
    // 48dp targets.
    final annotate = _src('lib/nextgen/ui/agent_browser_annotate_strip.dart');
    expect(_count(annotate, 'minimumSize: const Size(0, 48)'), 2);
    expect(_count(annotate, 'minWidth: 48'), 1);
    expect(_count(annotate, 'minHeight: 48'), 1);
    expect(annotate, isNot(contains('Size(0, 32)')));
    expect(annotate, isNot(contains('Size(0, 38)')));
    // Revise: compact density shrinks targets below 48dp even
    // with minimumSize set; all three sites removed.
    expect(_count(annotate, 'visualDensity'), 0);
    final maintenance = _src('lib/core/screens/server_maintenance_screen.dart');
    expect(maintenance, isNot(contains('Size(0, 40)')));
    expect(_count(maintenance, 'minimumSize: const Size(0, 48)'), 2);
    expect(host, contains('tightFor(width: 48, height: 48)'));
    expect(host, isNot(contains('width: 44')));
    final sidebar = _src('lib/nextgen/ui/sessions_sidebar.dart');
    expect(_count(sidebar, 'height: 48,'), 2);
    expect(sidebar, isNot(contains('height: 40,')));
  });

  test('survivor: lines[2..4] exact for all 38 hash-pinned leaves', () {
    const expected = <String, List<String>>{
      "lib/core/agent_browser/agent_browser_annotate_bridge.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit agent-browser",
        "// annotate product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/agent_browser/agent_browser_annotate_models.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit agent-browser",
        "// annotate product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/agent_browser/agent_browser_annotate_script.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit agent-browser",
        "// annotate product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/bubbles/agent_bubbles_controller.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit agent-bubbles",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/bubbles/agent_bubbles_platform.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only with",
        "// explicit user confirmation for Android bubbles.",
        "// Verbatim below this 5-line header; do not edit the body.",
      ],
      "lib/core/bubbles/agent_bubbles_settings_card.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit agent-bubbles",
        "// product decision, never auto-enabled from settings.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/bubbles/agent_bubbles_window.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit agent-bubbles window",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/l10n/tailnet_l10n.dart": [
        "// WIRING GATE: dormant, no callers wired; embedded tailnet strings; wire only behind an explicit embedded-Tailscale product decision, never auto-started.",
        "// Dormant-on-dormant imports stay verbatim; nothing calls this yet.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/screens/managed_server_installer_screen.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit managed-server",
        "// install decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/screens/server_maintenance_screen.dart": [
        "// WIRING GATE: dormant, no callers wired; server maintenance screen; wire only behind an explicit maintenance product decision with SSH host-key confirmation.",
        "// Dormant-on-dormant imports stay verbatim; nothing calls this yet.",
        "// Body diverged from v5.5.2 in integrate28 (a11y A1/A2, dead elapsed timer removed); re-pin hash on edit.",
      ],
      "lib/core/services/browser_view_dashboard_transport.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit host browser",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/cloud_machines_service.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit cloud-machines",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/desktop_local_runtime/ares_local_catalog.dart": [
        "// WIRING GATE: dormant, no callers wired; installer/supervisor",
        "// code touches Process/SSH, wire only behind explicit user",
        "// confirmation with host-key and sha256 verification.",
      ],
      "lib/core/services/desktop_local_runtime/desktop_local_runtime_platform.dart": [
        "// WIRING GATE: dormant, no callers wired; desktop local runtime platform; installer code touches Process/SSH, wire only behind explicit user confirmation with host-key and sha256 verification.",
        "// Dormant-on-dormant imports stay verbatim; nothing calls this yet.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/desktop_local_runtime/hermes_installer.dart": [
        "// WIRING GATE: dormant, no callers wired; installer/supervisor",
        "// code touches Process/SSH, wire only behind explicit user",
        "// confirmation with host-key and sha256 verification.",
      ],
      "lib/core/services/desktop_local_runtime/hermes_serve_supervisor.dart": [
        "// WIRING GATE: dormant, no callers wired; installer/supervisor",
        "// code touches Process/SSH, wire only behind explicit user",
        "// confirmation with host-key and sha256 verification.",
      ],
      "lib/core/services/gateway_audio_stream.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit streaming voice",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/genui_dashboard_transport.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit GenUI board transport",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/hermes_ssh_installer.dart": [
        "// WIRING GATE: dormant, no callers wired; installer/supervisor",
        "// code touches Process/SSH, wire only behind explicit user",
        "// confirmation with host-key and sha256 verification.",
      ],
      "lib/core/services/in_memory_audio_player.dart": [
        "// WIRING GATE: dormant, no callers wired; audio bytes must",
        "// never be written to disk or logged when this is wired.",
        "// Verbatim below this 5-line header; do not edit the body.",
      ],
      "lib/core/services/managed_server_installer.dart": [
        "// WIRING GATE: dormant, no callers wired; installer/supervisor",
        "// code touches Process/SSH, wire only behind explicit user",
        "// confirmation with host-key and sha256 verification.",
      ],
      "lib/core/services/model_booster_installer.dart": [
        "// WIRING GATE: dormant, no callers wired; installer/supervisor",
        "// code touches Process/SSH, wire only behind explicit user",
        "// confirmation with host-key and sha256 verification.",
      ],
      "lib/core/services/server_maintenance.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit server-maintenance",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/server_maintenance_diagnostics.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit server-maintenance diagnostics",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/streaming_stt_voice_adapter.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit streaming voice",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/core/services/streaming_tts_speaker.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit streaming voice",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/data/discover/directory_clients.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit discover directory clients",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/data/discover/discover_hub_client.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit discover directory clients",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/data/discover/plugin_catalog_client.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit discover directory clients",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/data/model_booster.dart": [
        "// Pause/resume toggles directly on tap, no confirmation,",
        "// exactly as upstream; never auto-started.",
        "// Verbatim below this 5-line header; do not edit the body.",
      ],
      "lib/nextgen/ui/agent_browser_annotate_strip.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit agent-browser annotate",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/ui/desktop_local_runtime_view.dart": [
        "// WIRING GATE: dormant, no callers wired; desktop local runtime view; wire only behind an explicit desktop local-runtime product decision.",
        "// Dormant-on-dormant imports stay verbatim; nothing calls this yet.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/ui/host_browser_image_viewer.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit host browser",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/ui/host_browser_page.dart": [
        "// WIRING GATE: dormant, no callers wired; wire only behind an explicit host browser",
        "// product decision, never auto-started.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/ui/model_booster_install_page.dart": [
        "// WIRING GATE: dormant, no callers wired; model booster install page; wire only behind an explicit install product decision with SSH host-key confirmation.",
        "// Dormant-on-dormant imports stay verbatim; nothing calls this yet.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/ui/model_booster_section.dart": [
        "// default-model and fallback sections, as upstream.",
        "// Never auto-started; hidden without the gateway plugin.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/ui/server_plugins_page.dart": [
        "// WIRING GATE: dormant, no callers wired; server plugins page; wire only behind an explicit plugins product decision.",
        "// Dormant-on-dormant imports stay verbatim; nothing calls this yet.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
      "lib/nextgen/ui/skate_game.dart": [
        "// Wait-state game only, opened by the user's tap;",
        "// never a blocking or auto-playing surface.",
        "// Body below is verbatim v5.5.2; do not edit without re-pinning.",
      ],
    };
    expect(expected, hasLength(38));
    for (final entry in expected.entries) {
      final lines = File(entry.key).readAsStringSync().split('\n');
      expect(lines.sublist(2, 5), entry.value, reason: entry.key);
    }
  });

  test('deps/l10n/CI guards: per-locale ceiling, SHA40 uses, dependabot', () {
    // Per-locale long-identical ceiling, exact measured values;
    // untranslated debt may only shrink per locale.
    const ceilings = <String, int>{
      'ar': 22,
      'de': 32,
      'es': 31,
      'fr': 51,
      'ja': 47,
      'ko': 48,
      'pl': 10,
      'pt': 56,
      'pt_BR': 55,
      'ru': 50,
      'uk': 28,
      'zh': 46,
      'zh_Hans': 46,
      'zh_Hant': 18,
    };
    Map<String, dynamic> arb(String locale) =>
        jsonDecode(_src('lib/l10n/app_$locale.arb')) as Map<String, dynamic>;
    final en = arb('en');
    var total = 0;
    for (final entry in ceilings.entries) {
      var count = 0;
      for (final e in arb(entry.key).entries) {
        if (e.key.startsWith('@')) continue;
        final english = en[e.key];
        if (english is String && e.value == english && english.length > 20) {
          count++;
        }
      }
      expect(count, lessThanOrEqualTo(entry.value), reason: entry.key);
      total += count;
    }
    expect(total, lessThanOrEqualTo(540));
    // Every workflow uses: is SHA40-pinned, exact count.
    var uses = 0;
    final sha40 = RegExp(r'uses:\s*\S+@[0-9a-f]{40}\s');
    for (final e in Directory('.github/workflows').listSync()) {
      if (e is! File || !e.path.endsWith('.yml')) continue;
      for (final line in e.readAsLinesSync()) {
        if (line.contains('uses:')) {
          uses++;
          expect(sha40.hasMatch(line), isTrue, reason: '${e.path}: $line');
        }
      }
    }
    // Integrate42: +1 upload-artifact for the APK size report.
    expect(uses, 86);
    // Dependabot excludes the cargokit build_tool on purpose:
    // its deps are pinned exact (bundle_tool_runner has no
    // pubspec.lock); integrate20 pin is authoritative.
    final dependabot = _src('.github/dependabot.yml');
    expect(dependabot, isNot(contains('build_tool')));
    expect(
      _count(dependabot, 'directory: "/rust_builder/cargokit/build_tool"'),
      0,
    );
    expect(_count(dependabot, 'directory: "/rust_builder"'), 1);
  });

  testWidgets('annotate targets render >=48dp (no compact density)', (
    tester,
  ) async {
    const pin = AnnotatePin(
      id: 'p1',
      number: 1,
      kind: AnnotatePinKind.area,
      rect: AnnotateRect(x: 0, y: 0, width: 10, height: 10),
      pageUrl: 'https://example.invalid/',
      pageTitle: 'fixture',
      note: 'note',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              AgentBrowserAnnotateBanner(
                pinCount: 1,
                atCap: false,
                supportsScreenshot: true,
                onDone: () {},
              ),
              AgentBrowserAnnotateStrip(
                pins: const [pin],
                busy: false,
                onTapPin: (_) {},
                onRemovePin: (_) {},
                onAddToChat: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    for (final key in const [
      'agent-browser-annotate-done',
      'agent-browser-annotate-add-to-chat',
      'agent-browser-pin-remove-1',
    ]) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
      if (key == 'agent-browser-pin-remove-1') {
        expect(size.width, greaterThanOrEqualTo(48), reason: key);
      }
    }
  });
}
