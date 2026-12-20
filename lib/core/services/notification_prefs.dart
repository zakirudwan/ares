import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/notification_tailnet.dart' as rust_notif;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only the stored-bool absent/non-bool default decline.
final class NotificationPrefsPlanError extends StateError {
  NotificationPrefsPlanError(super.message);
}

T _notifPlan<T>(T Function() call) {
  try {
    return call();
  } on NotificationPrefsPlanError {
    rethrow;
  } catch (err) {
    throw NotificationPrefsPlanError('notification prefs plan failed: $err');
  }
}

bool _notifBool(int code) {
  if (code != 0 && code != 1) {
    throw NotificationPrefsPlanError('notification prefs code invalid: $code');
  }
  return code == 1;
}

/// The native-notification kinds, mirroring the desktop app's seven toggles.
///
/// [approval] and [input] are "attention" kinds: they exist so a blocking
/// prompt cannot be missed while the app is away. The rest describe work that
/// finished in the background.
enum HermesNotificationKind {
  approval,
  input,
  turnDone,
  turnError,
  backgroundDone,
  credits,
  plugin,
}

enum WindowsCompletionSound { system, mail, reminder, silent }

/// Per-device notification preferences: one master switch and a toggle per
/// kind. Stored in [SharedPreferences] so they survive restarts and never
/// leave the device.
@immutable
class NotificationPrefs {
  final bool enabled;
  final Map<HermesNotificationKind, bool> kinds;

  final WindowsCompletionSound completionSound;
  final bool shareWindowActivity;

  /// Silences the completion sound Ares plays in the app while it is in
  /// front (Desktop's "Mute interface sounds"). Notifications keep theirs.
  final bool muteAppSounds;

  /// Opt-in message previews for server push (upstream v5.5.2,
  /// docs/push-previews.md). Dormant in this fork: the settings
  /// leaf is ported but no dispatcher reads these yet, so the
  /// upstream defaults change no delivered notification.
  final bool pushPreviews;

  /// Lets [pushPreviews] text show on the lock screen; see
  /// [pushLockScreen].
  final bool pushPreviewsLockScreen;

  /// Previews actually allowed on the lock screen.
  bool get pushLockScreen => pushPreviews && pushPreviewsLockScreen;
  const NotificationPrefs({
    required this.enabled,
    required this.kinds,
    this.completionSound = WindowsCompletionSound.system,
    this.shareWindowActivity = false,
    this.muteAppSounds = false,
    this.pushPreviews = true,
    this.pushPreviewsLockScreen = false,
  });

  static const defaults = NotificationPrefs(
    enabled: true,
    kinds: {
      HermesNotificationKind.approval: true,
      HermesNotificationKind.input: true,
      HermesNotificationKind.turnDone: true,
      HermesNotificationKind.turnError: true,
      HermesNotificationKind.backgroundDone: true,
      HermesNotificationKind.credits: true,
      HermesNotificationKind.plugin: true,
    },
  );

  /// Whether [kind] may post: the master switch gates every kind.
  bool kindEnabled(HermesNotificationKind kind) => _notifBool(
    _notifPlan(
      () => rust_notif.notifKindEnabledCode(
        enabled: enabled,
        kindOn: kinds[kind] == true,
      ),
    ),
  );

  NotificationPrefs copyWith({
    bool? enabled,
    HermesNotificationKind? kind,
    bool? kindValue,
    WindowsCompletionSound? completionSound,
    bool? shareWindowActivity,
    bool? muteAppSounds,
    bool? pushPreviews,
    bool? pushPreviewsLockScreen,
  }) {
    final nextKinds = Map<HermesNotificationKind, bool>.from(kinds);
    if (kind != null && kindValue != null) {
      nextKinds[kind] = kindValue;
    }
    return NotificationPrefs(
      enabled: enabled ?? this.enabled,
      kinds: nextKinds,
      completionSound: completionSound ?? this.completionSound,
      shareWindowActivity: shareWindowActivity ?? this.shareWindowActivity,
      muteAppSounds: muteAppSounds ?? this.muteAppSounds,
      pushPreviews: pushPreviews ?? this.pushPreviews,
      pushPreviewsLockScreen:
          pushPreviewsLockScreen ?? this.pushPreviewsLockScreen,
    );
  }

