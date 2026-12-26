// Integrate23: dormant leaves leaf6 (lib missing 64 -> 58),
// wiring hydration3, parse tier9, a11y loading/liveRegion,
// linux publish split, exact rust_builder dev deps, l10n
// short-identical ceiling. Leaf bodies are text/hash pinned
// only: this test never imports a dormant leaf (coverage floor
// stays honest, dormancy stays provable).
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/models/gateway_approval.dart';
import 'package:hermes_android/core/render/catalog_install.dart';
import 'package:hermes_android/core/render/latex_math_preference.dart';
import 'package:hermes_android/core/services/gateway_handshake.dart';
import 'package:hermes_android/core/services/read_aloud_preference.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/core/services/session_housekeeping.dart';
import 'package:hermes_android/nextgen/data/sidebar_shortcuts.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

String _job(String workflow, String job) {
  final start = workflow.indexOf('\n  $job:\n');
  expect(start, greaterThanOrEqualTo(0), reason: job);
  final rest = workflow.substring(start + 1);
  final next = RegExp(r'\n  [a-z][a-z0-9-]*:\n').firstMatch(rest.substring(3));
  return next == null ? rest : rest.substring(0, next.start + 3);
}

class _SpoofChoice {
  @override
  String toString() => 'always';
}

void main() {
  test('dormant leaves verbatim below header, no callers (64 -> 58)', () {
    const expected = {
      'lib/core/l10n/tailnet_l10n.dart':
          '8b29949879efffac8e05062a5f07c167689b52f23c829450c357c3b6fe76a431',
      // integrate28 A1/A2 a11y divergence + dead elapsed timer
      // removed; hash refreshed exact.
      'lib/core/screens/server_maintenance_screen.dart':
          'cab07e0ed54d9518079c121cd29d9faf88b06a703b12b4c682e16e5418f8d7a7',
      'lib/nextgen/ui/model_booster_install_page.dart':
          'e7ab9508e6ff5836ed7028174422a63e580a3682564971455142b01751d9a92f',
      'lib/nextgen/ui/server_plugins_page.dart':
          '933eba47806ca5aa6b8a4ee085a6420107265ca651f9130b55e7862b39471116',
      'lib/core/services/desktop_local_runtime/desktop_local_runtime_platform.dart':
          '5c27acfa0fe5d8a03c75fe3a22baca5f00dffc0ee723a038d3c3384380f400f6',
      'lib/nextgen/ui/desktop_local_runtime_view.dart':
          'e73b1c395df412c213c015de67503fc949b09f22985a6b2c3f017e6aa018bc48',
    };
    expect(expected, hasLength(6));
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
    // No caller outside the leaves themselves: pin basenames and
    // every public symbol the leaves declare (a wired caller need
    // not name the file). Dormant-on-dormant imports inside the
    // batch stay verbatim and are skipped with the batch itself.
    const leafSymbols = {
      'TailnetAppLocalizations',
      'ServerMaintenanceScreen',
      'NgModelBoosterInstallPage',
      'NgServerPluginsPage',
      'DesktopHermesInstallPhase',
      'DesktopLocalHermesSnapshot',
      'LatestHermesVersionLookup',
      'DesktopLocalRuntimePlatform',
      'DesktopLocalRuntimeView',
      'DesktopLocalHermesService',
      'desktopHermesHealthProbe',
      'describeHermesServeError',
      'fetchLatestHermesRelease',
      'currentHermesHostOs',
      'defaultDesktopHermesPaths',
      'pickDesktopGgufFile',
    };
    final leafSources = expected.keys.map(_src).join('\n');
    for (final symbol in leafSymbols) {
      expect(
        RegExp('\\b$symbol\\b').hasMatch(leafSources),
        isTrue,
        reason: 'leafSymbols entry not declared by a leaf: $symbol',
      );
    }
    final basenames = expected.keys.map((p) => p.split('/').last).toSet();
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (expected.containsKey(entity.path)) continue;
      // Only generated localizations are skipped: a hand-written
      // file under lib/l10n/ must not smuggle a leaf export past
      // the pin.
      if (RegExp(
        r'^lib/l10n/app_localizations(_[a-z]{2}(_[A-Za-z]+)?)?\.dart$',
      ).hasMatch(entity.path)) {
        continue;
      }
      final content = entity.readAsStringSync();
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
    // Prerequisites only: SshTerminalDialog upstream params,
    // desktopHost field/parse, HostKeyInvalidManual as a mismatch
    // subtype (leaf switches fail closed), guardrail exemption.
    final dialog = _src('lib/core/workspace/ssh_terminal_dialog.dart');
    for (final param in const [
      'this.body,',
      'this.initialHost,',
      'this.initialPort,',
      'this.initialUser,',
      'this.initialPin,',
      'this.hostHelperText,',
      'this.fingerprintOptional = false,',
    ]) {
      expect(dialog, contains(param), reason: param);
    }
    expect(dialog, contains('Password is NEVER prefilled'));
    final platform = _src('lib/core/services/local_runtime_platform.dart');
    expect(platform, contains('this.desktopHost = false,'));
    expect(platform, contains("desktopHost: _lrFalse(map['desktopHost'])"));
    expect(
      _src('lib/core/services/ssh_host_key_trust.dart'),
      contains('final class HostKeyInvalidManual extends HostKeyMismatch'),
    );
    expect(
      _src('scripts/test_apk_update_guardrails.py'),
      contains(
        '"lib/core/services/desktop_local_runtime/'
        'desktop_local_runtime_platform.dart"',
      ),
    );
  });

  test('leaf ARB key-sets verbatim in all 15 locales (315 + 2)', () {
    // 315 keys counted from the verbatim leaf sources
    // (dot-accessed upstream keys missing locally) + 2 SSH dialog
    // prerequisite keys. Present in every locale; en key count
    // pins the total so a dropped or invented key turns red.
    const expectedKeys = {
      'maint_queue_badge_cancelled',
      'maint_queue_badge_expired',
      'maint_queue_badge_failed',
      'maint_queue_badge_running',
      'maint_queue_badge_waiting',
      'maint_queue_confirm_body',
      'maint_queue_confirm_cancel_body',
      'maint_queue_confirm_cancel_title',
      'maint_queue_confirm_title',
      'maint_queue_cta_cancel',
      'maint_queue_cta_run_when_idle',
      'maint_queue_details_state',
      'maint_queue_expires',
      'maint_queue_last_checked',
      'maint_queue_outcome_cancelled',
      'maint_queue_outcome_done',
      'maint_queue_outcome_expired',
      'maint_queue_outcome_failed',
      'maint_queue_running_body',
      'maint_queue_voice_checkbox',
      'maint_queue_waiting_body',
      'maint_queue_waiting_reason',
      'maint_queue_waiting_title',
      'maintenance_core_verified_awaiting_voice',
      'maintenance_title',
      'maintenance_ux_badge_awaiting_verify',
      'maintenance_ux_badge_blocked',
      'maintenance_ux_badge_busy',
      'maintenance_ux_badge_cancelled',
      'maintenance_ux_badge_checking',
      'maintenance_ux_badge_not_checked',
      'maintenance_ux_badge_prepared',
      'maintenance_ux_badge_ready_to_prepare',
      'maintenance_ux_badge_restart_required',
      'maintenance_ux_badge_rolled_back',
      'maintenance_ux_badge_uncertain',
      'maintenance_ux_badge_updated',
      'maintenance_ux_badge_voice_paused',
      'maintenance_ux_benefit',
      'maintenance_ux_confirm_activate',
      'maintenance_ux_confirm_apply',
      'maintenance_ux_confirm_cancel_voice',
      'maintenance_ux_confirm_inspect',
      'maintenance_ux_confirm_receipt',
      'maintenance_ux_confirm_reconcile_voice',
      'maintenance_ux_confirm_renew',
      'maintenance_ux_confirm_restart_old',
      'maintenance_ux_confirm_restore_voice',
      'maintenance_ux_confirm_rollback',
      'maintenance_ux_confirm_stage',
      'maintenance_ux_confirm_stage_voice',
      'maintenance_ux_confirm_target',
      'maintenance_ux_copy_diagnostic',
      'maintenance_ux_cta_cancel_voice',
      'maintenance_ux_cta_check',
      'maintenance_ux_cta_check_again',
      'maintenance_ux_cta_check_status',
      'maintenance_ux_cta_finish',
      'maintenance_ux_cta_install',
      'maintenance_ux_cta_prepare',
      'maintenance_ux_cta_prepare_voice',
      'maintenance_ux_cta_recheck',
      'maintenance_ux_cta_reconcile_voice',
      'maintenance_ux_cta_restart',
      'maintenance_ux_cta_restart_old',
      'maintenance_ux_cta_restore_voice',
      'maintenance_ux_cta_rollback',
      'maintenance_ux_details_action_id',
      'maintenance_ux_details_raw_code',
      'maintenance_ux_details_raw_state',
      'maintenance_ux_details_recovery',
      'maintenance_ux_details_title',
      'maintenance_ux_details_version',
      'maintenance_ux_diagnostic_copied',
      'maintenance_ux_err_auth_body',
      'maintenance_ux_err_auth_title',
      'maintenance_ux_err_blocked_body',
      'maintenance_ux_err_blocked_title',
      'maintenance_ux_err_connection_body_readonly',
      'maintenance_ux_err_connection_body_uncertain',
      'maintenance_ux_err_connection_title',
      'maintenance_ux_err_diff_release_body',
      'maintenance_ux_err_diff_release_title',
      'maintenance_ux_err_host_key_body',
      'maintenance_ux_err_host_key_changed_body',
      'maintenance_ux_err_host_key_gateway_body',
      'maintenance_ux_err_host_key_title',
      'maintenance_ux_err_invalid_ssh_body',
      'maintenance_ux_err_invalid_ssh_title',
      'maintenance_ux_err_malformed_body_readonly',
      'maintenance_ux_err_malformed_body_uncertain',
      'maintenance_ux_err_malformed_title',
      'maintenance_ux_err_missing_password_body',
      'maintenance_ux_err_missing_password_title',
      'maintenance_ux_err_stale_body',
      'maintenance_ux_err_stale_title',
      'maintenance_ux_err_target_changed_body',
      'maintenance_ux_err_target_changed_title',
      'maintenance_ux_err_timeout_body_readonly',
      'maintenance_ux_err_timeout_body_uncertain',
      'maintenance_ux_err_timeout_title',
      'maintenance_ux_err_unknown_body_readonly',
      'maintenance_ux_err_unknown_body_uncertain',
      'maintenance_ux_err_unknown_title',
      'maintenance_ux_err_unverified_body',
      'maintenance_ux_err_unverified_title',
      'maintenance_ux_err_voice_not_restored_body',
      'maintenance_ux_err_voice_not_restored_title',
      'maintenance_ux_err_wrong_host_body',
      'maintenance_ux_err_wrong_host_title',
      'maintenance_ux_how_it_works',
      'maintenance_ux_last_checked',
      'maintenance_ux_not_checked_hint',
      'maintenance_ux_phase_connecting',
      'maintenance_ux_phase_preparing',
      'maintenance_ux_phase_sending',
      'maintenance_ux_phase_verifying',
      'maintenance_ux_phase_waiting',
      'maintenance_ux_progress_step',
      'maintenance_ux_reason_baseline',
      'maintenance_ux_reason_busy',
      'maintenance_ux_reason_generic',
      'maintenance_ux_reason_lifecycle',
      'maintenance_ux_reason_other_gateway',
      'maintenance_ux_reason_restarting',
      'maintenance_ux_reason_unsupported_env',
      'maintenance_ux_reason_voice_unavail',
      'maintenance_ux_saved_record_banner',
      'maintenance_ux_ssh_body',
      'maintenance_ux_ssh_host_helper',
      'maintenance_ux_state_activated_body',
      'maintenance_ux_state_applied_body',
      'maintenance_ux_state_busy_body',
      'maintenance_ux_state_cancelled_body',
      'maintenance_ux_state_core_verified_voice_body',
      'maintenance_ux_state_pending_local_body',
      'maintenance_ux_state_ready_body',
      'maintenance_ux_state_ready_prepare_body',
      'maintenance_ux_state_ready_prepare_voice_body',
      'maintenance_ux_state_ready_voice_note',
      'maintenance_ux_state_refused_body',
      'maintenance_ux_state_rolled_back_running_body',
      'maintenance_ux_state_rolled_back_stopped_body',
      'maintenance_ux_state_staged_body',
      'maintenance_ux_state_staged_voice_note',
      'maintenance_ux_state_unknown_body',
      'maintenance_ux_state_unsupported_body',
      'maintenance_ux_state_voice_stopped_body',
      'maintenance_ux_step_check',
      'maintenance_ux_step_check_desc',
      'maintenance_ux_step_install',
      'maintenance_ux_step_install_desc',
      'maintenance_ux_step_prepare',
      'maintenance_ux_step_prepare_desc',
      'maintenance_ux_step_restart',
      'maintenance_ux_step_restart_desc',
      'maintenance_ux_step_restore_voice',
      'maintenance_ux_title',
      'maintenance_ux_trust_accept',
      'maintenance_ux_trust_body',
      'maintenance_ux_trust_note',
      'maintenance_ux_trust_title',
      'maintenance_voice_consent_checkbox',
      'maintenance_voice_paused',
      'ng_boosterhost_activate',
      'ng_boosterhost_activate_body',
      'ng_boosterhost_activate_title',
      'ng_boosterhost_card_body',
      'ng_boosterhost_check',
      'ng_boosterhost_done',
      'ng_boosterhost_err_busy',
      'ng_boosterhost_err_connect',
      'ng_boosterhost_err_details',
      'ng_boosterhost_err_enable',
      'ng_boosterhost_err_hermes',
      'ng_boosterhost_err_host_key',
      'ng_boosterhost_err_import',
      'ng_boosterhost_err_not_installed',
      'ng_boosterhost_err_other',
      'ng_boosterhost_err_receipt',
      'ng_boosterhost_err_settings',
      'ng_boosterhost_err_unreachable',
      'ng_boosterhost_install',
      'ng_boosterhost_installed',
      'ng_boosterhost_intro',
      'ng_boosterhost_main_model',
      'ng_boosterhost_mode',
      'ng_boosterhost_mode_active',
      'ng_boosterhost_no_rules',
      'ng_boosterhost_not_checked',
      'ng_boosterhost_not_installed',
      'ng_boosterhost_open',
      'ng_boosterhost_remove',
      'ng_boosterhost_remove_body',
      'ng_boosterhost_remove_title',
      'ng_boosterhost_rules',
      'ng_boosterhost_sched_loaded',
      'ng_boosterhost_sched_missing',
      'ng_boosterhost_sched_stopped',
      'ng_boosterhost_sched_unsupported',
      'ng_boosterhost_schedule',
      'ng_boosterhost_title',
      'ng_boosterhost_unmanaged',
      'ng_boosterhost_update',
      'ng_boosterhost_update_available',
      'ng_boosterhost_working',
      'ng_core_handoff_supported',
      'ng_core_handoff_title',
      'ng_core_handoff_unknown',
      'ng_core_handoff_update',
      'ng_desktop_local_account_label',
      'ng_desktop_local_action_activate',
      'ng_desktop_local_action_delete',
      'ng_desktop_local_action_download',
      'ng_desktop_local_action_eject',
      'ng_desktop_local_badge_computer',
      'ng_desktop_local_cancel_install',
      'ng_desktop_local_catalog_empty',
      'ng_desktop_local_catalog_engine_hint',
      'ng_desktop_local_catalog_section',
      'ng_desktop_local_checking',
      'ng_desktop_local_custom_models_section',
      'ng_desktop_local_delete_confirm',
      'ng_desktop_local_engine_install',
      'ng_desktop_local_engine_installed',
      'ng_desktop_local_engine_not_installed',
      'ng_desktop_local_error_crashed',
      'ng_desktop_local_error_exited',
      'ng_desktop_local_error_health_timeout',
      'ng_desktop_local_error_not_installed',
      'ng_desktop_local_error_spawn_failed',
      'ng_desktop_local_hardware_ram',
      'ng_desktop_local_hardware_title',
      'ng_desktop_local_hardware_unified',
      'ng_desktop_local_hardware_vram',
      'ng_desktop_local_hermes_section',
      'ng_desktop_local_hf_files_title',
      'ng_desktop_local_hf_hint',
      'ng_desktop_local_hf_no_files',
      'ng_desktop_local_hf_no_results',
      'ng_desktop_local_hf_search',
      'ng_desktop_local_hf_section',
      'ng_desktop_local_install',
      'ng_desktop_local_install_failed',
      'ng_desktop_local_install_failed_code',
      'ng_desktop_local_installed_unknown',
      'ng_desktop_local_installed_version',
      'ng_desktop_local_installing',
      'ng_desktop_local_job_paused',
      'ng_desktop_local_log_copied',
      'ng_desktop_local_log_empty',
      'ng_desktop_local_log_install_tab',
      'ng_desktop_local_log_server_tab',
      'ng_desktop_local_log_title',
      'ng_desktop_local_models_section',
      'ng_desktop_local_models_start_hint',
      'ng_desktop_local_models_unavailable',
      'ng_desktop_local_not_installed',
      'ng_desktop_local_not_installed_body',
      'ng_desktop_local_notice',
      'ng_desktop_local_phone_chat',
      'ng_desktop_local_phone_ram',
      'ng_desktop_local_phone_section',
      'ng_desktop_local_phone_tools',
      'ng_desktop_local_pill_active',
      'ng_desktop_local_pill_downloaded',
      'ng_desktop_local_pill_fits_gpu',
      'ng_desktop_local_pill_loaded',
      'ng_desktop_local_pill_needs_engine',
      'ng_desktop_local_pill_needs_ram',
      'ng_desktop_local_pill_recommended',
      'ng_desktop_local_pill_too_big',
      'ng_desktop_local_pill_vision',
      'ng_desktop_local_restart_pending',
      'ng_desktop_local_restart_update',
      'ng_desktop_local_retry_install',
      'ng_desktop_local_running_on_port',
      'ng_desktop_local_server_running',
      'ng_desktop_local_server_start',
      'ng_desktop_local_server_stop',
      'ng_desktop_local_server_stopped',
      'ng_desktop_local_sideload_button',
      'ng_desktop_local_sideload_subtitle',
      'ng_desktop_local_sideload_success',
      'ng_desktop_local_sideload_title',
      'ng_desktop_local_update',
      'ng_desktop_local_update_available',
      'ng_desktop_local_updating',
      'ng_desktop_local_use_this_computer',
      'ng_desktop_local_view_log',
      'ng_local_already_downloading',
      'ng_local_downloading',
      'ng_server_plugins_also_needed',
      'ng_server_plugins_camofox_for',
      'ng_server_plugins_camofox_note',
      'ng_server_plugins_confirm_body',
      'ng_server_plugins_confirm_title',
      'ng_server_plugins_connector_for',
      'ng_server_plugins_connector_note',
      'ng_server_plugins_enable',
      'ng_server_plugins_host_browser_for',
      'ng_server_plugins_installed',
      'ng_server_plugins_intro',
      'ng_server_plugins_mobile_push_for',
      'ng_server_plugins_mobile_push_note',
      'ng_server_plugins_phone_for',
      'ng_server_plugins_phone_note',
      'ng_server_plugins_relay_for',
      'ng_server_plugins_relay_note',
      'ng_server_plugins_restart_note',
      'ng_server_plugins_state_missing',
      'ng_server_plugins_state_off',
      'ng_server_plugins_state_on',
      'ng_server_plugins_title',
      'ng_server_plugins_unavailable',
      'rel_ops_term_ssh_fingerprint_auto_helper',
      'rel_ops_term_ssh_fingerprint_optional',
    };
    expect(expectedKeys, hasLength(317));
    const locales = [
      'ar',
      'de',
      'en',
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
    ];
    for (final locale in locales) {
      final arb =
          jsonDecode(_src('lib/l10n/app_$locale.arb')) as Map<String, dynamic>;
      final keys = arb.keys.where((k) => !k.startsWith('@')).toSet();
      // 5156 keys: the integrate26 chat-toolbar mount (and
      // its 2 keys) was deferred in the PR24 fix, so the
      // count stays at the pre-toolbar baseline.
      expect(keys, hasLength(5156), reason: locale);
      expect(keys.containsAll(expectedKeys), isTrue, reason: locale);
    }
  });

  test('wiring hydration3: stored choices survive load', () async {
    SharedPreferences.setMockInitialValues({
      LatexMathPreference.storageKey: false,
      ReadAloudPreferenceStore.segmentsStorageKey: false,
      ReadAloudPreferenceStore.highlightStorageKey: false,
      ngSidebarShortcutsKey: ['kanban', 'models', 'skills', 'memory'],
    });
    final prefs = await SharedPreferences.getInstance();
    NextGenPreferences.load(prefs);
    expect(latexMathTypesetting.value, isFalse);
    expect(readAloudSegmentsEnabled.value, isFalse);
    expect(readAloudHighlightEnabled.value, isFalse);
    expect(nextGenSidebarShortcuts.value, [
      NgSidebarShortcut.kanban,
      NgSidebarShortcut.models,
      NgSidebarShortcut.skills,
      NgSidebarShortcut.memory,
    ]);
    // Defaults unchanged when nothing is stored.
    SharedPreferences.setMockInitialValues({});
    final empty = await SharedPreferences.getInstance();
    NextGenPreferences.load(empty);
    expect(latexMathTypesetting.value, isTrue);
    expect(readAloudSegmentsEnabled.value, isTrue);
    expect(readAloudHighlightEnabled.value, isTrue);
    expect(nextGenSidebarShortcuts.value, ngDefaultSidebarShortcuts);
  });

  test('parse tier9 F1: classic approval decline variant/flag/toString', () {
    for (final variant in [' Always ', 'SESSION', 'once ', ' Deny']) {
      expect(
        () => GatewayApprovalRequest.fromEventData({
          'command': 'ls',
          'choices': [variant],
        }),
        throwsA(isA<GatewayApprovalPlanError>()),
        reason: variant,
      );
      expect(
        () => GatewayApprovalRequest.fromEventData({
          'command': 'ls',
          'choices': ['once', variant],
        }),
        throwsA(isA<GatewayApprovalPlanError>()),
        reason: variant,
      );
    }
    for (final flag in ['smart_denied', 'allow_permanent']) {
      for (final bad in ['true', 'false', 0, 1, null]) {
        expect(
          () => GatewayApprovalRequest.fromEventData({
            'command': 'ls',
            flag: bad,
            'choices': ['once', 'deny'],
          }),
          throwsA(isA<GatewayApprovalPlanError>()),
          reason: '$flag=$bad',
        );
      }
    }
    expect(
      () => GatewayApprovalRequest.fromEventData({
        'command': 'ls',
        'choices': [_SpoofChoice()],
      }),
      throwsA(isA<GatewayApprovalPlanError>()),
    );
    // Exact choices and unknown non-variant strings still parse.
    final exact = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'allow_permanent': true,
      'choices': ['once', 'deny'],
    });
    expect(exact.choices, [
      GatewayApprovalChoice.once,
      GatewayApprovalChoice.deny,
    ]);
    final unknown = GatewayApprovalRequest.fromEventData({
      'command': 'ls',
      'allow_permanent': false,
      'choices': ['bogus'],
    });
    expect(unknown.choices, [
      GatewayApprovalChoice.once,
      GatewayApprovalChoice.session,
      GatewayApprovalChoice.deny,
    ]);
  });

  test('parse tier9 F2: authority finite cap handshake/housekeeping/'
      '_rwInt/catalog', () {
    for (final bad in [double.infinity, double.nan, 9007199254740992.0]) {
      final runtime = RuntimeDescription.tryParse({
        'capabilities': ['plugin-rpc-v1'],
        'authority_epoch': bad,
      });
      expect(runtime?.authorityEpoch, 0, reason: '$bad');
      final snapshot = SessionReplaySnapshot.tryParse({
        'session_id': 's1',
        'latest_seq': bad,
      });
      expect(snapshot?.latestSeq, 0, reason: '$bad');
      final stats = SessionStoreStats.fromJson({
        'total': bad,
        'by_source': {'cli': bad, 'web': 3},
      });
      expect(stats.total, 0, reason: '$bad');
      expect(stats.bySource, {'web': 3}, reason: '$bad');
      final imported = SessionImportResult.fromJson({
        'imported': bad,
        'revision': bad,
      });
      expect(imported.imported, 0, reason: '$bad');
      expect(imported.revision, isNull, reason: '$bad');
      final room = RoomSummary.fromJson({
        'room_id': 'r1',
        'revision': bad,
        'latest_seq': bad,
      });
      expect(room.revision, 0, reason: '$bad');
      expect(room.latestSeq, isNull, reason: '$bad');
      expect(
        CatalogOperation.parse({
          'op_id': 'op1',
          'seq': bad,
          'targets': [
            {
              'name': 'blender',
              'kind': 'plugin',
              'action': 'install',
              'state': 'pending',
              'display': 'Blender',
              'target_profile': 'work',
            },
          ],
        }),
        isNull,
        reason: '$bad',
      );
    }
    // In-range authority values still parse exactly.
    expect(
      RuntimeDescription.tryParse({
        'capabilities': ['plugin-rpc-v1'],
        'authority_epoch': 9007199254740991,
      })?.authorityEpoch,
      9007199254740991,
    );
    expect(RoomSummary.fromJson({'room_id': 'r1', 'revision': 7}).revision, 7);
    expect(
      CatalogOperation.parse({
        'op_id': 'op1',
        'seq': 7,
        'targets': [
          {
            'name': 'blender',
            'kind': 'plugin',
            'action': 'install',
            'state': 'pending',
            'display': 'Blender',
            'target_profile': 'work',
          },
        ],
      })?.seq,
      7,
    );
  });

  test('parse tier9 F4: AgentPolicy fail-closed', () async {
    Future<AgentPolicy> policy(Object config) {
      final admin = CapabilityAdmin(
        rest: (method, path, {query, body, timeout}) async =>
            CapabilityResponse(
              200,
              config is String ? config : jsonEncode(config),
            ),
      );
      return admin.agentPolicy();
    }

    // 1e999 is how a non-finite timeout arrives over JSON.
    final bad = await policy(
      jsonEncode({
        'approvals': {'mode': 'smart', 'timeout': 0},
        'command_allowlist': [
          'ls',
          42,
          true,
          {'cmd': 'rm'},
          '',
          '  ',
          'git status',
        ],
        'checkpoints': {'enabled': true, 'max_snapshots': -5},
        'browser': {'allow_private_urls': 'true', 'use_real_profile': 1},
      }).replaceFirst('"timeout":0', '"timeout":1e999'),
    );
    expect(bad.approvalTimeout, 60);
    expect(bad.checkpointLimit, 20);
    expect(bad.allowlist, ['ls', 'git status']);
    expect(bad.browserPrivateUrls, isFalse);
    expect(bad.realBrowserProfile, isFalse);

    final good = await policy({
      'approvals': {'mode': 'manual', 'timeout': 120},
      'command_allowlist': ['ls'],
      'checkpoints': {'enabled': false, 'max_snapshots': 5},
      'browser': {'allow_private_urls': true, 'use_real_profile': false},
    });
    expect(good.approvalTimeout, 120);
    expect(good.checkpointLimit, 5);
    expect(good.allowlist, ['ls']);
    expect(good.browserPrivateUrls, isTrue);
  });

  test('a11y loading label + liveRegion pin count, no new ARB', () {
    // Exact per-file counts [semanticsLabel, liveRegion]. Revise
    // audit: +28 Linear +2 Circular loading labels (connection
    // Circular x3 already landed in integrate23) and +27
    // liveRegion, all reusing the existing `loading` string (en
    // ARB key count 5156 pinned above: zero new ARB). Deferred 1:
    // nous portal_unavailable liveRegion -- _section renders it
    // once per section (portal/usage/models), so a liveRegion
    // there would announce the identical text up to 3x; its
    // Linear loading label is done. Accessor per site follows
    // the enclosing build (context.l10n only where that build
    // already resolves it, sharedL10n / shared var elsewhere).
    const sites = <String, List<int>>{
      'lib/core/presentation/radio.dart': [0, 2],
      'lib/core/preview/chat_preview.dart': [0, 1],
      'lib/core/render/rich_transcript.dart': [0, 1],
      'lib/core/screens/assets_screen.dart': [1, 1],
      'lib/core/screens/bot_profile_forms.dart': [1, 2],
      'lib/core/screens/fleet_managed_ssh_screen.dart': [1, 1],
      'lib/core/screens/fleet_ssh_screen.dart': [0, 1],
      'lib/core/screens/fleet_updates_screen.dart': [1, 0],
      'lib/core/screens/fleet_webapp_screen.dart': [1, 1],
      'lib/core/screens/gateway_queue_screen.dart': [1, 1],
      'lib/core/screens/memory_screen.dart': [2, 1],
      'lib/core/screens/model_admin_screen.dart': [0, 2],
      'lib/core/screens/model_picker_settings_screen.dart': [1, 0],
      'lib/core/screens/nous_portal_screen.dart': [1, 0],
      'lib/core/screens/profile_admin_panel.dart': [1, 1],
      'lib/core/screens/profile_bundle_screen.dart': [1, 1],
      'lib/core/screens/profile_transfer_screen.dart': [1, 1],
      'lib/core/screens/provider_browser_oauth_screen.dart': [1, 1],
      'lib/core/screens/provider_oauth_screen.dart': [2, 2],
      'lib/core/screens/provider_usage_screen.dart': [2, 2],
      'lib/core/screens/skills_screen.dart': [1, 1],
      'lib/core/widgets/attachment_draft_tile.dart': [2, 0],
      'lib/core/widgets/attachment_preview_dialog.dart': [1, 1],
      'lib/core/widgets/auxiliary_models.dart': [1, 1],
      'lib/core/widgets/bot_desktop_viewer.dart': [1, 1],
      'lib/core/widgets/config_backup_card.dart': [1, 0],
      'lib/core/widgets/connection_editor_dialogs.dart': [4, 3],
      'lib/core/widgets/cron_model_picker.dart': [1, 1],
      'lib/core/widgets/delegated_task_timeline.dart': [1, 0],
      'lib/core/widgets/fallback_models.dart': [2, 4],
      'lib/core/widgets/gateway_activity_card.dart': [2, 0],
      'lib/core/widgets/gateway_insight_card.dart': [1, 0],
      'lib/core/widgets/git_review_pane.dart': [1, 1],
      'lib/core/widgets/mobile_push_settings.dart': [1, 2],
      'lib/core/widgets/projects_root_settings_card.dart': [1, 0],
      'lib/core/widgets/server_profile_sheet.dart': [0, 1],
      'lib/core/widgets/session_files_view.dart': [1, 1],
      'lib/core/widgets/tailnet_connection_card.dart': [1, 0],
      'lib/core/workspace/parallel_workspace.dart': [1, 0],
      'lib/core/workspace/terminal_page.dart': [1, 1],
    };
    var labels = 0;
    var live = 0;
    for (final entry in sites.entries) {
      final content = _src(entry.key);
      expect(
        _count(content, 'semanticsLabel:'),
        entry.value[0],
        reason: '${entry.key} semanticsLabel',
      );
      expect(
        _count(content, 'liveRegion: true'),
        entry.value[1],
        reason: '${entry.key} liveRegion',
      );
      labels += entry.value[0];
      live += entry.value[1];
    }
    // Integrate27 B: chat_preview + fleet_ssh bars excluded
    // as decorative twins, their loading labels removed.
    expect(labels, 43);
    expect(live, 40);
  });

  test('linux split, exact deps, locks byte-identical', () {
    final release = _src('.github/workflows/release.yml');
    final linux = _job(release, 'linux');
    expect(linux, contains('contents: read'));
    expect(linux, isNot(contains('contents: write')));
    expect(linux, contains('actions/checkout'));
    expect(linux, isNot(contains('gh release upload')));
    final publishLinux = _job(release, 'publish-linux');
    expect(publishLinux, contains('contents: write'));
    expect(publishLinux, contains('needs: [linux]'));
    expect(publishLinux, contains("startsWith(github.ref, 'refs/tags/v')"));
    expect(publishLinux, isNot(contains('actions/checkout')));
    expect(publishLinux, isNot(contains('scripts/')));
    expect(publishLinux, isNot(contains('flutter ')));
    expect(publishLinux, contains('name: ares-linux-x86_64'));
    expect(publishLinux, contains('gh release upload'));
    // Write lines in release.yml: publish + publish-linux only.
    expect(_count(release, 'contents: write'), 2);

    final builder = _src('rust_builder/pubspec.yaml');
    expect(builder, contains('ffigen: 20.1.1'));
    expect(builder, contains('flutter_lints: 2.0.0'));
    expect(builder, isNot(contains('^')));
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

  test('l10n short-identical ceiling ratchet', () {
    // Short (<=20 chars) strings still identical to English across
    // the 14 non-en locales: untranslated debt may only shrink.
    // Ceiling measured at integrate23 after the leaf ARB batch.
    const ceiling = 1316;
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
            english.length <= 20) {
          total++;
        }
      }
    }
    expect(total, lessThanOrEqualTo(ceiling));
    expect(total, greaterThan(0));
  });
}
