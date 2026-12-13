import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../src/rust/api/space_keepawake.dart' as rust_sk;
import '../l10n/service_strings.dart';
import '../models/session.dart';

/// Rust-only plan failure: native throw or malformed/out-of-range plan.
/// Fail-loud; only a genuine Rust decline (-1, non-ASCII edge where Dart
/// Unicode trim/lowercase stays exact) falls through to Dart plain.
final class ChatSpacePlanError extends StateError {
  ChatSpacePlanError(super.message);
}

T _sk<T>(T Function() call) {
  try {
    return call();
  } on ChatSpacePlanError {
    rethrow;
  } catch (e) {
    throw ChatSpacePlanError('chat space plan failed: $e');
  }
}

class ChatSpace {
  final String id;
  final String name;
  final int createdAt;

  const ChatSpace({
    required this.id,
    required this.name,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'created_at': createdAt,
  };

  factory ChatSpace.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final createdAt = json['created_at'];
    final plan = _sk(
      () => rust_sk.spaceFromJsonPlan(
        idIsString: id is String,
        id: id is String ? id : '',
        nameIsString: name is String,
        name: name is String ? name : '',
        createdIsInt: createdAt is int,
      ),
    );
    if (plan.length == 2 && plan.first == '1') {
      // Canonical payload: trimmed non-empty name, typed id/createdAt.
      if (id is! String ||
          id.isEmpty ||
          createdAt is! int ||
          plan[1].isEmpty ||
          plan[1].trim() != plan[1]) {
        throw ChatSpacePlanError('chat space fromJson payload invalid');
      }
      return ChatSpace(id: id, name: plan[1], createdAt: createdAt);
    }
    if (plan.length == 1 && plan.first == '0') {
      throw const FormatException('Invalid chat space');
    }
    if (!(plan.length == 1 && plan.first == '-1')) {
      throw ChatSpacePlanError('chat space fromJson plan invalid: $plan');
    }
    // Decline: non-ASCII name edge, Dart Unicode trim decides plain.
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        createdAt is! int) {
      throw const FormatException('Invalid chat space');
    }
    return ChatSpace(id: id, name: name.trim(), createdAt: createdAt);
  }
}

enum ChatSpaceScopeKind { all, unassigned, space }

class ChatSpaceScope {
  final ChatSpaceScopeKind kind;
  final String? spaceId;

  const ChatSpaceScope.all() : kind = ChatSpaceScopeKind.all, spaceId = null;

  const ChatSpaceScope.unassigned()
    : kind = ChatSpaceScopeKind.unassigned,
      spaceId = null;

  const ChatSpaceScope.space(String id)
    : kind = ChatSpaceScopeKind.space,
      spaceId = id;
}

class ChatSpaceState {
  final List<ChatSpace> spaces;
  final Map<String, String> assignments;

  const ChatSpaceState({required this.spaces, required this.assignments});

  String? spaceIdForSession(String sessionId) => assignments[sessionId];

  double? latestActivityFor(Iterable<Session> sessions, String spaceId) {
    final rows = sessions.toList(growable: false);
    final plan = _sk(
      () => rust_sk.spaceLatestPlan(
        matches: [for (final s in rows) assignments[s.id] == spaceId],
        started: [for (final s in rows) s.startedAt],
      ),
    );
    if (plan.length == 1 && plan.first == 0) {
      if (rows.any((s) => assignments[s.id] == spaceId)) {
        throw ChatSpacePlanError('chat space latest plan invalid: $plan');
      }
      return null;
    }
    if (plan.length == 2 && plan.first == 1) {
      // Canonical: value must be a matching row's startedAt (NaN-aware).
      final value = plan[1];
      final member = rows.any(
        (s) =>
            assignments[s.id] == spaceId &&
            (s.startedAt == value || (s.startedAt.isNaN && value.isNaN)),
      );
      if (!member) {
        throw ChatSpacePlanError('chat space latest payload invalid');
      }
      return value;
    }
    throw ChatSpacePlanError('chat space latest plan invalid: $plan');
  }

