import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/slash_command.dart';
import '../../src/rust/api/slash_voice.dart' as rust_sv;

/// Rust-only plan failure: native throw or malformed/out-of-range plan.
/// Fail-loud; only a genuine Rust decline (-1/0 non-ASCII, where Dart
/// Unicode semantics stay exact) falls through to Dart plain.
final class SlashCommandPlanError extends StateError {
  SlashCommandPlanError(super.message);
}

T _sv<T>(T Function() f) {
  try {
    return f();
  } on SlashCommandPlanError {
    rethrow;
  } catch (err) {
    throw SlashCommandPlanError('slash command plan failed: $err');
  }
}

int _svCode(int code, int max, String what) {
  if (code < 0 || code > max) {
    throw SlashCommandPlanError('slash $what code invalid: $code');
  }
  return code;
}

/// Returns the command token when [text] is a single leading slash token.
///
/// This is the dropdown trigger: a trailing space, a newline, an argument or a
/// slash anywhere else is a normal message, so the dropdown never intercepts
/// prose or URLs and only shows while the first token is being typed.
String? slashCommandQuery(String text) {
  final plan = _sv(() => rust_sv.slashQueryPlan(text: text));
  if (plan.length == 2 && plan.first == '1') return plan[1];
  if (plan.length == 1 && plan.first == '0') return null;
  if (!(plan.length == 1 && plan.first == '-1')) {
    throw SlashCommandPlanError('slash query plan invalid: $plan');
  }
  // Decline: non-ASCII, Dart Unicode \s decides plain.
  if (!text.startsWith('/')) return null;
  if (text.length > 1 && text.contains(RegExp(r'\s'))) return null;
  return text.substring(1);
}

/// Returns the command name at the start of [text], arguments included.
///
/// This is the send gate: the gateway parses the whole line itself
/// (`/title My chat`, `/yolo on`), so only the leading whitespace-delimited
/// token decides whether the line is a command. A lone `/` is not one.
String? slashCommandName(String text) {
  final plan = _sv(() => rust_sv.slashNamePlan(text: text));
  if (plan.length == 2 && plan.first == '1') return plan[1];
  if (plan.length == 1 && plan.first == '0') return null;
  if (!(plan.length == 1 && plan.first == '-1')) {
    throw SlashCommandPlanError('slash name plan invalid: $plan');
  }
  // Decline: non-ASCII token, Dart Unicode \s decides plain.
  if (!text.startsWith('/')) return null;
  final token = text.split(RegExp(r'\s')).first;
  final name = token.substring(1);
  return name.isEmpty ? null : name;
}

String _bareName(String name) {
  final plan = _sv(() => rust_sv.slashBarePlan(name: name));
  if (plan.length == 2 && plan.first == '1') return plan[1];
  if (!(plan.length == 1 && plan.first == '0')) {
    throw SlashCommandPlanError('slash bare plan invalid: $plan');
  }
  // Decline: non-ASCII, Dart trim/lowercase decides plain.
  return name.trim().replaceFirst(RegExp(r'^/+'), '').toLowerCase();
}

/// Owns slash-command trigger detection, the per-connection catalogue cache
/// and the local per-keystroke filter.
///
/// It never submits a prompt and never edits the composer: execution stays on
/// the chat screen's existing send path so the busy-steer contract from #191
/// keeps exactly one owner.
class SlashCommandController extends ChangeNotifier {
  SlashCommandController({
    required this.loadCatalog,
    String cacheScope = '',
    this.limit = 8,
    SlashCommandRefusals? refusals,
    this.localCommands,
  }) : _scope = cacheScope {
    _refusals = refusals ?? SlashCommandRefusals();
    _memoryEpoch = _refusals.epoch;
    _refusals.addListener(_onMemoryChanged);
  }

  final Future<SlashCommandCatalog> Function() loadCatalog;
  final int limit;

  /// Commands the app runs itself (Classic's `/kanban` and `/bots` open a
  /// screen). Offered whatever the gateway's catalogue lists, after its own
  /// commands; a gateway entry of the same name wins.
  final List<SlashCommand> Function()? localCommands;

  List<SlashCommand> get _local => localCommands?.call() ?? const [];

  bool _isLocal(String name) {
    final bare = _bareName(name);
    return _local.any((command) => command.name.toLowerCase() == bare);
  }

