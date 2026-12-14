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

/// Rust tray plan failed/malformed. Fail-loud, fence at callers.
final class TrayPlanError extends StateError {
  TrayPlanError(super.message);
}

T _htPlan<T>(T Function() call) {
  try {
    return call();
  } on TrayPlanError {
    rethrow;
  } catch (_) {
    throw TrayPlanError('tray plan failed');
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
    TrayAction? twin;
    for (final action in values) {
      if (action.wireId == id) twin = action;
    }
    if (id is String && _hasUnpairedSurrogate(id)) return twin;
    final index = _htPlan(
      () => rust_ht.trayActionIndex(
        wire: id is String ? id : '',
        isString: id is String,
      ),
    );
    if (index != (twin?.index ?? -1)) {
      throw TrayPlanError('trayActionIndex payload');
    }
    return twin;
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
    final twin = !_started && !_disposed;
    final startCode = _htPlan(
      () => rust_ht.desktopStartCode(started: _started, disposed: _disposed),
    );
    if (startCode != (twin ? 1 : 0)) {
      throw TrayPlanError('desktopStartCode payload');
    }
    if (!twin) return;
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

  void _refresh() {
    unawaited(
      sync().onError((Object e, StackTrace st) {
        // Fail-loud terstruktur, bukan unhandled async error.
        FlutterError.reportError(
          FlutterErrorDetails(exception: e, stack: st, library: 'tray'),
        );
      }),
    );
  }

  /// Applies the saved preference. Calls run in order, and each reads the
  /// state when it runs, so the last change wins.
  Future<void> sync() {
    final operation = _queue.then((_) => _apply());
    // Satu PlanError dilaporkan sekali lewat future ini; queue direset
    // supaya sync berikutnya tidak skip selamanya.
    _queue = operation.catchError((Object _) {});
    return operation;
  }

  /// The menu sent to the runner for the current state.
  @visibleForTesting
  List<Map<String, Object>> menuItems() {
    final quick = _quickEntryAvailable?.call() ?? false;
    final plan = _htPlan(() => rust_ht.trayMenuPlan(quickAvailable: quick));
    final expected = quick ? [0, 1, 2, 3, 4] : [0, 1, 3, 4];
    if (plan.length != expected.length ||
        !List.generate(
          plan.length,
          (i) => plan[i] == expected[i],
        ).every((ok) => ok)) {
      throw TrayPlanError('trayMenuPlan payload');
    }
    final labels = _labels();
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
    final applyTwin = !enabled && !_installed ? 0 : (enabled ? 1 : 2);
    final applyCode = _htPlan(
      () => rust_ht.trayApplyCode(
        disposed: _disposed,
        enabledPref: _prefs.trayEnabled,
        installed: _installed,
      ),
    );
    if (applyCode != applyTwin) {
      throw TrayPlanError('trayApplyCode payload');
    }
    if (applyTwin == 0) {
      if (!_disposed) status.value = TrayStatus.off;
      return;
    }
    // Prevalidasi kedua kemungkinan kode status sebelum invoke/mutasi.
    for (final shown in const [true, false]) {
      final twin = !enabled
          ? TrayStatus.off
          : shown
          ? TrayStatus.shown
          : TrayStatus.unsupported;
      final code = _htPlan(
        () => rust_ht.trayStatusCode(enabled: enabled, shown: shown),
      );
      if (code != twin.index) {
        throw TrayPlanError('trayStatusCode payload');
      }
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
    final statusTwin = !enabled
        ? TrayStatus.off
        : shown
        ? TrayStatus.shown
        : TrayStatus.unsupported;
    final statusCode = _htPlan(
      () => rust_ht.trayStatusCode(enabled: enabled, shown: shown),
    );
    if (statusCode != statusTwin.index) {
      throw TrayPlanError('trayStatusCode payload');
    }
    status.value = statusTwin;
  }

  Future<Object?> _onCall(MethodCall call) async {
    final action = TrayAction.fromWire(call.arguments);
    final quick = _quickEntryAvailable?.call() ?? false;
    // Twin plain: 0 abaikan, 1 status, 2 aksi.
    final int kindTwin;
    if (_disposed) {
      kindTwin = 0;
    } else if (call.method == 'onTrayStatus') {
      kindTwin = _prefs.trayEnabled ? 1 : 0;
    } else if (call.method != 'onTrayAction' ||
        action == null ||
        (action == TrayAction.quickEntry && !quick)) {
      kindTwin = 0;
    } else {
      kindTwin = 2;
    }
    if (!_hasUnpairedSurrogate(call.method)) {
      final plan = _htPlan(
        () => rust_ht.trayCallPlan(
          method: call.method,
          disposed: _disposed,
          trayEnabled: _prefs.trayEnabled,
          actionIndex: action?.index ?? -1,
          quickAvailable: quick,
        ),
      );
      final expected = [kindTwin, kindTwin == 2 ? action!.index : -1];
      if (plan.length != 2 ||
          plan[0] != expected[0] ||
          plan[1] != expected[1]) {
        throw TrayPlanError('trayCallPlan payload');
      }
    }
    if (kindTwin == 1) {
      final shown = call.arguments == true;
      final statusTwin = shown ? TrayStatus.shown : TrayStatus.unsupported;
      final statusCode = _htPlan(
        () => rust_ht.trayStatusCode(enabled: true, shown: shown),
      );
      if (statusCode != statusTwin.index) {
        throw TrayPlanError('trayStatusCode payload');
      }
      _installed = shown;
      status.value = statusTwin;
      if (shown) supported.value = true;
    } else if (kindTwin == 2) {
      _onAction(action!);
    }
    return null;
  }

  /// Removes the icon and stops listening. Safe to call more than once.
  Future<void> dispose() async {
    if (_disposed) return;
    Object? planError;
    try {
      final disposeCode = _htPlan(
        () => rust_ht.desktopDisposeCode(disposed: _disposed),
      );
      if (disposeCode != 1) throw TrayPlanError('desktopDisposeCode payload');
    } on TrayPlanError catch (e) {
      planError = e;
    }
    // Cleanup plain tidak plan-gated, baru rethrow.
    _disposed = true;
    desktopOsPrefsChanges.removeListener(_refresh);
    _refreshOn?.removeListener(_refresh);
    _channel.setMethodCallHandler(null);
    try {
      await (_queue = _queue.then((_) => _apply()));
    } on TrayPlanError catch (e) {
      planError ??= e;
      // Plan layer rusak: tetap matikan ikon secara plain.
      if (_installed) {
        try {
          await _channel.invokeMethod<bool>('setTray', const {
            'enabled': false,
            'closeToTray': false,
          });
        } on MissingPluginException {
          // Runner gone; icon gone with it.
        } on PlatformException {
          // Best-effort plain cleanup.
        }
        _installed = false;
      }
    }
    if (planError != null) throw planError;
  }
}
