/// Remappable keyboard shortcuts, device-local.
///
/// The registry holds the actions the shell can bind and the defaults the
/// shell used before this layer existed. Bindings are stored as stable
/// serialized chords so a future store can share one preferences file.
/// Duplicate chords are never repaired — they are reported so the UI can show
/// the conflict; the binding keeps the default for that action.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueNotifier, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/shortcuts.dart' as rust_shortcuts;

final class _ScPlanError extends StateError {
  _ScPlanError(super.m);
}

T _sc<T>(T Function() f) {
  try {
    return f();
  } on _ScPlanError {
    rethrow;
  } catch (e) {
    throw _ScPlanError('shortcuts plan: $e');
  }
}

int _scCode(int c, int max) {
  if (c < 0 || c > max) throw _ScPlanError('shortcuts code $c');
  return c;
}

/// Broadcasts whenever [ShortcutsStore] persists or resets a key chord.
final ValueNotifier<int> shortcutsStoreChanges = ValueNotifier<int>(0);

/// Whether [platform] also answers each uncustomized Cmd (meta) default with
/// its Ctrl twin (Ctrl+K for Cmd+K). Windows and Linux keyboards use Ctrl as
/// the shortcut modifier (meta is the Windows/Super key); Android and Fuchsia
/// hardware keyboards follow the same convention. macOS and iOS never get the
/// twins: there Ctrl+letter is a text-editing command (Ctrl+K deletes to the
/// end of the line, Ctrl+A moves to the line start) that the app must not
/// steal from a focused text field.
bool shortcutsAddCtrlTwins(TargetPlatform platform) =>
    _scCode(
      _sc(
        () => rust_shortcuts.shortcutTwinsCode(platformIndex: platform.index),
      ),
      1,
    ) ==
    1;

/// A stable identifier for a bindable action.
enum ShortcutAction {
  commandPalette,
  newChat,
  search,
  settings,
  tab1,
  tab2,
  tab3,
  tab4,
}

extension ShortcutActionIds on ShortcutAction {
  /// Stable string id persisted in preferences.
  String get id => name;
}

/// A single chord, optionally with modifier flags. Serializes stably.
class KeyChord {
  const KeyChord({
    required this.key,
    this.meta = false,
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
  });

  final LogicalKeyboardKey key;
  final bool meta;
  final bool ctrl;
  final bool shift;
  final bool alt;

  /// Canonical name for the chord, derived from the explicit registry.
  String get keyName => _normalizedKeyName(key) ?? 'key:${key.keyId}';

  /// e.g. `meta+alt+shift+keyK`
  String serialize() => _sc(
    () => rust_shortcuts.shortcutSerialize(
      meta: meta,
      ctrl: ctrl,
      shift: shift,
      alt: alt,
      keyName: keyName,
    ),
  );

