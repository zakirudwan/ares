import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/toast_ledger.dart' as rust_toast;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustToastInitStarted = false;

void _noteRustToastFailure() {
  if (!_rustToastInitStarted) {
    _rustToastInitStarted = true;
    RustLib.init().catchError((_) {});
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
      List<int>? plan;
      try {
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
        final result = rust_toast.toastRevokePlan(
          rowKinds: kinds,
          connections: connections,
          changed: ids.toList(),
        );
        if (!(result.length == 1 && result[0] == -1)) plan = result;
      } catch (_) {
        _noteRustToastFailure();
      }
      if (plan != null) {
        for (final index in plan) {
          entries.remove(keys[index]);
        }
      } else {
        entries.removeWhere((_, row) {
          if (row is! Map) return true;
          final target = row['target'];
          return target is Map && ids.contains(target['connection']);
        });
      }
      if (entries.length == count) return;
      if (!await prefs.setString(key, jsonEncode(entries))) {
        throw StateError('Windows notification revocation failed');
      }
    });
  }
}