  late SlashCommandRefusals _refusals;
  int _memoryEpoch = 0;
  void _onMemoryChanged() {
    if (_memoryEpoch != _refusals.epoch) {
      _memoryEpoch = _refusals.epoch;
      invalidate();
    } else {
      _notify();
    }
  }

  int get generation => _generation;
  void useRefusals(SlashCommandRefusals refusals) {
    if (identical(_refusals, refusals)) return;
    _refusals.removeListener(_onMemoryChanged);
    _refusals = refusals;
    _memoryEpoch = _refusals.epoch;
    _refusals.addListener(_onMemoryChanged);
    invalidate();
  }

  String _scope;
  SlashCommandCatalog? _catalog;
  Object? _catalogError;
  Future<bool>? _flight;
  int _generation = 0;
  bool _open = false;
  String _query = '';
  bool _disposed = false;

  /// Whether the dropdown should be visible for the current draft. Local
  /// commands keep it usable when the catalogue cannot load.
  bool get isOpen =>
      _svCode(
        _sv(
          () => rust_sv.slashOpenCode(
            open: _open,
            hasError: _catalogError != null,
            localEmpty: _local.isEmpty,
          ),
        ),
        1,
        'open',
      ) ==
      1;

  bool get catalogLoaded =>
      _svCode(
        _sv(
          () => rust_sv.slashLoadedCode(
            hasCatalog: _catalog != null,
            hasError: _catalogError != null,
            localEmpty: _local.isEmpty,
          ),
        ),
        1,
        'loaded',
      ) ==
      1;

  /// The loaded catalogue (read-only), or null before it loads.
  SlashCommandCatalog? get catalog => _catalog;

  /// A failed catalogue fetch disables the feature without touching the
  /// composer; it never rethrows into the text field's listener.
  bool get catalogUnavailable => _catalogError != null;

  String get query => _query;

  List<SlashCommand> get matches {
    final catalog = _catalog;
    if (catalog == null && !catalogLoaded) return const [];
    final query = _query.toLowerCase();
    final visible = [
      if (catalog != null)
        ...catalog.commands.where(
          (command) =>
              catalog.canExecute(command.name) &&
              !_refusals.contains(catalog.canonicalName(command.name)),
        ),
      for (final command in _local)
        if (catalog == null || !catalog.containsName(command.name)) command,
    ];
    final indices = _sv(
      () => rust_sv.slashMatchesIndices(
        names: [for (final command in visible) command.name],
        query: _query,
        limit: limit,
      ),
    );
    if (!(indices.length == 1 && indices.first == -1)) {
      final seenIndices = <int>{};
      for (final i in indices) {
        if (i < 0 || i >= visible.length || !seenIndices.add(i)) {
          throw SlashCommandPlanError('slash matches indices invalid');
        }
      }
      if (indices.length > limit) {
        throw SlashCommandPlanError('slash matches over limit');
      }
      return List<SlashCommand>.unmodifiable([
        for (final i in indices) visible[i],
      ]);
    }
    // Decline: non-ASCII names/query, Dart decides plain. A negative
    // limit has no Dart take() semantics, so it is malformed here.
    if (limit < 0) {
      throw SlashCommandPlanError('slash matches limit invalid: $limit');
    }
    if (query.isEmpty) {
      return List<SlashCommand>.unmodifiable(visible.take(limit));
    }
    final prefix = <SlashCommand>[];
    final contains = <SlashCommand>[];
    for (final command in visible) {
      final name = command.name.toLowerCase();
      if (name.startsWith(query)) {
        prefix.add(command);
      } else if (name.contains(query)) {
        contains.add(command);
      }
    }
    return List<SlashCommand>.unmodifiable(
      [...prefix, ...contains].take(limit),
    );
  }