  /// Parses a serialized chord. Returns null for an unparseable or empty
  /// value. The modifier order is normalized (meta, ctrl, shift, alt).
  static KeyChord? parse(String? raw) {
    if (raw == null) return null;
    final plan = _sc(() => rust_shortcuts.shortcutParsePlan(raw: raw));
    if (plan.isEmpty || (plan.first != '0' && plan.first != '1')) {
      throw _ScPlanError('shortcut parse plan');
    }
    if (plan.first == '0') return null;
    if (plan.length != 6 ||
        plan.sublist(1, 5).any((v) => v != '0' && v != '1')) {
      throw _ScPlanError('shortcut parse plan');
    }
    final key = _keyByName(plan[5]);
    if (key == null) return null;
    return KeyChord(
      key: key,
      meta: plan[1] == '1',
      ctrl: plan[2] == '1',
      shift: plan[3] == '1',
      alt: plan[4] == '1',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KeyChord &&
      other.key == key &&
      other.meta == meta &&
      other.ctrl == ctrl &&
      other.shift == shift &&
      other.alt == alt;

  @override
  int get hashCode => Object.hash(key, meta, ctrl, shift, alt);
}

/// Explicit name → key table. Anything not listed here cannot be serialized
/// to a stable name, so it is rejected by [parse] and by [serialize].
const _supportedKeys = <String, LogicalKeyboardKey>{
  'keyA': LogicalKeyboardKey.keyA,
  'keyB': LogicalKeyboardKey.keyB,
  'keyC': LogicalKeyboardKey.keyC,
  'keyD': LogicalKeyboardKey.keyD,
  'keyE': LogicalKeyboardKey.keyE,
  'keyF': LogicalKeyboardKey.keyF,
  'keyG': LogicalKeyboardKey.keyG,
  'keyH': LogicalKeyboardKey.keyH,
  'keyI': LogicalKeyboardKey.keyI,
  'keyJ': LogicalKeyboardKey.keyJ,
  'keyK': LogicalKeyboardKey.keyK,
  'keyL': LogicalKeyboardKey.keyL,
  'keyM': LogicalKeyboardKey.keyM,
  'keyN': LogicalKeyboardKey.keyN,
  'keyO': LogicalKeyboardKey.keyO,
  'keyP': LogicalKeyboardKey.keyP,
  'keyQ': LogicalKeyboardKey.keyQ,
  'keyR': LogicalKeyboardKey.keyR,
  'keyS': LogicalKeyboardKey.keyS,
  'keyT': LogicalKeyboardKey.keyT,
  'keyU': LogicalKeyboardKey.keyU,
  'keyV': LogicalKeyboardKey.keyV,
  'keyW': LogicalKeyboardKey.keyW,
  'keyX': LogicalKeyboardKey.keyX,
  'keyY': LogicalKeyboardKey.keyY,
  'keyZ': LogicalKeyboardKey.keyZ,
  'digit0': LogicalKeyboardKey.digit0,
  'digit1': LogicalKeyboardKey.digit1,
  'digit2': LogicalKeyboardKey.digit2,
  'digit3': LogicalKeyboardKey.digit3,
  'digit4': LogicalKeyboardKey.digit4,
  'digit5': LogicalKeyboardKey.digit5,
  'digit6': LogicalKeyboardKey.digit6,
  'digit7': LogicalKeyboardKey.digit7,
  'digit8': LogicalKeyboardKey.digit8,
  'digit9': LogicalKeyboardKey.digit9,
  'comma': LogicalKeyboardKey.comma,
  'period': LogicalKeyboardKey.period,
  'slash': LogicalKeyboardKey.slash,
  'semicolon': LogicalKeyboardKey.semicolon,
  'quoteSingle': LogicalKeyboardKey.quoteSingle,
  'backslash': LogicalKeyboardKey.backslash,
  'minus': LogicalKeyboardKey.minus,
  'equal': LogicalKeyboardKey.equal,
  'bracketLeft': LogicalKeyboardKey.bracketLeft,
  'bracketRight': LogicalKeyboardKey.bracketRight,
  'backquote': LogicalKeyboardKey.backquote,
  'enter': LogicalKeyboardKey.enter,
  'space': LogicalKeyboardKey.space,
  'escape': LogicalKeyboardKey.escape,
  'tab': LogicalKeyboardKey.tab,
  'arrowLeft': LogicalKeyboardKey.arrowLeft,
  'arrowRight': LogicalKeyboardKey.arrowRight,
  'arrowUp': LogicalKeyboardKey.arrowUp,
  'arrowDown': LogicalKeyboardKey.arrowDown,
  'home': LogicalKeyboardKey.home,
  'end': LogicalKeyboardKey.end,
  'pageUp': LogicalKeyboardKey.pageUp,
  'pageDown': LogicalKeyboardKey.pageDown,
  'insert': LogicalKeyboardKey.insert,
  'delete': LogicalKeyboardKey.delete,
};

/// Reverse of the forward table — canonical name for a key.
/// Keys not in the table serialize as `key:<keyId>` and cannot re-parse.
String? _normalizedKeyName(LogicalKeyboardKey key) {
  for (final entry in _supportedKeys.entries) {
    if (entry.value.keyId == key.keyId) return entry.key;
  }
  return null;
}

/// Human-readable key names → LogicalKeyboardKey. Kept small and explicit.
LogicalKeyboardKey? _keyByName(String name) {
  return _supportedKeys[name];
}

/// Read-only view of supported keys for UI chord pickers on touch/narrow devices.
Map<String, LogicalKeyboardKey> get supportedShortcutKeys =>
    Map<String, LogicalKeyboardKey>.unmodifiable(_supportedKeys);

/// Formats a [KeyChord] for human-readable badges (e.g. `⌘ K` or `Ctrl + K`).
String formatKeyChord(KeyChord chord, {bool appleSymbols = false}) => _sc(
  () => rust_shortcuts.shortcutFormatChord(
    meta: chord.meta,
    ctrl: chord.ctrl,
    alt: chord.alt,
    shift: chord.shift,
    keyName: chord.keyName,
    appleSymbols: appleSymbols,
  ),
);

/// Human-friendly label for a canonical key name from [supportedShortcutKeys].
String formatShortcutKeyName(String keyName) =>
    _sc(() => rust_shortcuts.shortcutFormatKeyName(keyName: keyName));

/// Registry: the stable actions, their defaults, and their labels.
class ShortcutRegistry {
  const ShortcutRegistry._();

  /// Default bindings — mirror the pre-registry shell bindings, which used
  /// the platform-appropriate modifier. The platform layer decides whether
  /// the default is meta (macOS/iOS) or ctrl (Windows/Linux).
  static const defaults = <ShortcutAction, String>{
    ShortcutAction.commandPalette: 'meta+keyK',
    ShortcutAction.newChat: 'meta+keyN',
    ShortcutAction.search: 'meta+keyF',
    ShortcutAction.settings: 'meta+comma',
    ShortcutAction.tab1: 'meta+digit1',
    ShortcutAction.tab2: 'meta+digit2',
    ShortcutAction.tab3: 'meta+digit3',
    ShortcutAction.tab4: 'meta+digit4',
  };

  static const labels = <ShortcutAction, String>{
    ShortcutAction.commandPalette: 'Command palette',
    ShortcutAction.newChat: 'New chat',
    ShortcutAction.search: 'Search',
    ShortcutAction.settings: 'Settings',
    ShortcutAction.tab1: 'Go to tab 1',
    ShortcutAction.tab2: 'Go to tab 2',
    ShortcutAction.tab3: 'Go to tab 3',
    ShortcutAction.tab4: 'Go to tab 4',
  };

  /// The actions in display order.
  static const actions = [
    ShortcutAction.commandPalette,
    ShortcutAction.newChat,
    ShortcutAction.search,
    ShortcutAction.settings,
    ShortcutAction.tab1,
    ShortcutAction.tab2,
    ShortcutAction.tab3,
    ShortcutAction.tab4,
  ];

  static String label(ShortcutAction action) => labels[action] ?? action.name;

  static KeyChord defaultChord(ShortcutAction action) {
    final raw = _sc(
      () => rust_shortcuts.shortcutDefaultRaw(actionIndex: action.index),
    );
    final parsed = raw.isEmpty ? null : KeyChord.parse(raw);
    if (parsed == null) throw _ScPlanError('shortcut default decline $action');
    return parsed;
  }
}

/// Device-local shortcut store. The read is non-destructive: an unknown or
/// unparseable persisted value falls back to the default for that action.
/// The private plan error deliberately propagates (it cannot be caught by
/// name outside this library): a Rust/Dart plan mismatch must stay loud,
/// not silently reset bindings.
class ShortcutsStore {
  ShortcutsStore(this._prefs);

  static const preferenceKey = 'shortcut_bindings_v1';

  final SharedPreferences _prefs;

  Map<String, String> readMap() {
    final raw = _prefs.getString(preferenceKey);
    if (raw == null || raw.isEmpty) return <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, String>{};
      final out = <String, String>{};
      for (final entry in decoded.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || value is! String) continue;
        if (KeyChord.parse(value) == null) continue;
        out[key] = value;
      }
      return Map<String, String>.unmodifiable(out);
    } on _ScPlanError {
      rethrow;
    } catch (_) {
      return <String, String>{};
    }
  }

