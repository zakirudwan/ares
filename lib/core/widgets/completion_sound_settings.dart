import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../src/rust/api/completion_sound_settings.dart' as rust_csnd;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart';
import '../services/notification_prefs.dart';
import '../services/turn_notification_service.dart';

bool _rustCsndInitStarted = false;

void _noteRustCsndFailure() {
  if (!_rustCsndInitStarted) {
    _rustCsndInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _csndCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustCsndFailure();
    return fallback();
  }
}

/// Activity sharing and the completion sound, shared by the Classic and
/// NextGen notification settings (both already listen to
/// [NotificationPrefsStore]). The same control is shown on every platform.
///
/// The sound picker never sits in a [ListTile]'s `trailing` slot: on a narrow
/// phone with large text a trailing menu takes the whole tile width. The tile
/// shows the current choice as its subtitle and opens a sheet that wraps.
class CompletionSoundSettings extends StatelessWidget {
  const CompletionSoundSettings({
    super.key,
    required this.prefs,
    this.contentPadding,
    this.showActivityShare = true,
  });
  final NotificationPrefs prefs;

  /// Row inset; null keeps the Material default (Classic layout).
  final EdgeInsetsGeometry? contentPadding;

  /// NextGen shows activity sharing with server push instead.
  final bool showActivityShare;

  static String soundLabel(AppLocalizations l, WindowsCompletionSound sound) {
    // Only the code crosses to Rust, pinned to the enum order
    // system/mail/reminder/silent = 0/1/2/3; l10n stays Dart and
    // only the selected getter is evaluated.
    final soundCode = switch (sound) {
      WindowsCompletionSound.system => 0,
      WindowsCompletionSound.mail => 1,
      WindowsCompletionSound.reminder => 2,
      WindowsCompletionSound.silent => 3,
    };
    return switch (_csndCode(
      () => rust_csnd.csndSoundLabelCode(soundCode: soundCode).toInt(),
      () => soundCode,
    )) {
      0 => l.completion_sound_system,
      1 => l.completion_sound_mail,
      2 => l.completion_sound_reminder,
      3 => l.completion_sound_silent,
      _ => switch (sound) {
        WindowsCompletionSound.system => l.completion_sound_system,
        WindowsCompletionSound.mail => l.completion_sound_mail,
        WindowsCompletionSound.reminder => l.completion_sound_reminder,
        WindowsCompletionSound.silent => l.completion_sound_silent,
      },
    };
  }

  static Future<void> _choose(WindowsCompletionSound sound) async {
    await NotificationPrefsStore.setWindowsSound(sound);
    await TurnNotificationService.shared.pruneCompletionChannels();
  }

  Future<void> _pick(BuildContext context) {
    final l = context.sharedL10n;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.completion_sound,
                  style: Theme.of(sheet).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                RadioGroup<WindowsCompletionSound>(
                  groupValue: prefs.completionSound,
                  onChanged: (value) {
                    // Pop always happens, including a null value, and
                    // never waits for the unawaited choose.
                    switch (_csndCode(
                      () => rust_csnd
                          .csndPickCode(valuePresent: value != null)
                          .toInt(),
                      () => value != null ? 1 : 0,
                    )) {
                      case 1:
                        unawaited(_choose(value!));
                        Navigator.of(sheet).pop();
                      case 0:
                        Navigator.of(sheet).pop();
                      default:
                        if (value != null) unawaited(_choose(value));
                        Navigator.of(sheet).pop();
                    }
                  },
                  child: Column(
                    children: [
                      for (final sound in WindowsCompletionSound.values)
                        RadioListTile<WindowsCompletionSound>(
                          key: ValueKey('completion-sound-${sound.name}'),
                          value: sound,
                          title: Text(soundLabel(l, sound)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    // Resolved once per build; isAndroid is read fresh each build so
    // platform overrides in tests still apply. Unknown masks decline
    // to the original flags per bit.
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final mask = _csndCode(
      () => rust_csnd
          .csndLayoutMask(
            showActivityShare: showActivityShare,
            isAndroid: isAndroid,
          )
          .toInt(),
      () => (showActivityShare ? 1 : 0) | (isAndroid ? 2 : 0),
    );
    final showShare = mask >= 0 && mask <= 3
        ? mask & 1 == 1
        : showActivityShare;
    final androidScope = mask >= 0 && mask <= 3 ? mask & 2 == 2 : isAndroid;
    return Column(
      children: [
        if (showShare)
          SwitchListTile(
            key: const ValueKey('share-chat-activity'),
            contentPadding: contentPadding,
            title: Text(l.chat_activity_share),
            subtitle: Text(l.chat_activity_share_hint),
            value: prefs.shareWindowActivity,
            onChanged: NotificationPrefsStore.setShareWindowActivity,
          ),
        ListTile(
          key: const ValueKey('completion-sound'),
          contentPadding: contentPadding,
          title: Text(l.completion_sound),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(soundLabel(l, prefs.completionSound)),
              Text(
                androidScope
                    ? l.completion_sound_scope_android
                    : l.completion_sound_scope,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          trailing: const Icon(Icons.arrow_drop_down),
          onTap: () => _pick(context),
        ),
        SwitchListTile(
          key: const ValueKey('mute-app-sounds'),
          contentPadding: contentPadding,
          title: Text(l.app_sounds_mute),
          subtitle: Text(l.app_sounds_mute_hint),
          value: prefs.muteAppSounds,
          onChanged: NotificationPrefsStore.setMuteAppSounds,
        ),
      ],
    );
  }
}