  /// Feeds composer text changes into the dropdown. Returns whether [text]
  /// keeps the dropdown open.
  bool updateText(String text) {
    final query = slashCommandQuery(text);
    if (query == null) {
      close();
      return false;
    }
    final update = _svCode(
      _sv(
        () => rust_sv.slashUpdateCode(
          hasQuery: true,
          open: _open,
          sameQuery: _query == query,
          hasCatalog: _catalog != null,
        ),
      ),
      2,
      'update',
    );
    if (update == 0) {
      throw SlashCommandPlanError('slash update code invalid for query');
    }
    // Validate post-mutation plans before mutating state.
    final openAfter =
        _svCode(
          _sv(
            () => rust_sv.slashOpenCode(
              open: true,
              hasError: _catalogError != null,
              localEmpty: _local.isEmpty,
            ),
          ),
          1,
          'open',
        ) ==
        1;
    if (update == 2) {
      _svCode(
        _sv(
          () => rust_sv.slashEnsureCode(
            disposed: _disposed,
            hasCatalog: _catalog != null,
            hasError: _catalogError != null,
            hasFlight: _flight != null,
          ),
        ),
        3,
        'ensure',
      );
    }
    _open = true;
    _query = query;
    if (update == 2) {
      unawaited(ensureCatalog());
    }
    _notify();
    return openAfter;
  }

  /// Loads the immutable catalogue once per scope. A
  /// successful response is cached until [invalidate]; a failure is sticky
  /// until the next explicit invalidation (connection change) and never
  /// retried per keystroke.
  Future<bool> ensureCatalog() {
    final code = _svCode(
      _sv(
        () => rust_sv.slashEnsureCode(
          disposed: _disposed,
          hasCatalog: _catalog != null,
          hasError: _catalogError != null,
          hasFlight: _flight != null,
        ),
      ),
      3,
      'ensure',
    );
    if (code == 0) return Future<bool>.value(false);
    if (code == 1) return Future<bool>.value(true);
    final flight = _flight;
    if (code == 2) {
      if (flight == null) {
        throw SlashCommandPlanError('slash ensure flight missing');
      }
      return flight;
    }
    final generation = _generation;
    final started = _load(generation);
    _flight = started;
    return started;
  }

  Future<bool> _load(int generation) async {
    try {
      final catalog = await loadCatalog();
      if (_disposed || generation != _generation) return false;
      _catalog = catalog;
      _catalogError = null;
      _notify();
      return true;
    } on SlashCommandPlanError {
      rethrow;
    } on SlashCatalogPlanError {
      rethrow;
    } catch (error) {
      if (_disposed || generation != _generation) return false;
      _catalogError = error;
      if (_local.isEmpty) _open = false;
      _notify();
      return false;
    } finally {
      if (!_disposed && generation == _generation) _flight = null;
    }
  }

  /// Whether the gateway dispatches [name] through `slash.exec`.
  ///
  /// A loaded catalogue is authoritative. Without one, the reviewed
  /// [kSlashExecutableCommands] set is only a last-resort hint: the dispatch
  /// path still attempts a `/`-line and the server's `unsupported_command`
  /// reply is never permission to resend the command as prose.
  bool isExecutable(String name) {
    if (_isLocal(name)) return true;
    final catalog = _catalog;
    if (catalog != null) return catalog.canExecute(name);
    final bare = _bareName(name);
    return bare.isNotEmpty && kSlashExecutableCommands.contains(bare);
  }

  /// Records that the gateway refused [name] with `unsupported_command`; the
  /// dropdown stops offering it until the connection memory is reset.
  void markRefused(String name) {
    final catalog = _catalog;
    if (_disposed) return;
    final refused = _sv(() => rust_sv.slashRefusedPlan(name: name));
    final String bare;
    if (refused.length == 2 && refused.first == '1') {
      bare = refused[1];
    } else if (refused.length == 1 && refused.first == '0') {
      // Decline: non-ASCII, Dart lowercase decides plain.
      bare = name.replaceFirst(RegExp(r'^/+'), '').toLowerCase();
    } else {
      throw SlashCommandPlanError('slash refused plan invalid: $refused');
    }
    _refusals.mark(catalog?.canonicalName(name) ?? bare);
  }

  bool knowsCommand(String name) =>
      _isLocal(name) || (_catalog?.containsName(name) ?? false);

  /// Drops the cache. Called on connection changes and scope switches.
  void invalidate() {
    _generation++;
    _catalog = null;
    _catalogError = null;
    _flight = null;
    _open = false;
    _query = '';
    _notify();
  }

  /// Invalidates only when the cache scope (connection/session) changed.
  void updateScope(String scope) {
    if (scope == _scope) return;
    _scope = scope;
    invalidate();
  }

  void close() {
    if (!_open && _query.isEmpty) return;
    _open = false;
    _query = '';
    _notify();
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _refusals.removeListener(_onMemoryChanged);
    super.dispose();
  }
}
