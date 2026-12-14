import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../src/rust/api/composer_draft.dart' as rust_cdr;
import '../../src/rust/api/draft_pet.dart' as rust_dp;
import 'server_profile_switcher.dart';

bool _dpUnpairedSurrogate(String s) {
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

/// Rust-only plan code validated to 0..max before any side effect;
/// decline, out-of-range, or a native failure throws [ComposerDraftPlanError] (fail-loud).
final class ComposerDraftPlanError extends StateError {
  ComposerDraftPlanError(super.message);
}

int _cdrPlan(Object Function() call, int max) {
  final int code;
  try {
    final v = call();
    code = v is int ? v : (v as dynamic).toInt() as int;
  } on ComposerDraftPlanError {
    rethrow;
  } catch (e) {
    throw ComposerDraftPlanError('composer_draft plan native failure: $e');
  }
  if (code < 0 || code > max) {
    throw ComposerDraftPlanError(
      'composer_draft plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// An unavailable read is not evidence that a draft is absent. Keep provider
/// details out of this public error, including paths and stored values.
class ComposerDraftReadException implements Exception {
  const ComposerDraftReadException();

  @override
  String toString() => 'Composer draft is unavailable.';
}

/// A route's write authority, independent of its composer edit revision. A
/// replacement route owns later writes; disposing the old route cannot erase
/// the replacement's draft. This handle contains no widget or callback.
class ComposerDraftHandle {
  final String connectionId;
  final String sessionId;
  final int _owner;
  final String? recoveryScope;
  final bool _deviceLocal;

  ComposerDraftHandle._(
    this.connectionId,
    this.sessionId,
    this._owner,
    this.recoveryScope,
    this._deviceLocal,
  );

  /// True while this composer belongs to a chat that has never been sent.
  /// Its unsent text is then the connection's new-chat draft, which the next
  /// new chat picks up (see [ComposerDraftStore.newChatDraftFor]). The view
  /// keeps this current; a chat that now exists on the server is not one.
  bool newChat = false;

  /// An explicit edit may take ownership back, including a deliberate clear.
  void edited() => ComposerDraftStore._claim(this);

  /// The composer that held this lease is gone. Its text may now move on.
  void release() => ComposerDraftStore._live.remove(this);

  Future<bool> ownsLease() => ComposerDraftStore._serialized((prefs) async {
    await ComposerDraftStore._ensureLegacyMigrated(prefs, connectionId);
    return ComposerDraftStore._owners[ComposerDraftStore._resolve(
          prefs,
          connectionId,
          sessionId,
        )] ==
        _owner;
  }).catchError((Object _) => false, test: (e) => e is! ComposerDraftPlanError);

  /// Transfer only a participating lease after a verified durable alias. This
  /// does not manufacture user intent or reclaim an unrelated newer writer.
  Future<void> handoffFrom(
    Iterable<ComposerDraftHandle> participants, {
    required String canonicalSessionId,
    required bool Function() isCurrent,
  }) => ComposerDraftStore._serialized((prefs) async {
    final current = isCurrent();
    String? key;
    var keyEqCanonical = false;
    var participantMatch = false;
    if (current) {
      await ComposerDraftStore._ensureLegacyMigrated(prefs, connectionId);
      key = ComposerDraftStore._resolve(prefs, connectionId, sessionId);
      final canonical = ComposerDraftStore._resolve(
        prefs,
        connectionId,
        canonicalSessionId,
      );
      keyEqCanonical = key == canonical;
      if (keyEqCanonical) {
        final owner = ComposerDraftStore._owners[key];
        participantMatch = participants.any(
          (handle) =>
              handle.connectionId == connectionId && handle._owner == owner,
        );
      }
    }
    final plan = _cdrPlan(
      () => rust_cdr.cdrHandoff(
        isCurrent: current,
        keyEqCanonical: keyEqCanonical,
        participantMatch: participantMatch,
      ),
      3,
    );
    // A failed alias publication is not a handoff (plan 1).
    if (plan == 2) ComposerDraftStore._owners[key!] = _owner;
  }).catchError((Object _) {}, test: (e) => e is! ComposerDraftPlanError);

  Future<void> save(String text, {bool Function()? isCurrent}) =>
      ComposerDraftStore._save(
        connectionId: connectionId,
        sessionId: sessionId,
        text: text,
        owner: _owner,
        recoveryScope: recoveryScope,
        deviceLocal: _deviceLocal,
        newChat: newChat,
        isCurrent: isCurrent,
      );
}

/// Connection-scoped composer drafts and durable local -> stored aliases.
/// All reads, writes, and alias migrations share one physical queue, including
/// writes from an old route during replacement. Empty strings are tombstones:
/// an intentional canonical clear must not resurrect an older local draft.
abstract final class ComposerDraftStore {
  static const _prefix = 'composer_draft';
  static const _aliasPrefix = 'composer_draft_alias';
  static const _writtenPrefix = 'composer_draft_written';
  static const _recoveryPrefix = 'composer_draft_recovery';
  static const _heldPrefix = 'client_held_queue';
  static const _newChatPrefix = 'composer_new_chat_draft';
  static const _legacyOwnerPrefix = 'composer_draft_legacy_owner';
  static const _defaultProfileOwner = '__default__';
  static const _savedConnectionsKey = 'saved_connections';

  /// Storage scope key for `(connectionId, profile)`.
  static String scopeId(String connectionId, {String? profile}) =>
      connectionProfileScopeKey(connectionId, profile);

  static String _baseConnectionId(String storageConnectionId) {
    final idx = storageConnectionId.indexOf('::profile:');
    final want = idx < 0
        ? storageConnectionId
        : storageConnectionId.substring(0, idx);
    if (_dpUnpairedSurrogate(storageConnectionId)) return want;
    final String got;
    try {
      got = rust_dp.draftBaseConnection(storageId: storageConnectionId);
    } catch (e) {
      throw ComposerDraftPlanError('draft base connection failed: $e');
    }
    if (got != want) {
      throw ComposerDraftPlanError('draft base connection mismatch');
    }
    return want;
  }

  static String _legacyOwnerKey(String baseConnectionId) {
    final want =
        '$_legacyOwnerPrefix.${base64Url.encode(utf8.encode(baseConnectionId)).replaceAll('=', '')}';
    if (_dpUnpairedSurrogate(baseConnectionId)) return want;
    final String got;
    try {
      got = rust_dp.draftLegacyOwnerKey(baseId: baseConnectionId);
    } catch (e) {
      throw ComposerDraftPlanError('draft legacy owner key failed: $e');
    }
    if (got != want) {
      throw ComposerDraftPlanError('draft legacy owner key mismatch');
    }
    return want;
  }

  static String _rekey(String prefix, String connectionId, String sessionId) {
    final namespace = base64Url
        .encode(utf8.encode('$connectionId\u0000$sessionId'))
        .replaceAll('=', '');
    final want = '$prefix.$namespace';
    if (_dpUnpairedSurrogate(prefix) ||
        _dpUnpairedSurrogate(connectionId) ||
        _dpUnpairedSurrogate(sessionId)) {
      return want;
    }
    final String got;
    try {
      got = rust_dp.draftNamespacedKey(
        prefix: prefix,
        connectionId: connectionId,
        sessionId: sessionId,
      );
    } catch (e) {
      throw ComposerDraftPlanError('draft namespaced key failed: $e');
    }
    if (got != want) {
      throw ComposerDraftPlanError('draft namespaced key mismatch');
    }
    return want;
  }

  /// One-owner migration of pre-upgrade raw-`connectionId` drafts, aliases,
  /// written markers, recovery proofs, held prompts, and new-chat pointers to
  /// the saved pre-switch [ownerProfile]. Never copies ambiguously into other
  /// profiles; runs at most once per connection.
  static Future<void> migrateLegacyConnectionDrafts({
    required String connectionId,
    required String? ownerProfile,
  }) async {
    try {
      await _serialized((prefs) async {
        await prefs.reload();
        await _migrateLegacyInPrefs(
          prefs,
          _baseConnectionId(connectionId),
          explicitOwner: normalizeServerProfile(ownerProfile),
          hasExplicitOwner: true,
        );
      });
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      // Best-effort; never block profile switching.
    }
  }

  static Future<void> _ensureLegacyMigrated(
    SharedPreferences prefs,
    String storageConnectionId,
  ) async {
    final baseId = _baseConnectionId(storageConnectionId);
    if (prefs.getString(_legacyOwnerKey(baseId)) != null) return;
    await _migrateLegacyInPrefs(prefs, baseId, hasExplicitOwner: false);
  }

  static Future<void> _migrateLegacyInPrefs(
    SharedPreferences prefs,
    String baseId, {
    String? explicitOwner,
    required bool hasExplicitOwner,
  }) async {
    final ownerKey = _legacyOwnerKey(baseId);
    if (prefs.getString(ownerKey) != null) return;
    String? ownerProfile;
    var rawNonnull = false;
    var found = false;
    if (hasExplicitOwner) {
      ownerProfile = explicitOwner;
    } else {
      final rawConnections = prefs.getStringList(_savedConnectionsKey);
      rawNonnull = rawConnections != null;
      if (rawNonnull) {
        for (final raw in rawConnections) {
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map && decoded['id'] == baseId) {
              ownerProfile = normalizeServerProfile(
                decoded['gateway_profile'] as String?,
              );
              found = true;
              break;
            }
          } on ComposerDraftPlanError {
            rethrow;
          } catch (_) {
            // Ignore malformed connection rows.
          }
        }
      }
    }
    final ownerNonnull = (hasExplicitOwner || found) && ownerProfile != null;
    final ownerPlan = _cdrPlan(
      () => rust_cdr.cdrMigrateOwner(
        hasExplicit: hasExplicitOwner,
        rawNonnull: rawNonnull,
        found: found,
        ownerNonnull: ownerNonnull,
      ),
      3,
    );
    if (ownerPlan == 0 || ownerPlan == 1) return;
    if (ownerPlan == 2) {
      await prefs.setString(ownerKey, _defaultProfileOwner);
      return;
    }
    final targetScope = connectionProfileScopeKey(baseId, ownerProfile);
    final rawMarker = '$baseId\u0000';
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith('$_newChatPrefix.')) {
        final decoded = _decode(key, _newChatPrefix);
        final decodedNonnull = decoded != null;
        final decodedMatch =
            decodedNonnull &&
            (decoded == baseId || decoded.startsWith(rawMarker));
        String? newKey;
        String? existing;
        var existingNonnull = false;
        var targetExists = false;
        if (decodedMatch) {
          final suffix = decoded == baseId
              ? ''
              : decoded.substring(baseId.length);
          newKey =
              '$_newChatPrefix.${base64Url.encode(utf8.encode('$targetScope$suffix')).replaceAll('=', '')}';
          existing = prefs.getString(key);
          existingNonnull = existing != null;
          targetExists = existingNonnull && prefs.containsKey(newKey);
        }
        final plan = _cdrPlan(
          () => rust_cdr.cdrMigrateNewchat(
            decodedNonnull: decodedNonnull,
            decodedMatch: decodedMatch,
            existingNonnull: existingNonnull,
            targetExists: targetExists,
          ),
          2,
        );
        if (plan == 1) await prefs.setString(newKey!, existing!);
        if (plan != 0) await prefs.remove(key);
        continue;
      }
      final prefix = key.startsWith('$_prefix.')
          ? _prefix
          : key.startsWith('$_aliasPrefix.')
          ? _aliasPrefix
          : key.startsWith('$_writtenPrefix.')
          ? _writtenPrefix
          : key.startsWith('$_recoveryPrefix.')
          ? _recoveryPrefix
          : key.startsWith('$_heldPrefix.')
          ? _heldPrefix
          : null;
      final prefixCode = prefix == _prefix
          ? 0
          : prefix == _aliasPrefix
          ? 1
          : prefix == _writtenPrefix
          ? 2
          : prefix == _recoveryPrefix
          ? 3
          : prefix == _heldPrefix
          ? 4
          : 5;
      final decoded = prefix == null ? null : _decode(key, prefix);
      final decodedNonnull = prefixCode != 5 && decoded != null;
      final startsMarker = decodedNonnull && decoded.startsWith(rawMarker);
      String? newKey;
      var targetExists = false;
      bool? boolValue;
      String? stringValue;
      var valueNonnull = false;
      if (startsMarker) {
        final sessionId = decoded.substring(rawMarker.length);
        newKey = _rekey(prefix!, targetScope, sessionId);
        targetExists = prefs.containsKey(newKey);
        if (!targetExists) {
          if (prefix == _writtenPrefix) {
            boolValue = prefs.getBool(key);
            valueNonnull = boolValue != null;
          } else {
            stringValue = prefs.getString(key);
            valueNonnull = stringValue != null;
          }
        }
      }
      final plan = _cdrPlan(
        () => rust_cdr.cdrMigrateKey(
          prefixCode: prefixCode,
          decodedNonnull: decodedNonnull,
          startsMarker: startsMarker,
          targetExists: targetExists,
          valueNonnull: valueNonnull,
        ),
        3,
      );
      if (plan == 0) continue;
      if (plan == 1) await prefs.setBool(newKey!, boolValue!);
      if (plan == 2) await prefs.setString(newKey!, stringValue!);
      await prefs.remove(key);
      if (prefix == _prefix && _owners.containsKey(key)) {
        _owners[newKey!] ??= _owners[key]!;
        _owners.remove(key);
      }
    }
    await prefs.setString(ownerKey, ownerProfile!);
  }

  // The slash disambiguates this client-only namespace from a server ID.
  static String newLocalKey() => 'local-draft/${const Uuid().v4()}';
  static bool isLocalKey(String id) {
    final want = RegExp(
      r'^local-draft/[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
    ).hasMatch(id);
    if (_dpUnpairedSurrogate(id)) return want;
    final int code;
    try {
      code = rust_dp.draftIsLocalKey(id: id);
    } catch (e) {
      throw ComposerDraftPlanError('draft local key failed: $e');
    }
    if (code != (want ? 1 : 0)) {
      throw ComposerDraftPlanError('draft local key mismatch: $code');
    }
    return want;
  }

  static Future<void>? _tail;
  static int _nextOwner = 0;
  static final Map<String, int> _owners = {};
  // Leases whose composer is still mounted. A new chat never takes the text
  // of a composer that is still on screen (a second pane, a covered route).
  static final Set<ComposerDraftHandle> _live = {};
  static SharedPreferences? _ownerPreferences;

  static String _key(String connectionId, String sessionId) =>
      _rekey(_prefix, connectionId, sessionId);

  static String _aliasKey(String key) {
    // Decline sah: key too short for the Dart substring, or the substring
    // boundary splits a surrogate pair; Dart decides, including its throw.
    if (_dpUnpairedSurrogate(key) ||
        key.codeUnits.take(_prefix.length + 1).any((c) => c > 0x7f) ||
        key.length < _prefix.length + 1 ||
        (key.length > _prefix.length + 1 &&
            key.codeUnitAt(_prefix.length) >= 0xd800 &&
            key.codeUnitAt(_prefix.length) <= 0xdbff)) {
      return '$_aliasPrefix.${key.substring(_prefix.length + 1)}';
    }
    final want = '$_aliasPrefix.${key.substring(_prefix.length + 1)}';
    final String got;
    try {
      got = rust_dp.draftAliasKey(key: key);
    } catch (e) {
      throw ComposerDraftPlanError('draft alias key failed: $e');
    }
    if (got != want) {
      throw ComposerDraftPlanError('draft alias key mismatch');
    }
    return want;
  }

  static String _resolve(
    SharedPreferences prefs,
    String connectionId,
    String sessionId,
  ) {
    var key = _key(connectionId, sessionId);
    final seen = <String>{};
    while (true) {
      // seen.add and the alias read happen exactly once per step; the
      // fallback reads these locals and never repeats either.
      final seenAdded = seen.add(key);
      final target = seenAdded ? prefs.getString(_aliasKey(key)) : null;
      final hasTarget = seenAdded && target != null;
      final plan = _cdrPlan(
        () =>
            rust_cdr.cdrResolveStep(seenAdded: seenAdded, hasTarget: hasTarget),
        2,
      );
      if (plan == 2) throw StateError('Cyclic composer draft alias.');
      if (plan == 0) return key;
      key = _key(connectionId, target!);
    }
  }

  static Future<T> _serialized<T>(
    Future<T> Function(SharedPreferences) action,
  ) {
    Future<T> perform() async {
      final prefs = await SharedPreferences.getInstance();
      if (!identical(_ownerPreferences, prefs)) {
        _owners.clear();
        _ownerPreferences = prefs;
      }
      return action(prefs);
    }

    final previous = _tail;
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

  static ComposerDraftHandle open({
    required String connectionId,
    String? profile,
    required String sessionId,
    String? recoveryScope,
    bool deviceLocal = false,
  }) {
    final storageId = scopeId(connectionId, profile: profile);
    final handle = ComposerDraftHandle._(
      storageId,
      sessionId,
      ++_nextOwner,
      recoveryScope,
      deviceLocal,
    );
    _claim(handle);
    _live.add(handle);
    return handle;
  }

  static void _claim(ComposerDraftHandle handle) {
    _serialized((prefs) async {
      await _ensureLegacyMigrated(prefs, handle.connectionId);
      _owners[_resolve(prefs, handle.connectionId, handle.sessionId)] =
          handle._owner;
    }).catchError((Object _) {}, test: (e) => e is! ComposerDraftPlanError);
  }

  /// Copy before publishing the alias, with best-effort physical rollback.
  /// Existing canonical text/clear wins; retain the public legacy source copy.
  /// This shares the same physical queue and writer ownership as normal saves.
  static Future<void> bind({
    required String connectionId,
    String? profile,
    required String localSessionId,
    required String storedSessionId,
    bool Function()? isCurrent,
  }) async {
    final storageId = scopeId(connectionId, profile: profile);
    try {
      await _serialized((prefs) async {
        // Activity/WAL reloads can roll back the speculative cache during a
        // draft write. Join draft writes, then read the physical source,
        // canonical value and clear marker before migrating.
        await prefs.reload();
        final isCurrentFalse = isCurrent?.call() == false;
        String? local;
        String? stored;
        String? targetMarker;
        String? aliasKey;
        String? oldAlias;
        String? oldText;
        bool? oldMarker;
        String? draft;
        var localEqStored = false;
        var canonicalExists = false;
        var draftNonnull = false;
        var localMarkerTrue = false;
        if (!isCurrentFalse) {
          await _ensureLegacyMigrated(prefs, storageId);
          local = _resolve(prefs, storageId, localSessionId);
          stored = _resolve(prefs, storageId, storedSessionId);
          localEqStored = local == stored;
          if (!localEqStored) {
            targetMarker = _writtenKey(stored);
            aliasKey = _aliasKey(local);
            oldAlias = prefs.getString(aliasKey);
            oldText = prefs.getString(stored);
            oldMarker = prefs.getBool(targetMarker);
            canonicalExists = oldText != null || oldMarker == true;
            if (!canonicalExists) {
              draft = prefs.getString(local);
              draftNonnull = draft != null;
              localMarkerTrue =
                  !draftNonnull && prefs.getBool(_writtenKey(local)) == true;
            }
          }
        }
        final gatePlan = _cdrPlan(
          () => rust_cdr.cdrBindGate(
            isCurrentFalse: isCurrentFalse,
            localEqStored: localEqStored,
            canonicalExists: canonicalExists,
            draftNonnull: draftNonnull,
            localMarkerTrue: localMarkerTrue,
          ),
          3,
        );
        if (gatePlan == 0 || gatePlan == 1) return;
        var copied = false;
        try {
          if (gatePlan == 2) {
            await _write(prefs, stored!, draft ?? '');
            copied = true;
            await _restoreValue(
              prefs,
              _recoveryKey(stored),
              prefs
                  .getString(_recoveryKey(local!))
                  ?.replaceFirst(RegExp(r':local$'), ''),
            );
          }
          // isCurrent is called again at exactly this point, after the
          // copy awaits; setString is not called when it is false.
          final publishCurrentFalse = isCurrent?.call() == false;
          final aliasSaved =
              !publishCurrentFalse &&
              await prefs.setString(aliasKey!, storedSessionId);
          final publishPlan = _cdrPlan(
            () => rust_cdr.cdrBindPublish(
              isCurrentFalse: publishCurrentFalse,
              aliasSaved: aliasSaved,
            ),
            1,
          );
          if (publishPlan == 0) {
            throw StateError('Composer draft alias was not committed.');
          }
        } on ComposerDraftPlanError {
          // Plain rollback fence: never strand a committed alias/copy.
          await _restoreValue(prefs, aliasKey!, oldAlias);
          if (copied) {
            await _restoreValue(prefs, stored!, oldText);
            await _restoreValue(prefs, targetMarker!, oldMarker);
          }
          rethrow;
        } catch (_) {
          await _restoreValue(prefs, aliasKey!, oldAlias);
          await prefs.reload();
          // A physically committed alias after ACK loss and rejected rollback
          // retains its copied target AND joins the same ownership handoff.
          final aliasCommitted = prefs.getString(aliasKey) == storedSessionId;
          final copiedFlag = !aliasCommitted && copied;
          final rollbackPlan = _cdrPlan(
            () => rust_cdr.cdrBindRollback(
              aliasCommitted: aliasCommitted,
              copied: copiedFlag,
            ),
            2,
          );
          if (rollbackPlan == 1) {
            await _restoreValue(prefs, stored!, oldText);
            await _restoreValue(prefs, targetMarker!, oldMarker);
          }
          if (rollbackPlan != 0) {
            await prefs.reload();
            return;
          }
        }
        // Never let an old local checkpoint/rejection steal a canonical draft.
        // Only an explicit later edit can claim this shared lease again.
        final hasStoredOwner = _owners[stored] != null;
        final hasLocalOwner =
            !hasStoredOwner && !canonicalExists && _owners[local] != null;
        final ownerPlan = _cdrPlan(
          () => rust_cdr.cdrBindOwner(
            hasStoredOwner: hasStoredOwner,
            canonicalExists: canonicalExists,
            hasLocalOwner: hasLocalOwner,
          ),
          2,
        );
        if (ownerPlan == 1) _owners[stored!] = 0;
        if (ownerPlan == 2) _owners[stored!] = _owners[local!]!;
        _owners.remove(local);
        final targetHeld = _heldStorageKey(stored!);
        if (prefs.getString(targetHeld) == null) {
          final held = prefs.getString(_heldStorageKey(local!));
          if (held != null && held.isNotEmpty) {
            await prefs.setString(targetHeld, held);
          }
        }
      });
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      // Best-effort; the untouched source remains available to retry migration.
    }
  }

  /// Returns null only after successfully observing no nonempty draft. Throws
  /// [ComposerDraftReadException] if storage or alias resolution is unavailable.
  static Future<String?> read({
    required String connectionId,
    String? profile,
    required String sessionId,
    String? expectedScope,
  }) async {
    final storageId = scopeId(connectionId, profile: profile);
    try {
      return await _serialized((prefs) async {
        // Remount hydration must observe physical drafts, not a process-wide
        // cache that an older unrelated reload may have replaced during save.
        await prefs.reload();
        await _ensureLegacyMigrated(prefs, storageId);
        final key = _resolve(prefs, storageId, sessionId);
        final value = prefs.getString(key);
        final hasExpectedScope = expectedScope != null;
        final valueNonnull = value != null;
        var stampMatches = false;
        if (hasExpectedScope && valueNonnull) {
          final proof = _proof(expectedScope, value);
          final stamp = prefs.getString(_recoveryKey(key));
          stampMatches = stamp == proof || stamp == '$proof:local';
        }
        final valueNonempty = valueNonnull && value.isNotEmpty;
        final plan = _cdrPlan(
          () => rust_cdr.cdrReadRoute(
            hasExpectedScope: hasExpectedScope,
            valueNonnull: valueNonnull,
            stampMatches: stampMatches,
            valueNonempty: valueNonempty,
          ),
          2,
        );
        return plan == 2 ? value : null;
      });
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      throw const ComposerDraftReadException();
    }
  }

  static Future<void> save({
    required String connectionId,
    String? profile,
    required String sessionId,
    required String text,
    bool Function()? isCurrent,
  }) => _save(
    connectionId: scopeId(connectionId, profile: profile),
    sessionId: sessionId,
    text: text,
    isCurrent: isCurrent,
  );

  static Future<void> _save({
    required String connectionId,
    required String sessionId,
    required String text,
    int? owner,
    String? recoveryScope,
    bool deviceLocal = false,
    bool newChat = false,
    bool Function()? isCurrent,
  }) async {
    try {
      await _serialized((prefs) async {
        final isCurrentFalse = isCurrent?.call() == false;
        String? key;
        var ownerMatches = false;
        if (!isCurrentFalse) {
          await _ensureLegacyMigrated(prefs, connectionId);
          key = _resolve(prefs, connectionId, sessionId);
          ownerMatches = owner != null && _owners[key] == owner;
        }
        final savePlan = _cdrPlan(
          () => rust_cdr.cdrSaveGate(
            isCurrentFalse: isCurrentFalse,
            hasOwner: owner != null,
            ownerMatches: ownerMatches,
          ),
          3,
        );
        if (savePlan == 0 || savePlan == 1) return;
        if (savePlan == 2) _owners[key!] = 0;
        await _write(prefs, key!, text);
        // The newest unsent text of a never-sent chat is the connection/profile's
        // new-chat draft. Sending, clearing or the chat becoming a stored
        // one ends that.
        final pointer = _newChatKey(connectionId, recoveryScope: recoveryScope);
        final pointerTextNonempty = newChat && text.isNotEmpty;
        final keyDirect =
            pointerTextNonempty && key == _key(connectionId, sessionId);
        // Read once after the write await, with no await between the
        // read and the pointer action, inside the same serialized queue.
        final pointerEqSession = prefs.getString(pointer) == sessionId;
        final pointerPlan = _cdrPlan(
          () => rust_cdr.cdrSavePointer(
            newChat: newChat,
            textNonempty: pointerTextNonempty,
            keyDirect: keyDirect,
            pointerEqSession: pointerEqSession,
          ),
          3,
        );
        if (pointerPlan == 0) {
          await prefs.setString(pointer, sessionId);
        } else if (pointerPlan == 2) {
          await prefs.remove(pointer);
        }
        // Cross-chat discovery requires provenance that exact-chat legacy
        // reads never recorded. Bind the proof to these exact bytes so a
        // failed/partial publication cannot lend an old scope to new text.
        final hasScope = recoveryScope != null;
        final recoveryTextNonempty = hasScope && text.isNotEmpty;
        final deviceLocalDirect =
            recoveryTextNonempty &&
            deviceLocal &&
            key == _key(connectionId, sessionId);
        final recoveryExists =
            !(hasScope && recoveryTextNonempty) &&
            prefs.containsKey(_recoveryKey(key));
        final recoveryPlan = _cdrPlan(
          () => rust_cdr.cdrSaveRecovery(
            hasScope: hasScope,
            textNonempty: recoveryTextNonempty,
            deviceLocalDirect: deviceLocalDirect,
            recoveryExists: recoveryExists,
          ),
          3,
        );
        if (recoveryPlan == 0 || recoveryPlan == 1) {
          final proof = _proof(recoveryScope!, text);
          await prefs.setString(
            _recoveryKey(key),
            recoveryPlan == 1 ? '$proof:local' : proof,
          );
        } else if (recoveryPlan == 2) {
          await prefs.remove(_recoveryKey(key));
        }
      });
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      // Best-effort: a failed save must never break the screen.
    }
  }

  static Future<void> _write(
    SharedPreferences prefs,
    String key,
    String text,
  ) async {
    // A clear is a deliberate value, even though the string entry is removed.
    // Without this marker, a delayed local alias migration can resurrect it.
    final marker = _writtenKey(key);
    final oldText = prefs.getString(key);
    final oldMarker = prefs.getBool(marker);
    try {
      // Whitespace may be the literal body of a recovered paste. Only an
      // explicit empty string is a clear; keep all nonempty draft bytes.
      final saved = text.isEmpty
          ? await prefs.remove(key)
          : await prefs.setString(key, text);
      // setBool is not called when the first write was rejected.
      final markerSaved = saved && await prefs.setBool(marker, true);
      final commitPlan = _cdrPlan(
        () => rust_cdr.cdrWriteCommit(saved: saved, markerSaved: markerSaved),
        1,
      );
      if (commitPlan == 0) {
        throw StateError('Composer draft write was rejected.');
      }
    } catch (_) {
      // SharedPreferences updates its cache even when the platform rejects a
      // write. Restore that cache as well as making a best-effort disk rollback.
      if (oldText == null) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, oldText);
      }
      if (oldMarker == null) {
        await prefs.remove(marker);
      } else {
        await prefs.setBool(marker, oldMarker);
      }
      rethrow;
    }
  }

  static String _writtenKey(String key) =>
      "$_writtenPrefix.${key.substring(_prefix.length + 1)}";

  static String _recoveryKey(String key) =>
      '$_recoveryPrefix.${key.substring(_prefix.length + 1)}';
  static String _proof(String scope, String text) =>
      '$scope:${sha256.convert(utf8.encode(text))}';

  static String _newChatKey(String connectionId, {String? recoveryScope}) {
    final payload = recoveryScope == null
        ? connectionId
        : '$connectionId\u0000$recoveryScope';
    return '$_newChatPrefix.${base64Url.encode(utf8.encode(payload)).replaceAll('=', '')}';
  }

  /// The text typed into the last never-sent chat of this connection, for a
  /// new chat's empty composer to continue. Null when there is none, when it
  /// was written under another account or profile, when that chat has since
  /// been sent, or while its composer is still mounted somewhere. Read-only:
  /// the caller shows the text, then calls [dropNewChatDraft].
  static Future<({String source, String text})?> newChatDraftFor(
    ComposerDraftHandle target,
  ) => _serialized((prefs) async {
    await prefs.reload();
    await _ensureLegacyMigrated(prefs, target.connectionId);
    final scope = target.recoveryScope;
    final connectionId = target.connectionId;
    final hasScope = scope != null;
    final targetNewChat = hasScope && target.newChat;
    String? source;
    String? sourceKey;
    var sourceNonnull = false;
    var sourceEqTarget = false;
    var guardOk = false;
    if (hasScope && targetNewChat) {
      source =
          prefs.getString(_newChatKey(connectionId, recoveryScope: scope)) ??
          prefs.getString(_newChatKey(connectionId));
      sourceNonnull = source != null;
      sourceEqTarget = sourceNonnull && source == target.sessionId;
      if (sourceNonnull && !sourceEqTarget) {
        sourceKey = _key(connectionId, source);
        final targetKey = _resolve(prefs, connectionId, target.sessionId);
        guardOk =
            !(targetKey != _key(connectionId, target.sessionId) ||
                sourceKey == targetKey ||
                _owners[targetKey] != target._owner ||
                prefs.containsKey(_aliasKey(sourceKey)) ||
                (prefs.getString(targetKey) ?? '').isNotEmpty ||
                _live.any(
                  (handle) =>
                      !identical(handle, target) &&
                      handle.connectionId == connectionId &&
                      handle.sessionId == source,
                ));
      }
    }
    final gatePlan = _cdrPlan(
      () => rust_cdr.cdrNewchatGate(
        hasScope: hasScope,
        targetNewChat: targetNewChat,
        sourceNonnull: sourceNonnull,
        sourceEqTarget: sourceEqTarget,
        guardOk: guardOk,
      ),
      3,
    );
    if (gatePlan != 3) return null;
    final text = prefs.getString(sourceKey!);
    if (text == null || text.isEmpty) return null;
    final proof = _proof(scope!, text);
    final stamp = prefs.getString(_recoveryKey(sourceKey));
    if (stamp != proof && stamp != '$proof:local') return null;
    return (source: source!, text: text);
  }).catchError((Object _) => null, test: (e) => e is! ComposerDraftPlanError);

  /// The new chat now holds [text]; the chat it was typed in gives it up, so
  /// it is offered neither twice nor as a separate orphan. Leaves the source
  /// alone if it changed, was sent, or is open again.
  static Future<void> dropNewChatDraft(
    ComposerDraftHandle target, {
    required String source,
    required String text,
  }) => _serialized((prefs) async {
    await _ensureLegacyMigrated(prefs, target.connectionId);
    final connectionId = target.connectionId;
    final sourceKey = _key(connectionId, source);
    final sourceEqTarget = source == target.sessionId;
    final aliasExists =
        !sourceEqTarget && prefs.containsKey(_aliasKey(sourceKey));
    final textEq =
        !sourceEqTarget && !aliasExists && prefs.getString(sourceKey) == text;
    final liveSource =
        !sourceEqTarget &&
        !aliasExists &&
        textEq &&
        _live.any(
          (handle) =>
              !identical(handle, target) &&
              handle.connectionId == connectionId &&
              handle.sessionId == source,
        );
    final gatePlan = _cdrPlan(
      () => rust_cdr.cdrDropNewchat(
        phase: 0,
        gateFlagA: sourceEqTarget,
        gateFlagB: aliasExists,
        gateFlagC: textEq,
        gateFlagD: liveSource,
      ),
      1,
    );
    if (gatePlan == 0) return;
    await _write(prefs, sourceKey, '');
    if (prefs.containsKey(_recoveryKey(sourceKey))) {
      await prefs.remove(_recoveryKey(sourceKey));
    }
    final scopedPointer = _newChatKey(
      connectionId,
      recoveryScope: target.recoveryScope,
    );
    final scopedEq = prefs.getString(scopedPointer) == source;
    final legacyPointer = _newChatKey(connectionId);
    final legacyDiff = legacyPointer != scopedPointer;
    final legacyEq = legacyDiff && prefs.getString(legacyPointer) == source;
    final pointerMask = _cdrPlan(
      () => rust_cdr.cdrDropNewchat(
        phase: 1,
        gateFlagA: scopedEq,
        gateFlagB: legacyDiff,
        gateFlagC: legacyEq,
        gateFlagD: false,
      ),
      3,
    );
    if (pointerMask & 1 != 0) await prefs.remove(scopedPointer);
    if (pointerMask & 2 != 0) await prefs.remove(legacyPointer);
  }).catchError((Object _) {}, test: (e) => e is! ComposerDraftPlanError);

  /// Only canonical, nonempty drafts written under this account can cross
  /// into a different chat. A legacy unscoped draft remains in its own chat.
  static Future<List<String>> recoveryCandidates(ComposerDraftHandle target) =>
      _serialized((prefs) async {
        await prefs.reload();
        await _ensureLegacyMigrated(prefs, target.connectionId);
        final scope = target.recoveryScope;
        if (scope == null) return [];
        final prefix = '${target.connectionId}\u0000';
        final excluded = _resolve(prefs, target.connectionId, target.sessionId);
        final candidates = <String>[];
        for (final key in prefs.getKeys()) {
          final prefixOk = key.startsWith('$_prefix.');
          final notExcluded = prefixOk && key != excluded;
          final aliasAbsent =
              notExcluded && prefs.getString(_aliasKey(key)) == null;
          final stampScope =
              aliasAbsent &&
              prefs.getString(_recoveryKey(key))?.startsWith('$scope:') == true;
          final decoded = stampScope ? _decode(key, _prefix) : null;
          final decodedNonnull = stampScope && decoded != null;
          final decodedPrefixOk = decodedNonnull && decoded.startsWith(prefix);
          final session = decodedPrefixOk
              ? decoded.substring(prefix.length)
              : '';
          final sessionNoNul = decodedPrefixOk && !session.contains('\u0000');
          final plan = _cdrPlan(
            () => rust_cdr.cdrRecoveryCandidate(
              prefixOk: prefixOk,
              notExcluded: notExcluded,
              aliasAbsent: aliasAbsent,
              stampScope: stampScope,
              decodedNonnull: decodedNonnull,
              decodedPrefixOk: decodedPrefixOk,
              sessionNoNul: sessionNoNul,
            ),
            1,
          );
          if (plan == 1) candidates.add(session);
        }
        return candidates..sort();
      });

  static Future<String?> recoveryText(
    ComposerDraftHandle target,
    String sourceId,
  ) => _serialized((prefs) async {
    await prefs.reload();
    await _ensureLegacyMigrated(prefs, target.connectionId);
    final scope = target.recoveryScope;
    final targetKey = _resolve(prefs, target.connectionId, target.sessionId);
    final sourceKey = _key(target.connectionId, sourceId);
    final hasScope = scope != null;
    final targetEqSource = hasScope && targetKey == sourceKey;
    final ownerMatches =
        hasScope && !targetEqSource && _owners[targetKey] == target._owner;
    final aliasExists = ownerMatches && prefs.containsKey(_aliasKey(sourceKey));
    final gateOk = hasScope && !targetEqSource && ownerMatches && !aliasExists;
    final text = gateOk ? prefs.getString(sourceKey) : null;
    final textNonempty = gateOk && text != null && text.isNotEmpty;
    var stampExpected = false;
    if (textNonempty) {
      final proof = _proof(scope, text);
      // Never bypass a server lookup based on just the spelling of a stored ID.
      final expected = isLocalKey(sourceId) ? '$proof:local' : proof;
      stampExpected = prefs.getString(_recoveryKey(sourceKey)) == expected;
    }
    final plan = _cdrPlan(
      () => rust_cdr.cdrRecoveryText(
        hasScope: hasScope,
        targetEqSource: targetEqSource,
        ownerMatches: ownerMatches,
        aliasExists: aliasExists,
        textNonempty: textNonempty,
        stampExpected: stampExpected,
      ),
      3,
    );
    return plan == 3 ? text : null;
  });

  static Future<void> _restoreValue(
    SharedPreferences prefs,
    String key,
    Object? value,
  ) async {
    try {
      if (value == null) {
        await prefs.remove(key);
      } else if (value is String) {
        await prefs.setString(key, value);
      } else if (value is bool) {
        await prefs.setBool(key, value);
      }
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      // Continue restoring the other transaction keys if one rollback fails.
    }
  }

  /// Clear through aliases too; retain a tombstone against stale migration.
  static Future<void> remove({
    required String connectionId,
    String? profile,
    required String sessionId,
  }) async {
    final storageId = scopeId(connectionId, profile: profile);
    await save(connectionId: storageId, sessionId: sessionId, text: '');
    await saveHeldPrompts(
      connectionId: storageId,
      sessionId: sessionId,
      texts: const [],
    );
  }

  /// Prompt texts only. Same owner and session resolution as a draft. No
  /// credentials and no attachments.
  static Future<List<String>> readHeldPrompts({
    required String connectionId,
    String? profile,
    required String sessionId,
  }) async => [
    for (final entry in await readHeldPromptEntries(
      connectionId: connectionId,
      profile: profile,
      sessionId: sessionId,
    ))
      entry.text,
  ];

  /// Prompt texts plus, per row, the recovery-v2 `client_turn_id` of a send
  /// whose acknowledgement was lost. A plain string row is an ordinary
  /// prompt; an object row is `{text, uncertain_client_turn_id}`.
  static Future<List<({String text, String? uncertainTurnId})>>
  readHeldPromptEntries({
    required String connectionId,
    String? profile,
    required String sessionId,
  }) async {
    final storageId = scopeId(connectionId, profile: profile);
    try {
      return await _serialized((prefs) async {
        await prefs.reload();
        await _ensureLegacyMigrated(prefs, storageId);
        final raw = prefs.getString(
          _heldStorageKey(_resolve(prefs, storageId, sessionId)),
        );
        if (raw == null || raw.isEmpty) {
          return const <({String text, String? uncertainTurnId})>[];
        }
        final decoded = jsonDecode(raw);
        if (decoded is! List) {
          return const <({String text, String? uncertainTurnId})>[];
        }
        final entries = <({String text, String? uncertainTurnId})>[];
        for (final item in decoded) {
          if (item is String && item.trim().isNotEmpty) {
            entries.add((text: item, uncertainTurnId: null));
          } else if (item is Map) {
            final text = item['text'];
            final turnId = item[_heldUncertainKey];
            if (text is! String || text.trim().isEmpty) continue;
            entries.add((
              text: text,
              uncertainTurnId: turnId is String && turnId.isNotEmpty
                  ? turnId
                  : null,
            ));
          }
        }
        return entries;
      });
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      return const <({String text, String? uncertainTurnId})>[];
    }
  }

  /// [uncertainTurnIds] is index-aligned with [texts].
  static Future<void> saveHeldPrompts({
    required String connectionId,
    String? profile,
    required String sessionId,
    required List<String> texts,
    List<String?> uncertainTurnIds = const [],
  }) async {
    final storageId = scopeId(connectionId, profile: profile);
    try {
      await _serialized((prefs) async {
        await _ensureLegacyMigrated(prefs, storageId);
        final key = _heldStorageKey(_resolve(prefs, storageId, sessionId));
        final body = <Object>[];
        for (var index = 0; index < texts.length; index++) {
          final text = texts[index];
          if (text.trim().isEmpty) continue;
          final turnId = index < uncertainTurnIds.length
              ? uncertainTurnIds[index]
              : null;
          body.add(
            turnId == null || turnId.isEmpty
                ? text
                : <String, String>{'text': text, _heldUncertainKey: turnId},
          );
        }
        if (body.isEmpty) {
          if (prefs.containsKey(key)) await prefs.remove(key);
          return;
        }
        final saved = await prefs.setString(key, jsonEncode(body));
        if (!saved) {
          throw StateError('Client-held queue write was rejected.');
        }
      });
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      // Best-effort, same as a draft save.
    }
  }

  static const _heldUncertainKey = 'uncertain_client_turn_id';

  static String _heldStorageKey(String resolvedDraftKey) =>
      '$_heldPrefix.${resolvedDraftKey.substring(_prefix.length + 1)}';

  /// Drops every draft, alias, held prompt, and profile bucket for this
  /// connection only.
  static Future<void> removeConnection(String connectionId) async {
    final baseId = _baseConnectionId(connectionId);
    try {
      await _serialized((prefs) async {
        final marker = '$baseId\u0000';
        final profilePrefix = connectionProfileScopePrefix(baseId);
        await prefs.remove(_newChatKey(baseId));
        await prefs.remove(_legacyOwnerKey(baseId));
        for (final key in prefs.getKeys().toList()) {
          if (key.startsWith('$_newChatPrefix.')) {
            final decoded = _decode(key, _newChatPrefix);
            if (decoded != null &&
                (decoded == baseId ||
                    decoded.startsWith(marker) ||
                    decoded.startsWith(profilePrefix))) {
              await prefs.remove(key);
            }
            continue;
          }
          final prefix = key.startsWith('$_prefix.')
              ? _prefix
              : key.startsWith('$_aliasPrefix.')
              ? _aliasPrefix
              : key.startsWith('$_writtenPrefix.')
              ? _writtenPrefix
              : key.startsWith('$_recoveryPrefix.')
              ? _recoveryPrefix
              : key.startsWith('$_heldPrefix.')
              ? _heldPrefix
              : null;
          if (prefix == null) continue;
          final decoded = _decode(key, prefix);
          if (decoded != null &&
              (decoded.startsWith(marker) ||
                  decoded.startsWith(profilePrefix))) {
            await prefs.remove(key);
            _owners.remove(key);
          }
        }
      });
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      // Best-effort.
    }
  }

  static String? _decode(String key, String prefix) {
    final encoded = key.substring(prefix.length + 1);
    try {
      return utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
    } on ComposerDraftPlanError {
      rethrow;
    } catch (_) {
      return null;
    }
  }
}
