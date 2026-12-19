// The gateway's slash-command catalogue for the NextGen composer: it decides
// which typed `/command` is highlighted, described on tap and, on send, run
// on the gateway instead of going out as a prompt. Running a command is the
// chat controller's job; nothing here dispatches one.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models/slash_command.dart';
import '../../core/widgets/slash_command_highlight.dart';
import 'nextgen_gateway.dart';
import 'slash_exec.dart';

import '../../src/rust/api/catalog_power.dart' as rust_cp;

T _cpPlan<T>(T Function() call) {
  try {
    return call();
  } on SlashCatalogPlanError {
    rethrow;
  } catch (_) {
    throw SlashCatalogPlanError('slash catalogue plan failed');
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

bool _isAscii(String s) => s.codeUnits.every((c) => c < 0x80);

/// A cached, scoped `commands.catalog` reader for one composer.
///
/// Answers are cached per gateway (one connection) and per profile and live
/// session, since the server binds skills to the session's profile and
/// workspace. One request is in flight per scope; a failure leaves the
/// composer working with no highlight and is retried no sooner than
/// [retryAfter], on the next typed slash. A reconnect marks cached answers
/// stale so a restarted gateway's new commands appear.
class NgSlashCatalog extends ChangeNotifier {
  NgSlashCatalog({this.retryAfter = const Duration(seconds: 30)});

  final Duration retryAfter;

  static final Expando<Map<String, _NgCatalogEntry>> _cache = Expando(
    'nextgen slash catalogue',
  );

  static final Expando<StreamSubscription<void>> _reconnects = Expando(
    'nextgen slash catalogue reconnects',
  );

  /// Forgets every cached answer for [gateway].
  @visibleForTesting
  static void clearCache(NextGenGateway gateway) => _cache[gateway] = null;

  /// The cache for [gateway]. A (re)connection may be a restarted gateway
  /// with new plugins or skills, so each one marks that gateway's answers
  /// stale: they keep highlighting until the next typed slash refetches.
  static Map<String, _NgCatalogEntry> _entriesFor(NextGenGateway gateway) {
    _reconnects[gateway] ??= gateway.reconnected.listen((_) {
      for (final entry
          in _cache[gateway]?.values ?? const <_NgCatalogEntry>[]) {
        entry
          ..stale = true
          ..failedAt = null;
      }
    });
    return _cache[gateway] ??= <String, _NgCatalogEntry>{};
  }

  NextGenGateway? _gateway;
  String? _sessionId;
  String _key = '';
  bool _disposed = false;

  /// The loaded lookup for the current scope, or null.
  SlashCommandLookup? get lookup => _entry?.lookup;

  /// The loaded commands for the current scope, in the gateway's order, or
  /// null before the catalogue loads. Skills carry the `Skills` category.
  List<SlashCommand>? get commands => _entry?.catalog?.commands;

  /// The loaded alias map (bare lower-case alias → canonical name).
  Map<String, String> get aliases => _entry?.aliases ?? const {};

  /// Whether a catalogue read for the current scope is in flight.
  bool get isLoading => _entry?.flight != null;

  _NgCatalogEntry? get _entry {
    final gateway = _gateway;
    return gateway == null ? null : _cache[gateway]?[_key];
  }

  /// Points this reader at [gateway] and the chat's live [sessionId].
  void scopeTo(NextGenGateway gateway, {String? sessionId}) {
    final twinKey = '${gateway.profile ?? ''}\u0000${sessionId ?? ''}';
    final String key;
    if (_hasUnpairedSurrogate(gateway.profile ?? '') ||
        _hasUnpairedSurrogate(sessionId ?? '')) {
      key = twinKey;
    } else {
      key = _cpPlan(
        () => rust_cp.catalogScopeKey(
          hasProfile: gateway.profile != null,
          profile: gateway.profile ?? '',
          hasSession: sessionId != null,
          sessionId: sessionId ?? '',
        ),
      );
      if (key != twinKey) {
        throw SlashCatalogPlanError('catalogScopeKey payload');
      }
    }
    final twinChanged = !(identical(gateway, _gateway) && key == _key);
    final changed = _cpPlan(
      () => rust_cp.catalogScopeChangedCode(
        identicalGateway: identical(gateway, _gateway),
        keyEqual: key == _key,
      ),
    );
    if (changed != (twinChanged ? 1 : 0)) {
      throw SlashCatalogPlanError('catalogScopeChangedCode payload');
    }
    if (!twinChanged) return;
    final before = lookup;
    _gateway = gateway;
    _sessionId = sessionId;
    _key = key;
    if (!identical(before, lookup)) {
      try {
        _notify();
      } on SlashCatalogPlanError catch (e, st) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: e, stack: st, library: 'slash'),
        );
      }
    }
  }

  /// Whether `slash.exec` is known to be missing on the current connection.
  bool get _execUnsupported {
    final gateway = _gateway;
    return gateway != null && ngSlashExecUnsupported(gateway.socket ?? gateway);
  }

  /// Highlights exactly what a send would run as a command, now:
  ///
  /// * NextGen's own `/new`, `/reset`, `/stop` and `/model` always, and
  ///   `/kanban`, `/bots` and `/catalog` (read-only Discover), which open
  ///   a screen;
  /// * with a loaded catalogue, the names it knows (aliases via `canon`,
  ///   skills, plugin commands);
  /// * before it loads, or when it cannot, Classic's reviewed
  ///   [kSlashExecutableCommands] fallback;
  /// * nothing else once this connection said it has no `slash.exec`.
  SlashCommandTokenInfo? resolve(String name) {
    final bare = name.toLowerCase();
    final known = lookup?.resolve(name);
    final SlashCommandTokenInfo? twin;
    final int twinCode;
    if (kNgLocalSlashCommands.contains(bare)) {
      twin = known ?? SlashCommandTokenInfo(typed: name, canonical: bare);
      twinCode = known != null ? 1 : 2;
    } else if (kNgScreenSlashCommands[bare] case final description?) {
      twin =
          known ??
          SlashCommandTokenInfo(
            typed: name,
            canonical: bare,
            description: description,
          );
      twinCode = known != null ? 1 : 3;
    } else if (_execUnsupported) {
      twin = null;
      twinCode = 0;
    } else if (lookup != null) {
      twin = known;
      twinCode = known != null ? 1 : 0;
    } else if (!kSlashExecutableCommands.contains(bare)) {
      twin = null;
      twinCode = 0;
    } else {
      twin = SlashCommandTokenInfo(
        typed: name,
        canonical: bare,
        detailsPending: true,
      );
      twinCode = 4;
    }
    // Non-ASCII names decline (-1) in Rust; Dart lowercase stays exact.
    if (!_isAscii(name) || _hasUnpairedSurrogate(name)) return twin;
    final code = _cpPlan(
      () => rust_cp.catalogResolveCode(
        name: name,
        isLocal: kNgLocalSlashCommands.contains(bare),
        isScreen: kNgScreenSlashCommands.containsKey(bare),
        execUnsupported: _execUnsupported,
        hasLookup: lookup != null,
        knownPresent: known != null,
        inFallback: kSlashExecutableCommands.contains(bare),
      ),
    );
    if (code != twinCode) {
      throw SlashCatalogPlanError('catalogResolveCode payload');
    }
    return twin;
  }

  /// Whether a sent `/name` runs on the gateway rather than going out as a
  /// prompt. The same rule as [resolve], after waiting up to [wait] for a
  /// catalogue that is loading (or stale after a reconnect): when it has
  /// not arrived by then, Classic's fallback set decides.
  Future<bool> runsOnGateway(
    String name, {
    Duration wait = kNgSlashCatalogWait,
  }) async {
    if (_execUnsupported) return false;
    try {
      await ensureLoaded().timeout(wait);
    } on TimeoutException {
      // Decide with what is known now; the load carries on for next time.
    }
    final twin = !_disposed && resolve(name) != null;
    final runs = _cpPlan(
      () => rust_cp.catalogRunsCode(
        execUnsupported: false,
        disposed: _disposed,
        resolved: twin,
      ),
    );
    if (runs != (twin ? 1 : 0)) {
      throw SlashCatalogPlanError('catalogRunsCode payload');
    }
    return twin;
  }

  /// Loads the catalogue for the current scope unless it is cached, loading,
  /// or failed recently.
  Future<void> ensureLoaded() async {
    final gateway = _gateway;
    // Offline is not a failure: the next typed slash after connecting asks.
    if (gateway == null || _disposed || !gateway.state.isConnected) {
      return Future<void>.value();
    }
    final entry = _entriesFor(gateway)[_key] ??= _NgCatalogEntry();
    final flight = entry.flight;
    final failedAt = entry.failedAt;
    final failedRecently =
        failedAt != null && DateTime.now().difference(failedAt) < retryAfter;
    final twinCode = flight != null
        ? 1
        : ((entry.lookup != null && !entry.stale) || failedRecently)
        ? 0
        : 2;
    final ensure = _cpPlan(
      () => rust_cp.catalogEnsureCode(
        hasGateway: true,
        disposed: _disposed,
        connected: gateway.state.isConnected,
        hasFlight: flight != null,
        hasLookup: entry.lookup != null,
        stale: entry.stale,
        failedRecently: failedRecently,
      ),
    );
    if (ensure != twinCode) {
      throw SlashCatalogPlanError('catalogEnsureCode payload');
    }
    if (ensure == 0) return Future<void>.value();
    if (ensure == 1) return flight!;
    final done = Completer<void>();
    entry.flight = done.future;
    unawaited(_load(gateway, entry, _sessionId, done));
    return done.future;
  }

  Future<void> _load(
    NextGenGateway gateway,
    _NgCatalogEntry entry,
    String? sessionId,
    Completer<void> done,
  ) async {
    Object? planError;
    try {
      // The socket adds the connection's profile to every call; a live
      // session also binds the server to its workspace's skills.
      final result = await gateway.call('commands.catalog', {
        'session_id': ?sessionId,
      });
      // Precompute before mutating the entry.
      final lookup = SlashCommandLookup.fromCatalogResult(result);
      final catalog = SlashCommandCatalog.fromResult(result);
      final aliases = _aliasesOf(result);
      entry
        ..lookup = lookup
        ..catalog = catalog
        ..aliases = aliases
        ..stale = false
        ..failedAt = null;
    } on SlashCatalogPlanError catch (e) {
      // Fail loud via done.completeError below; failedAt only stops a
      // per-keystroke refetch loop repeating the same PlanError.
      planError = e;
      entry.failedAt = DateTime.now();
    } catch (_) {
      entry.failedAt = DateTime.now();
    } finally {
      entry.flight = null;
      if (planError != null) {
        done.completeError(planError);
      } else {
        done.complete();
      }
      try {
        _notify();
      } on SlashCatalogPlanError catch (e, st) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: e, stack: st, library: 'slash'),
        );
      }
    }
  }

  /// `canon` without its identity rows: `{bg: background}`.
  static Map<String, String> _aliasesOf(Object? result) {
    final canon = result is Map ? result['canon'] : null;
    if (canon is! Map) return const {};
    String bare(Object? v) => v is String
        ? v.trim().replaceFirst(RegExp(r'^/+'), '').toLowerCase()
        : '';
    final twin = <String, String>{
      for (final entry in canon.entries)
        if (bare(entry.key).isNotEmpty &&
            bare(entry.value).isNotEmpty &&
            bare(entry.key) != bare(entry.value) &&
            !bare(entry.key).contains(RegExp(r'[\s/]')))
          bare(entry.key): bare(entry.value),
    };
    final keys = [
      for (final e in canon.entries) e.key is String ? e.key as String : '',
    ];
    final values = [
      for (final e in canon.entries) e.value is String ? e.value as String : '',
    ];
    // Non-ASCII declines (["-1"]) in Rust; Dart Unicode trim stays exact.
    if (keys.any(
          (k) =>
              !_isAscii(k) ||
              _hasUnpairedSurrogate(k) ||
              bare(k).contains('\u000b'),
        ) ||
        values.any((v) => !_isAscii(v) || _hasUnpairedSurrogate(v))) {
      return twin;
    }
    final plan = _cpPlan(
      () => rust_cp.catalogAliasesPlan(keys: keys, values: values),
    );
    if (plan.length.isOdd) {
      throw SlashCatalogPlanError('catalogAliasesPlan payload');
    }
    final twinEntries = twin.entries.toList();
    if (plan.length != twinEntries.length * 2) {
      throw SlashCatalogPlanError('catalogAliasesPlan payload');
    }
    for (var i = 0; i < twinEntries.length; i++) {
      if (plan[i * 2] != twinEntries[i].key ||
          plan[i * 2 + 1] != twinEntries[i].value) {
        throw SlashCatalogPlanError('catalogAliasesPlan payload');
      }
    }
    return twin;
  }

  void _notify() {
    final twin = !_disposed;
    final code = _cpPlan(() => rust_cp.catalogNotifyCode(disposed: _disposed));
    if (code != (twin ? 1 : 0)) {
      throw SlashCatalogPlanError('catalogNotifyCode payload');
    }
    if (twin) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _NgCatalogEntry {
  SlashCommandLookup? lookup;
  SlashCommandCatalog? catalog;
  Map<String, String> aliases = const {};

  /// Loaded before the latest reconnect: still shown, refetched on demand.
  bool stale = false;
  Future<void>? flight;
  DateTime? failedAt;
}