  List<Session> sessionsFor(Iterable<Session> sessions, ChatSpaceScope scope) {
    final rows = sessions.toList(growable: false);
    final indices = _sk(
      () => rust_sk.spaceSessionsIndices(
        kind: scope.kind.index,
        assignedPresent: [for (final s in rows) assignments[s.id] != null],
        assignedMatches: [
          for (final s in rows) assignments[s.id] == scope.spaceId,
        ],
      ),
    );
    var previous = -1;
    for (final i in indices) {
      // Canonical: strictly increasing in-range indices.
      if (i <= previous || i >= rows.length) {
        throw ChatSpacePlanError('chat space sessions index invalid: $i');
      }
      previous = i;
    }
    return [for (final i in indices) rows[i]];
  }
}

class ChatSpaceStore {
  static const _uuid = Uuid();
  static final _owners = Expando<_SpacePreferenceOwner>();

  final SharedPreferences _preferences;
  final String connectionId;

  ChatSpaceStore(this._preferences, {required this.connectionId});

  String get _key {
    final key = _sk(
      () => rust_sk.spacePreferenceKey(connectionId: connectionId),
    );
    // Validate, never fall back: a drifted key would orphan stored spaces
    // and split the confirmed/dirty authority keyed by this string.
    if (key != 'chat_spaces_v1_$connectionId') {
      throw ChatSpacePlanError('chat space preference key invalid: $key');
    }
    return key;
  }

  _SpacePreferenceOwner get _owner =>
      _owners[_preferences] ??= _SpacePreferenceOwner();

  Future<T> _serialized<T>(Future<T> Function() action) async {
    final owner = _owner;
    final previous = owner.tail;
    final completed = Completer<void>();
    final tail = completed.future;
    owner.tail = tail;
    try {
      if (previous != null) await previous;
      return await action();
    } finally {
      if (identical(owner.tail, tail)) owner.tail = null;
      completed.complete();
    }
  }

  Future<T> _mutate<T>(Future<T> Function() action) => _serialized(() async {
    // A failed repair leaves only the prior confirmed projection readable.
    // No successor may serialize it (or speculative prefs) without fresh I/O.
    if (_owner.dirty.contains(_key)) await _reload();
    return action();
  });

  Future<void> _reload() async {
    final key = _key;
    try {
      await _preferences.reload();
      _owner.confirmed[key] = _preferences.getString(key);
      _owner.dirty.remove(key);
    } on ChatSpacePlanError {
      rethrow;
    } catch (_) {
      throw StateError('Could not read chat spaces on this device');
    }
  }

  Future<ChatSpaceState> load() => _serialized(() async => _readState());

  ChatSpaceState _readState() {
    final key = _key;
    final raw = _owner.dirty.contains(key)
        ? _owner.confirmed[key]
        : _preferences.getString(key);
    if (!_owner.dirty.contains(key)) _owner.confirmed[key] = raw;
    if (raw == null || raw.isEmpty) {
      return const ChatSpaceState(spaces: [], assignments: {});
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException();
      final map = Map<String, dynamic>.from(decoded);
      final rawSpaces = map['spaces'];
      final rawAssignments = map['assignments'];
      if (rawSpaces is! List || rawAssignments is! Map) {
        throw const FormatException();
      }
      final spaces = rawSpaces
          .map(
            (value) =>
                ChatSpace.fromJson(Map<String, dynamic>.from(value as Map)),
          )
          .toList();
      final knownIds = spaces.map((space) => space.id).toSet();
      final entries = rawAssignments.entries.toList(growable: false);
      final plan = _sk(
        () => rust_sk.spaceAssignmentsPlan(
          keys: [
            for (final e in entries) e.key is String ? e.key as String : '',
          ],
          keyIsString: [for (final e in entries) e.key is String],
          values: [
            for (final e in entries) e.value is String ? e.value as String : '',
          ],
          valueIsString: [for (final e in entries) e.value is String],
          knownIds: knownIds.toList(growable: false),
        ),
      );
      if (plan.isEmpty || plan.first != '1' || plan.length.isEven) {
        throw ChatSpacePlanError('chat space assignments plan invalid');
      }
      // Canonical subset: unique keys, each pair an input string entry
      // whose value is a known space id.
      final inputPairs = <String>{
        for (final e in entries)
          if (e.key is String && e.value is String) '${e.key}\u0000${e.value}',
      };
      final assignments = <String, String>{};
      for (var i = 1; i + 1 < plan.length; i += 2) {
        final key = plan[i];
        final value = plan[i + 1];
        if (assignments.containsKey(key) ||
            !knownIds.contains(value) ||
            !inputPairs.contains('$key\u0000$value')) {
          throw ChatSpacePlanError('chat space assignments payload invalid');
        }
        assignments[key] = value;
      }
      return ChatSpaceState(
        spaces: List.unmodifiable(spaces),
        assignments: Map.unmodifiable(assignments),
      );
    } on ChatSpacePlanError {
      rethrow;
    } catch (_) {
      return const ChatSpaceState(spaces: [], assignments: {});
    }
  }

