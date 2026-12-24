// Device preferences for Ares (NextGen).
//
// Stores look/accent preferences, active connection/session tracking,
// notification routing signals, and idempotent one-time Classic preference
// migration.
import 'package:flutter/material.dart';
import '../core/services/allowed_private_hosts.dart';
import '../core/services/android_auto_notifications.dart';
import '../core/services/notification_approval_authority.dart';
import '../core/render/latex_math_preference.dart';
import '../core/services/prompt_cache_ui_preference.dart';
import '../core/services/read_aloud_preference.dart';
import '../core/services/server_profile_switcher.dart';
import '../core/services/theme_preference.dart';
import '../core/services/turn_notification_service.dart'
    show WindowsToastTarget;
import '../core/theme/hermes_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../src/rust/api/nextgen_preferences.dart' as rust_nextgen_preferences;
import '../core/services/verbose_mode_preference.dart';
import 'data/kanban_block_notice_setting.dart';
import 'data/session_links.dart';
import 'data/sidebar_shortcuts.dart';
import 'icon_scale.dart';
import 'data/sidebar_attention_first_setting.dart';

/// Rust-only plan failure: native throw or mismatched plan. Fail-loud;
/// Dart keeps only documented declines.
final class NextGenPreferencesPlanError extends StateError {
  NextGenPreferencesPlanError(super.message);
}

/// A chat a notification tap asked NextGen to open, carrying its immutable
/// origin profile and optional account/mutation provenance.
typedef NgOpenRequest = ({
  String connectionId,
  String sessionId,
  String? profile,
  bool hasProfile,
  String? accountBinding,
  String? originMutation,
});

/// Set by the app root when a notification is tapped.
/// NextGen switches to the connection (and immutable origin profile), opens
/// the chat and clears it.
final ValueNotifier<NgOpenRequest?> nextGenOpenRequest = ValueNotifier(null);

/// Set by the app root when something owned by a connection (a quick-entry
/// hand-back waiting in the deep-link service or a connection-level
/// notification) must be shown there: NextGen switches to that connection and
/// clears it.
final ValueNotifier<String?> nextGenConnectionRequest = ValueNotifier(null);

/// Whether an assistant reply shows one bubble per message it sent between
/// tool calls (with its own Copy) instead of one bubble per turn. Default
/// OFF; loaded at startup by [NextGenPreferences.load].
final ValueNotifier<bool> nextGenSeparateReplyBubbles = ValueNotifier(false);

enum NgHistoryLinePosition { right, left, off }

/// Physical side of the conversation history rail; presentation only.
final ValueNotifier<NgHistoryLinePosition> nextGenHistoryLinePosition =
    ValueNotifier(NgHistoryLinePosition.right);

/// Whether a streaming reply stops at its first line once that line reaches
/// the top of the chat, instead of following the newest text. Default ON.
final ValueNotifier<bool> nextGenReplyStartInView = ValueNotifier(true);

/// Routes a notification tap to NextGen. Returns false when the payload names
/// no connection or chat.
WindowsToastTarget? pendingWindowsToastTarget;

bool routeNotificationToNextGen(
  String? connectionId,
  String? sessionId, {
  String? profile,
  bool hasProfile = false,
  String? accountBinding,
  String? originMutation,
  WindowsToastTarget? target,
}) {
  if (connectionId == null || connectionId.isEmpty) return false;
  if (sessionId == null || sessionId.isEmpty) return false;
  pendingWindowsToastTarget = target;
  nextGenOpenRequest.value = (
    connectionId: connectionId,
    sessionId: sessionId,
    profile: normalizeServerProfile(profile),
    hasProfile: hasProfile,
    accountBinding: accountBinding,
    originMutation: originMutation,
  );
  return true;
}

/// An approval answered from a notification's button.
/// Requires a validated [NotificationApprovalAuthority] bound to the exact
/// origin connection, profile, credentials, and mutation epoch.
typedef NgNotificationAnswer = ({
  String connectionId,
  String? profile,
  bool hasProfile,
  String? sessionId,
  String requestId,
  String choice,
  NotificationApprovalAuthority authority,
});

