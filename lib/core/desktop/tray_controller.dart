/// Opt-in tray / menu-bar icon for the primary window.
///
/// Dart owns the policy (whether the icon shows, its localized menu, what an
/// item does); the runner only draws the icon and reports which item the
/// user chose through `onTrayAction`. Off by default.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop_os.dart';

import '../../src/rust/api/hotkey_tray.dart' as rust_ht;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustHtInitStarted = false;
void _rustHtFallbackInit() {
  if (_rustHtInitStarted) return;
  _rustHtInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

T? _rustHt<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    _rustHtFallbackInit();
    return null;
  }
}

/// What a tray menu item does. The wire id is what the runner reports.
enum TrayAction {
  open('open'),
  newChat('new-chat'),
  quickEntry('quick-entry'),
  pauseNotifications('pause-notifications'),
  quit('quit');

  const TrayAction(this.wireId);

  final String wireId;

  static TrayAction? fromWire(Object? id) {
    final index = _rustHt(
      () => rust_ht.trayActionIndex(
        wire: id is String ? id : '',
        isString: id is String,
      ),
    );
    if (index != null) return index < 0 ? null : values[index];
    for (final action in values) {
      if (action.wireId == id) return action;
    }
    return null;
  }
}

/// The menu text, resolved by the caller in the device language.
@immutable
class TrayLabels {
  const TrayLabels({
    required this.tooltip,
    required this.open,
    required this.newChat,
    required this.quickEntry,
    required this.pauseNotifications,
    required this.quit,
  });

  final String tooltip;
  final String open;
  final String newChat;
  final String quickEntry;
  final String pauseNotifications;
  final String quit;
}

enum TrayStatus {
  /// The user has not turned the icon on (the default).
  off,

  /// The runner reports the icon is installed.
  shown,

  /// The icon is on but this desktop has no tray the runner can use.
  unsupported,
}

class TrayController {
  TrayController({
    required this._prefs,
    required this._labels,
    required this._onAction,
    required this._notificationsPaused,
    this._quickEntryAvailable,
    this._refreshOn,
    this._channel = DesktopOsChannels.shell,
  });

  final DesktopOsPrefs _prefs;
  final TrayLabels Function() _labels;
  final void Function(TrayAction action) _onAction;
  final bool Function() _notificationsPaused;
  final bool Function()? _quickEntryAvailable;
  final Listenable? _refreshOn;
  final MethodChannel _channel;

  final ValueNotifier<TrayStatus> status = ValueNotifier(TrayStatus.off);

  /// Whether the runner can show a tray icon on this desktop
  /// (`isTraySupported`): null until it answers, false without a runner.
  /// Settings offers the tray switches only when this is true.
  final ValueNotifier<bool?> supported = ValueNotifier(null);

  Future<void> _queue = Future<void>.value();
  bool _started = false;
  bool _disposed = false;
  bool _installed = false;

  void start() {
    final startCode = _rustHt(
      () => rust_ht.desktopStartCode(started: _started, disposed: _disposed),
    );
    if (startCode != null ? startCode == 0 : (_started || _disposed)) return;
    _started = true;
    _channel.setMethodCallHandler(_onCall);
    desktopOsPrefsChanges.addListener(_refresh);
    _refreshOn?.addListener(_refresh);
    unawaited(querySupport());
    _refresh();
  }

  /// Asks the runner whether this desktop has a usable tray.
  Future<bool> querySupport() async {
    bool answer;
    try {
      answer = await _channel.invokeMethod<bool>('isTraySupported') == true;
    } on MissingPluginException {
      answer = false;
    } on PlatformException {
      answer = false;
    }
    if (!_disposed) supported.value = answer;
    return answer;
  }

  void _refresh() => unawaited(sync());

  /// Applies the saved preference. Calls run in order, and each reads the
  /// state when it runs, so the last change wins.
  Future<void> sync() => _queue = _queue.then((_) => _apply());

