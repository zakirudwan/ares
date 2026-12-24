// NextGen settings: the gateway you're signed in to (with Kyllene's staged
// connection check), saved gateways, appearance, and the NextGen switch.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/parked_automotive.dart';
import '../../core/models/connection.dart';
import '../../core/screens/model_picker_settings_screen.dart';
import '../../core/screens/settings_screen.dart';
import '../../core/settings/settings_browser.dart';
import '../../core/services/notification_prefs.dart';
import '../../core/services/session_source_filter_preference.dart';
import '../../core/widgets/completion_sound_settings.dart';
import '../../core/services/android_auto_notifications.dart';
import '../../core/widgets/read_aloud_settings_card.dart';
import '../../core/utils/platform_capabilities.dart';
import '../../core/services/turn_notification_service.dart';
import '../../core/services/hermes_sign_in.dart';
import '../../core/services/server_profile_switcher.dart';
import '../../core/widgets/server_profile_sheet.dart';
import '../data/connection_check.dart';
import '../../core/widgets/gateway_wake_controls.dart';
import '../../core/services/tailnet_native.dart' show tailnetNativeBuildEnabled;
import '../../core/services/tailnet_runtime.dart';
import '../../core/widgets/tailnet_connection_card.dart';
import '../../core/widgets/voice_live_controls.dart';
import '../nextgen_preferences.dart';
import '../theme/nextgen_theme.dart';
import '../../core/services/local_runtime_platform.dart';
import '../../core/services/phone_use_platform.dart';
import '../data/local_background_controller.dart';
import 'cloud_providers_page.dart';
import 'local_runtime_screen.dart';
import 'mobile_connector_card.dart';
import 'phone_use_settings.dart';
import 'models_page.dart';
import '../../src/rust/api/settings_page.dart' as rust_sp;
import 'nextgen_scope.dart';
import 'render_settings.dart';
import 'widgets.dart';
import '../nextgen_l10n.dart';
import '../../core/widgets/a11y_controls.dart';
import 'icon_scale_setting.dart';
import 'kanban_block_notice_settings.dart';
import 'verbose_mode_settings.dart';
import 'reply_bubbles_setting.dart';
import 'sidebar_attention_first_settings.dart';
import 'android_auto_settings.dart';
import 'push_previews_settings.dart';

