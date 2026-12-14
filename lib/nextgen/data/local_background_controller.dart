// "Keep working in background for cloud models" for the on-device Hermes
// account. The native side (persistent foreground-service notification) is
// reached through [LocalRuntimeBackgroundPlatform]; the on-device model stays
// foreground-only whatever this says.
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/local_runtime_platform.dart';
import '../../core/services/turn_notification_service.dart';
import '../../src/rust/api/barge_desktop_background.dart' as rust_barge;

class LocalBackgroundPlanError implements Exception {
  LocalBackgroundPlanError(this.message);
  final String message;
  @override
  String toString() => 'LocalBackgroundPlanError: $message';
}

/// Unpaired surrogates cannot cross FFI as a Rust String; decline.
bool _hasUnpairedSurrogate(String text) {
  for (var i = 0; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= text.length) return true;
      final next = text.codeUnitAt(i + 1);
      if (next < 0xdc00 || next > 0xdfff) return true;
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

enum LocalBackgroundIssue {
  /// Notifications were not allowed, so the persistent notice cannot show.
  permissionDenied,

  /// This build's native runtime cannot run in the background (yet).
  unavailable,

  /// The native side refused for another reason.
  failed,
}

Future<bool> _defaultNotificationPermission() async {
  final service = TurnNotificationService.shared;
  await service.ensureInitialized(requestPermission: true);
  return service.permissionGranted;
}

class LocalCloudBackgroundController extends ChangeNotifier {
  LocalCloudBackgroundController({
    LocalRuntimeBackgroundPlatform? platform,
    Future<bool> Function()? requestNotificationPermission,
  }) : _platform = platform ?? MethodChannelLocalRuntimeBackground(),
       _requestPermission =
           requestNotificationPermission ?? _defaultNotificationPermission;

  static LocalCloudBackgroundController instance =
      LocalCloudBackgroundController();

  /// Device-local, non-secret preference; excluded from config backups like
  /// the other background-work choices.
  static const prefsKey = 'ares_local_cloud_background_enabled';

  final LocalRuntimeBackgroundPlatform _platform;
  final Future<bool> Function() _requestPermission;

  bool _enabled = false;
  bool _busy = false;
  bool _loaded = false;
  LocalBackgroundIssue? _issue;
  int _revision = 0;

  bool get enabled => _enabled;
  bool get busy => _busy;
  bool get loaded => _loaded;
  LocalBackgroundIssue? get issue => _issue;

  /// Reads the saved choice and re-asserts it to the native side (which may
  /// have been restarted). A failed re-assert turns the switch off.
  Future<void> load() async {
    final revision = _revision;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool(prefsKey) ?? false;
    if (revision != _revision) return;
    _loaded = true;
    if (!saved) {
      _enabled = false;
      notifyListeners();
      return;
    }
    final result = await _platform.setBackgroundEnabled(true);
    if (revision != _revision) return;
    try {
      await _loadResult(result, revision);
    } on LocalBackgroundPlanError {
      if (revision == _revision) {
        _enabled = false;
        _issue = LocalBackgroundIssue.failed;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<void> _loadResult(
    LocalRuntimeBackgroundResult result,
    int revision,
  ) async {
    final wantEnabled = result.ok && result.enabled;
    final wantIssue = wantEnabled ? null : _issueFor(result);
    final errorCode = result.errorCode;
    if (errorCode == null || !_hasUnpairedSurrogate(errorCode)) {
      final List<int> plan;
      try {
        plan = rust_barge
            .backgroundResultPlan(
              ok: result.ok,
              enabled: result.enabled,
              errorCode: result.errorCode,
            )
            .map((e) => e.toInt())
            .toList();
      } catch (_) {
        throw LocalBackgroundPlanError('background result plan failed');
      }
      final wantPlan = <int>[wantEnabled ? 1 : 0, wantIssue?.index ?? -1];
      if (plan.length != 2 ||
          plan[0] != wantPlan[0] ||
          plan[1] != wantPlan[1]) {
        throw LocalBackgroundPlanError('background result plan mismatch');
      }
    }
    _enabled = wantEnabled;
    if (!wantEnabled) _issue = wantIssue;
    notifyListeners();
  }

  /// Turns background operation on (asking for notification permission
  /// first) or off. Returns the resulting state. The preference is saved
  /// only after the native side confirms.
  Future<bool> setEnabled(bool value) async {
    if (_busy) return _enabled;
    final revision = ++_revision;
    _busy = true;
    _issue = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!value) {
        await _platform.setBackgroundEnabled(false);
        await prefs.setBool(prefsKey, false);
        if (revision == _revision) _enabled = false;
        return false;
      }
      final granted = await _requestPermission();
      if (revision != _revision) return _enabled;
      if (!granted) {
        _issue = LocalBackgroundIssue.permissionDenied;
        _enabled = false;
        return false;
      }
      final result = await _platform.setBackgroundEnabled(true);
      if (revision != _revision) return _enabled;
      if (!result.ok || !result.enabled) {
        _issue = _issueFor(result);
        _enabled = false;
        return false;
      }
      await prefs.setBool(prefsKey, true);
      _enabled = true;
      return true;
    } on LocalBackgroundPlanError {
      if (revision == _revision) {
        _enabled = false;
        _issue = LocalBackgroundIssue.failed;
      }
      rethrow;
    } catch (_) {
      if (revision == _revision) {
        _issue = LocalBackgroundIssue.failed;
        _enabled = false;
      }
      return false;
    } finally {
      if (revision == _revision) {
        _busy = false;
        _loaded = true;
        notifyListeners();
      }
    }
  }

  static LocalBackgroundIssue _issueFor(LocalRuntimeBackgroundResult result) {
    final want = result.errorCode == 'unavailable' || result.errorCode == null
        ? LocalBackgroundIssue.unavailable
        : result.errorCode == 'permission_denied'
        ? LocalBackgroundIssue.permissionDenied
        : LocalBackgroundIssue.failed;
    final errorCode = result.errorCode;
    if (errorCode != null && _hasUnpairedSurrogate(errorCode)) return want;
    final int code;
    try {
      code = rust_barge.backgroundIssueCode(errorCode: result.errorCode);
    } catch (_) {
      throw LocalBackgroundPlanError('background issue plan failed');
    }
    if (code != want.index) {
      throw LocalBackgroundPlanError('background issue plan mismatch');
    }
    return want;
  }
}
