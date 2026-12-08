import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/notification_tailnet.dart' as rust_notif;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustNotifInitStarted = false;

void _noteRustNotifFailure() {
  if (!_rustNotifInitStarted) {
    _rustNotifInitStarted = true;
    RustLib.init().catchError((_) {});
  }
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
  const NotificationPrefs({
    required this.enabled,
    required this.kinds,
    this.completionSound = WindowsCompletionSound.system,
    this.shareWindowActivity = false,
    this.muteAppSounds = false,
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
  bool kindEnabled(HermesNotificationKind kind) {
    try {
      return rust_notif.notifKindEnabledCode(
            enabled: enabled,
            kindOn: kinds[kind] == true,
          ) ==
          1;
    } catch (_) {
      _noteRustNotifFailure();
      return enabled && kinds[kind] == true;
    }
  }

  NotificationPrefs copyWith({
    bool? enabled,
    HermesNotificationKind? kind,
    bool? kindValue,
    WindowsCompletionSound? completionSound,
    bool? shareWindowActivity,
    bool? muteAppSounds,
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
    );
  }

  factory NotificationPrefs.fromJson(Map<String, dynamic> json) {
    final kinds = Map<HermesNotificationKind, bool>.from(defaults.kinds);
    final rawKinds = json['kinds'];
    if (rawKinds is Map) {
      List<int>? plan;
      try {
        plan = rust_notif.notifKindsPlan(
          present: [
            for (final kind in HermesNotificationKind.values)
              rawKinds[kind.name] is bool ? 1 : 0,
          ],
          values: [
            for (final kind in HermesNotificationKind.values)
              rawKinds[kind.name] == true ? 1 : 0,
          ],
        );
        if (plan.length != HermesNotificationKind.values.length) {
          plan = null;
        }
      } catch (_) {
        _noteRustNotifFailure();
      }
      if (plan != null) {
        for (var i = 0; i < HermesNotificationKind.values.length; i++) {
          kinds[HermesNotificationKind.values[i]] = plan[i] == 1;
        }
      } else {
        for (final kind in HermesNotificationKind.values) {
          final value = rawKinds[kind.name];
          if (value is bool) {
            kinds[kind] = value;
          }
        }
      }
    }
    bool storedBool(String key, bool fallback) {
      try {
        final code = rust_notif.storedBoolCode(
          isBool: json[key] is bool,
          value: json[key] == true,
        );
        return code < 0 ? fallback : code == 1;
      } catch (_) {
        _noteRustNotifFailure();
        return json[key] is bool ? json[key] as bool : fallback;
      }
    }

    WindowsCompletionSound sound() {
      try {
        final name = json['windowsSound'];
        return WindowsCompletionSound
            .values[rust_notif.notifSoundIndex(name: name is String ? name : '')];
      } catch (_) {
        _noteRustNotifFailure();
        return WindowsCompletionSound.values
                .where((s) => s.name == json['windowsSound'])
                .firstOrNull ??
            WindowsCompletionSound.system;
      }
    }

    return NotificationPrefs(
      enabled: storedBool('enabled', true),
      kinds: kinds,
      shareWindowActivity: storedBool('shareWindowActivity', false),
      muteAppSounds: storedBool('muteAppSounds', false),
      completionSound: sound(),
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    if (shareWindowActivity) 'shareWindowActivity': true,
    if (muteAppSounds) 'muteAppSounds': true,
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
  /// startup; a corrupt value keeps the defaults instead of throwing.
  static Future<void> load() async {
    try {
      final store = await SharedPreferences.getInstance();
      final raw = store.getString(storageKey);
      if (raw == null) return;
      final parsed = jsonDecode(raw);
      if (parsed is Map<String, dynamic>) {
        notificationPrefs.value = NotificationPrefs.fromJson(parsed);
      }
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