  KeyChord chordFor(ShortcutAction action) {
    final raw = readMap()[action.id];
    if (raw != null) {
      final parsed = KeyChord.parse(raw);
      if (parsed != null) return parsed;
    }
    return ShortcutRegistry.defaultChord(action);
  }

  /// All bindings for the current action set, in display order.
  Map<ShortcutAction, KeyChord> allBindings() {
    return {
      for (final action in ShortcutRegistry.actions) action: chordFor(action),
    };
  }

  Future<void> setChord(ShortcutAction action, KeyChord chord) async {
    final map = Map<String, String>.from(readMap());
    map[action.id] = chord.serialize();
    await _prefs.setString(preferenceKey, jsonEncode(map));
    shortcutsStoreChanges.value++;
  }

  Future<void> resetToDefaults() async {
    await _prefs.remove(preferenceKey);
    shortcutsStoreChanges.value++;
  }

  Future<void> resetAction(ShortcutAction action) async {
    final map = Map<String, String>.from(readMap());
    map.remove(action.id);
    if (map.isEmpty) {
      await _prefs.remove(preferenceKey);
    } else {
      await _prefs.setString(preferenceKey, jsonEncode(map));
    }
    shortcutsStoreChanges.value++;
  }

  /// What fires on [platform] (default: the current one) and which custom
  /// bindings collide with something that would fire. See [ShortcutPlan].
  ShortcutPlan plan({TargetPlatform? platform}) =>
      ShortcutPlan.resolve(readMap(), platform ?? defaultTargetPlatform);

  /// Chords claimed by two actions among the bindings that actually fire on
  /// [platform] (default: the current one), including the automatic Ctrl
  /// twins on Windows and Linux. Empty when every binding is distinct. Each
  /// entry is `[actionA, actionB, sharedChord]` (serialized chord).
  List<List<dynamic>> conflicts({TargetPlatform? platform}) => [
    for (final conflict in plan(platform: platform).conflicts)
      [conflict.first, conflict.second, conflict.chord.serialize()],
  ];
}

/// How a chord reaches its action.
enum ShortcutBindingKind {
  /// The action's own chord (default or custom), shown in Settings.
  primary,