  Future<ChatSpace> createSpace(String name) => _mutate(() async {
    final normalized = _normalizeName(name);
    final state = _readState();
    final duplicate = _sk(
      () => rust_sk.spaceDuplicateCode(
        ids: [for (final s in state.spaces) s.id],
        names: [for (final s in state.spaces) s.name],
        normalized: normalized,
        hasExclude: false,
        excludeId: '',
      ),
    );
    if (duplicate == -1
        ? state.spaces.any(
            (space) => space.name.toLowerCase() == normalized.toLowerCase(),
          )
        : duplicate == 1
        ? true
        : duplicate == 0
        ? false
        : throw ChatSpacePlanError(
            'chat space duplicate code invalid: $duplicate',
          )) {
      throw FormatException(
        serviceStrings.rel_svc_backup_space_name_already_exists,
      );
    }
    final space = ChatSpace(
      id: _uuid.v4(),
      name: normalized,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _save(
      ChatSpaceState(
        spaces: [...state.spaces, space],
        assignments: state.assignments,
      ),
    );
    return space;
  });

  Future<void> renameSpace(String spaceId, String name) => _mutate(() async {
    final normalized = _normalizeName(name);
    final state = _readState();
    final rustIndex = _sk(
      () => rust_sk.spaceIndex(
        ids: [for (final s in state.spaces) s.id],
        target: spaceId,
      ),
    );
    if (rustIndex < -1 ||
        rustIndex >= state.spaces.length ||
        (rustIndex >= 0 && state.spaces[rustIndex].id != spaceId) ||
        (rustIndex == -1 && state.spaces.any((space) => space.id == spaceId))) {
      throw ChatSpacePlanError('chat space index invalid: $rustIndex');
    }
    final index = rustIndex;
    if (index < 0) {
      throw ArgumentError.value(spaceId, 'spaceId', 'Unknown chat space');
    }
    final duplicate = _sk(
      () => rust_sk.spaceDuplicateCode(
        ids: [for (final s in state.spaces) s.id],
        names: [for (final s in state.spaces) s.name],
        normalized: normalized,
        hasExclude: true,
        excludeId: spaceId,
      ),
    );
    if (duplicate == -1
        ? state.spaces.any(
            (space) =>
                space.id != spaceId &&
                space.name.toLowerCase() == normalized.toLowerCase(),
          )
        : duplicate == 1
        ? true
        : duplicate == 0
        ? false
        : throw ChatSpacePlanError(
            'chat space duplicate code invalid: $duplicate',
          )) {
      throw FormatException(
        serviceStrings.rel_svc_backup_space_name_already_exists,
      );
    }
    final spaces = List<ChatSpace>.from(state.spaces);
    final existing = spaces[index];
    spaces[index] = ChatSpace(
      id: existing.id,
      name: normalized,
      createdAt: existing.createdAt,
    );
    await _save(ChatSpaceState(spaces: spaces, assignments: state.assignments));
  });

  Future<void> assignSession(String sessionId, String? spaceId) =>
      _mutate(() async {
        final sessionCode = _sk(
          () => rust_sk.spaceSessionIdCode(sessionId: sessionId),
        );
        if (sessionCode == -1
            ? sessionId.trim().isEmpty
            : sessionCode == 0
            ? true
            : sessionCode == 1
            ? false
            : throw ChatSpacePlanError(
                'chat space session code invalid: $sessionCode',
              )) {
          throw ArgumentError.value(sessionId, 'sessionId');
        }
        final state = _readState();
        final targetCode = _sk(
          () => rust_sk.spaceAssignTargetCode(
            ids: [for (final s in state.spaces) s.id],
            hasSpace: spaceId != null,
            spaceId: spaceId ?? '',
          ),
        );
        if (targetCode == 0
            ? true
            : targetCode == 1
            ? false
            : throw ChatSpacePlanError(
                'chat space target code invalid: $targetCode',
              )) {
          throw ArgumentError.value(spaceId, 'spaceId', 'Unknown chat space');
        }
        final assignments = Map<String, String>.from(state.assignments);
        if (spaceId == null) {
          assignments.remove(sessionId);
        } else {
          assignments[sessionId] = spaceId;
        }
        await _save(
          ChatSpaceState(spaces: state.spaces, assignments: assignments),
        );
      });

  String _normalizeName(String value) {
    final plan = _sk(() => rust_sk.spaceNormalizePlan(value: value));
    if (plan.length == 2 && plan.first == '1') {
      final normalized = plan[1];
      if (normalized.isEmpty ||
          normalized.length > 80 ||
          normalized.trim() != normalized ||
          normalized.codeUnits.any((unit) => unit > 127) ||
          normalized.contains('\u0000') ||
          RegExp(r'[\r\n]').hasMatch(normalized)) {
        throw ChatSpacePlanError('chat space normalize payload invalid');
      }
      return normalized;
    }
    if (plan.length == 1 && plan.first == '0') {
      throw FormatException(
        serviceStrings.rel_svc_backup_space_name_length_invalid,
      );
    }
    if (!(plan.length == 1 && plan.first == '-1')) {
      throw ChatSpacePlanError('chat space normalize plan invalid: $plan');
    }
    // Decline: non-ASCII, Dart trim/UTF-16 length decides plain.
    final normalized = value.trim();
    if (normalized.isEmpty ||
        normalized.length > 80 ||
        normalized.contains('\u0000') ||
        RegExp(r'[\r\n]').hasMatch(normalized)) {
      throw FormatException(
        serviceStrings.rel_svc_backup_space_name_length_invalid,
      );
    }
    return normalized;
  }

  Future<void> _save(ChatSpaceState state) async {
    final key = _key;
    final encoded = jsonEncode({
      'spaces': state.spaces.map((space) => space.toJson()).toList(),
      'assignments': state.assignments,
    });
    try {
      final saved = await _preferences.setString(key, encoded);
      if (saved) {
        _owner.confirmed[key] = encoded;
        return;
      }
    } on ChatSpacePlanError {
      rethrow;
    } catch (_) {
      // Surface one safe storage error, not a platform exception payload.
    }
    // SharedPreferences mutates cache before platform acknowledgement. Share
    // the confirmed snapshot across wrappers even if physical repair fails.
    // The dirty fence also blocks later writes until a fresh read succeeds.
    _owner.dirty.add(key);
    try {
      await _reload();
    } on ChatSpacePlanError {
      rethrow;
    } catch (_) {
      // A failed cache repair is still a failed save, not a platform payload.
    }
    throw StateError('Could not save chat spaces on this device');
  }
}

class _SpacePreferenceOwner {
  Future<void>? tail;
  final confirmed = <String, String?>{};
  final dirty = <String>{};
}