/// Set by the app root when an approval notification's button is pressed;
/// NextGen answers the request on the owning profile's socket and clears it.
final ValueNotifier<NgNotificationAnswer?> nextGenNotificationAnswer =
    ValueNotifier(null);

/// Routes an approval button to NextGen; rejects when validated [authority]
/// proof is missing or no longer current.
bool routeNotificationAnswerToNextGen({
  required String? connectionId,
  String? profile,
  bool hasProfile = false,
  required String? sessionId,
  required String? requestId,
  required String? choice,
  required NotificationApprovalAuthority? authority,
}) {
  if (connectionId == null || connectionId.isEmpty) return false;
  if (requestId == null || requestId.isEmpty || choice == null) return false;
  if (authority == null || !authority.isCurrent) return false;
  if (authority.connectionId != connectionId) return false;
  nextGenNotificationAnswer.value = (
    connectionId: connectionId,
    profile: normalizeServerProfile(profile),
    hasProfile: hasProfile,
    sessionId: sessionId,
    requestId: requestId,
    choice: choice,
    authority: authority,
  );
  return true;
}

/// Whether a NextGen turn is running, so the app root keeps the process up
/// (its foreground service) while the app is in the background, as Kyllene's
/// ChatService does.
final ValueNotifier<bool> nextGenTurnActive = ValueNotifier(false);

/// The accents NextGen offers (Kyllene's palette: one blue, five others).
enum NgAccent { blue, violet, green, orange, pink, teal }

/// Look-and-feel settings for NextGen, observed by its theme.
class NextGenLook extends ChangeNotifier {
  NextGenLook({
    this.themeMode = ThemeMode.system,
    this.accent = NgAccent.blue,
    this.pureBlack = false,
    this.glow = true,
  });
  static final NextGenLook instance = NextGenLook();

  ThemeMode themeMode;
  NgAccent accent;
  bool pureBlack;

  /// Soft coloured light behind the top of each screen.
  bool glow;

  void _apply(void Function() change) {
    change();
    notifyListeners();
  }
}

abstract final class NextGenPreferences {
  static const enabledKey = 'nextgen_enabled';
  static const currentConnectionKey = 'nextgen_current_connection';
  static const themeModeKey = 'nextgen_theme_mode';
  static const accentKey = 'nextgen_accent';
  static const pureBlackKey = 'nextgen_pure_black';
  static const glowKey = 'nextgen_glow';
  static const wheelModelPickerKey = 'nextgen_wheel_model_picker';
  static const starredModelsKey = 'nextgen_starred_models';
  static const recentModelsKey = 'nextgen_recent_models';
  static const lastSessionKeyPrefix = 'nextgen_last_session.';
  static const chatToolbarActionsKey = 'nextgen_chat_toolbar_actions';
  static const chatToolbarCustomisableKey = 'nextgen_chat_toolbar_customisable';
  static bool chatToolbarCustomisable(SharedPreferences prefs) =>
      prefs.getBool(chatToolbarCustomisableKey) ?? true;
  static const chatToolbarShowTitleKey = 'nextgen_chat_toolbar_show_title';
  static bool chatToolbarShowTitle(SharedPreferences prefs) =>
      prefs.getBool(chatToolbarShowTitleKey) ?? true;
  static const separateReplyBubblesKey = 'nextgen_separate_reply_bubbles';
  static const historyLinePositionKey = 'nextgen_history_line_position';

  static NgHistoryLinePosition historyLinePosition(SharedPreferences prefs) {
    final raw = prefs.get(historyLinePositionKey);
    return NgHistoryLinePosition.values
            .where((position) => position.name == raw)
            .firstOrNull ??
        NgHistoryLinePosition.right;
  }

  static Future<void> setHistoryLinePosition(
    SharedPreferences prefs,
    NgHistoryLinePosition position,
  ) async {
    nextGenHistoryLinePosition.value = position;
    await prefs.setString(historyLinePositionKey, position.name);
  }

