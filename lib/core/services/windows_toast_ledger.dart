import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/toast_ledger.dart' as rust_toast;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class WindowsToastPlanError extends StateError {
  WindowsToastPlanError(super.message);
}

T _toastPlan<T>(T Function() call) {
  try {
    return call();
  } on WindowsToastPlanError {
    rethrow;
  } catch (err) {
    throw WindowsToastPlanError('plan failed: $err');
  }
}

/// Per-process ordering for the one on-disk Windows activation ledger. All
/// sinks and saved-account transactions must participate, not just one window.
abstract final class WindowsToastLedger {
  static const key = 'windows_toast_tickets_v1';
  static Future<void>? _tail;

  static Future<T> serialized<T>(Future<T> Function() action) async {
    final previous = _tail;
    final release = Completer<void>();
    _tail = release.future;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      if (identical(_tail, release.future)) _tail = null;
      release.complete();
    }
  }

  /// Commit revocation *before* any saved-account data changes. Restoring an
  /// old credential value must never bring its original tickets back to life.
  static Future<void> revokeConnections(Iterable<String> changed) {
    final ids = changed.toSet();
    return serialized(() async {
      if (ids.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      // An unacknowledged setString may have changed the preferences cache.
      await prefs.reload();
      final raw = prefs.getString(key);
      if (raw == null) return;
      final entries = jsonDecode(raw) as Map<String, dynamic>;
      final count = entries.length;
      final keys = entries.keys.toList();
      final kinds = <int>[];
      final connections = <String>[];
      for (final row in entries.values) {
        if (row is! Map) {
          kinds.add(0);
          connections.add('');
        } else {
          final target = row['target'];
          if (target is Map && target['connection'] is String) {
            kinds.add(1);
            connections.add(target['connection'] as String);
          } else {
            kinds.add(2);
            connections.add('');
          }
        }
      }
      final wantRemove = <int>[
        for (var i = 0; i < keys.length; i++)
          if (kinds[i] == 0 || (kinds[i] == 1 && ids.contains(connections[i])))
            i,
      ];
      final plan = _toastPlan(
        () => rust_toast.toastRevokePlan(
          rowKinds: kinds,
          connections: connections,
          changed: ids.toList(),
        ),
      );
      // Decline sah: non-ASCII connection/changed id keeps Dart plain.
      if (plan.length == 1 && plan[0] == -1) {
        final plain = [
          ...connections,
          ...ids,
        ].every((v) => v.codeUnits.every((unit) => unit <= 127));
        if (plain) throw WindowsToastPlanError('toast declined plain input');
      } else if (plan.length != wantRemove.length ||
          plan.asMap().entries.any((e) => e.value != wantRemove[e.key])) {
        throw WindowsToastPlanError('toast mismatch: $plan');
      }
      // Validate exact before mutating entries / writing prefs.
      for (final index in wantRemove.reversed) {
        entries.remove(keys[index]);
      }
      if (entries.length == count) return;
      if (!await prefs.setString(key, jsonEncode(entries))) {
        throw StateError('Windows notification revocation failed');
      }
    });
  }
}
