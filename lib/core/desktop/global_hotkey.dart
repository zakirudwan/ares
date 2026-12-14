/// Opt-in, remappable system-wide hotkey that toggles quick entry.
///
/// Dart validates the chord (a real modifier, not a reserved OS chord, not
/// an in-app shortcut) before the runner registers it; the runner reports a
/// chord another app owns as a conflict. The hotkey is unregistered when it
/// is turned off, remapped, and when the app exits.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../services/shortcuts_store.dart';
import 'desktop_os.dart';

import '../../src/rust/api/hotkey_tray.dart' as rust_ht;

/// Rust hotkey plan failed/malformed. Fail-loud, fence at callers.
final class HotkeyPlanError extends StateError {
  HotkeyPlanError(super.message);
}

T _htPlan<T>(T Function() call) {
  try {
    return call();
  } on HotkeyPlanError {
    rethrow;
  } catch (_) {
    throw HotkeyPlanError('hotkey plan failed');
  }
}

bool _hasUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

enum HotkeyStatus {
  /// Off (the default).
  off,

  /// Registered with the OS.
  registered,

  /// Another app already owns the chord.
  conflict,

  /// The desktop cannot register a global hotkey (e.g. Wayland).
  unsupported,

  /// Dart rejected the chord before asking the OS ([HotkeyCheck.problem]).
  invalid,
}

enum HotkeyProblem {
  /// Needs Cmd, Ctrl or Alt so ordinary typing never triggers it.
  noModifier,

  /// The Windows / Super key belongs to the OS shell on Windows and Linux.
  superKey,

  /// The system uses this chord (app switching, Spotlight, …).
  reserved,

  /// The chord is one of Ares' own in-app shortcuts.
  inAppShortcut,
}

@immutable
class HotkeyCheck {
  const HotkeyCheck(this.problem, [this.action]);

  static const ok = HotkeyCheck(null);

  final HotkeyProblem? problem;

  /// The in-app action the chord collides with.
  final ShortcutAction? action;

  bool get isOk => problem == null;
}

bool _isApple(TargetPlatform platform) {
  final twin =
      platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
  final code = _htPlan(() => rust_ht.hotkeyAppleCode(platform: platform.index));
  if (code != (twin ? 1 : 0)) throw HotkeyPlanError('hotkeyAppleCode payload');
  return twin;
}

/// Cmd+Shift+Space on macOS, Ctrl+Shift+Space elsewhere (Desktop's default).
KeyChord defaultQuickEntryChord(TargetPlatform platform) => _isApple(platform)
    ? const KeyChord(key: LogicalKeyboardKey.space, meta: true, shift: true)
    : const KeyChord(key: LogicalKeyboardKey.space, ctrl: true, shift: true);

const _reservedApple = {
  'meta+space', // Spotlight
  'ctrl+space', // input source
  'meta+alt+space', // Finder search
  'meta+keyQ',
  'meta+keyW',
  'meta+keyH',
  'meta+keyM',
  'meta+tab',
  'meta+shift+tab',
  'meta+backquote',
  'meta+shift+digit3',
  'meta+shift+digit4',
  'meta+shift+digit5',
  'meta+ctrl+keyQ', // lock screen
  'meta+ctrl+space', // character viewer
};

const _reservedOther = {
  'alt+tab',
  'alt+shift+tab',
  'alt+space', // window menu
  'alt+escape',
  'ctrl+escape', // Start menu
  'ctrl+shift+escape', // Task Manager
  'ctrl+alt+delete',
  'ctrl+alt+keyT', // terminal on many Linux desktops
  'ctrl+alt+keyL', // lock on many Linux desktops
};

/// Checks [chord] as a global hotkey on [platform] against [inApp] (the
/// effective in-app shortcuts). On Windows and Linux an uncustomized Cmd
/// shortcut also answers to Ctrl, so both forms collide.
HotkeyCheck checkGlobalHotkey(
  KeyChord chord, {
  required TargetPlatform platform,
  required Map<ShortcutAction, KeyChord> inApp,
}) {
  final entries = inApp.entries.toList();
  final twin = _checkGlobalHotkeyDart(chord, platform: platform, inApp: inApp);
  final serialized = chord.serialize();
  if (_hasUnpairedSurrogate(serialized) ||
      entries.any((e) => _hasUnpairedSurrogate(e.value.keyName))) {
    return twin;
  }
  final plan = _htPlan(
    () => rust_ht.hotkeyCheckPlan(
      platform: platform.index,
      meta: chord.meta,
      ctrl: chord.ctrl,
      alt: chord.alt,
      serialized: serialized,
      bindingKeys: [for (final e in entries) e.value.keyName],
      bindingMeta: [for (final e in entries) e.value.meta],
      bindingCtrl: [for (final e in entries) e.value.ctrl],
      bindingShift: [for (final e in entries) e.value.shift],
      bindingAlt: [for (final e in entries) e.value.alt],
    ),
  );
  final twinCode = switch (twin.problem) {
    null => 0,
    HotkeyProblem.noModifier => 1,
    HotkeyProblem.superKey => 2,
    HotkeyProblem.reserved => 3,
    HotkeyProblem.inAppShortcut => 4,
  };
  final twinIndex = twin.problem == HotkeyProblem.inAppShortcut
      ? entries.indexWhere((e) => e.key == twin.action)
      : -1;
  if (plan.length != 2 || plan[0] != twinCode || plan[1] != twinIndex) {
    throw HotkeyPlanError('hotkeyCheckPlan payload');
  }
  return twin;
}