  static const replyStartInViewKey = 'nextgen_reply_start_in_view';

  static bool replyStartInView(SharedPreferences prefs) {
    try {
      return prefs.getBool(replyStartInViewKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> setReplyStartInView(
    SharedPreferences prefs,
    bool value,
  ) async {
    nextGenReplyStartInView.value = value;
    await prefs.setBool(replyStartInViewKey, value);
  }

  static bool separateReplyBubbles(SharedPreferences prefs) {
    try {
      return prefs.getBool(separateReplyBubblesKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setSeparateReplyBubbles(
    SharedPreferences prefs,
    bool value,
  ) async {
    nextGenSeparateReplyBubbles.value = value;
    await prefs.setBool(separateReplyBubblesKey, value);
  }

  /// The connection manager's saved-connection list.
  static const savedConnectionsKey = 'saved_connections';

  /// Classic HomeScreen's last-opened connection preference key.
  static const classicLastConnectionKey = 'last_connection_id';

  /// Maps a Classic [HermesPalette] to its closest NextGen [NgAccent].
  static NgAccent mapClassicPalette(HermesPalette palette) => switch (palette) {
    HermesPalette.blue => NgAccent.blue,
    HermesPalette.purple || HermesPalette.indigo => NgAccent.violet,
    HermesPalette.green => NgAccent.green,
    HermesPalette.orange || HermesPalette.gold => NgAccent.orange,
    HermesPalette.pink || HermesPalette.red => NgAccent.pink,
    HermesPalette.teal || HermesPalette.cyan => NgAccent.teal,
  };

  /// Idempotently copies matching Classic preferences into NextGen keys when
  /// the corresponding NextGen preference is absent. Explicit NextGen values
  /// always win, and original Classic keys are preserved non-destructively.
  static Future<void> migrateFromClassic(SharedPreferences prefs) async {
    if (!prefs.containsKey(themeModeKey)) {
      final classicMode = prefs.get(ThemePreferenceStore.modeKey);
      if (classicMode == 'light' ||
          classicMode == 'dark' ||
          classicMode == 'system') {
        await prefs.setString(themeModeKey, classicMode as String);
      }
    }
    if (!prefs.containsKey(accentKey)) {
      final classicPaletteName = prefs.get(ThemePreferenceStore.paletteKey);
      if (classicPaletteName is String) {
        final match = HermesPalette.values
            .where((p) => p.name == classicPaletteName)
            .firstOrNull;
        if (match != null) {
          await prefs.setString(accentKey, mapClassicPalette(match).name);
        }
      }
    }
    if (!prefs.containsKey(currentConnectionKey)) {
      final classicLast = prefs.get(classicLastConnectionKey);
      if (classicLast is String && classicLast.trim().isNotEmpty) {
        await prefs.setString(currentConnectionKey, classicLast.trim());
      }
    }
  }

  /// Reads every NextGen preference into memory. Synchronous: the shared
  /// [SharedPreferences] instance is already loaded at startup.
  static void load(SharedPreferences prefs) {
    final look = NextGenLook.instance;
    final rawMode =
        prefs.getString(themeModeKey) ??
        (prefs.get(ThemePreferenceStore.modeKey) is String
            ? prefs.get(ThemePreferenceStore.modeKey) as String
            : null);
    look.themeMode = switch (rawMode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final rawAccent = prefs.getString(accentKey);
    if (rawAccent != null) {
      look.accent = NgAccent.values.firstWhere(
        (a) => a.name == rawAccent,
        orElse: () => NgAccent.blue,
      );
    } else {
      final classicPalette = prefs.get(ThemePreferenceStore.paletteKey);
      final match = classicPalette is String
          ? HermesPalette.values
                .where((p) => p.name == classicPalette)
                .firstOrNull
          : null;
      look.accent = match != null ? mapClassicPalette(match) : NgAccent.blue;
    }
    look.pureBlack = prefs.getBool(pureBlackKey) ?? false;
    look.glow = prefs.getBool(glowKey) ?? true;
    nextGenSeparateReplyBubbles.value = separateReplyBubbles(prefs);
    // Integrate19 wiring (upstream v5.5.2): icon scale default OFF,
    // kanban block notice default ON -- both exactly as upstream.
    NgIconScale.load(prefs);
    nextGenKanbanBlockNotice.value = ngKanbanBlockNoticeEnabled(prefs);
    // Integrate20 wiring: verbose mode default OFF = behaviour today.
    VerboseModePreferenceStore.read(prefs);
    nextGenSidebarAttentionFirst.value = ngSidebarAttentionFirstEnabled(prefs);
    nextGenHistoryLinePosition.value = historyLinePosition(prefs);
    nextGenReplyStartInView.value = replyStartInView(prefs);
    PromptCacheUiPreferenceStore.loadFromPrefs(prefs);
    NgSessionLinksPreference.loadFromPrefs(prefs);
    AllowedPrivateHostsPreference.loadFromPrefs(prefs);
    // Integrate23 wiring hydration: these three stores were
    // already read by live UI (markdown maths, read-aloud
    // settings, sidebar shortcut tiles) but never hydrated, so a
    // stored choice silently reverted to the default on restart.
    // Defaults are unchanged (maths/read-aloud ON, default tiles).
    LatexMathPreference.loadFromPrefs(prefs);
    ReadAloudPreferenceStore.loadFromPrefs(prefs);
    loadSidebarShortcuts(prefs);
    // Integrate25 wiring: Android Auto switch hydrates only on
    // builds carrying the extensions (available); default ON
    // exactly as upstream, other builds keep today's behaviour.
    // The reply-route consumer is still dormant (no lib caller),
    // so this only restores the stored switch, nothing more.
    if (AndroidAutoNotifications.available) {
      AndroidAutoNotifications.loadFromPrefs(prefs);
    }
  }

  static String? currentConnectionId(SharedPreferences prefs) =>
      prefs.getString(currentConnectionKey);

  static Future<void> setCurrentConnectionId(
    SharedPreferences prefs,
    String? id,
  ) => id == null
      ? prefs.remove(currentConnectionKey)
      : prefs.setString(currentConnectionKey, id);

  static Future<void> setThemeMode(
    SharedPreferences prefs,
    ThemeMode mode,
  ) async {
    NextGenLook.instance._apply(() => NextGenLook.instance.themeMode = mode);
    await prefs.setString(themeModeKey, mode.name);
  }

  static Future<void> setAccent(
    SharedPreferences prefs,
    NgAccent accent,
  ) async {
    NextGenLook.instance._apply(() => NextGenLook.instance.accent = accent);
    await prefs.setString(accentKey, accent.name);
  }

  static Future<void> setPureBlack(SharedPreferences prefs, bool value) async {
    NextGenLook.instance._apply(() => NextGenLook.instance.pureBlack = value);
    await prefs.setBool(pureBlackKey, value);
  }

  static Future<void> setGlow(SharedPreferences prefs, bool value) async {
    NextGenLook.instance._apply(() => NextGenLook.instance.glow = value);
    await prefs.setBool(glowKey, value);
  }

  static Future<void> setWheelModelPicker(
    SharedPreferences prefs,
    bool value,
  ) => prefs.setBool(wheelModelPickerKey, value);

  static List<String> starredModels(SharedPreferences prefs) =>
      prefs.getStringList(starredModelsKey) ?? const [];

  static Future<void> setStarredModels(
    SharedPreferences prefs,
    List<String> keys,
  ) => prefs.setStringList(starredModelsKey, keys);

  static List<String> recentModels(SharedPreferences prefs) =>
      prefs.getStringList(recentModelsKey) ?? const [];

  static Future<void> pushRecentModel(SharedPreferences prefs, String key) {
    final recent = recentModels(prefs);
    final want = [key, ...recent.where((k) => k != key)].take(6).toList();
    final List<dynamic> plan;
    try {
      plan = rust_nextgen_preferences.ngpRecentPushPlan(
        sameAsKey: [for (final k in recent) k == key],
      );
    } catch (_) {
      throw NextGenPreferencesPlanError('recent push plan failed');
    }
    final got = <String>[key];
    for (final i in plan) {
      final index = i.toInt();
      if (index < 0 || index >= recent.length) {
        throw NextGenPreferencesPlanError('recent push plan malformed');
      }
      got.add(recent[index]);
    }
    if (got.length != want.length ||
        !List.generate(got.length, (i) => got[i] == want[i]).every((e) => e)) {
      throw NextGenPreferencesPlanError('recent push plan mismatch');
    }
    return prefs.setStringList(recentModelsKey, want);
  }

  static const reopenKey = 'nextgen_reopen_last_chat';
  static bool reopenLastChat(SharedPreferences prefs) =>
      prefs.getBool(reopenKey) ?? true;
  static const _lastSessionOwnerPrefix = 'nextgen_last_session_owner.';
  static const _defaultProfileMarker = '__default__';

  static String _lastSessionProfileSlot(String? profile) =>
      normalizeServerProfile(profile) ?? _defaultProfileMarker;

  static String _lastSessionScopedKey(String connectionId, String? profile) {
    final slot = _lastSessionProfileSlot(profile);
    return '$lastSessionKeyPrefix$connectionId::profile:${Uri.encodeComponent(slot)}';
  }

  static String? launchSession(
    SharedPreferences prefs,
    String connectionId, {
    String? profile,
    String? requested,
  }) =>
      requested ??
      (reopenLastChat(prefs)
          ? lastSession(prefs, connectionId, profile: profile, scopedOnly: true)
          : null);

  /// The chat NextGen last had open on [connectionId] (and [profile]),
  /// reopened on launch.
  ///
  /// When [scopedOnly] is false (default, used by connection-level callers
  /// that do not pass [profile]), reads the profile-scoped key if [profile]
  /// is supplied, or the active-connection mirror when omitted. When
  /// [scopedOnly] is true, reads strictly for [profile] (falling back to the
  /// legacy unscoped key only when no other profile owns it).
  static String? lastSession(
    SharedPreferences prefs,
    String connectionId, {
    String? profile,
    bool scopedOnly = false,
  }) {
    if (!scopedOnly && profile == null) {
      return prefs.getString('$lastSessionKeyPrefix$connectionId');
    }
    final slot = _lastSessionProfileSlot(profile);
    final scopedKey = _lastSessionScopedKey(connectionId, profile);
    final scoped = prefs.getString(scopedKey);
    if (scoped != null) return scoped;
    final owner = prefs.getString('$_lastSessionOwnerPrefix$connectionId');
    if (owner == null && profile == null) {
      return prefs.getString('$lastSessionKeyPrefix$connectionId');
    }
    if (owner == slot) {
      return prefs.getString('$lastSessionKeyPrefix$connectionId');
    }
    return null;
  }

  static Future<void> setLastSession(
    SharedPreferences prefs,
    String connectionId,
    String? sessionId, {
    String? profile,
  }) async {
    final slot = _lastSessionProfileSlot(profile);
    final scopedKey = _lastSessionScopedKey(connectionId, profile);
    final mirrorKey = '$lastSessionKeyPrefix$connectionId';
    final ownerKey = '$_lastSessionOwnerPrefix$connectionId';
    if (sessionId == null) {
      await prefs.remove(scopedKey);
      if (prefs.getString(ownerKey) == slot ||
          (prefs.getString(ownerKey) == null && profile == null)) {
        await prefs.remove(mirrorKey);
      }
      await prefs.setString(ownerKey, slot);
    } else {
      await prefs.setString(scopedKey, sessionId);
      await prefs.setString(mirrorKey, sessionId);
      await prefs.setString(ownerKey, slot);
    }
  }
}
