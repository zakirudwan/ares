import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/intake_pending.dart' as rust_pending;

/// Rust pending-receipt plan failed/malformed. Fail-loud, fence at
/// callers; a throw never persists a speculative receipt/tombstone.
final class NormalGatewayPendingPlanError extends StateError {
  NormalGatewayPendingPlanError(super.message);
}

T _pendingPlan<T>(T Function() call) {
  try {
    return call();
  } on NormalGatewayPendingPlanError {
    rethrow;
  } catch (_) {
    throw NormalGatewayPendingPlanError('pending receipt plan failed');
  }
}

List<int> _pendingIndices(List<int> plan, int length, String what) {
  final seen = <int>{};
  for (final i in plan) {
    if (i < 0 || i >= length || !seen.add(i)) {
      throw NormalGatewayPendingPlanError('$what payload');
    }
  }
  return plan;
}

bool _pendingUnpairedSurrogate(String s) {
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

/// A receipt, not a prompt journal. No text, credentials, runtime session ids,
/// approvals or sensitive answers may cross this persistence boundary.
class NormalGatewayPendingMarker {
  final String scope;
  final String localSessionId;
  final String storedSessionId;
  final String turnId;
  final int? rowFloor;
  final String phase;
  final int createdAt;
  final int updatedAt;

  const NormalGatewayPendingMarker({
    required this.scope,
    required this.localSessionId,
    required this.storedSessionId,
    required this.turnId,
    required this.rowFloor,
    required this.phase,
    required this.createdAt,
    required this.updatedAt,
  });

  String get key => jsonEncode([scope, localSessionId, turnId]);

  NormalGatewayPendingMarker withPhase(String value) =>
      NormalGatewayPendingMarker(
        scope: scope,
        localSessionId: localSessionId,
        storedSessionId: storedSessionId,
        turnId: turnId,
        rowFloor: rowFloor,
        phase: value,
        createdAt: createdAt,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );

  Map<String, Object?> toJson() => {
    'schema': 1,
    'scope': scope,
    'local_id': localSessionId,
    'stored_id': storedSessionId,
    'local_turn_id': turnId,
    'row_floor': rowFloor,
    'phase': phase,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  static NormalGatewayPendingMarker? parse(Object? raw) {
    if (raw is! Map || raw['schema'] != 1) return null;
    String? id(String key) {
      final value = raw[key];
      return value is String && value.isNotEmpty && value.length <= 512
          ? value
          : null;
    }

    final scope = id('scope');
    final local = id('local_id');
    final stored = id('stored_id');
    final turn = id('local_turn_id');
    final phase = raw['phase'];
    final floor = raw['row_floor'];
    NormalGatewayPendingMarker? plain() {
      if (scope == null ||
          local == null ||
          stored == null ||
          turn == null ||
          !{'write_ahead', 'emitted', 'settled'}.contains(phase) ||
          (floor != null && (floor is! int || floor < 0)) ||
          raw['created_at'] is! int ||
          raw['updated_at'] is! int) {
        return null;
      }
      return NormalGatewayPendingMarker(
        scope: scope,
        localSessionId: local,
        storedSessionId: stored,
        turnId: turn,
        rowFloor: floor as int?,
        phase: phase as String,
        createdAt: raw['created_at'] as int,
        updatedAt: raw['updated_at'] as int,
      );
    }

    final phaseText = phase is String ? phase : '';
    // Id/phase ber-surrogate tak berpasangan tak menyeberang FFI.
    if ([
      scope ?? '',
      local ?? '',
      stored ?? '',
      turn ?? '',
      phaseText,
    ].any(_pendingUnpairedSurrogate)) {
      return plain();
    }
    final code = _pendingPlan(
      () => rust_pending.pendingMarkerCode(
        scope: scope ?? '',
        localId: local ?? '',
        storedId: stored ?? '',
        turnId: turn ?? '',
        phase: phaseText,
        floorKind: floor == null ? 0 : (floor is int ? 1 : 2),
        floorValue: floor is int ? floor.toDouble() : 0,
        createdIsInt: raw['created_at'] is int,
        updatedIsInt: raw['updated_at'] is int,
      ),
    );
    if (code == 0) return null;
    if (code == 1) {
      final marker = plain();
      if (marker == null) {
        throw NormalGatewayPendingPlanError('pendingMarkerCode payload');
      }
      return marker;
    }
    if (code == -1) {
      // Decline sah: id non-ASCII, panjang UTF-16 Dart berkuasa.
      final trigger = [
        scope ?? '',
        local ?? '',
        stored ?? '',
        turn ?? '',
      ].any((id) => id.codeUnits.any((c) => c > 127));
      if (!trigger) {
        throw NormalGatewayPendingPlanError('pendingMarkerCode decline');
      }
      return plain();
    }
    throw NormalGatewayPendingPlanError('pendingMarkerCode payload');
  }
}

/// All instances share the physical read/modify/write queue. Never expire an
/// unresolved receipt or evict it to admit another prompt: absence is not proof
/// that a server-side turn stopped. The bounded store fails closed when full.
class NormalGatewayPendingStore {
  static const preferenceKey = 'normal_gateway_pending_v1';
  static const maxMarkers = 256;
  static Future<void>? _tail;
  final Future<SharedPreferences> Function() _preferences;

  NormalGatewayPendingStore({Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance;

  Future<T> _serialized<T>(Future<T> Function(SharedPreferences) action) {
    final previous = _tail;
    Future<T> perform() async {
      final prefs = await _preferences();
      // SharedPreferences updates its process cache before physical ACK. A
      // rejected or lost-ACK write must not hide an unresolved WAL on reload or
      // let the next transaction persist a speculative tombstone.
      await prefs.reload();
      return action(prefs);
    }

    final flight = previous == null
        ? perform()
        : previous.then((_) => perform());
    final tail = flight.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _tail = tail;
    tail.whenComplete(() {
      if (identical(_tail, tail)) _tail = null;
    }).ignore();
    return flight;
  }

  List<NormalGatewayPendingMarker> _read(SharedPreferences prefs) {
    final value = prefs.getString(preferenceKey);
    if (value == null) return [];
    final raw = jsonDecode(value);
    if (raw is! List || raw.length > maxMarkers) {
      throw StateError('Invalid normal gateway pending receipts.');
    }
    final markers = raw.map(NormalGatewayPendingMarker.parse).toList();
    if (markers.any((marker) => marker == null)) {
      throw StateError('Invalid normal gateway pending receipt.');
    }
    return markers.cast<NormalGatewayPendingMarker>();
  }

  Future<List<NormalGatewayPendingMarker>> load(String scope) => _serialized((
    prefs,
  ) async {
    final rows = _read(prefs);
    if (rows.any(
          (row) =>
              _pendingUnpairedSurrogate(row.scope) ||
              _pendingUnpairedSurrogate(row.phase),
        ) ||
        _pendingUnpairedSurrogate(scope)) {
      return rows
          .where((marker) => marker.scope == scope && marker.phase != 'settled')
          .toList(growable: false);
    }
    final indices = _pendingPlan(
      () => rust_pending.pendingLoadIndices(
        scopes: rows.map((row) => row.scope).toList(),
        phases: rows.map((row) => row.phase).toList(),
        scope: scope,
      ),
    );
    // [-1] ragged mustahil dari caller ini (list sejajar).
    _pendingIndices(indices, rows.length, 'pendingLoadIndices');
    final eligible = [
      for (var i = 0; i < rows.length; i++)
        if (rows[i].scope == scope && rows[i].phase != 'settled') i,
    ];
    if (indices.length != eligible.length ||
        !List.generate(
          indices.length,
          (i) => indices[i] == eligible[i],
        ).every((ok) => ok)) {
      throw NormalGatewayPendingPlanError('pendingLoadIndices payload');
    }
    return [for (final i in indices) rows[i]];
  });

  Future<void> put(NormalGatewayPendingMarker marker) =>
      _serialized((prefs) async {
        final all = _read(prefs);
        final List<NormalGatewayPendingMarker> rows;
        if (all.any(
              (row) =>
                  _pendingUnpairedSurrogate(row.key) ||
                  _pendingUnpairedSurrogate(row.phase),
            ) ||
            _pendingUnpairedSurrogate(marker.key)) {
          rows = all
              .where((row) => row.key != marker.key && row.phase != 'settled')
              .toList();
          if (rows.length >= maxMarkers) {
            throw StateError('Pending turn receipt capacity reached.');
          }
        } else {
          final plan = _pendingPlan(
            () => rust_pending.pendingPutPlan(
              keys: all.map((row) => row.key).toList(),
              phases: all.map((row) => row.phase).toList(),
              newKey: marker.key,
              maxMarkers: maxMarkers,
            ),
          );
          final eligible = [
            for (var i = 0; i < all.length; i++)
              if (all[i].key != marker.key && all[i].phase != 'settled') i,
          ];
          if (plan.length == 1 && plan.first == -2) {
            if (eligible.length < maxMarkers) {
              throw NormalGatewayPendingPlanError('pendingPutPlan decline');
            }
            throw StateError('Pending turn receipt capacity reached.');
          }
          // [-1] ragged mustahil dari caller ini (list sejajar, cap sah).
          _pendingIndices(plan, all.length, 'pendingPutPlan');
          if (plan.length != eligible.length ||
              !List.generate(
                plan.length,
                (i) => plan[i] == eligible[i],
              ).every((ok) => ok)) {
            throw NormalGatewayPendingPlanError('pendingPutPlan payload');
          }
          if (plan.length >= maxMarkers) {
            throw StateError('Pending turn receipt capacity reached.');
          }
          rows = [for (final i in plan) all[i]];
        }
        rows.add(marker);
        if (!await prefs.setString(
          preferenceKey,
          jsonEncode(rows.map((row) => row.toJson()).toList()),
        )) {
          throw StateError('Could not persist pending turn receipt.');
        }
      });

  Future<void> remove(NormalGatewayPendingMarker marker) =>
      _serialized((prefs) async {
        final all = _read(prefs);
        final List<NormalGatewayPendingMarker> rows;
        if (all.any((row) => _pendingUnpairedSurrogate(row.key)) ||
            _pendingUnpairedSurrogate(marker.key)) {
          rows = all.where((row) => row.key != marker.key).toList();
        } else {
          final indices = _pendingPlan(
            () => rust_pending.pendingRemoveIndices(
              keys: all.map((row) => row.key).toList(),
              key: marker.key,
            ),
          );
          _pendingIndices(indices, all.length, 'pendingRemoveIndices');
          final eligible = [
            for (var i = 0; i < all.length; i++)
              if (all[i].key != marker.key) i,
          ];
          if (indices.length != eligible.length ||
              !List.generate(
                indices.length,
                (i) => indices[i] == eligible[i],
              ).every((ok) => ok)) {
            throw NormalGatewayPendingPlanError('pendingRemoveIndices payload');
          }
          rows = [for (final i in indices) all[i]];
        }
        if (!await prefs.setString(
          preferenceKey,
          jsonEncode(rows.map((row) => row.toJson()).toList()),
        )) {
          throw StateError('Could not clear pending turn receipt.');
        }
      });
}