  /// The menu sent to the runner for the current state.
  @visibleForTesting
  List<Map<String, Object>> menuItems() {
    final labels = _labels();
    final quick = _quickEntryAvailable?.call() ?? false;
    final plan = _rustHt(() => rust_ht.trayMenuPlan(quickAvailable: quick));
    if (plan != null) {
      final byIndex = <int, Map<String, Object>>{
        0: {'id': TrayAction.open.wireId, 'label': labels.open},
        1: {'id': TrayAction.newChat.wireId, 'label': labels.newChat},
        2: {'id': TrayAction.quickEntry.wireId, 'label': labels.quickEntry},
        3: {
          'id': TrayAction.pauseNotifications.wireId,
          'label': labels.pauseNotifications,
          'checked': _notificationsPaused(),
        },
        4: {
          'id': TrayAction.quit.wireId,
          'label': labels.quit,
          'separatorBefore': true,
        },
      };
      return [for (final i in plan) byIndex[i]!];
    }
    return [
      {'id': TrayAction.open.wireId, 'label': labels.open},
      {'id': TrayAction.newChat.wireId, 'label': labels.newChat},
      if (quick)
        {'id': TrayAction.quickEntry.wireId, 'label': labels.quickEntry},
      {
        'id': TrayAction.pauseNotifications.wireId,
        'label': labels.pauseNotifications,
        'checked': _notificationsPaused(),
      },
      {
        'id': TrayAction.quit.wireId,
        'label': labels.quit,
        'separatorBefore': true,
      },
    ];
  }

  Future<void> _apply() async {
    final enabled = !_disposed && _prefs.trayEnabled;
    final applyCode = _rustHt(
      () => rust_ht.trayApplyCode(
        disposed: _disposed,
        enabledPref: _prefs.trayEnabled,
        installed: _installed,
      ),
    );
    if (applyCode != null ? applyCode == 0 : (!enabled && !_installed)) {
      if (!_disposed) status.value = TrayStatus.off;
      return;
    }
    final arguments = enabled
        ? <String, Object>{
            'enabled': true,
            'closeToTray': _prefs.closeToTray,
            'tooltip': _labels().tooltip,
            'items': menuItems(),
          }
        : const <String, Object>{'enabled': false, 'closeToTray': false};
    bool shown;
    try {
      shown = await _channel.invokeMethod<bool>('setTray', arguments) == true;
    } on MissingPluginException {
      shown = false;
    } on PlatformException {
      shown = false;
    }
    _installed = enabled && shown;
    if (_disposed) return;
    final statusCode = _rustHt(
      () => rust_ht.trayStatusCode(enabled: enabled, shown: shown),
    );
    status.value = statusCode != null
        ? TrayStatus.values[statusCode]
        : !enabled
        ? TrayStatus.off
        : shown
        ? TrayStatus.shown
        : TrayStatus.unsupported;
  }

  Future<Object?> _onCall(MethodCall call) async {
    final action = TrayAction.fromWire(call.arguments);
    final plan = _rustHt(
      () => rust_ht.trayCallPlan(
        method: call.method,
        disposed: _disposed,
        trayEnabled: _prefs.trayEnabled,
        actionIndex: action?.index ?? -1,
        quickAvailable: _quickEntryAvailable?.call() ?? false,
      ),
    );
    if (plan != null) {
      if (plan.first == 1) {
        final shown = call.arguments == true;
        _installed = shown;
        final statusCode = _rustHt(
          () => rust_ht.trayStatusCode(enabled: true, shown: shown),
        );
        status.value = statusCode != null
            ? TrayStatus.values[statusCode]
            : shown
            ? TrayStatus.shown
            : TrayStatus.unsupported;
        if (shown) supported.value = true;
      } else if (plan.first == 2) {
        _onAction(TrayAction.values[plan[1]]);
      }
      return null;
    }
    if (_disposed) return null;
    if (call.method == 'onTrayStatus') {
      // The icon appeared or went away after setTray answered (a tray host
      // started late, or the desktop shell restarted).
      if (!_prefs.trayEnabled) return null;
      final shown = call.arguments == true;
      _installed = shown;
      status.value = shown ? TrayStatus.shown : TrayStatus.unsupported;
      if (shown) supported.value = true;
      return null;
    }
    if (call.method != 'onTrayAction') return null;
    final fallbackAction = TrayAction.fromWire(call.arguments);
    // Unknown ids (or a quick-entry item that is not offered) do nothing.
    if (fallbackAction == null) return null;
    if (fallbackAction == TrayAction.quickEntry &&
        !(_quickEntryAvailable?.call() ?? false)) {
      return null;
    }
    _onAction(fallbackAction);
    return null;
  }

  /// Removes the icon and stops listening. Safe to call more than once.
  Future<void> dispose() async {
    final disposeCode = _rustHt(
      () => rust_ht.desktopDisposeCode(disposed: _disposed),
    );
    if (disposeCode != null ? disposeCode == 0 : _disposed) return;
    _disposed = true;
    desktopOsPrefsChanges.removeListener(_refresh);
    _refreshOn?.removeListener(_refresh);
    _channel.setMethodCallHandler(null);
    await (_queue = _queue.then((_) => _apply()));
  }
}
