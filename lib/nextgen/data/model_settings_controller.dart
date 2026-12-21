// Loads and changes the selected profile's model settings for the Models
// page: the default model, the fallback list and the helper-task models.
//
// Every change is read back from the gateway before it counts as saved, one
// change runs at a time, and an answer that arrives after the page has moved
// to another gateway or closed is dropped.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/models/fallback_config.dart';
import '../../core/services/connection_manager.dart';
import '../../core/services/main_model_route.dart';
import '../../core/services/ws_client.dart' show StreamEvent;
import '../../src/rust/api/model_settings.dart' as rust_ms;
import 'model_capabilities.dart';
import 'model_catalog.dart';

final class _MsPlanError extends StateError {
  _MsPlanError(super.message);
}

int _msRaw(Object Function() call) {
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    throw _MsPlanError('model_settings_controller.dart plan failed: $e');
  }
}

int _msCode(Object Function() call, int max) {
  final code = _msRaw(call);
  if (code < 0 || code > max) {
    throw _MsPlanError(
      'model_settings_controller.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

bool _msBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _MsPlanError('model_settings_controller.dart plan failed: $e');
  }
}

/// How a change ended.
sealed class NgModelSave {
  const NgModelSave();
}

class NgModelSaved extends NgModelSave {
  const NgModelSaved();
}

/// The gateway wants the user to agree to its warning first. Nothing changed.
class NgModelNeedsConfirmation extends NgModelSave {
  const NgModelNeedsConfirmation(this.message);
  final String message;
}

/// Not saved, or saved but not confirmed by reading it back.
class NgModelSaveFailed extends NgModelSave {
  const NgModelSaveFailed();
}

class NgModelSettingsController extends ChangeNotifier {
  NgModelSettingsController(
    this._client, {
    Stream<StreamEvent>? events,
    Stream<void>? reconnected,
    Duration catalogCoalesce = const Duration(milliseconds: 1500),
    // ignore: prefer_initializing_formals
  }) : _catalogCoalesce = catalogCoalesce {
    _eventsSub = events?.listen(_onEvent, onError: (_) {});
    _reconnectedSub = reconnected?.listen(
      (_) => _scheduleCatalogReload(),
      onError: (_) {},
    );
  }

  final DashboardClient _client;
  final Duration _catalogCoalesce;
  StreamSubscription<StreamEvent>? _eventsSub;
  StreamSubscription<void>? _reconnectedSub;
  Timer? _catalogTimer;
  bool _catalogReloadPending = false;
  int _generation = 0;
  bool _disposed = false;

  // Default model.
  NgMainModel? main;
  bool mainLoading = true;
  bool mainFailed = false;
  bool _routeVerified = false;
  bool _endpointOnlyHere = false;

  // Providers and their models.
  NgModelCatalog? catalog;
  bool catalogLoading = true;
  bool catalogFailed = false;

  // Helper tasks.
  List<NgAuxTask>? auxTasks;
  bool auxLoading = true;
  bool auxFailed = false;

  // Fallback list.
  FallbackConfig? fallback;
  List<FallbackEntry> fallbackDraft = const [];
  bool fallbackLoading = true;
  bool fallbackFailed = false;

  /// A change is being saved and read back.
  bool saving = false;

  bool get loading => _msBool(
    () => rust_ms.msLoading(
      main: mainLoading,
      catalog: catalogLoading,
      aux: auxLoading,
      fallback: fallbackLoading,
    ),
  );

  /// The default model's route was read and matches what `model/info` names.
  bool get routeVerified => _routeVerified;

  /// The default model's endpoint address could be lost by assigning another
  /// model (see [DashboardClient.getMainModelEndpointOwnership]), or its
  /// route could not be confirmed, so it is not changed from here. A default
  /// on a named endpoint at its own address, on a provider's reviewed
  /// standard address or on a provider plugin's own address can be changed:
  /// the gateway restores those when the provider is chosen again.
  bool get endpointOnlyHere => _msBool(
    () => rust_ms.msEndpointOnlyHere(
      routeVerified: _routeVerified,
      onlyHere: _endpointOnlyHere,
    ),
  );

  bool get canChangeMain => _msBool(
    () => rust_ms.msCanChangeMain(
      disposed: _disposed,
      saving: saving,
      mainLoading: mainLoading,
      mainFailed: mainFailed,
      mainPresent: main != null,
      catalogPresent: catalog != null,
      endpointOnlyHere: endpointOnlyHere,
    ),
  );

  bool get canEditFallbacks => _msBool(
    () => rust_ms.msCanEditFallbacks(
      disposed: _disposed,
      saving: saving,
      loading: fallbackLoading,
      failed: fallbackFailed,
      present: fallback != null,
    ),
  );

  bool get canEditAux => _msBool(
    () => rust_ms.msCanEditAux(
      disposed: _disposed,
      saving: saving,
      loading: auxLoading,
      failed: auxFailed,
      present: auxTasks != null,
    ),
  );

  bool get fallbackDirty {
    final saved = fallback?.entries;
    final code = _msCode(
      () => rust_ms.msFallbackDirtyCode(
        savedPresent: saved != null,
        sameLength: saved != null && saved.length == fallbackDraft.length,
      ),
      2,
    );
    if (code != 0) return code == 1;
    if (saved == null) return false;
    for (var i = 0; i < saved.length; i++) {
      if (!_sameJson(saved[i].toJson(), fallbackDraft[i].toJson())) return true;
    }
    return false;
  }

  /// A fallback whose model cannot be changed here: it carries routing
  /// details the app must not move to another model, or names a provider
  /// that is not in the list models are assigned from. It can still be
  /// moved or removed.
  bool fallbackLocked(FallbackEntry entry) => _msBool(
    () => rust_ms.msFallbackLocked(
      hasMetadata: entry.hasMetadata,
      catalogPresent: catalog != null,
      assignableContains:
          catalog?.assignable.any((p) => p.slug == entry.provider) ?? false,
    ),
  );

  bool _alive(int generation) => _msBool(
    () => rust_ms.msAlive(
      disposed: _disposed,
      generationEqual: generation == _generation,
    ),
  );

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// model_catalog.changed is an invalidation hint only; payload never read.
  void _onEvent(StreamEvent event) {
    if (_disposed || event.type != 'model_catalog.changed') return;
    _scheduleCatalogReload();
  }

  void _scheduleCatalogReload() {
    if (_disposed) return;
    _catalogTimer ??= Timer(_catalogCoalesce, _reloadCatalogChanged);
  }

  void _reloadCatalogChanged() {
    _catalogTimer = null;
    if (_disposed) return;
    if (saving) {
      _catalogReloadPending = true;
      return;
    }
    unawaited(reloadWithCapabilities());
  }

  /// Rebinds the catalog-change streams without reloading: the answers
  /// already on screen stay, only future hints come from the new
  /// streams. A null stream simply stops that hint source.
  void rebindStreams({Stream<StreamEvent>? events, Stream<void>? reconnected}) {
    if (_disposed) return;
    unawaited(_eventsSub?.cancel());
    unawaited(_reconnectedSub?.cancel());
    _eventsSub = events?.listen(_onEvent, onError: (_) {});
    _reconnectedSub = reconnected?.listen(
      (_) => _scheduleCatalogReload(),
      onError: (_) {},
    );
  }

  /// Reloads this page and the shared capabilities from ONE pair of
  /// model/info + model/options requests: both readers await the same
  /// futures instead of each asking the gateway again.
  Future<void> reloadWithCapabilities() async {
    // A reload asked for mid-save must not vanish: queue it as the
    // pending catalog reload the save drains on completion, exactly
    // like a catalog hint that lands while saving. No fetch now.
    if (saving && !_disposed) {
      _catalogReloadPending = true;
      return;
    }
    if (_msBool(
      () => rust_ms.msLoadBlocked(saving: saving, disposed: _disposed),
    )) {
      return;
    }
    final info = _client.getModelInfo();
    final options = _client.getModelOptions();
    await Future.wait([
      NgModelCapabilities.of(_client).invalidate(info: info, options: options),
      load(info: info, options: options),
    ]);
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _catalogTimer?.cancel();
    _catalogReloadPending = false;
    _eventsSub?.cancel();
    _reconnectedSub?.cancel();
    super.dispose();
  }

  /// Reads everything again. Does nothing while a change is being saved, so
  /// a reload can never overtake a read-back.
  Future<void> load({
    Future<Map<String, dynamic>>? info,
    Future<Map<String, dynamic>>? options,
  }) async {
    if (_msBool(
      () => rust_ms.msLoadBlocked(saving: saving, disposed: _disposed),
    )) {
      return;
    }
    // This reload satisfies any coalesced catalog hint still waiting;
    // a blocked load above must not cancel it (it never reloaded).
    _catalogTimer?.cancel();
    _catalogTimer = null;
    _catalogReloadPending = false;
    // Edits to the fallback list that are not saved yet survive a refresh.
    final keepDraft = fallbackDirty;
    final generation = ++_generation;
    mainLoading = catalogLoading = auxLoading = fallbackLoading = true;
    mainFailed = catalogFailed = auxFailed = fallbackFailed = false;
    _notify();
    await Future.wait([
      _loadMain(generation, info: info),
      _loadCatalog(generation, options: options),
      _loadAux(generation),
      _loadFallback(generation, keepDraft),
    ]);
  }

  Future<void> _loadMain(
    int generation, {
    Future<Map<String, dynamic>>? info,
  }) async {
    try {
      final results = await Future.wait<Object?>([
        info ?? _client.getModelInfo(),
        _readRoute(),
      ]);
      if (!_alive(generation)) return;
      main = NgMainModel.fromInfo(results[0] as Map<String, dynamic>);
      _acceptRoute(results[1] as _Route?);
    } on _MsPlanError {
      if (!_disposed && generation == _generation) {
        mainLoading = false;
        _notify();
      }
      rethrow;
    } on MainModelRoutePlanError {
      if (!_disposed && generation == _generation) {
        mainLoading = false;
        _notify();
      }
      rethrow;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      mainFailed = true;
    }
    mainLoading = false;
    _notify();
  }

  Future<void> _loadCatalog(
    int generation, {
    Future<Map<String, dynamic>>? options,
  }) async {
    try {
      final data = await (options ?? _client.getModelOptions());
      if (!_alive(generation)) return;
      catalog = NgModelCatalog.fromOptions(data);
    } on _MsPlanError {
      if (!_disposed && generation == _generation) {
        catalogLoading = false;
        _notify();
      }
      rethrow;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      catalog = null;
      catalogFailed = true;
    }
    catalogLoading = false;
    _notify();
  }

  Future<void> _loadAux(int generation) async {
    try {
      final data = await _client.getAuxiliaryModels();
      if (!_alive(generation)) return;
      auxTasks = NgAuxTask.parseAll(data);
    } on _MsPlanError {
      if (!_disposed && generation == _generation) {
        auxLoading = false;
        _notify();
      }
      rethrow;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      auxTasks = null;
      auxFailed = true;
    }
    auxLoading = false;
    _notify();
  }

  Future<void> _loadFallback(int generation, bool keepDraft) async {
    try {
      final config = await _client.getFallbackConfig();
      if (!_alive(generation)) return;
      fallback = config;
      if (!keepDraft) fallbackDraft = config.entries.toList();
    } on _MsPlanError {
      if (!_disposed && generation == _generation) {
        fallbackLoading = false;
        _notify();
      }
      rethrow;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      // A list that cannot be read in full must not be left half editable.
      // Unsaved edits are kept for the next read that works; until then
      // [fallbackFailed] keeps them from being changed or saved.
      if (!keepDraft) {
        fallback = null;
        fallbackDraft = const [];
      }
      fallbackFailed = true;
    }
    fallbackLoading = false;
    _notify();
  }

  // `model/info` leaves the endpoint out, so it cannot show that there is
  // none. Only the route the gateway reports for this profile can.
  Future<_Route?> _readRoute() async {
    try {
      final route = await _client.getMainModelEndpointOwnership();
      return _Route(route.provider, route.model, route.endpointOnlyHere);
    } on MainModelRoutePlanError {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  void _acceptRoute(_Route? route) {
    _routeVerified = _msBool(
      () => rust_ms.msRouteVerified(
        routePresent: route != null,
        providerEqual: route != null && route.provider == main?.provider,
        modelEqual: route != null && route.model == main?.model,
      ),
    );
    _endpointOnlyHere = route?.endpointOnlyHere ?? false;
  }

  /// Makes [model] the profile's default. Pass [confirmed] only after the
  /// user has agreed to the warning from [NgModelNeedsConfirmation].
  Future<NgModelSave> setMain(
    String provider,
    String model, {
    bool confirmed = false,
  }) async {
    if (!_msBool(
      () => rust_ms.msSetMainAllowed(
        canChange: canChangeMain,
        canAssign: catalog?.canAssign(provider, model) ?? false,
      ),
    )) {
      return const NgModelSaveFailed();
    }
    return _save((generation) async {
      final result = await _client.assignMainModel(
        provider,
        model,
        confirmExpensive: confirmed,
      );
      if (!_alive(generation)) return const NgModelSaveFailed();
      final refused = _refusal(result, confirmed);
      if (refused != null) return refused;
      final readback = await Future.wait<Object?>([
        _client.getModelInfo(),
        _readRoute(),
      ]);
      if (!_alive(generation)) return const NgModelSaveFailed();
      final info = NgMainModel.fromInfo(readback[0] as Map<String, dynamic>);
      // Whatever came back is what the gateway holds now, so the page shows
      // it even when it is not the model that was asked for.
      main = info;
      _acceptRoute(readback[1] as _Route?);
      final matches = _msBool(
        () => rust_ms.msReadbackMatch(
          providerEqual: info.provider == provider,
          modelEqual: info.model == model,
        ),
      );
      if (!matches) {
        return const NgModelSaveFailed();
      }
      // A route that cannot be confirmed after the write, or an address the
      // gateway left behind from the old model, is not a clean save.
      return _msBool(
            () => rust_ms.msMainSaveClean(
              matches: matches,
              endpointOnlyHere: endpointOnlyHere,
            ),
          )
          ? const NgModelSaved()
          : const NgModelSaveFailed();
    });
  }

  /// Sets a helper task's model. `auto` with an empty model returns it to
  /// the default model.
  Future<NgModelSave> setAux(
    String task,
    String provider,
    String model, {
    bool confirmed = false,
  }) => _writeAux(task, provider, model, confirmed: confirmed);

  /// Sets a helper task's thinking level and leaves its model as it is. Null
  /// goes back to the level the default model uses.
  Future<NgModelSave> setAuxEffort(
    String task,
    String? effort, {
    bool confirmed = false,
  }) {
    final row = _auxTask(task);
    if (!_msBool(
      () => rust_ms.msEffortWriteAllowed(
        rowPresent: row != null,
        effortSupported: row?.effortSupported ?? false,
      ),
    )) {
      return Future.value(const NgModelSaveFailed());
    }
    return _writeAux(
      task,
      row!.provider,
      row.model,
      confirmed: confirmed,
      setEffort: true,
      effort: effort,
    );
  }

  NgAuxTask? _auxTask(String task) {
    for (final row in auxTasks ?? const <NgAuxTask>[]) {
      if (row.task == task) return row;
    }
    return null;
  }

  Future<NgModelSave> _writeAux(
    String task,
    String provider,
    String model, {
    bool confirmed = false,
    bool setEffort = false,
    String? effort,
  }) async {
    final current = _auxTask(task);
    final auto = _msBool(
      () => rust_ms.msAuxAuto(
        providerAuto: provider == 'auto',
        modelEmpty: model.isEmpty,
      ),
    );
    final unchangedRoute = _msBool(
      () => rust_ms.msAuxUnchanged(
        currentPresent: current != null,
        providerEqual: current != null && current.provider == provider,
        modelEqual: current != null && current.model == model,
      ),
    );
    if (!_msBool(
      () => rust_ms.msAuxWriteAllowed(
        canEdit: canEditAux,
        currentPresent: current != null,
        // The gateway drops a task's own endpoint when it is reassigned.
        endpoint: current?.endpoint ?? false,
        auto: auto,
        unchanged: unchangedRoute,
        canAssign: catalog?.canAssign(provider, model) ?? false,
      ),
    )) {
      return const NgModelSaveFailed();
    }
    return _save((generation) async {
      final result = await _client.assignAuxiliaryModel(
        task: task,
        provider: provider,
        model: model,
        confirmExpensive: confirmed,
        setReasoningEffort: setEffort,
        reasoningEffort: effort,
      );
      if (!_alive(generation)) return const NgModelSaveFailed();
      final refused = _refusal(result, confirmed);
      if (refused != null) return refused;
      final rows = NgAuxTask.parseAll(await _client.getAuxiliaryModels());
      if (!_alive(generation)) return const NgModelSaveFailed();
      auxTasks = rows;
      final saved = _auxTask(task);
      return _msBool(
            () => rust_ms.msAuxSaved(
              savedPresent: saved != null,
              providerEqual: saved != null && saved.provider == provider,
              modelEqual: saved != null && saved.model == model,
              setEffort: setEffort,
              effortEqual: saved != null && saved.effort == effort,
            ),
          )
          ? const NgModelSaved()
          : const NgModelSaveFailed();
    });
  }

  // HTTP 200 with ok:false is a refusal, or a request to confirm an
  // expensive model. Neither is a save.
  NgModelSave? _refusal(Map<String, dynamic> result, bool confirmed) {
    final message = result['confirm_message'];
    final code = _msCode(
      () => rust_ms.msRefusalCode(
        ok: result['ok'] == true,
        confirmed: confirmed,
        confirmRequired: result['confirm_required'] == true,
        messageNonempty: message is String && message.trim().isNotEmpty,
      ),
      2,
    );
    if (code == 0) return null;
    if (code == 1 && message is String) {
      return NgModelNeedsConfirmation(message.trim());
    }
    return const NgModelSaveFailed();
  }

  /// Adds a fallback to the end of the draft. Nothing is sent until
  /// [saveFallbacks].
  bool addFallback(String provider, String model) {
    if (!_msBool(
      () => rust_ms.msAddFallbackAllowed(
        canEdit: canEditFallbacks,
        canAssign: catalog?.canAssign(provider, model) ?? false,
        duplicate: fallbackDraft.any(
          (e) => e.provider == provider && e.model == model,
        ),
      ),
    )) {
      return false;
    }
    fallbackDraft = [
      ...fallbackDraft,
      FallbackEntry({'provider': provider, 'model': model}),
    ];
    _notify();
    return true;
  }

  /// Gives the fallback at [index] another model. Nothing is sent until
  /// [saveFallbacks]. A row that carries routing details is left alone: its
  /// address and key belong to the model it has.
  bool replaceFallback(int index, String provider, String model) {
    final inRange = _msBool(
      () => rust_ms.msIndexInRange(index: index, length: fallbackDraft.length),
    );
    var duplicateOther = false;
    for (var i = 0; i < fallbackDraft.length; i++) {
      final other = fallbackDraft[i];
      if (i != index && other.provider == provider && other.model == model) {
        duplicateOther = true;
      }
    }
    final current = inRange ? fallbackDraft[index] : null;
    if (!_msBool(
      () => rust_ms.msReplaceFallbackAllowed(
        canEdit: canEditFallbacks,
        inRange: inRange,
        locked: current != null && fallbackLocked(current),
        canAssign: catalog?.canAssign(provider, model) ?? false,
        duplicateOther: duplicateOther,
        same:
            current != null &&
            current.provider == provider &&
            current.model == model,
      ),
    )) {
      return false;
    }
    fallbackDraft = [...fallbackDraft]
      ..[index] = FallbackEntry({'provider': provider, 'model': model});
    _notify();
    return true;
  }

  void removeFallback(int index) {
    if (!canEditFallbacks ||
        !_msBool(
          () => rust_ms.msIndexInRange(
            index: index,
            length: fallbackDraft.length,
          ),
        )) {
      return;
    }
    fallbackDraft = [...fallbackDraft]..removeAt(index);
    _notify();
  }

  void moveFallback(int index, int by) {
    final to = index + by;
    if (!_msBool(
      () => rust_ms.msMoveFallbackAllowed(
        canEdit: canEditFallbacks,
        index: index,
        by: by,
        length: fallbackDraft.length,
      ),
    )) {
      return;
    }
    final rows = [...fallbackDraft];
    rows.insert(to, rows.removeAt(index));
    fallbackDraft = rows;
    _notify();
  }

  void revertFallbacks() {
    if (!canEditFallbacks) return;
    fallbackDraft = fallback!.entries.toList();
    _notify();
  }

  /// Replaces the saved fallback list with the draft, in order. The draft is
  /// kept when the save cannot be confirmed.
  Future<NgModelSave> saveFallbacks() async {
    if (!_msBool(
      () => rust_ms.msSaveFallbacksAllowed(
        canEdit: canEditFallbacks,
        anyIncomplete: fallbackDraft.any((e) => !e.complete),
      ),
    )) {
      return const NgModelSaveFailed();
    }
    final before = fallback!;
    final expected = List<FallbackEntry>.of(fallbackDraft);
    return _save((generation) async {
      if (!await _client.setFallbackProviders(expected)) {
        return const NgModelSaveFailed();
      }
      if (!_alive(generation)) return const NgModelSaveFailed();
      final actual = await _client.getFallbackConfig();
      if (!_alive(generation)) return const NgModelSaveFailed();
      if (!actual.confirms(expected, before)) return const NgModelSaveFailed();
      fallback = actual;
      fallbackDraft = actual.entries.toList();
      return const NgModelSaved();
    });
  }

  void _drainCatalogPending(int generation) {
    if (_catalogReloadPending && !_disposed && generation == _generation) {
      _catalogReloadPending = false;
      _reloadCatalogChanged();
    }
  }

  Future<NgModelSave> _save(
    Future<NgModelSave> Function(int generation) run,
  ) async {
    final generation = _generation;
    saving = true;
    _notify();
    NgModelSave result;
    try {
      result = await run(generation);
    } on _MsPlanError {
      // Plain fence: clear the busy flag before failing loud.
      if (!_disposed && generation == _generation) {
        saving = false;
        _notify();
        _drainCatalogPending(generation);
      }
      rethrow;
    } on MainModelRoutePlanError {
      if (!_disposed && generation == _generation) {
        saving = false;
        _notify();
        _drainCatalogPending(generation);
      }
      rethrow;
    } catch (_) {
      result = const NgModelSaveFailed();
    }
    if (!_disposed && generation == _generation) {
      saving = false;
      _notify();
    }
    _drainCatalogPending(generation);
    return result;
  }
}

class _Route {
  const _Route(this.provider, this.model, this.endpointOnlyHere);
  final String provider;
  final String model;
  final bool endpointOnlyHere;
}

bool _sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _sameJson(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