  factory NotificationPrefs.fromJson(Map<String, dynamic> json) {
    final kinds = Map<HermesNotificationKind, bool>.from(defaults.kinds);
    final rawKinds = json['kinds'];
    if (rawKinds is Map) {
      final present = [
        for (final kind in HermesNotificationKind.values)
          rawKinds[kind.name] is bool ? 1 : 0,
      ];
      final values = [
        for (final kind in HermesNotificationKind.values)
          rawKinds[kind.name] == true ? 1 : 0,
      ];
      final plan = _notifPlan(
        () => rust_notif.notifKindsPlan(present: present, values: values),
      );
      if (plan.length != HermesNotificationKind.values.length) {
        throw NotificationPrefsPlanError(
          'notification kinds plan malformed: $plan',
        );
      }
      for (var i = 0; i < plan.length; i++) {
        final expected = present[i] == 1 ? values[i] : 1;
        if (plan[i] != expected) {
          throw NotificationPrefsPlanError(
            'notification kinds plan invalid: $plan',
          );
        }
        kinds[HermesNotificationKind.values[i]] = plan[i] == 1;
      }
    }
    bool storedBool(String key, bool fallback) {
      final code = _notifPlan(
        () => rust_notif.storedBoolCode(
          isBool: json[key] is bool,
          value: json[key] == true,
        ),
      );
      // -1 decline: absent or non-bool, caller default applies.
      if (code == -1) return fallback;
      return _notifBool(code);
    }

    WindowsCompletionSound sound() {
      final name = json['windowsSound'];
      final index = _notifPlan(
        () => rust_notif.notifSoundIndex(name: name is String ? name : ''),
      );
      if (index < 0 || index >= WindowsCompletionSound.values.length) {
        throw NotificationPrefsPlanError(
          'notification sound index invalid: $index',
        );
      }
      return WindowsCompletionSound.values[index];
    }

    return NotificationPrefs(
      enabled: storedBool('enabled', true),
      kinds: kinds,
      shareWindowActivity: storedBool('shareWindowActivity', false),
      muteAppSounds: storedBool('muteAppSounds', false),
      pushPreviews: storedBool('pushPreviews', true),
      pushPreviewsLockScreen: storedBool('pushPreviewsLockScreen', false),
      completionSound: sound(),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    if (shareWindowActivity) 'shareWindowActivity': true,
    if (muteAppSounds) 'muteAppSounds': true,
    if (!pushPreviews) 'pushPreviews': false,
    if (pushPreviewsLockScreen) 'pushPreviewsLockScreen': true,
    if (completionSound != WindowsCompletionSound.system)
      'windowsSound': completionSound.name,
    'kinds': {for (final entry in kinds.entries) entry.key.name: entry.value},
  };
}

/// The live value every dispatcher reads synchronously; the settings screen
/// writes through [NotificationPrefsStore] so the change persists per device.
final ValueNotifier<NotificationPrefs> notificationPrefs = ValueNotifier(
  NotificationPrefs.defaults,
);

/// Convenience for dispatchers: may [kind] post right now?
bool notificationKindEnabled(HermesNotificationKind kind) =>
    notificationPrefs.value.kindEnabled(kind);

/// Loads and persists [notificationPrefs] on this device.
abstract final class NotificationPrefsStore {
  static const storageKey = 'hermes_notification_prefs';

  /// Reads the persisted value into [notificationPrefs]. Safe to call on every
  /// startup; a corrupt value keeps the defaults, but a Rust plan failure
  /// throws [NotificationPrefsPlanError] fail-loud for the caller to route.
  static Future<void> load() async {
    try {
      final store = await SharedPreferences.getInstance();
      final raw = store.getString(storageKey);
      if (raw == null) return;
      final parsed = jsonDecode(raw);
      if (parsed is Map<String, dynamic>) {
        notificationPrefs.value = NotificationPrefs.fromJson(parsed);
      }
    } on NotificationPrefsPlanError {
      rethrow;
    } catch (_) {
      // A corrupt value must never block startup; defaults stay in place.
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    final next = notificationPrefs.value.copyWith(enabled: enabled);
    notificationPrefs.value = next;
    await _persist(next);
  }

  static Future<void> setShareWindowActivity(bool value) async {
    final next = notificationPrefs.value.copyWith(shareWindowActivity: value);
    notificationPrefs.value = next;
    await _persist(next);
  }

  static Future<void> setMuteAppSounds(bool value) async {
    final next = notificationPrefs.value.copyWith(muteAppSounds: value);
    notificationPrefs.value = next;
    await _persist(next);
  }

  static Future<void> setPushPreviews(bool value) async {
    final next = notificationPrefs.value.copyWith(pushPreviews: value);
    notificationPrefs.value = next;
    await _persist(next);
  }

  static Future<void> setPushPreviewsLockScreen(bool value) async {
    final next = notificationPrefs.value.copyWith(
      pushPreviewsLockScreen: value,
    );
    notificationPrefs.value = next;
    await _persist(next);
  }

  static Future<void> setWindowsSound(WindowsCompletionSound sound) async {
    final next = notificationPrefs.value.copyWith(completionSound: sound);
    notificationPrefs.value = next;
    await _persist(next);
  }

  static Future<void> setKind(HermesNotificationKind kind, bool value) async {
    final next = notificationPrefs.value.copyWith(kind: kind, kindValue: value);
    notificationPrefs.value = next;
    await _persist(next);
  }

  static Future<void> _persist(NotificationPrefs prefs) async {
    try {
      final store = await SharedPreferences.getInstance();
      await store.setString(storageKey, jsonEncode(prefs.toJson()));
    } catch (_) {
      // Persistence is best-effort: the live value already changed.
    }
  }
}