HotkeyCheck _checkGlobalHotkeyDart(
  KeyChord chord, {
  required TargetPlatform platform,
  required Map<ShortcutAction, KeyChord> inApp,
}) {
  final apple = _isApple(platform);
  if (!apple && chord.meta) return const HotkeyCheck(HotkeyProblem.superKey);
  if (!(chord.meta || chord.ctrl || chord.alt)) {
    return const HotkeyCheck(HotkeyProblem.noModifier);
  }
  final serialized = chord.serialize();
  if ((apple ? _reservedApple : _reservedOther).contains(serialized)) {
    return const HotkeyCheck(HotkeyProblem.reserved);
  }
  for (final entry in inApp.entries) {
    final binding = entry.value;
    if (binding == chord) {
      return HotkeyCheck(HotkeyProblem.inAppShortcut, entry.key);
    }
    if (!apple && binding.meta && !binding.ctrl) {
      final mirror = KeyChord(
        key: binding.key,
        ctrl: true,
        shift: binding.shift,
        alt: binding.alt,
      );
      if (mirror == chord) {
        return HotkeyCheck(HotkeyProblem.inAppShortcut, entry.key);
      }
    }
  }
  return HotkeyCheck.ok;
}

class GlobalHotkeyController {
  GlobalHotkeyController({
    required this._prefs,
    required this._onPressed,
    this._shortcuts,
    this._channel = DesktopOsChannels.hotkey,
    TargetPlatform? platform,
  }) : _platform = platform ?? defaultTargetPlatform;

  final DesktopOsPrefs _prefs;
  final VoidCallback _onPressed;
  final ShortcutsStore? _shortcuts;
  final MethodChannel _channel;
  final TargetPlatform _platform;

  final ValueNotifier<HotkeyStatus> status = ValueNotifier(HotkeyStatus.off);

  /// Whether the runner can register a global shortcut on this desktop
  /// (`isSupported`; false on Wayland and without a runner): null until it
  /// answers. Settings offers the switch only when this is true.
  final ValueNotifier<bool?> supported = ValueNotifier(null);

  /// Why the saved chord was rejected, when [status] is invalid.
  HotkeyCheck lastCheck = HotkeyCheck.ok;

  Future<void> _queue = Future<void>.value();
  KeyChord? _registered;
  bool _started = false;
  bool _disposed = false;

  TargetPlatform get platform => _platform;

  /// The saved chord, or the platform default.
  KeyChord get chord =>
      KeyChord.parse(_prefs.hotkeyChord) ?? defaultQuickEntryChord(_platform);

  /// Validates a candidate chord against the current in-app shortcuts.
  HotkeyCheck check(KeyChord candidate) => checkGlobalHotkey(
    candidate,
    platform: _platform,
    inApp: _shortcuts?.allBindings() ?? _defaultBindings(),
  );

  static Map<ShortcutAction, KeyChord> _defaultBindings() => {
    for (final action in ShortcutRegistry.actions)
      action: ShortcutRegistry.defaultChord(action),
  };

  void start() {
    final twin = !_started && !_disposed;
    final startCode = _htPlan(
      () => rust_ht.desktopStartCode(started: _started, disposed: _disposed),
    );
    if (startCode != (twin ? 1 : 0)) {
      throw HotkeyPlanError('desktopStartCode payload');
    }
    if (!twin) return;
    _started = true;
    _channel.setMethodCallHandler(_onCall);
    desktopOsPrefsChanges.addListener(_refresh);
    shortcutsStoreChanges.addListener(_refresh);
    unawaited(querySupport());
    _refresh();
  }

  /// Asks the runner whether this desktop allows a global shortcut.
  Future<bool> querySupport() async {
    bool answer;
    try {
      answer = await _channel.invokeMethod<bool>('isSupported') == true;
    } on MissingPluginException {
      answer = false;
    } on PlatformException {
      answer = false;
    }
    if (!_disposed) supported.value = answer;
    return answer;
  }