  /// The automatic Ctrl twin of an uncustomized Cmd default (Windows, Linux).
  /// Settings shows it as part of the default (`Cmd/Ctrl + K`).
  ctrlTwin,

  /// A hidden convenience (Shift+Cmd/Ctrl+F for search). It never conflicts:
  /// it simply stops firing when any other binding claims the chord.
  alias,
}

/// One chord that fires one action.
class ShortcutBinding {
  const ShortcutBinding(
    this.action,
    this.chord, {
    this.kind = ShortcutBindingKind.primary,
  });

  final ShortcutAction action;
  final KeyChord chord;
  final ShortcutBindingKind kind;
}

/// Two actions claiming the same chord.
class ShortcutConflict {
  const ShortcutConflict(this.first, this.second, this.chord);

  final ShortcutAction first;
  final ShortcutAction second;
  final KeyChord chord;
}

/// The single answer to "what does this chord do here", shared by the key
/// handler ([bindings]) and Settings ([conflicts]) so they cannot disagree.
///
/// Every visible binding takes part: each action's chord and, where the
/// platform adds them, the Ctrl twins of uncustomized Cmd defaults. A custom
/// chord that collides with any of them is reported and reverted to the
/// action's default (with its twin), repeatedly until nothing collides, so a
/// conflict never silently takes another action's shortcut away.
class ShortcutPlan {
  const ShortcutPlan._({
    required this.bindings,
    required this.conflicts,
    required this.reverted,
  });

  /// Every chord that fires, each at most once, in priority order.
  final List<ShortcutBinding> bindings;

  /// Collisions found among the configured bindings.
  final List<ShortcutConflict> conflicts;

  /// Actions whose custom chord was reverted to the default.
  final Set<ShortcutAction> reverted;

  /// The chord → action table the key handler installs.
  Map<KeyChord, ShortcutAction> get firing => {
    for (final binding in bindings) binding.chord: binding.action,
  };

  static ShortcutPlan resolve(
    Map<String, String> customMap,
    TargetPlatform platform,
  ) {
    final twins = shortcutsAddCtrlTwins(platform);
    final plan = _sc(
      () => rust_shortcuts.shortcutPlanPlan(
        custom: [
          for (final a in ShortcutRegistry.actions) customMap[a.id] ?? '',
        ],
        twins: twins,
      ),
    );
    if (plan.isEmpty || plan.first != '1') {
      throw _ScPlanError('shortcut plan decline');
    }
    var at = 1;
    int nextInt() {
      if (at >= plan.length) throw _ScPlanError('shortcut plan truncated');
      final v = int.tryParse(plan[at++]);
      if (v == null || v < 0) throw _ScPlanError('shortcut plan int');
      return v;
    }

    String nextStr() {
      if (at >= plan.length) throw _ScPlanError('shortcut plan truncated');
      return plan[at++];
    }

    ShortcutAction nextAction() {
      final v = nextInt();
      if (v >= ShortcutRegistry.actions.length) {
        throw _ScPlanError('shortcut action $v');
      }
      return ShortcutRegistry.actions[v];
    }

    final bindings = <ShortcutBinding>[];
    for (var i = 0, n = nextInt(); i < n; i++) {
      final a = nextAction();
      final chord = KeyChord.parse(nextStr());
      final k = nextInt();
      if (k >= ShortcutBindingKind.values.length || chord == null) {
        throw _ScPlanError('shortcut binding');
      }
      bindings.add(
        ShortcutBinding(a, chord, kind: ShortcutBindingKind.values[k]),
      );
    }
    final conflicts = <ShortcutConflict>[];
    for (var i = 0, n = nextInt(); i < n; i++) {
      final a = nextAction();
      final b = nextAction();
      final chord = KeyChord.parse(nextStr());
      if (chord == null) throw _ScPlanError('shortcut conflict');
      conflicts.add(ShortcutConflict(a, b, chord));
    }
    final reverted = <ShortcutAction>{
      for (var i = 0, n = nextInt(); i < n; i++) nextAction(),
    };
    if (at != plan.length) throw _ScPlanError('shortcut plan trailing');
    return ShortcutPlan._(
      bindings: List.unmodifiable(bindings),
      conflicts: List.unmodifiable(conflicts),
      reverted: Set.unmodifiable(reverted),
    );
  }
}

/// True for Cmd/Ctrl + C, V, X, Z, A or Y (with or without Shift): the
/// clipboard, undo/redo and select-all commands of every text field. Binding
/// an app shortcut there takes the command away from the composer, so
/// Settings warns about it.
bool isTextEditingChord(KeyChord chord) =>
    _scCode(
      _sc(
        () => rust_shortcuts.shortcutTextEditingCode(
          meta: chord.meta,
          ctrl: chord.ctrl,
          alt: chord.alt,
          keyName: chord.keyName,
        ),
      ),
      1,
    ) ==
    1;