final class _SpPlanError extends StateError {
  _SpPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _spBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _SpPlanError('settings_page plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _spCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _SpPlanError('settings_page plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _SpPlanError(
      'settings_page plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

int _spCodeSet(Object Function() call, Set<int> allowed) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _SpPlanError('settings_page plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (!allowed.contains(code)) {
    throw _SpPlanError('settings_page plan decline/out-of-set: $code');
  }
  return code;
}

/// Header semantics with the original-case label (WCAG 1.3.1).
Widget _ngHeaderText(String text, TextStyle style) => Semantics(
  header: true,
  label: text,
  child: ExcludeSemantics(child: Text(text, style: style)),
);

class NgSettingsPage extends StatefulWidget {
  const NgSettingsPage({
    super.key,
    this.initialCategory,
    this.initialTarget,
    this.localBackground,
  });
  final SettingsCategory? initialCategory;
  final String? initialTarget;

  /// Overrides [LocalCloudBackgroundController.instance] (tests).
  final LocalCloudBackgroundController? localBackground;

  @override
  State<NgSettingsPage> createState() => _NgSettingsPageState();
}

class _NgSettingsPageState extends State<NgSettingsPage> {
  ConnectionReport? _report;
  bool _checking = false;
  String? _signedInAs;
  Object? _owner;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final gateway = NgScope.of(context).gateway;
    if (identical(_owner, gateway)) return;
    final localCtrl =
        NgScope.of(context).localRuntime ?? LocalRuntimeController.instance;
    final background =
        widget.localBackground ?? LocalCloudBackgroundController.instance;
    final refreshLocal = _spBool(
      () => rust_sp.spRefreshLocal(
        build: isLocalRuntimeBuild,
        hasRuntime: NgScope.of(context).localRuntime != null,
        initialized: localCtrl.initialized,
      ),
    );
    final loadBackground = _spBool(
      () => rust_sp.spLoadBackground(
        build: isLocalRuntimeBuild,
        hasRuntime: NgScope.of(context).localRuntime != null,
        loaded: background.loaded,
        busy: background.busy,
      ),
    );
    _owner = gateway;
    _generation++;
    _signedInAs = null;
    _report = null;
    _checking = false;
    if (refreshLocal) unawaited(localCtrl.refresh());
    if (loadBackground) unawaited(background.load());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_spBool(
        () => rust_sp.spMountedSame(
          mounted: mounted,
          same: identical(_owner, gateway),
        ),
      )) {
        _loadMe();
      }
    });
  }

  Future<void> _loadMe() async {
    final gateway = NgScope.of(context).gateway;
    final generation = _generation;
    final refreshMask = _spCodeSet(
      () => rust_sp.spRefreshMask(
        parked: isParkedAutomotive,
        connected: gateway.state.isConnected,
      ),
      const {0, 1, 3},
    );
    if (refreshMask & 1 != 0) unawaited(gateway.voiceLiveMode.refresh());
    if (refreshMask & 2 != 0) {
      unawaited(gateway.wakeWord.refreshStatus());
      unawaited(gateway.wakeWord.refreshClientInputDevices());
    }
    try {
      final res = await gateway.dashboard.apiRequest('GET', 'auth/me');
      if (_spBool(
        () => rust_sp.spAdoptAuth(
          statusCode: res.statusCode,
          mounted: mounted,
          generation: generation,
          current: _generation,
        ),
      )) {
        final user = AuthUser.fromJson(
          Map<String, dynamic>.from(jsonDecode(res.body) as Map),
        );
        setState(() => _signedInAs = user.label);
      }
    } on _SpPlanError {
      rethrow;
    } catch (_) {
      // Shown as unknown.
    }
  }

  Future<void> _check() async {
    final conn = NgScope.of(context).connection;
    final generation = _generation;
    setState(() {
      _checking = true;
      _report = null;
    });
    final ConnectionReport report;
    try {
      report = await runConnectionCheck(
        conn,
        onProgress: (r) {
          if (_spBool(
            () => rust_sp.spMountedSame(
              mounted: mounted,
              same: generation == _generation,
            ),
          )) {
            setState(() => _report = r);
          }
        },
      );
    } on _SpPlanError {
      if (mounted && generation == _generation) {
        setState(() => _checking = false);
      }
      rethrow;
    } on ConnectionCheckPlanError {
      if (mounted && generation == _generation) {
        setState(() => _checking = false);
      }
      rethrow;
    }
    final bool abortStale;
    try {
      abortStale = _spBool(
        () => rust_sp.spAbortStale(
          mounted: mounted,
          generation: generation,
          current: _generation,
        ),
      );
    } on _SpPlanError {
      if (mounted && generation == _generation) {
        setState(() => _checking = false);
      }
      rethrow;
    }
    if (abortStale) {
      if (mounted && generation == _generation) {
        setState(() => _checking = false);
      }
      return;
    }
    setState(() {
      _checking = false;
      _report = report;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = NgScope.of(context);
    final conn = scope.connection;
    return ListenableBuilder(
      listenable: NextGenLook.instance,
      builder: (context, _) {
        final c = NgColors.of(context);
        final look = NextGenLook.instance;
        final brightness = Theme.of(context).brightness;
        return SettingsScreen(
          connection: conn,
          dashboardClient: scope.gateway.dashboard,
          connectionManager: scope.connManager,
          initialCategory: widget.initialCategory,
          initialTarget: widget.initialTarget,
          extraItems: [
            SettingsItem(
              id: 'ng.theme',
              category: SettingsCategory.appearance,
              title: (l) => l.ng_theme,
              summary: (l) =>
                  '${l.ng_theme}: ${switch (look.themeMode) {
                    ThemeMode.light => l.ng_light,
                    ThemeMode.dark => l.ng_dark,
                    ThemeMode.system => l.ng_system,
                  }}',
              builder: (_) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NgSectionLabel(ngL.ng_appearance),
                  NgCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ngHeaderText(
                          ngL.ng_theme,
                          NgType.label.copyWith(color: c.text2),
                        ),
                        const SizedBox(height: 8),
                        SegmentedButton<ThemeMode>(
                          key: const ValueKey('ng-theme-mode'),
                          showSelectedIcon: false,
                          // tapTargetSize.padded is the mechanism
                          // SegmentedButton actually forwards
                          // (minimumSize is dropped in Flutter 3.44);
                          // minimumSize 48x48 stays as the stated
                          // floor if that changes, as on the bots tabs.
                          style: const ButtonStyle(
                            minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                            tapTargetSize: MaterialTapTargetSize.padded,
                          ),
                          segments: [
                            ButtonSegment(
                              value: ThemeMode.system,
                              label: Text(ngL.ng_system),
                            ),
                            ButtonSegment(
                              value: ThemeMode.light,
                              label: Text(ngL.ng_light),
                            ),
                            ButtonSegment(
                              value: ThemeMode.dark,
                              label: Text(ngL.ng_dark),
                            ),
                          ],
                          selected: {look.themeMode},
                          onSelectionChanged: (m) =>
                              NextGenPreferences.setThemeMode(
                                scope.prefs,
                                m.single,
                              ),
                        ),
                        const SizedBox(height: 18),
                        _ngHeaderText(
                          ngL.ng_accent,
                          NgType.label.copyWith(color: c.text2),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final a in NgAccent.values)
                              MergeSemantics(
                                child: Semantics(
                                  selected: a == look.accent,
                                  child: IconButton(
                                    tooltip: switch (a) {
                                      NgAccent.blue => ngL.theme_palette_blue,
                                      NgAccent.violet =>
                                        ngL.theme_palette_purple,
                                      NgAccent.green => ngL.theme_palette_green,
                                      NgAccent.orange =>
                                        ngL.theme_palette_orange,
                                      NgAccent.pink => ngL.theme_palette_pink,
                                      NgAccent.teal => ngL.theme_palette_teal,
                                    },
                                    constraints: const BoxConstraints(
                                      minWidth: 48,
                                      minHeight: 48,
                                    ),
                                    onPressed: () =>
                                        NextGenPreferences.setAccent(
                                          scope.prefs,
                                          a,
                                        ),
                                    icon: CircleAvatar(
                                      radius: 18,
                                      backgroundColor: ngAccentSwatch(
                                        a,
                                        brightness,
                                      ),
                                      child: a == look.accent
                                          ? Icon(
                                              Icons.check,
                                              size: 18,
                                              color: c.onAccent,
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        A11ySwitchTile(
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(ngL.ng_pure_black),
                            subtitle: Text(
                              ngL.ng_dark_theme_uses_true_black_oled,
                            ),
                            value: look.pureBlack,
                            onChanged: (v) =>
                                NextGenPreferences.setPureBlack(scope.prefs, v),
                          ),
                        ),
                        A11ySwitchTile(
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(ngL.ng_glow),
                            subtitle: Text(
                              ngL.ng_soft_accent_light_behind_each_screen,
                            ),
                            value: look.glow,
                            onChanged: (v) =>
                                NextGenPreferences.setGlow(scope.prefs, v),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SettingsItem(
              id: 'ng.scaleIcons',
              category: SettingsCategory.appearance,
              title: (l) => l.ng_shell_scale_icons,
              summary: (l) => l.ng_shell_scale_icons_hint,
              builder: (_) => NgIconScaleSetting(prefs: scope.prefs),
            ),
            SettingsItem(
              id: 'ng.wheelModelPicker',
              category: SettingsCategory.appearance,
              title: (l) => l.ng_wheel_model_picker,
              summary: (l) => l.ng_wheel_model_picker_summary,
              builder: (_) => NgCard(
                padding: EdgeInsets.zero,
                child: SwitchListTile.adaptive(
                  key: const ValueKey('ng-wheel-model-picker-setting'),
                  contentPadding: const EdgeInsets.fromLTRB(16, 4, 10, 4),
                  title: Text(
                    ngL.ng_wheel_model_picker,
                    style: NgType.body.copyWith(color: c.text),
                  ),
                  subtitle: Text(
                    ngL.ng_wheel_model_picker_summary,
                    style: NgType.bodySmall.copyWith(color: c.text3),
                  ),
                  value: _spBool(
                    () => rust_sp.spWheelDefault(
                      hasValue:
                          scope.prefs.getBool(
                            NextGenPreferences.wheelModelPickerKey,
                          ) !=
                          null,
                      value:
                          scope.prefs.getBool(
                            NextGenPreferences.wheelModelPickerKey,
                          ) ??
                          false,
                    ),
                  ),
                  onChanged: (value) async {
                    await NextGenPreferences.setWheelModelPicker(
                      scope.prefs,
                      value,
                    );
                    if (mounted) setState(() {});
                  },
                ),
              ),
            ),
            ngSeparateReplyBubblesSettingsItem(scope.prefs),
            // Integrate26: NgChatToolbarSettingsCard mount deferred
            // until its chat_view consumer lands; mounting switches
            // that only store a choice would promise an effect that
            // does not happen yet. Leaf stays dormant.
            ngKanbanBlockNoticeSettingsItem(scope.prefs),
            ngVerboseModeSettingsItem(scope.prefs),
            ngSidebarAttentionFirstSettingsItem(scope.prefs),
            SettingsItem(
              id: 'ng.chat.reopen',
              category: SettingsCategory.chat,
              title: (l) => l.settings_reopen_chat,
              builder: (_) => Card(
                child: A11ySwitchTile(
                  child: SwitchListTile(
                    key: const ValueKey('ng-reopen-chat'),
                    title: Text(ngL.settings_reopen_chat),
                    subtitle: Text(ngL.settings_reopen_chat_hint),
                    value: NextGenPreferences.reopenLastChat(scope.prefs),
                    onChanged: (value) async {
                      await scope.prefs.setBool(
                        NextGenPreferences.reopenKey,
                        value,
                      );
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              ),
            ),
            SettingsItem(
              id: 'ng.chat.typesetMaths',
              category: SettingsCategory.chat,
              title: (l) => l.ng_render_typeset_maths,
              builder: (_) => NgTypesetMathsSetting(prefs: scope.prefs),
            ),
            SettingsItem(
              id: 'ng.chat.sessionSources',
              category: SettingsCategory.chat,
              title: (l) => l.session_sources,
              terms: (l) =>
                  '${l.session_sources} ${l.telegram_messages} '
                  '${l.whatsapp_messages} ${l.discord_chats} '
                  '${l.slack_chats} ${l.signal_messages} '
                  '${l.command_line_chats} ${l.scheduled_tasks}',
              builder: (_) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NgSectionLabel(ngL.session_sources),
                  _SessionSourcesFilter(
                    preferences: scope.prefs,
                    connectionId: connectionProfileScopeKey(
                      conn.id,
                      conn.gatewayProfile,
                    ),
                  ),
                ],
              ),
            ),
            SettingsItem(
              id: 'ng.chat.sessionLinks',
              category: SettingsCategory.chat,
              title: (l) => l.ng_render_session_links,
              builder: (_) => NgSessionLinksSetting(prefs: scope.prefs),
            ),
            SettingsItem(
              id: 'ng.chat.allowedPrivateHosts',
              category: SettingsCategory.chat,
              title: (l) => l.ng_allowed_private_hosts,
              builder: (_) => NgAllowedPrivateHostsSetting(prefs: scope.prefs),
            ),
            SettingsItem(
              id: 'ng.notifications',
              category: SettingsCategory.notifications,
              title: (l) => l.ng_notifications,
              terms: ngPushPreviewTerms,
              // The NextGen notification panel lost its mount when settings
              // moved into scoped categories (only Classic registered one).
              builder: (_) => const NgNotificationSettings(),
            ),
            // Integrate25: Android Auto switch, only on builds
            // carrying the extensions (available); default ON.
            if (AndroidAutoNotifications.available)
              SettingsItem(
                id: 'ng.notifications.androidAuto',
                category: SettingsCategory.notifications,
                title: (l) => l.ng_auto_notifications_title,
                builder: (_) => AndroidAutoNotificationsSettingsCard(
                  preferences: scope.prefs,
                ),
              ),
            // Integrate25: read-aloud card, one mount in
            // Settings > Voice. Its segment-caption consumer is
            // still dormant; the switches only store the choice.
            SettingsItem(
              id: 'ng.voice.readAloud',
              category: SettingsCategory.voice,
              title: (l) => l.ng_voice_stream_segments_title,
              builder: (_) => const ReadAloudSettingsCard(),
            ),
            if (_spCodeSet(
                      () => rust_sp.spItemMask(
                        parked: isParkedAutomotive,
                        supported:
                            PhoneUsePlatform.instance.isSupportedPlatform,
                      ),
                      const {0, 1, 3},
                    ) &
                    1 !=
                0)
              SettingsItem(
                id: 'voice.gateway',
                category: SettingsCategory.voice,
                title: (l) => l.wake_word_title,
                builder: (_) => NgCard(
                  child: Column(
                    children: [
                      ListenableBuilder(
                        listenable: scope.gateway.voiceLiveMode,
                        builder: (context, _) =>
                            scope.gateway.voiceLiveMode.hasStatus
                            ? VoiceEngineSettingsPanel(
                                controller: scope.gateway.voiceLiveMode,
                              )
                            : const SizedBox.shrink(),
                      ),
                      GatewayWakeSettingsPanel(
                        controller: scope.gateway.wakeWord,
                      ),
                    ],
                  ),
                ),
              ),
            if (_spCodeSet(
                      () => rust_sp.spItemMask(
                        parked: isParkedAutomotive,
                        supported:
                            PhoneUsePlatform.instance.isSupportedPlatform,
                      ),
                      const {0, 1, 3},
                    ) &
                    2 !=
                0)
              SettingsItem(
                id: 'ng.phone_use',
                category: SettingsCategory.device,
                title: (l) => l.ng_phone_use_title,
                summary: (l) => l.ng_phone_use_settings_subtitle,
                terms: (l) => l.ng_phone_use_search_terms,
                builder: (_) => NgCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: NgRow(
                    key: const ValueKey('ng-settings-phone-use'),
                    icon: Icons.touch_app_rounded,
                    title: ngL.ng_phone_use_title,
                    subtitle: ngL.ng_phone_use_settings_subtitle,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PhoneUseSettingsPage(),
                      ),
                    ),
                  ),
                ),
              ),
            SettingsItem(
              id: 'ng.connection',
              category: SettingsCategory.connections,
              title: (l) => l.ng_saved_gateways,
              builder: (_) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NgSectionLabel(ngL.ng_gateway_2),
                  NgCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Label + URL + status pill read as one node;
                        // the dns icon is decorative (WCAG 1.3.1).
                        MergeSemantics(
                          child: Row(
                            children: [
                              ExcludeSemantics(
                                child: Icon(
                                  Icons.dns_outlined,
                                  color: c.accentText,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      conn.label,
                                      style: NgType.heading.copyWith(
                                        color: c.text,
                                      ),
                                    ),
                                    Text(
                                      scope.gateway.url.display,
                                      style: NgType.caption.copyWith(
                                        color: c.text3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              ListenableBuilder(
                                listenable: scope.gateway,
                                builder: (context, _) => NgPill(
                                  scope.gateway.state.label,
                                  tone: scope.gateway.state.isConnected
                                      ? NgTone.success
                                      : NgTone.warning,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        _kv(c, ngL.ng_signed_in, switch (_spCode(
                          () => rust_sp.spSignedInCode(
                            isLocal: conn.isLocalDevice,
                            singleLogin: conn.singleLogin,
                            browser: conn.usesBrowserSignIn,
                            signedInNull: _signedInAs == null,
                            methodNone: conn.signInMethod == 'none',
                            usernameNull: conn.dashboardUsername == null,
                          ),
                          7,
                        )) {
                          0 => ngL.ng_local_on_device_loopback,
                          1 => ngL.ng_classic_connection_2,
                          2 => ngL.ng_in_the_browser,
                          3 => ngL.ng_in_the_browser_as(_signedInAs!),
                          4 => ngL.ng_not_required,
                          5 => _signedInAs!,
                          6 => conn.dashboardUsername!,
                          _ => ngL.ng_password,
                        }),
                        if (_spCode(
                              () => rust_sp.spProfileRowCode(
                                supportsSwitching:
                                    supportsServerProfileSwitching(conn),
                                profileNull: conn.gatewayProfile == null,
                              ),
                              2,
                            ) ==
                            0)
                          _kv(
                            c,
                            ngL.server_profile_label,
                            conn.gatewayProfile ?? ngL.ng_server_default,
                          )
                        else if (_spCode(
                              () => rust_sp.spProfileRowCode(
                                supportsSwitching:
                                    supportsServerProfileSwitching(conn),
                                profileNull: conn.gatewayProfile == null,
                              ),
                              2,
                            ) ==
                            1)
                          _kv(c, ngL.ng_profile, conn.gatewayProfile!),
                        if (_report != null) ...[
                          const Divider(height: 24),
                          for (final stage in CheckStage.values)
                            _stage(c, stage, _report!.results[stage]!),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (supportsServerProfileSwitching(conn))
                              TextButton.icon(
                                key: const ValueKey(
                                  'ng-settings-server-profile',
                                ),
                                onPressed: () => _switchServerProfile(scope),
                                icon: const Icon(
                                  Icons.layers_outlined,
                                  size: 18,
                                ),
                                label: Text(ngL.server_profile_switch),
                              ),
                            TextButton.icon(
                              onPressed:
                                  _spCode(
                                        () => rust_sp.spCheckButtonCode(
                                          checking: _checking,
                                        ),
                                        1,
                                      ) ==
                                      1
                                  ? null
                                  : _check,
                              icon: const Icon(Icons.network_check, size: 18),
                              label: Text(
                                _spCode(
                                          () => rust_sp.spCheckButtonCode(
                                            checking: _checking,
                                          ),
                                          1,
                                        ) ==
                                        1
                                    ? ngL.ng_testing
                                    : ngL.ng_test_connection,
                              ),
                            ),
                            if (!conn.isLocalDevice)
                              TextButton.icon(
                                onPressed: scope.signInAgain,
                                icon: const Icon(Icons.login, size: 18),
                                label: Text(ngL.ng_sign_in_again_2),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Embedded Tailscale node controls for this gateway: only in
                  // builds that embed Tailscale, or when this connection already
                  // has it on (e.g. a restored backup) so it can be switched off.
                  // Play/standard/desktop builds would otherwise show a card that
                  // can only report missing native support.
                  if (_spBool(
                    () => rust_sp.spShowTailnet(
                      isLocal: conn.isLocalDevice,
                      buildEnabled: tailnetNativeBuildEnabled,
                      nativePresent:
                          TailnetRuntime.instance.nativeSupportPresent,
                      tailnetEnabled: conn.tailnetEnabled,
                    ),
                  )) ...[
                    const SizedBox(height: 12),
                    NgCard(
                      key: const ValueKey('ng-settings-tailnet-card'),
                      child: TailnetConnectionCard(
                        key: ValueKey('ng-settings-tailnet-${conn.id}'),
                        connection: conn,
                        connectionManager: scope.connManager,
                        onConnectionChanged: (_) => unawaited(scope.reload()),
                      ),
                    ),
                  ],
                  ...[
                    NgSectionLabel(ngL.ng_saved_gateways),
                    NgCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          for (final other in scope.connections)
                            NgRow(
                              icon: other.id == conn.id
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                              // Selected state announced, not just the
                              // radio icon + pill colour (WCAG 4.1.2).
                              selected: other.id == conn.id,
                              semanticLabelSuffix: other.id == conn.id
                                  ? ngL.ng_in_use
                                  : null,
                              title: other.label,
                              subtitle: switch (_spCode(
                                () => rust_sp.spGatewaySubtitleCode(
                                  singleLogin: other.singleLogin,
                                  singleUrlNull: other.singleLoginUrl == null,
                                ),
                                2,
                              )) {
                                0 => other.singleLoginUrl!,
                                1 => other.baseUrl,
                                _ => ngL.ng_classic_connection(other.baseUrl),
                              },
                              trailing: other.id == conn.id
                                  ? ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 96,
                                      ),
                                      // In the row label already.
                                      child: ExcludeSemantics(
                                        child: NgPill(
                                          ngL.ng_in_use,
                                          tone: NgTone.accent,
                                        ),
                                      ),
                                    )
                                  : null,
                              onTap: other.id == conn.id
                                  ? null
                                  : () => scope.switchTo(other.id),
                            ),
                          NgRow(
                            icon: Icons.add,
                            title: ngL.ng_add_a_gateway,
                            onTap: scope.addGateway,
                          ),
                        ],
                      ),
                    ),
                  ],
                  _localHermesSettingsCard(context, scope),
                ],
              ),
            ),
            // The device account is a normal Hermes dashboard on loopback:
            // model and provider management apply to it as well.
            SettingsItem(
              id: 'models',
              category: SettingsCategory.connections,
              title: (l) => l.ng_model_management,
              builder: (_) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NgSectionLabel(ngL.ng_models_and_providers),
                  NgCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: NgRow(
                      key: const ValueKey('ng-settings-model-management'),
                      icon: Icons.tune,
                      title: ngL.ng_model_management,
                      subtitle: ngL.ng_default_fallback_and_auxiliary_models,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => NgModelsPage(
                            connection: conn,
                            client: scope.gateway.dashboard,
                            events: scope.gateway.events,
                            reconnected: scope.gateway.reconnected,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SettingsItem(
              id: 'ng.models.picker',
              category: SettingsCategory.connections,
              title: (l) => l.model_picker_settings_title,
              terms: (l) => l.model_picker_settings_subtitle,
              builder: (_) => NgCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: NgRow(
                  key: const ValueKey('ng-settings-model-picker'),
                  icon: Icons.visibility_outlined,
                  title: ngL.model_picker_settings_title,
                  subtitle: ngL.model_picker_settings_subtitle,
                  // Discovery starts only when the page opens, never here.
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ModelPickerSettingsScreen(
                        connection: conn,
                        preferences: scope.prefs,
                        dashboardClient: scope.gateway.dashboard,
                        nextGen: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            SettingsItem(
              id: 'ng.connection.sign-out',
              category: SettingsCategory.security,
              title: (l) => l.ng_sign_out,
              builder: (_) => NgCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ngHeaderText(
                      ngL.settings_danger,
                      NgType.heading.copyWith(color: c.danger),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: c.danger),
                      onPressed: () => _signOut(conn),
                      icon: const Icon(Icons.logout),
                      label: Text(ngL.ng_sign_out_of(conn.label)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _signOut(SavedConnection conn) async {
    final generation = _generation;
    final scope = NgScope.of(context);
    final ok = await ngConfirm(
      context,
      title: ngL.ng_sign_out_of(conn.label),
      body: ngL.ng_this_gateway_and_its_saved_sign,
      confirm: ngL.ng_sign_out,
    );
    if (_spBool(
      () => rust_sp.spAbortSignOut(
        ok: ok,
        mounted: mounted,
        generation: generation,
        current: _generation,
      ),
    )) {
      return;
    }
    await scope.signOut(conn);
  }

  Future<void> _switchServerProfile(NgScope scope) async {
    final generation = _generation;
    final gateway = scope.gateway;
    final selection = await showServerProfileSheet(
      context,
      connection: scope.connection,
      dashboard: gateway.dashboard,
      loadProfiles: scope.testProfileLoader,
      useNextGenTheme: true,
    );
    if (_spBool(
      () => rust_sp.spAbortSwitch(
        selectionNull: selection == null,
        mounted: mounted,
        generation: generation,
        current: _generation,
        gatewayIdentical: identical(NgScope.of(context).gateway, gateway),
      ),
    )) {
      return;
    }
    try {
      await scope.switchServerProfile?.call(selection!.profile);
    } catch (_) {
      if (mounted) ngToast(context, ngL.server_profile_save_failed);
    }
  }

  Widget _localHermesSettingsCard(BuildContext context, NgScope scope) {
    final localCtrl = scope.localRuntime ?? LocalRuntimeController.instance;
    final background =
        widget.localBackground ?? LocalCloudBackgroundController.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([localCtrl, background]),
      builder: (context, _) {
        if (!localCtrl.isSupported) return const SizedBox.shrink();
        final textOnly = localCtrl.capabilities.basicChatTextOnly;
        final statusText = switch (_spCode(
          () => rust_sp.spLocalStatusCode(
            running: localCtrl.isRunning,
            modelInstalled: localCtrl.isModelInstalled,
            textOnly: textOnly,
          ),
          3,
        )) {
          0 => ngL.ng_local_running_status,
          1 => ngL.ng_local_model_ready,
          2 => ngL.ng_local_run_on_device_subtitle,
          _ => ngL.ng_local_full_subtitle,
        };
        final device = scope.connection.isLocalDevice
            ? scope.connection
            : scope.connections.where((c) => c.isLocalDevice).firstOrNull;
        // One plan read for the cloud-providers row: code 1 means the
        // device account IS the active gateway, so its own client and
        // hint streams apply; any other code gets a page-owned loopback
        // client and no streams (never another gateway's hints).
        final cloudDeviceCode = _spCode(
          () => rust_sp.spCloudDeviceCode(
            currentIsLocal: scope.connection.isLocalDevice,
            hasLocalInList: scope.connections.any((c) => c.isLocalDevice),
            deviceIdenticalCurrent: identical(device, scope.connection),
          ),
          2,
        );
        final ownCloudDevice = cloudDeviceCode == 1;
        final c = NgColors.of(context);
        final issue = switch (background.issue) {
          LocalBackgroundIssue.permissionDenied =>
            ngL.ng_local_background_permission_denied,
          LocalBackgroundIssue.unavailable =>
            ngL.ng_local_background_unavailable,
          LocalBackgroundIssue.failed => ngL.ng_local_background_failed,
          null => null,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NgSectionLabel(ngL.ng_local_title),
            NgCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                children: [
                  NgRow(
                    key: const ValueKey('ng-settings-local-hermes'),
                    icon: Icons.phone_android_rounded,
                    title: ngL.ng_local_title,
                    subtitle: statusText,
                    trailing: NgPill(
                      switch (_spCode(
                        () => rust_sp.spLocalPillCode(
                          running: localCtrl.isRunning,
                          textOnly: textOnly,
                        ),
                        2,
                      )) {
                        0 => ngL.ng_running,
                        1 => ngL.ng_local_experimental_badge,
                        _ => ngL.ng_local_badge_on_device,
                      },
                      tone: switch (_spCode(
                        () => rust_sp.spLocalPillCode(
                          running: localCtrl.isRunning,
                          textOnly: textOnly,
                        ),
                        2,
                      )) {
                        0 => NgTone.success,
                        1 => NgTone.warning,
                        _ => NgTone.neutral,
                      },
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => NgLocalRuntimeScreen(
                          connManager: scope.connManager,
                          controller: localCtrl,
                          onConnected: (saved) async {
                            Navigator.of(context).popUntil((r) => r.isFirst);
                            await scope.useLocalConnection?.call(saved);
                          },
                        ),
                      ),
                    ),
                  ),
                  if (cloudDeviceCode != 0)
                    NgRow(
                      key: const ValueKey('ng-settings-local-cloud-providers'),
                      icon: Icons.cloud_outlined,
                      title: ngL.ng_cloud_providers,
                      subtitle: ngL.ng_cloud_providers_subtitle,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => NgCloudProvidersPage(
                            connection: device!,
                            // The active device account's own client; any
                            // other account gets a page-owned loopback client.
                            client: ownCloudDevice
                                ? scope.gateway.dashboard
                                : null,
                            events: ownCloudDevice
                                ? scope.gateway.events
                                : null,
                            reconnected: ownCloudDevice
                                ? scope.gateway.reconnected
                                : null,
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    key: const ValueKey('ng-settings-local-background'),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Merge so the switch node carries its title +
                        // subtitle; bare, it had no label (WCAG 4.1.2).
                        MergeSemantics(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 2,
                                  right: 12,
                                ),
                                child: Icon(
                                  Icons.notifications_active_outlined,
                                  size: 20,
                                  color: c.text2,
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ngL.ng_local_background_title,
                                      style: NgType.label.copyWith(
                                        color: c.text,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      ngL.ng_local_background_subtitle,
                                      style: NgType.caption.copyWith(
                                        color: c.text3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              // No inner merge/label here: the outer
                              // MergeSemantics above already puts title +
                              // subtitle on this switch node; an inner
                              // boundary split the subtitle off and
                              // duplicated the title.
                              Switch(
                                key: const ValueKey(
                                  'ng-settings-local-background-switch',
                                ),
                                value: background.enabled,
                                onChanged:
                                    _spCode(
                                              () => rust_sp.spBackgroundMask(
                                                issuePresent: issue != null,
                                                busy: background.busy,
                                              ),
                                              3,
                                            ) &
                                            2 ==
                                        0
                                    ? null
                                    : (value) => unawaited(
                                        background.setEnabled(value),
                                      ),
                              ),
                            ],
                          ),
                        ),
                        if (_spCode(
                                  () => rust_sp.spBackgroundMask(
                                    issuePresent: issue != null,
                                    busy: background.busy,
                                  ),
                                  3,
                                ) &
                                1 !=
                            0)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                issue!,
                                key: const ValueKey(
                                  'ng-settings-local-background-issue',
                                ),
                                style: NgType.caption.copyWith(
                                  color: c.warning,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _kv(NgColors c, String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    // Key + value read as one node (WCAG 1.3.1).
    child: MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: NgType.label.copyWith(color: c.text3)),
          const SizedBox(height: 4),
          Text(v, style: NgType.label.copyWith(color: c.text)),
        ],
      ),
    ),
  );

  Widget _stage(NgColors c, CheckStage stage, StageResult r) {
    final (icon, color) = switch (_spCode(
      () => rust_sp.spStageCode(outcomeCode: r.outcome.index),
      3,
    )) {
      0 => (Icons.check_circle, c.success),
      1 => (Icons.cancel, c.danger),
      2 => (Icons.more_horiz, c.accent),
      _ => (Icons.remove_circle_outline, c.text3),
    };
    final outcomeLabel = switch (r.outcome) {
      CheckOutcome.checking => ngL.task_status_pending,
      CheckOutcome.passed => ngL.catalog_scan_passed,
      CheckOutcome.failed => ngL.catalog_scan_failed,
      CheckOutcome.skipped => ngL.catalog_skipped,
    };
    // Outcome was icon-only; stages update during the check, so the
    // row is a live region naming stage + outcome + detail (4.1.3).
    return Semantics(
      liveRegion: true,
      label: [
        stage.label,
        outcomeLabel,
        r.detail,
        if (r.fix != null) r.fix!,
      ].join(' · '),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stage.label,
                      style: NgType.label.copyWith(color: c.text),
                    ),
                    Text(
                      r.detail,
                      style: NgType.caption.copyWith(color: c.text2),
                    ),
                    if (r.fix != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          r.fix!,
                          style: NgType.caption.copyWith(color: c.accentText),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kyllene's notification settings: replies and requests while the app is
/// out of sight, and keeping a running reply connected in the background.
class NgNotificationSettings extends StatelessWidget {
  const NgNotificationSettings({super.key});

  static const _replyKinds = [
    HermesNotificationKind.turnDone,
    HermesNotificationKind.turnError,
  ];
  static const _requestKinds = [
    HermesNotificationKind.approval,
    HermesNotificationKind.input,
  ];
  static const _jobKinds = [HermesNotificationKind.backgroundDone];

  /// One inset for every row so titles share a left edge: the card supplies
  /// the 16 px gutter, rows add none, and no row carries a leading icon.
  static const _row = EdgeInsets.zero;

  Future<void> _setKinds(List<HermesNotificationKind> kinds, bool on) async {
    for (final k in kinds) {
      await NotificationPrefsStore.setKind(k, on);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final scope = NgScope.of(context);
    return ListenableBuilder(
      listenable: notificationPrefs,
      builder: (context, _) {
        final prefs = notificationPrefs.value;
        final on = prefs.enabled;
        Widget kindSwitch(
          String key,
          String title,
          String subtitle,
          List<HermesNotificationKind> kinds,
        ) => SwitchListTile(
          key: ValueKey(key),
          contentPadding: _row,
          title: Text(title),
          subtitle: Text(subtitle),
          value:
              _spCodeSet(
                    () => rust_sp.spKindMask(
                      on_: on,
                      enabledCount: kinds
                          .where((k) => prefs.kinds[k] == true)
                          .length,
                      kindCount: kinds.length,
                    ),
                    const {0, 2, 3},
                  ) &
                  1 !=
              0,
          onChanged:
              _spCodeSet(
                        () => rust_sp.spKindMask(
                          on_: on,
                          enabledCount: kinds
                              .where((k) => prefs.kinds[k] == true)
                              .length,
                          kindCount: kinds.length,
                        ),
                        const {0, 2, 3},
                      ) &
                      2 !=
                  0
              ? (v) => _setKinds(kinds, v)
              : null,
        );
        return Column(
          key: const ValueKey('ng-notification-settings'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            NgSectionLabel(ngL.ng_notify_section_device),
            NgCard(
              key: const ValueKey('ng-notify-device-card'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  A11ySwitchTile(
                    child: SwitchListTile(
                      key: const ValueKey('ng-notify-enabled'),
                      contentPadding: _row,
                      title: Text(ngL.ng_notifications),
                      subtitle: Text(ngL.ng_notifications_hint),
                      value: on,
                      onChanged: (v) async {
                        await NotificationPrefsStore.setEnabled(v);
                        if (v) {
                          await TurnNotificationService.shared
                              .ensureInitialized(requestPermission: true);
                        }
                      },
                    ),
                  ),
                  kindSwitch(
                    'ng-notify-replies',
                    ngL.ng_notify_replies,
                    ngL.ng_notify_replies_hint,
                    _replyKinds,
                  ),
                  kindSwitch(
                    'ng-notify-requests',
                    ngL.ng_notify_requests,
                    ngL.ng_notify_requests_hint,
                    _requestKinds,
                  ),
                  kindSwitch(
                    'ng-notify-jobs',
                    ngL.background_task_completed,
                    ngL.background_task_completed_description,
                    _jobKinds,
                  ),
                  CompletionSoundSettings(
                    prefs: prefs,
                    contentPadding: _row,
                    showActivityShare: false,
                  ),
                  ListTile(
                    key: const ValueKey('ng-send-test-notification'),
                    contentPadding: _row,
                    title: Text(ngL.ng_send_test_notification),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final ok = await TurnNotificationService.shared
                          .sendTestNotification(
                            title: ngL.ng_test_notification_title,
                            body: ngL.ng_test_notification_body,
                          );
                      final toastCode = _spCode(
                        () => rust_sp.spTestToastCode(
                          mounted: context.mounted,
                          ok: ok,
                          isWindows: isWindowsPlatform,
                        ),
                        3,
                      );
                      if (context.mounted && toastCode != 0) {
                        ngToast(context, switch (toastCode) {
                          1 => ngL.ng_test_notification_sent,
                          2 => ngL.windows_notifications_blocked,
                          _ => ngL.ng_notifications_blocked,
                        });
                      }
                    },
                  ),
                  ListTile(
                    key: const ValueKey('ng-recent-notifications'),
                    contentPadding: _row,
                    title: Text(ngL.ng_recent_notifications),
                    subtitle: Text(
                      isWindowsPlatform
                          ? ngL.windows_notification_diagnostics
                          : ngL.ng_recent_notifications_hint,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      unawaited(TurnNotificationService.loadRecentAttempts());
                      showNgSheet<void>(
                        context,
                        builder: (_) => const NgRecentNotificationsSheet(),
                      );
                    },
                  ),
                  if (!on)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          ngL.ng_notifications_off_hint,
                          style: NgType.caption.copyWith(color: c.text3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Server push via Nous's connector plugin and the Ares relay. Not
            // for the on-device loopback: there is no second device to push to.
            if (_spCodeSet(
                      () => rust_sp.spServerPushMask(
                        isLocal: scope.connection.isLocalDevice,
                        isAndroid:
                            defaultTargetPlatform == TargetPlatform.android,
                      ),
                      const {0, 1, 3},
                    ) &
                    1 !=
                0) ...[
              NgSectionLabel(ngL.ng_notify_section_server),
              // The connector's push relay is Android-only (ConnectorPush
              // returns early elsewhere), so other platforms show only the
              // activity share, which any gateway notification plugin reads.
              if (_spCodeSet(
                        () => rust_sp.spServerPushMask(
                          isLocal: scope.connection.isLocalDevice,
                          isAndroid:
                              defaultTargetPlatform == TargetPlatform.android,
                        ),
                        const {0, 1, 3},
                      ) &
                      2 !=
                  0) ...[
                NgMobileConnectorCard(
                  dashboard: scope.gateway.dashboard,
                  connectionId: scope.connection.id,
                  profile: scope.connection.gatewayProfile,
                ),
                const SizedBox(height: 10),
                NgPushPreviewSettings(connectionId: scope.connection.id),
                const SizedBox(height: 10),
              ],
              NgCard(
                key: const ValueKey('ng-notify-server-card'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: A11ySwitchTile(
                  child: SwitchListTile(
                    key: const ValueKey('share-chat-activity'),
                    contentPadding: _row,
                    title: Text(ngL.chat_activity_share),
                    subtitle: Text(ngL.chat_activity_share_hint),
                    value: prefs.shareWindowActivity,
                    onChanged: NotificationPrefsStore.setShareWindowActivity,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// What Ares tried to post lately and what came of it, so a notification
/// that never showed can be explained on the device. Earlier runs' entries
/// keep only kind, id, outcome and error class.
class NgRecentNotificationsSheet extends StatelessWidget {
  const NgRecentNotificationsSheet({super.key});

  static String _detail(String detail) =>
      TurnNotificationService.localizedAttemptDetail(ngL, detail);

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final service = TurnNotificationService.shared;
    return SafeArea(
      child: ValueListenableBuilder<List<NotificationAttempt>>(
        valueListenable: TurnNotificationService.recentAttempts,
        builder: (context, attempts, _) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            children: [
              _ngHeaderText(
                ngL.ng_recent_notifications,
                NgType.heading.copyWith(color: c.text),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  _spCode(
                                () => rust_sp.spRecentMask(
                                  permission: service.permissionGranted,
                                  masterOn: notificationPrefs.value.enabled,
                                  attemptCount: attempts.length,
                                ),
                                7,
                              ) &
                              1 !=
                          0
                      ? ngL.ng_notify_permission_granted
                      : ngL.ng_notify_permission_denied,
                  _spCode(
                                () => rust_sp.spRecentMask(
                                  permission: service.permissionGranted,
                                  masterOn: notificationPrefs.value.enabled,
                                  attemptCount: attempts.length,
                                ),
                                7,
                              ) &
                              2 !=
                          0
                      ? ngL.ng_notify_master_on
                      : ngL.ng_notify_master_off,
                ].join(' · '),
                style: NgType.bodySmall.copyWith(color: c.text2),
              ),
              const SizedBox(height: 12),
              if (_spCode(
                        () => rust_sp.spRecentMask(
                          permission: service.permissionGranted,
                          masterOn: notificationPrefs.value.enabled,
                          attemptCount: attempts.length,
                        ),
                        7,
                      ) &
                      4 !=
                  0)
                Text(
                  ngL.ng_recent_notifications_empty,
                  style: NgType.bodySmall.copyWith(color: c.text3),
                ),
              for (final a in attempts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Outcome is in the caption text already.
                      ExcludeSemantics(
                        child: Icon(
                          switch (_spCode(
                            () => rust_sp.spAttemptCode(
                              succeeded: a.succeeded,
                              outcomeCode: a.outcome == 'skipped'
                                  ? 0
                                  : a.outcome == 'unknown'
                                  ? 1
                                  : a.outcome == 'failed'
                                  ? 2
                                  : 3,
                            ),
                            3,
                          )) {
                            0 => Icons.check_circle_outline,
                            1 => Icons.remove_circle_outline,
                            2 => Icons.help_outline,
                            _ => Icons.error_outline,
                          },
                          size: 18,
                          color: switch (_spCode(
                            () => rust_sp.spAttemptCode(
                              succeeded: a.succeeded,
                              outcomeCode: a.outcome == 'skipped'
                                  ? 0
                                  : a.outcome == 'unknown'
                                  ? 1
                                  : a.outcome == 'failed'
                                  ? 2
                                  : 3,
                            ),
                            3,
                          )) {
                            0 => c.success,
                            1 => c.text3,
                            2 => c.text2,
                            _ => c.danger,
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${ngStamp(context, a.at, seconds: true)} · ${a.kind} · ${a.outcome}',
                              style: NgType.caption.copyWith(color: c.text3),
                            ),
                            if (a.title.isNotEmpty)
                              Text(
                                a.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NgType.bodySmall.copyWith(color: c.text),
                              ),
                            if (a.reference.isNotEmpty)
                              Text(
                                a.reference,
                                style: NgType.caption.copyWith(color: c.text2),
                              ),
                            if (a.detail != null)
                              Text(
                                _detail(a.detail!),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: NgType.caption.copyWith(
                                  color: a.outcome == 'failed'
                                      ? c.danger
                                      : c.text2,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Session-source filter (integrate28 wiring of the dormant
/// session_source_filter_preference leaf, upstream v5.5.2
/// settings_page): one checkbox per known source, all ON by
/// default (excluded set empty); unchecking excludes that
/// source from the sessions sidebar for this connection+profile.
/// Unknown sources are always shown. A11y divergence from
/// upstream: `dense: true` is dropped so every checkbox row
/// keeps a >=48dp target (WCAG 2.5.8).
class _SessionSourcesFilter extends StatefulWidget {
  const _SessionSourcesFilter({
    required this.preferences,
    required this.connectionId,
  });

  final SharedPreferences preferences;
  final String connectionId;

  @override
  State<_SessionSourcesFilter> createState() => _SessionSourcesFilterState();
}

class _SessionSourcesFilterState extends State<_SessionSourcesFilter> {
  Map<String, String> get _knownSources => {
    'acp': ngL.autonomous_agents,
    'api_server': ngL.external_api_clients,
    'cli': ngL.command_line_chats,
    'cron': ngL.scheduled_tasks,
    'desktop': ngL.desktop_app,
    'discord': ngL.discord_chats,
    'gateway': ngL.gateway_api_access,
    'mobile': ngL.phone_or_tablet,
    'signal': ngL.signal_messages,
    'slack': ngL.slack_chats,
    'telegram': ngL.telegram_messages,
    'tool': ngL.developer_tool_calls,
    'tui': ngL.terminal_sessions,
    'whatsapp': ngL.whatsapp_messages,
  };

  late Set<String> _excluded;

  @override
  void initState() {
    super.initState();
    _load();
    sessionSourceFilterChanges.addListener(_sync);
  }

  @override
  void didUpdateWidget(covariant _SessionSourcesFilter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.connectionId != widget.connectionId ||
        !identical(oldWidget.preferences, widget.preferences)) {
      _load();
    }
  }

  @override
  void dispose() {
    sessionSourceFilterChanges.removeListener(_sync);
    super.dispose();
  }

  void _load() {
    _excluded = readExcludedSessionSources(
      widget.preferences,
      widget.connectionId,
    ).toSet();
  }

  void _sync() {
    if (!mounted) return;
    setState(_load);
  }

  Future<void> _toggle(String source, bool enabled) async {
    setState(() {
      if (enabled) {
        _excluded.remove(source);
      } else {
        _excluded.add(source);
      }
    });
    await saveExcludedSessionSources(
      widget.preferences,
      widget.connectionId,
      _excluded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _knownSources.entries.toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return Card(
      key: const ValueKey('ng-settings-session-sources'),
      child: Column(
        children: [
          for (final entry in entries)
            CheckboxListTile(
              key: ValueKey('ng-session-source-${entry.key}'),
              title: Text(entry.value),
              value: !_excluded.contains(entry.key),
              onChanged: (checked) => _toggle(entry.key, checked ?? true),
            ),
        ],
      ),
    );
  }
}