  void _refresh() {
    unawaited(
      sync().onError((Object e, StackTrace st) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: e, stack: st, library: 'hotkey'),
        );
      }),
    );
  }

  /// Applies the saved preference; calls run in order and the last wins.
  /// A failed apply reports to its caller but never poisons the queue.
  Future<void> sync() {
    final run = _queue.then((_) => _apply());
    _queue = run.catchError((Object _) {});
    return run;
  }

  Future<void> _apply() async {
    try {
      await _applyInner();
    } on HotkeyPlanError {
      // Plain fence: never leave a native registration behind on plan
      // failure, even if _registered was never recorded.
      _registered = null;
      try {
        await _channel.invokeMethod<void>('unregister');
      } on MissingPluginException {
        // Nothing was registered natively.
      } on PlatformException {
        // Runner releases on window close anyway.
      }
      if (_disposed) status.value = HotkeyStatus.off;
      rethrow;
    }
  }

  Future<void> _applyInner() async {
    final wanted = chord;
    final verdict = check(wanted);
    final twinCode = (_disposed || !_prefs.hotkeyEnabled)
        ? 0
        : !verdict.isOk
        ? 1
        : _registered == wanted
        ? 2
        : 3;
    final applyCode = _htPlan(
      () => rust_ht.hotkeyApplyCode(
        disposed: _disposed,
        enabled: _prefs.hotkeyEnabled,
        verdictOk: verdict.isOk,
        registeredSame: _registered == wanted,
      ),
    );
    if (applyCode != twinCode) {
      throw HotkeyPlanError('hotkeyApplyCode payload');
    }
    if (applyCode == 0) {
      await _unregister();
      if (!_disposed) status.value = HotkeyStatus.off;
      return;
    }
    lastCheck = verdict;
    if (applyCode == 1) {
      await _unregister();
      status.value = HotkeyStatus.invalid;
      return;
    }
    if (applyCode == 2) {
      status.value = HotkeyStatus.registered;
      return;
    }
    // Prevalidate every result outcome before native side effects.
    for (final (sample, present, twin) in <(String, bool, int)>[
      ('registered', true, 0),
      ('conflict', true, 1),
      ('invalid', true, 2),
      ('unsupported', true, 3),
      ('', false, 3),
    ]) {
      if (_htPlan(
            () => rust_ht.hotkeyResultCode(result: sample, present: present),
          ) !=
          twin) {
        throw HotkeyPlanError('hotkeyResultCode payload');
      }
    }
    await _unregister();
    String? result;
    try {
      result = await _channel.invokeMethod<String>('register', {
        'key': wanted.keyName,
        'meta': wanted.meta,
        'ctrl': wanted.ctrl,
        'alt': wanted.alt,
        'shift': wanted.shift,
      });
    } on MissingPluginException {
      result = 'unsupported';
    } on PlatformException {
      result = 'unsupported';
    }
    if (_disposed) {
      if (result == 'registered') {
        _registered = wanted;
        await _unregister();
      }
      return;
    }
    final resultTwinCode = switch (result) {
      'registered' => 0,
      'conflict' => 1,
      'invalid' => 2,
      _ => 3,
    };
    if (result != null && _hasUnpairedSurrogate(result)) {
      _applyResultCode(resultTwinCode, wanted);
      return;
    }
    final resultCode = _htPlan(
      () => rust_ht.hotkeyResultCode(
        result: result ?? '',
        present: result != null,
      ),
    );
    if (resultCode != resultTwinCode) {
      throw HotkeyPlanError('hotkeyResultCode payload');
    }
    _applyResultCode(resultCode, wanted);
  }

  void _applyResultCode(int code, KeyChord wanted) {
    switch (code) {
      case 0:
        _registered = wanted;
        status.value = HotkeyStatus.registered;
      case 1:
        status.value = HotkeyStatus.conflict;
      case 2:
        status.value = HotkeyStatus.invalid;
      default:
        status.value = HotkeyStatus.unsupported;
        supported.value = false;
    }
  }

  Future<void> _unregister() async {
    if (_registered == null) return;
    _registered = null;
    try {
      await _channel.invokeMethod<void>('unregister');
    } on MissingPluginException {
      // Nothing was registered natively.
    } on PlatformException {
      // The runner releases the hotkey when the window closes anyway.
    }
  }

  Future<Object?> _onCall(MethodCall call) async {
    final twin = call.method == 'onHotKey' && !_disposed && _registered != null;
    if (!_hasUnpairedSurrogate(call.method)) {
      final callCode = _htPlan(
        () => rust_ht.hotkeyCallCode(
          method: call.method,
          disposed: _disposed,
          registered: _registered != null,
        ),
      );
      if (callCode != (twin ? 1 : 0)) {
        throw HotkeyPlanError('hotkeyCallCode payload');
      }
    }
    if (twin) _onPressed();
    return null;
  }

  /// Unregisters the hotkey and stops listening (app exit).
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    desktopOsPrefsChanges.removeListener(_refresh);
    shortcutsStoreChanges.removeListener(_refresh);
    _channel.setMethodCallHandler(null);
    Object? planError;
    try {
      final disposeCode = _htPlan(
        () => rust_ht.desktopDisposeCode(disposed: false),
      );
      if (disposeCode != 1) {
        throw HotkeyPlanError('desktopDisposeCode payload');
      }
    } on HotkeyPlanError catch (e) {
      planError = e;
    }
    try {
      await sync();
    } on HotkeyPlanError catch (e) {
      planError ??= e;
      _registered = null;
      try {
        await _channel.invokeMethod<void>('unregister');
      } on MissingPluginException {
        // Nothing was registered natively.
      } on PlatformException {
        // Runner releases on window close anyway.
      }
      status.value = HotkeyStatus.off;
    }
    if (planError != null) throw planError;
  }
}
