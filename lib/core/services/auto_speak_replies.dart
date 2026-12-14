import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/bool_prefs.dart' as rust_bool_prefs;

/// Rust-only preference plan failure; never masked as a Dart fallback.
final class AutoSpeakPlanError extends StateError {
  AutoSpeakPlanError(super.message);
}

/// Whether replies are read aloud automatically after a turn completes.
///
/// Opt-in, off by default: reading a reply aloud out loud is a visible side
/// effect, so it is never on until the user asks for it. Stored in
/// [SharedPreferences] so it survives restarts and never leaves the device.
/// Separate from the per-chat in-chat "Spoken replies" toggle, which still
/// governs hands-free/voice-turn playback.
final ValueNotifier<bool> autoSpeakRepliesEnabled = ValueNotifier(false);

/// Loads and persists [autoSpeakRepliesEnabled] on this device.
abstract final class AutoSpeakRepliesStore {
  static const storageKey = 'hermes_auto_speak_replies';

  /// Reads the persisted value into [autoSpeakRepliesEnabled]. Safe to call on
  /// every startup; a failed read keeps the default instead of blocking
  /// startup.
  static Future<void> load() async {
    try {
      final store = await SharedPreferences.getInstance();
      final value = store.getBool(storageKey);
      try {
        autoSpeakRepliesEnabled.value = rust_bool_prefs.boolPrefResolve(
          storedCode: value == null ? -1 : (value ? 1 : 0),
          defaultValue: autoSpeakRepliesEnabled.value,
        );
      } catch (e) {
        throw AutoSpeakPlanError('auto-speak resolve plan failed: $e');
      }
    } on AutoSpeakPlanError {
      rethrow; // Plan failure is fail-loud, not a startup read failure.
    } catch (_) {
      // A failed read must never block startup; the default stays in place.
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    autoSpeakRepliesEnabled.value = enabled;
    try {
      final store = await SharedPreferences.getInstance();
      await store.setBool(storageKey, enabled);
    } catch (_) {
      // The live value already changed; persistence can retry on a later write.
    }
  }
}

/// The replies Classic auto-read has read, per chat, for as long as the app
/// runs (memory only): each reply is read at most once, however often its
/// snapshot is applied again or its chat route comes back.
///
/// A reply is named by its turn/submission id and/or its durable row id,
/// never by its text: two turns can both say "Done.". Bounded, oldest chats
/// and replies first out.
abstract final class AutoReadLedger {
  /// Chat key → reply keys: chats least recently used first, replies oldest
  /// first.
  static final _chats = <String, Set<String>>{};

  /// Claims the reply named by [replyKeys] in [chatKey]. True only the first
  /// time: false when any of the keys was claimed before, and false with no
  /// key at all (a reply with no identity cannot be read at most once).
  static bool claim(String chatKey, Iterable<String> replyKeys) {
    final keys = replyKeys.where((key) => key.isNotEmpty).toSet();
    if (keys.isEmpty) return false;
    final List<int> plan;
    final int evict;
    try {
      plan = rust_bool_prefs.autoReadClaimPlan(
        spoken: (_chats[chatKey] ?? const <String>{}).toList(),
        replyKeys: keys.toList(),
      );
      evict = rust_bool_prefs.autoReadChatEvict(
        chatsAfterInsert: _chats.length + (_chats.containsKey(chatKey) ? 0 : 1),
      );
    } catch (e) {
      throw AutoSpeakPlanError('auto-read claim plan failed: $e');
    }
    // Validate exact plan before any ledger mutation (fence).
    if (plan.length != 2 ||
        plan[0] < 1 ||
        plan[0] > 2 ||
        plan[1] < 0 ||
        evict < 0 ||
        evict > _chats.length) {
      throw AutoSpeakPlanError(
        'auto-read claim plan malformed: $plan evict=$evict',
      );
    }
    final spoken = _chats.remove(chatKey) ?? <String>{};
    _chats[chatKey] = spoken;
    for (var i = 0; i < evict; i++) {
      _chats.remove(_chats.keys.first);
    }
    spoken.addAll(keys);
    if (plan[0] == 1) return false;
    for (var i = 0; i < plan[1]; i++) {
      spoken.remove(spoken.first);
    }
    return true;
  }

  @visibleForTesting
  static void reset() => _chats.clear();
}
