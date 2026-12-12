import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../utils/rust_fallback_counter.dart';
import '../services/connection_manager.dart';
import '../services/model_admin.dart';
import '../services/remote_model_admin.dart';
import '../../src/rust/api/model_admin.dart' as rust_ma;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustMaInitStarted = false;

/// Model admin decisions live in Rust (`rust/src/api/model_admin.rs`);
/// any native failure falls back to the Dart original. The fallback is
/// lazy so it never runs when Rust answers, and it is the original
/// expression, never this wrapper.
bool _maBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustFallbackCounter.record(
      RustFallbackModule.modelAdmin,
      RustFallbackReason.boolThrow,
    );
    _noteRustMaFailure();
    return fallback();
  }
}

int _maCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustFallbackCounter.record(
      RustFallbackModule.modelAdmin,
      RustFallbackReason.codeThrow,
    );
    _noteRustMaFailure();
    return fallback();
  }
}

void _noteRustMaFailure() {
  if (!_rustMaInitStarted) {
    _rustMaInitStarted = true;
    RustLib.init().catchError((_) {
      RustFallbackCounter.record(
        RustFallbackModule.modelAdmin,
        RustFallbackReason.initFailed,
      );
    });
  }
}

bool _ma2NativeFailed = false;
void _ma2NoteFailure(Object error) {
  if (_ma2NativeFailed) return;
  _ma2NativeFailed = true;
  if (!error.toString().contains('not been initialized')) return;
  RustLib.init()
      .then((_) {
        _ma2NativeFailed = false;
        RustFallbackCounter.record(
          RustFallbackModule.modelAdmin,
          RustFallbackReason.latchOff,
        );
      })
      .catchError((Object e) {
        if (e.toString().contains('twice')) {
          _ma2NativeFailed = false;
          RustFallbackCounter.record(
            RustFallbackModule.modelAdmin,
            RustFallbackReason.latchOff,
          );
        } else {
          RustFallbackCounter.record(
            RustFallbackModule.modelAdmin,
            RustFallbackReason.initFailed,
          );
        }
      });
}

/// Rust plan code validated to 0..max before any side effect; decline (-1),
/// out-of-range, or a native failure latches native off and runs the
/// verbatim Dart fallback lazily (never this wrapper, never recursive).
int _ma2Plan(Object Function() call, int Function() fallback, int max) {
  if (_ma2NativeFailed) {
    RustFallbackCounter.record(
      RustFallbackModule.modelAdmin,
      RustFallbackReason.latchOn,
    );
    return fallback();
  }
  try {
    final v = call();
    final code = v is int ? v : (v as dynamic).toInt() as int;
    if (code < 0 || code > max) {
      if (code == -1) {
        RustFallbackCounter.record(
          RustFallbackModule.modelAdmin,
          RustFallbackReason.declineNeg,
        );
      } else {
        RustFallbackCounter.record(
          RustFallbackModule.modelAdmin,
          RustFallbackReason.outOfRange,
        );
      }
      _ma2NativeFailed = true;
      return fallback();
    }
    return code;
  } catch (e) {
    RustFallbackCounter.record(
      RustFallbackModule.modelAdmin,
      RustFallbackReason.nativeThrow,
    );
    _ma2NoteFailure(e);
    return fallback();
  }
}

enum ModelAdminSection {
  keys,
  endpoints,
  accounts,
  presets,
  delegation,
  mixture,
  billing,
}

class PreferencesModelPresetStore implements ModelPresetStore {
  PreferencesModelPresetStore(this.prefs);
  final SharedPreferences prefs;
  static const storageKey = 'hermes.model-presets';

  Map<String, dynamic> _all() {
    final raw = prefs.getString(storageKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      final plan = _ma2Plan(
        () => rust_ma.ma2PresetStoreReadPlan(
          stage: 0,
          presentA: true,
          presentB: decoded is Map,
        ),
        () => decoded is Map ? 1 : 0,
        1,
      );
      if (plan & 1 != 0 && decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {
      return {};
    }
    return {};
  }

  @override
  ModelPreset? read(String provider, String model) {
    final row = _all()[MemoryModelPresetStore.keyFor(provider, model)];
    final effort = row is Map ? row['effort']?.toString() : null;
    final mask = _maCode(
      () => rust_ma.maPresetRowMask(
        rowIsMap: row is Map,
        effortValid: reasoningEffortLevels.contains(effort),
        fastIsBool: row is Map && row['fast'] is bool,
      ),
      () => row is! Map
          ? -1
          : (reasoningEffortLevels.contains(effort) ? 1 : 0) +
                (row['fast'] is bool ? 2 : 0),
    );
    final readPlan = _ma2Plan(
      () => rust_ma.ma2PresetStoreReadPlan(
        stage: 1,
        presentA: true,
        presentB: row is Map,
      ),
      () => row is Map ? 1 : 0,
      1,
    );
    if (readPlan & 1 == 0 || mask < 0 || row is! Map) return null;
    return ModelPreset(
      effort: mask & 1 != 0 ? effort : null,
      fast: mask & 2 != 0 ? row['fast'] as bool : null,
    );
  }

  @override
  Future<void> save(String provider, String model, ModelPreset preset) async {
    final memory = MemoryModelPresetStore()
      ..values.addAll({
        for (final entry in _all().entries)
          if (_ma2Plan(
                    () => rust_ma.ma2PresetStoreSavePlan(
                      stage: 0,
                      entryIsMap: entry.value is Map,
                    ),
                    () => entry.value is Map ? 1 : 0,
                    2,
                  ) &
                  1 !=
              0)
            entry.key: ModelPreset(
              effort: reasoningEffortLevels.contains(entry.value['effort'])
                  ? entry.value['effort'] as String
                  : null,
              fast: entry.value['fast'] is bool
                  ? entry.value['fast'] as bool
                  : null,
            ),
      });
    await memory.save(provider, model, preset);
    final stored =
        memory.values[MemoryModelPresetStore.keyFor(provider, model)];
    final next = _all();
    final includeMask = _maCode(
      () => rust_ma.maPresetIncludeMask(
        effortPresent: stored?.effort != null,
        fastPresent: stored?.fast != null,
      ),
      () => (stored?.effort != null ? 1 : 0) + (stored?.fast != null ? 2 : 0),
    );
    next[MemoryModelPresetStore.keyFor(provider, model)] = {
      if (includeMask & 1 != 0 && stored?.effort != null)
        'effort': stored!.effort,
      if (includeMask & 2 != 0 && stored?.fast != null) 'fast': stored!.fast,
    };
    final persistPlan = _ma2Plan(
      () => rust_ma.ma2PresetStoreSavePlan(stage: 1, entryIsMap: false),
      () => 2,
      2,
    );
    if (persistPlan & 2 != 0) {
      await prefs.setString(storageKey, jsonEncode(next));
    }
  }
}

class _SlotFields {
  _SlotFields({String provider = '', String model = ''})
    : provider = TextEditingController(text: provider),
      model = TextEditingController(text: model);
  final TextEditingController provider;
  final TextEditingController model;
  void dispose() {
    provider.dispose();
    model.dispose();
  }

  Map<String, dynamic> toSlot({Map<String, dynamic>? base}) => {
    ...?base,
    'provider': provider.text.trim(),
    'model': model.text.trim(),
    'enabled':
        _maBool(
          () => rust_ma.maSlotEnabledDefault(
            basePresent: base != null,
            enabledPresent: base?['enabled'] != null,
          ),
          () => base == null || base['enabled'] == null,
        )
        ? true
        : base!['enabled'],
  };
}

/// Provider keys, named endpoints, delegation, mixtures and consented billing.
class ModelAdminScreen extends StatefulWidget {
  final SavedConnection connection;
  final DashboardClient? dashboard;
  final Future<Map<String, dynamic>> Function(
    String method,
    Map<String, dynamic> params,
  )?
  rpc;
  final ModelPresetStore? presets;
  final ModelAdminSection initialSection;

  const ModelAdminScreen({
    required this.connection,
    this.dashboard,
    this.rpc,
    this.presets,
    this.initialSection = ModelAdminSection.keys,
    super.key,
  });

  @override
  State<ModelAdminScreen> createState() => _ModelAdminScreenState();
}

class _ModelAdminScreenState extends State<ModelAdminScreen> {
  Map<String, String> get _modeLabels => {
    '': context.sharedL10n.rel_admin_auto,
    'chat_completions': context.sharedL10n.rel_admin_chat_completions,
    'codex_responses': context.sharedL10n.rel_admin_codex_responses,
    'anthropic_messages': context.sharedL10n.rel_admin_anthropic_messages,
  };

  late final DashboardClient _client =
      widget.dashboard ?? DashboardClient.fromConnection(widget.connection);
  late final RemoteModelAdmin _admin = RemoteModelAdmin(
    _client,
    rpc: widget.rpc,
  );
  late ModelPresetStore _presets = widget.presets ?? MemoryModelPresetStore();
  late ModelAdminSection _section = widget.initialSection;
  final _keyValue = TextEditingController();
  final _endpointName = TextEditingController();
  final _endpointUrl = TextEditingController();
  final _endpointModel = TextEditingController();
  final _endpointKey = TextEditingController();
  final _iterations = TextEditingController();
  final _children = TextEditingController();
  final _timeout = TextEditingController();
  final _routeName = TextEditingController();
  final _routeProvider = TextEditingController();
  final _routeModel = TextEditingController();
  final _presetProvider = TextEditingController();
  final _presetModel = TextEditingController();
  final _sessionId = TextEditingController();
  final _aggregator = _SlotFields();
  bool _busy = false;
  String? _error;
  String? _notice;
  List<ProviderKeyGroup> _keys = const [];
  String? _selectedKey;
  List<NamedEndpoint> _endpoints = const [];
  String _endpointId = '';
  String _apiMode = '';
  String? _testResult;
  List<ProviderAccountRow> _accounts = const [];
  String? _blocked;
  List<Map<String, dynamic>> _backends = const [];
  String? _backend;
  List<Map<String, dynamic>> _routes = const [];
  String? _defaultRoute;
  List<String> _hostProfiles = const [];
  List<Map<String, dynamic>> _profileRoutes = const [];
  String? _defaultProfile;
  String? _limitEffort;
  String _routeEffort = '';
  Map<String, dynamic>? _mixture;
  bool _mixtureEnabled = false;
  String _policy = 'loud';
  List<_SlotFields> _references = [];
  String _presetEffort = 'medium';
  bool _presetFast = false;
  String? _clamp;
  Map<String, dynamic>? _billing;
  Map<String, dynamic>? _subscription;
  String? _amount;
  String? _previewEffect;
  String? _previewTier;
  String? _previewName;
  String? _previewPrice;
  String? _previewWhen;
  String? _chargeKey;
  String? _chargeAmount;
  bool _chargeUnknown = false;

  @override
  void initState() {
    super.initState();
    final initPlan = _ma2Plan(
      () => rust_ma.ma2InitPlan(
        stage: 0,
        presetsPresent: widget.presets != null,
        mounted: mounted,
      ),
      () => (widget.presets == null ? 1 : 0) | 2,
      3,
    );
    if (initPlan & 1 != 0) {
      SharedPreferences.getInstance().then((prefs) {
        final plan = _ma2Plan(
          () => rust_ma.ma2InitPlan(
            stage: 1,
            presetsPresent: widget.presets != null,
            mounted: mounted,
          ),
          () => mounted && widget.presets == null ? 1 : 0,
          3,
        );
        if (plan & 1 == 0) return;
        setState(() => _presets = PreferencesModelPresetStore(prefs));
      }, onError: (_) {});
    }
    if (initPlan & 2 != 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final plan = _ma2Plan(
          () => rust_ma.ma2InitPlan(
            stage: 2,
            presetsPresent: widget.presets != null,
            mounted: mounted,
          ),
          () => mounted ? 2 : 0,
          3,
        );
        if (plan & 2 != 0) _load();
      });
    }
  }

  @override
  void dispose() {
    final plan = _ma2Plan(
      () => rust_ma.ma2DisposePlan(
        dashboardPresent: widget.dashboard != null,
        referenceCount: _references.length,
      ),
      () => (widget.dashboard == null ? 1 : 0) | 2 | 4 | 8 | 16,
      31,
    );
    if (plan & 1 != 0) _client.close();
    if (plan & 2 != 0) {
      for (final controller in [
        _keyValue,
        _endpointName,
        _endpointUrl,
        _endpointModel,
        _endpointKey,
        _iterations,
        _children,
        _timeout,
        _routeName,
        _routeProvider,
        _routeModel,
        _presetProvider,
        _presetModel,
        _sessionId,
      ]) {
        controller.dispose();
      }
    }
    if (plan & 4 != 0) _aggregator.dispose();
    if (plan & 8 != 0) {
      for (final row in _references) {
        row.dispose();
      }
    }
    if (plan & 16 != 0) super.dispose();
  }

  Future<void> _load() async {
    await _run(() async {
      switch (_section) {
        case ModelAdminSection.keys:
          final keys = await _admin.keys();
          final plan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 0,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => mounted ? 1 : 0,
            7,
          );
          if (plan & 1 == 0) return;
          setState(() {
            _keys = keys;
            _selectedKey =
                _maCode(
                      () => rust_ma.maKeepOrFirstCode(
                        currentInList: keys.any(
                          (key) => key.envKey == _selectedKey,
                        ),
                        listEmpty: keys.isEmpty,
                      ),
                      () => keys.any((key) => key.envKey == _selectedKey)
                          ? 0
                          : (keys.isEmpty ? 2 : 1),
                    ) ==
                    0
                ? _selectedKey
                : keys.firstOrNull?.envKey;
          });
        case ModelAdminSection.endpoints:
          final endpoints = await _admin.endpoints();
          final plan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 1,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => mounted ? 1 : 0,
            7,
          );
          if (plan & 1 == 0) return;
          setState(() => _endpoints = endpoints);
        case ModelAdminSection.accounts:
          final accounts = await _admin.accounts();
          final plan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 2,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => mounted ? 1 : 0,
            7,
          );
          if (plan & 1 == 0) return;
          setState(() => _accounts = accounts);
        case ModelAdminSection.presets:
          final plan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 3,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => 4,
            7,
          );
          if (plan & 4 != 0) break;
        case ModelAdminSection.delegation:
          final routing = await _admin.delegation();
          final limits = await _admin.limits();
          final plan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 4,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => mounted ? 1 : 0,
            7,
          );
          if (plan & 1 == 0) return;
          _applyRouting(routing, limits);
        case ModelAdminSection.mixture:
          final mixture = await _admin.mixture();
          final plan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 5,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => mounted ? 1 : 0,
            7,
          );
          if (plan & 1 == 0) return;
          _applyMixture(mixture);
        case ModelAdminSection.billing:
          final entryPlan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 6,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => widget.rpc == null ? 2 : (mounted ? 1 : 0),
            7,
          );
          if (entryPlan & 2 != 0) {
            throw const ModelAdminException(
              ModelAdminFailure.connectBeforeBilling,
            );
          }
          final state = await _admin.billingState();
          final subscription = await _admin.subscriptionState();
          final plan = _ma2Plan(
            () => rust_ma.ma2LoadSectionPlan(
              section: 6,
              mounted: mounted,
              rpcPresent: widget.rpc != null,
            ),
            () => mounted ? 1 : 0,
            7,
          );
          if (plan & 1 == 0) return;
          setState(() {
            _billing = state;
            _subscription = subscription;
            _previewEffect = null;
            _previewTier = null;
            _previewName = null;
            _previewPrice = null;
            _previewWhen = null;
            final presets = _amounts(state);
            _amount =
                _maCode(
                      () => rust_ma.maKeepOrFirstCode(
                        currentInList: presets.contains(_amount),
                        listEmpty: presets.isEmpty,
                      ),
                      () => presets.contains(_amount)
                          ? 0
                          : (presets.isEmpty ? 2 : 1),
                    ) ==
                    0
                ? _amount
                : presets.firstOrNull;
          });
      }
    });
  }

  void _applyRouting(Map<String, dynamic> routing, DelegationLimits limits) {
    final backends = [
      for (final row
          in routing['backends'] is List
              ? routing['backends'] as List
              : const [])
        if (row is Map) Map<String, dynamic>.from(row),
    ];
    final modelMap = routing['model_map'] is Map
        ? Map<String, dynamic>.from(routing['model_map'] as Map)
        : const <String, dynamic>{};
    final routes = [
      for (final row
          in modelMap['options'] is List
              ? modelMap['options'] as List
              : const [])
        if (row is Map) Map<String, dynamic>.from(row),
    ];
    final profileRoutes = routing['profile_routes'] is Map
        ? Map<String, dynamic>.from(routing['profile_routes'] as Map)
        : const <String, dynamic>{};
    final selectedProfiles = [
      for (final row
          in profileRoutes['profiles'] is List
              ? profileRoutes['profiles'] as List
              : const [])
        if (row is Map) Map<String, dynamic>.from(row),
    ];
    setState(() {
      _backends = backends;
      _blocked = routing['blocked_reason']?.toString();
      _backend = routing['configured']?.toString();
      _routes = routes;
      _defaultRoute = modelMap['default']?.toString();
      _hostProfiles = [
        for (final name
            in routing['profiles'] is List
                ? routing['profiles'] as List
                : const [])
          if (name is String) name,
      ];
      _profileRoutes = selectedProfiles;
      _defaultProfile = profileRoutes['default']?.toString();
      _iterations.text = limits.maxIterations?.toString() ?? '';
      _children.text = limits.maxConcurrentChildren?.toString() ?? '';
      _timeout.text = limits.childTimeoutSeconds?.toString() ?? '';
      _limitEffort = limits.reasoningEffort;
    });
  }

  void _applyMixture(Map<String, dynamic> mixture) {
    final presets = mixture['presets'];
    final active = mixture['active_preset']?.toString();
    final preset =
        _maCode(
                  () => rust_ma.maMixtureSourceCode(
                    presetsIsMap: presets is Map,
                    activePresent: active != null,
                    presetIsMap:
                        presets is Map &&
                        active != null &&
                        presets[active] is Map,
                  ),
                  () =>
                      presets is Map && active != null && presets[active] is Map
                      ? 1
                      : 0,
                ) ==
                1 &&
            presets is Map &&
            active != null
        ? Map<String, dynamic>.from(presets[active] as Map)
        : mixture;
    final applyPlan = _ma2Plan(
      () => rust_ma.ma2MixtureApplyPlan(
        aggregatorIsMap: preset['aggregator'] is Map,
        referencesIsList: preset['reference_models'] is List,
        oldReferenceCount: _references.length,
      ),
      () =>
          (_references.isNotEmpty ? 1 : 0) |
          2 |
          (preset['aggregator'] is Map ? 4 : 0) |
          (preset['reference_models'] is List ? 8 : 0),
      15,
    );
    final aggregator = applyPlan & 4 != 0 && preset['aggregator'] is Map
        ? Map<String, dynamic>.from(preset['aggregator'] as Map)
        : const <String, dynamic>{};
    if (applyPlan & 1 != 0) {
      for (final row in _references) {
        row.dispose();
      }
    }
    if (applyPlan & 2 == 0) return;
    setState(() {
      _mixture = mixture;
      final applyMask = _maCode(
        () => rust_ma.maMixtureApplyMask(
          enabledIsTrue: preset['enabled'] == true,
          policyIsSilent: preset['degraded_reference_policy'] == 'silent',
        ),
        () =>
            (preset['enabled'] == true ? 1 : 0) +
            (preset['degraded_reference_policy'] == 'silent' ? 2 : 0),
      );
      _mixtureEnabled = applyMask & 1 != 0;
      _policy = applyMask & 2 != 0 ? 'silent' : 'loud';
      _aggregator.provider.text = aggregator['provider']?.toString() ?? '';
      _aggregator.model.text = aggregator['model']?.toString() ?? '';
      _references = [
        for (final row
            in applyPlan & 8 != 0 && preset['reference_models'] is List
                ? preset['reference_models'] as List
                : const [])
          if (row is Map)
            _SlotFields(
              provider: row['provider']?.toString() ?? '',
              model: row['model']?.toString() ?? '',
            ),
      ];
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    final l = context.sharedL10n;
    final entryPlan = _ma2Plan(
      () => rust_ma.ma2RunPlan(stage: 0, busy: _busy, mounted: mounted),
      () => _busy ? 0 : 1,
      15,
    );
    if (entryPlan & 1 == 0) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
    } on ModelAdminException catch (error) {
      final plan = _ma2Plan(
        () => rust_ma.ma2RunPlan(stage: 1, busy: _busy, mounted: mounted),
        () => mounted ? 2 : 0,
        15,
      );
      if (plan & 2 != 0) setState(() => _error = error.localized(l));
    } catch (_) {
      final plan = _ma2Plan(
        () => rust_ma.ma2RunPlan(stage: 2, busy: _busy, mounted: mounted),
        () => mounted ? 4 : 0,
        15,
      );
      if (plan & 4 != 0) {
        setState(() => _error = l.rel_admin_could_not_complete_that_request);
      }
    } finally {
      final plan = _ma2Plan(
        () => rust_ma.ma2RunPlan(stage: 3, busy: _busy, mounted: mounted),
        () => mounted ? 8 : 0,
        15,
      );
      if (plan & 8 != 0) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final l = context.sharedL10n;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        key: const Key('admin-confirm'),
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l.rel_admin_cancel),
          ),
          FilledButton(
            key: const Key('admin-confirm-yes'),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l.rel_admin_confirm),
          ),
        ],
      ),
    );
    return _maBool(
      () => rust_ma.maConfirmResult(
        agreedIsTrue: agreed == true,
        mounted: mounted,
      ),
      () => agreed == true && mounted,
    );
  }

  EndpointDraft _draft({bool makeDefault = false}) => EndpointDraft(
    id: _endpointId.isEmpty ? null : _endpointId,
    name: _endpointName.text,
    baseUrl: _endpointUrl.text,
    model: _endpointModel.text,
    apiMode: _apiMode,
    apiKey: _endpointKey.text,
    makeDefault: makeDefault,
  );

  List<String> _amounts(Map<String, dynamic>? state) => [
    for (final amount
        in state?['charge_presets'] is List
            ? state!['charge_presets'] as List
            : const [])
      if (_maBool(
            () => rust_ma.maAmountItemKept(
              isString: amount is String,
              nonEmpty: amount is String && amount.isNotEmpty,
            ),
            () => amount is String && amount.isNotEmpty,
          ) &&
          amount is String)
        amount,
  ];

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.rel_admin_providers_and_billing),
        actions: [
          IconButton(
            tooltip: l.rel_admin_refresh,
            onPressed:
                _ma2Plan(
                          () => rust_ma.ma2SectionSwitchPlan(
                            busy: _busy,
                            sectionPresent: true,
                          ),
                          () => _busy ? 0 : 3,
                          3,
                        ) &
                        1 ==
                    0
                ? null
                : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DropdownButton<ModelAdminSection>(
            key: const Key('model-admin-section'),
            isExpanded: true,
            value: _section,
            items: [
              DropdownMenuItem(
                value: ModelAdminSection.keys,
                child: Text(l.rel_admin_api_keys),
              ),
              DropdownMenuItem(
                value: ModelAdminSection.endpoints,
                child: Text(l.rel_admin_custom_endpoints),
              ),
              DropdownMenuItem(
                value: ModelAdminSection.accounts,
                child: Text(l.rel_admin_provider_accounts),
              ),
              DropdownMenuItem(
                value: ModelAdminSection.presets,
                child: Text(l.rel_admin_effort_and_speed_presets),
              ),
              DropdownMenuItem(
                value: ModelAdminSection.delegation,
                child: Text(l.rel_admin_delegation),
              ),
              DropdownMenuItem(
                value: ModelAdminSection.mixture,
                child: Text(l.rel_admin_mixture_of_agents),
              ),
              DropdownMenuItem(
                value: ModelAdminSection.billing,
                child: Text(l.rel_admin_credits_and_plans),
              ),
            ],
            onChanged:
                _ma2Plan(
                          () => rust_ma.ma2SectionSwitchPlan(
                            busy: _busy,
                            sectionPresent: true,
                          ),
                          () => _busy ? 0 : 3,
                          3,
                        ) &
                        1 ==
                    0
                ? null
                : (section) {
                    final plan = _ma2Plan(
                      () => rust_ma.ma2SectionSwitchPlan(
                        busy: _busy,
                        sectionPresent: section != null,
                      ),
                      () => _busy ? 0 : (section != null ? 3 : 1),
                      3,
                    );
                    if (plan & 2 == 0 || section == null) return;
                    setState(() => _section = section);
                    _load();
                  },
          ),
          if (_error != null) Text(_error!, key: const Key('admin-error')),
          if (_notice != null) Text(_notice!, key: const Key('admin-notice')),
          const SizedBox(height: 12),
          ...switch (_section) {
            ModelAdminSection.keys => _keySection(),
            ModelAdminSection.endpoints => _endpointSection(),
            ModelAdminSection.accounts => _accountSection(),
            ModelAdminSection.presets => _presetSection(),
            ModelAdminSection.delegation => _delegationSection(),
            ModelAdminSection.mixture => _mixtureSection(),
            ModelAdminSection.billing => _billingSection(),
          },
        ],
      ),
    );
  }

  List<Widget> _keySection() {
    final l = context.sharedL10n;
    return [
      if (_keys.isEmpty)
        Text(l.rel_admin_no_provider_keys_were_reported_for_this_profile),
      if (_keys.isNotEmpty)
        DropdownButton<String>(
          key: const Key('provider-key'),
          isExpanded: true,
          value: _selectedKey,
          items: [
            for (final key in _keys)
              DropdownMenuItem(
                value: key.envKey,
                child: Text(
                  '${key.name} · ${key.envKey} · ${key.saved ? l.rel_admin_saved : l.rel_admin_not_saved}',
                ),
              ),
          ],
          onChanged: (value) => setState(() => _selectedKey = value),
        ),
      TextField(
        key: const Key('provider-key-value'),
        controller: _keyValue,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        decoration: InputDecoration(labelText: l.rel_admin_new_key_value),
      ),
      FilledButton(
        key: const Key('provider-key-save'),
        onPressed:
            _maBool(
              () => rust_ma.maKeyDisabled(
                busy: _busy,
                selectedPresent: _selectedKey != null,
              ),
              () => _busy || _selectedKey == null,
            )
            ? null
            : () => _run(() async {
                await _admin.saveKey(_selectedKey!, _keyValue.text);
                final plan = _ma2Plan(
                  () => rust_ma.ma2KeyMutationPlan(
                    stage: 1,
                    agreed: true,
                    mounted: mounted,
                  ),
                  () => (mounted ? 2 : 0) | 4,
                  15,
                );
                _keyValue.clear();
                if (plan & 2 != 0) {
                  setState(() => _notice = l.rel_admin_provider_key_saved);
                }
                if (plan & 4 == 0) return;
                final keys = await _admin.keys();
                final applyPlan = _ma2Plan(
                  () => rust_ma.ma2KeyMutationPlan(
                    stage: 2,
                    agreed: true,
                    mounted: mounted,
                  ),
                  () => mounted ? 8 : 0,
                  15,
                );
                if (applyPlan & 8 != 0) setState(() => _keys = keys);
              }),
        child: Text(l.rel_admin_save_key),
      ),
      TextButton(
        key: const Key('provider-key-clear'),
        onPressed:
            _maBool(
              () => rust_ma.maKeyDisabled(
                busy: _busy,
                selectedPresent: _selectedKey != null,
              ),
              () => _busy || _selectedKey == null,
            )
            ? null
            : () => _run(() async {
                final key = _selectedKey!;
                final agreed = await _confirm(
                  l.rel_admin_clear_provider_key,
                  l.rel_admin_remove_key_confirm(key),
                );
                final gatePlan = _ma2Plan(
                  () => rust_ma.ma2KeyMutationPlan(
                    stage: 0,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => agreed ? 1 : 0,
                  15,
                );
                if (gatePlan & 1 == 0) return;
                await _admin.clearKey(key);
                final plan = _ma2Plan(
                  () => rust_ma.ma2KeyMutationPlan(
                    stage: 1,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => (mounted ? 2 : 0) | 4,
                  15,
                );
                if (plan & 2 != 0) {
                  setState(() => _notice = l.rel_admin_provider_key_cleared);
                }
                if (plan & 4 == 0) return;
                final keys = await _admin.keys();
                final applyPlan = _ma2Plan(
                  () => rust_ma.ma2KeyMutationPlan(
                    stage: 2,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => mounted ? 8 : 0,
                  15,
                );
                if (applyPlan & 8 != 0) setState(() => _keys = keys);
              }),
        child: Text(l.rel_admin_clear_key),
      ),
    ];
  }

  List<Widget> _endpointSection() {
    final l = context.sharedL10n;
    return [
      DropdownButton<String>(
        key: const Key('endpoint-existing'),
        isExpanded: true,
        value: _endpointId,
        items: [
          DropdownMenuItem(value: '', child: Text(l.rel_admin_new_endpoint)),
          for (final endpoint in _endpoints)
            DropdownMenuItem(
              value: endpoint.id,
              child: Text(
                endpoint.current
                    ? l.rel_admin_current_endpoint(endpoint.name)
                    : endpoint.name,
              ),
            ),
        ],
        onChanged: (value) {
          final endpoint = _endpoints
              .where((row) => row.id == value)
              .firstOrNull;
          final plan = _ma2Plan(
            () => rust_ma.ma2EndpointSelectPlan(
              endpointPresent: endpoint != null,
            ),
            () => 1 | (endpoint != null ? 2 : 0),
            3,
          );
          setState(() {
            if (plan & 1 != 0) {
              _endpointId = value ?? '';
              _testResult = null;
            }
            // Selecting '' leaves the old fields stale, exactly as HEAD.
            if (plan & 2 != 0 && endpoint != null) {
              _endpointName.text = endpoint.name;
              _endpointUrl.text = endpoint.baseUrl;
              _endpointModel.text = endpoint.model;
              _apiMode = endpoint.apiMode;
              _endpointKey.clear();
            }
          });
        },
      ),
      TextField(
        key: const Key('endpoint-name'),
        controller: _endpointName,
        decoration: InputDecoration(labelText: l.rel_admin_name),
      ),
      TextField(
        key: const Key('endpoint-url'),
        controller: _endpointUrl,
        decoration: InputDecoration(labelText: l.rel_admin_base_url),
      ),
      TextField(
        key: const Key('endpoint-model'),
        controller: _endpointModel,
        decoration: InputDecoration(labelText: l.rel_admin_model),
      ),
      DropdownButton<String>(
        key: const Key('endpoint-mode'),
        isExpanded: true,
        value: _apiMode,
        items: [
          for (final mode in customEndpointApiModes)
            DropdownMenuItem(value: mode, child: Text(_modeLabels[mode]!)),
        ],
        onChanged: (value) => setState(() => _apiMode = value ?? ''),
      ),
      TextField(
        controller: _endpointKey,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        decoration: InputDecoration(
          labelText: l.rel_admin_api_key,
          helperText:
              l.rel_admin_leave_blank_to_keep_a_key_this_endpoint_already_has,
        ),
      ),
      FilledButton(
        key: const Key('endpoint-test'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                final result = await _admin.testEndpoint(_draft());
                final plan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 0,
                    stage: 1,
                    agreed: true,
                    mounted: mounted,
                  ),
                  () => mounted ? 2 : 0,
                  127,
                );
                if (plan & 2 == 0) return;
                final testMask = _maCode(
                  () => rust_ma.maEndpointTestMask(
                    transportEmpty: result.transport.isEmpty,
                    reachable: result.reachable,
                  ),
                  () =>
                      (result.transport.isEmpty ? 1 : 0) +
                      (result.reachable ? 2 : 0),
                );
                final transport = testMask & 1 != 0
                    ? l.rel_admin_auto_lower
                    : result.transport;
                setState(() {
                  _testResult = l.rel_admin_endpoint_result(
                    testMask & 2 != 0
                        ? l.rel_admin_reachable
                        : l.rel_admin_unreachable,
                    transport,
                    result.models.length.toString(),
                    result.localizedMessage(l),
                  );
                });
              }),
        child: Text(l.rel_admin_test_endpoint),
      ),
      if (_testResult != null)
        Text(_testResult!, key: const Key('endpoint-test-result')),
      FilledButton(
        key: const Key('endpoint-save'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                await _admin.saveEndpoint(_draft());
                final plan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 1,
                    stage: 1,
                    agreed: true,
                    mounted: mounted,
                  ),
                  () => 4 | (mounted ? 8 : 0) | 16,
                  127,
                );
                if (plan & 4 != 0) _endpointKey.clear();
                if (plan & 8 != 0) {
                  setState(() => _notice = l.rel_admin_endpoint_saved);
                }
                if (plan & 16 == 0) return;
                final endpoints = await _admin.endpoints();
                final applyPlan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 1,
                    stage: 2,
                    agreed: true,
                    mounted: mounted,
                  ),
                  () => mounted ? 64 : 0,
                  127,
                );
                if (applyPlan & 64 != 0) {
                  setState(() => _endpoints = endpoints);
                }
              }),
        child: Text(l.rel_admin_save_endpoint),
      ),
      TextButton(
        key: const Key('endpoint-activate'),
        onPressed:
            _maBool(
              () => rust_ma.maEndpointDisabled(
                busy: _busy,
                idEmpty: _endpointId.isEmpty,
              ),
              () => _busy || _endpointId.isEmpty,
            )
            ? null
            : () => _run(() async {
                final agreed = await _confirm(
                  l.rel_admin_use_this_endpoint,
                  l.rel_admin_make_this_named_endpoint_the_current_model_for_this_profile,
                );
                final gatePlan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 2,
                    stage: 0,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => agreed ? 1 : 0,
                  127,
                );
                if (gatePlan & 1 == 0) return;
                await _admin.activateEndpoint(_endpointId);
                // HEAD does not refetch endpoints after activate.
                final plan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 2,
                    stage: 1,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => mounted ? 8 : 0,
                  127,
                );
                if (plan & 8 != 0) {
                  setState(() => _notice = l.rel_admin_endpoint_is_now_current);
                }
              }),
        child: Text(l.rel_admin_use_endpoint),
      ),
      TextButton(
        key: const Key('endpoint-delete'),
        onPressed:
            _maBool(
              () => rust_ma.maEndpointDisabled(
                busy: _busy,
                idEmpty: _endpointId.isEmpty,
              ),
              () => _busy || _endpointId.isEmpty,
            )
            ? null
            : () => _run(() async {
                final agreed = await _confirm(
                  l.rel_admin_delete_endpoint,
                  l.rel_admin_delete_this_named_endpoint_from_the_profile,
                );
                final gatePlan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 3,
                    stage: 0,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => agreed ? 1 : 0,
                  127,
                );
                if (gatePlan & 1 == 0) return;
                await _admin.deleteEndpoint(_endpointId);
                final plan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 3,
                    stage: 1,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => (mounted ? 32 : 0) | 16,
                  127,
                );
                if (plan & 32 != 0) {
                  setState(() {
                    _endpointId = '';
                    _notice = l.rel_admin_endpoint_deleted;
                  });
                }
                if (plan & 16 == 0) return;
                final endpoints = await _admin.endpoints();
                final applyPlan = _ma2Plan(
                  () => rust_ma.ma2EndpointMutationPlan(
                    action: 3,
                    stage: 2,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => mounted ? 64 : 0,
                  127,
                );
                if (applyPlan & 64 != 0) {
                  setState(() => _endpoints = endpoints);
                }
              }),
        child: Text(l.rel_admin_delete_endpoint),
      ),
    ];
  }

  List<Widget> _accountSection() {
    final l = context.sharedL10n;
    return [
      Text(l.rel_admin_signing_in_stays_on_the_provider_sign_in_screen),
      for (final account in _accounts)
        ListTile(
          title: Text(account.name),
          subtitle: Text(
            account.loggedIn
                ? l.rel_admin_signed_in
                : l.rel_admin_not_signed_in,
          ),
          trailing:
              _maCode(
                    () => rust_ma.maAccountRowCode(
                      loggedIn: account.loggedIn,
                      disconnectable: account.disconnectable,
                      busy: _busy,
                    ),
                    () => !(account.disconnectable && account.loggedIn)
                        ? 0
                        : (_busy ? 2 : 1),
                  ) !=
                  0
              ? TextButton(
                  key: Key('disconnect-${account.id}'),
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                          final agreed = await _confirm(
                            l.rel_admin_disconnect_account(account.name),
                            l.rel_admin_disconnect_this_provider_account_on_the_gateway,
                          );
                          final gatePlan = _ma2Plan(
                            () => rust_ma.ma2AccountDisconnectPlan(
                              stage: 0,
                              agreed: agreed,
                              mounted: mounted,
                            ),
                            () => agreed ? 1 : 0,
                            7,
                          );
                          if (gatePlan & 1 == 0) return;
                          await _admin.disconnectAccount(account.id);
                          final plan = _ma2Plan(
                            () => rust_ma.ma2AccountDisconnectPlan(
                              stage: 1,
                              agreed: agreed,
                              mounted: mounted,
                            ),
                            () => 2,
                            7,
                          );
                          if (plan & 2 == 0) return;
                          final accounts = await _admin.accounts();
                          final applyPlan = _ma2Plan(
                            () => rust_ma.ma2AccountDisconnectPlan(
                              stage: 2,
                              agreed: agreed,
                              mounted: mounted,
                            ),
                            () => mounted ? 4 : 0,
                            7,
                          );
                          if (applyPlan & 4 != 0) {
                            setState(() {
                              _accounts = accounts;
                              _notice =
                                  l.rel_admin_provider_account_disconnected;
                            });
                          }
                        }),
                  child: Text(l.rel_admin_disconnect),
                )
              : Text(l.rel_admin_not_disconnectable),
        ),
    ];
  }

  String _effortLabel(String effort) => switch (effort) {
    'none' => context.sharedL10n.rel_admin_effort_none,
    'minimal' => context.sharedL10n.rel_admin_effort_minimal,
    'low' => context.sharedL10n.rel_admin_effort_low,
    'medium' => context.sharedL10n.rel_admin_effort_medium,
    'high' => context.sharedL10n.rel_admin_effort_high,
    'xhigh' => context.sharedL10n.rel_admin_effort_xhigh,
    'max' => context.sharedL10n.rel_admin_effort_max,
    'ultra' => context.sharedL10n.rel_admin_effort_ultra,
    _ => effort,
  };

  List<Widget> _presetSection() {
    final l = context.sharedL10n;
    return [
      TextField(
        controller: _presetProvider,
        decoration: InputDecoration(labelText: l.rel_admin_provider),
      ),
      TextField(
        key: const Key('preset-model'),
        controller: _presetModel,
        decoration: InputDecoration(labelText: l.rel_admin_model),
      ),
      DropdownButton<String>(
        key: const Key('preset-effort'),
        isExpanded: true,
        value: _presetEffort,
        items: [
          for (final effort in reasoningEffortLevels)
            DropdownMenuItem(value: effort, child: Text(_effortLabel(effort))),
        ],
        onChanged: (value) => setState(() => _presetEffort = value ?? 'medium'),
      ),
      SwitchListTile(
        key: const Key('preset-fast'),
        title: Text(l.rel_admin_fast),
        value: _presetFast,
        onChanged: (value) => setState(() => _presetFast = value),
      ),
      FilledButton(
        key: const Key('preset-save'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                await _presets.save(
                  _presetProvider.text,
                  _presetModel.text,
                  ModelPreset(effort: _presetEffort, fast: _presetFast),
                );
                final plan = _ma2Plan(
                  () => rust_ma.ma2PresetMutationPlan(
                    action: 0,
                    stage: 1,
                    agreed: true,
                    mounted: mounted,
                  ),
                  () => mounted ? 2 : 0,
                  3,
                );
                if (plan & 2 != 0) {
                  setState(
                    () => _notice = l.rel_admin_preset_saved_for_this_model,
                  );
                }
              }),
        child: Text(l.rel_admin_save_preset),
      ),
      TextField(
        key: const Key('preset-session'),
        controller: _sessionId,
        decoration: InputDecoration(labelText: l.rel_admin_chat_id),
      ),
      FilledButton(
        key: const Key('preset-apply'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                final preset = _presets.read(
                  _presetProvider.text,
                  _presetModel.text,
                );
                if (_maBool(
                      () => rust_ma.maPresetApplyRefused(
                        presetPresent: preset != null,
                        presetEmpty: preset?.isEmpty ?? false,
                      ),
                      () => preset == null || preset.isEmpty,
                    ) ||
                    preset == null) {
                  throw const ModelAdminException(
                    ModelAdminFailure.presetRequired,
                  );
                }
                final agreed = await _confirm(
                  l.rel_admin_apply_preset,
                  l.rel_admin_set_this_chat_s_effort_and_speed_from_the_saved_preset,
                );
                final gatePlan = _ma2Plan(
                  () => rust_ma.ma2PresetMutationPlan(
                    action: 1,
                    stage: 0,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => agreed ? 1 : 0,
                  3,
                );
                if (gatePlan & 1 == 0) return;
                await _admin.applyPreset(
                  sessionId: _sessionId.text,
                  preset: preset,
                );
                final plan = _ma2Plan(
                  () => rust_ma.ma2PresetMutationPlan(
                    action: 1,
                    stage: 1,
                    agreed: agreed,
                    mounted: mounted,
                  ),
                  () => mounted ? 2 : 0,
                  3,
                );
                if (plan & 2 != 0) {
                  setState(
                    () => _notice = l.rel_admin_preset_applied_to_this_chat,
                  );
                }
              }),
        child: Text(l.rel_admin_apply_to_this_chat),
      ),
      TextButton(
        key: const Key('route-clamp'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                final clamp = await _admin.routeClamp(_sessionId.text);
                final plan = _ma2Plan(
                  () => rust_ma.ma2PresetMutationPlan(
                    action: 2,
                    stage: 1,
                    agreed: true,
                    mounted: mounted,
                  ),
                  () => mounted ? 2 : 0,
                  3,
                );
                if (plan & 2 == 0) return;
                setState(() {
                  _clamp = clamp == null
                      ? l.rel_admin_this_route_sends_the_picked_effort_unchanged
                      : '${_effortLabel(clamp.picked)}→${_effortLabel(clamp.wire)}';
                });
              }),
        child: Text(l.rel_admin_show_route_clamp),
      ),
      if (_clamp != null) Text(_clamp!, key: const Key('route-clamp-label')),
    ];
  }

  List<Widget> _delegationSection() {
    final l = context.sharedL10n;
    return [
      if (_maBool(
            () => rust_ma.maBlockedShown(
              blockedPresent: _blocked != null,
              blockedNonEmpty: _blocked?.isNotEmpty ?? false,
            ),
            () => _blocked != null && _blocked!.isNotEmpty,
          ) &&
          _blocked != null)
        Text(
          l.rel_admin_delegation_blocked(_blocked!),
          key: const Key('delegation-blocked'),
        ),
      DropdownButton<String>(
        key: const Key('delegation-backend'),
        isExpanded: true,
        value:
            _maCode(
                  () => rust_ma.maDropdownKeepCode(
                    inList: _backends.any((row) => row['name'] == _backend),
                  ),
                  () => _backends.any((row) => row['name'] == _backend) ? 0 : 1,
                ) ==
                0
            ? _backend
            : null,
        hint: Text(l.rel_admin_delegation_backend),
        items: [
          for (final backend in _backends)
            DropdownMenuItem(
              value: backend['name']?.toString(),
              enabled: backend['available'] == true,
              child: Text(
                backend['available'] == true
                    ? '${backend['label'] ?? backend['name']}'
                    : l.rel_admin_backend_unavailable(
                        '${backend['label'] ?? backend['name']}',
                      ),
              ),
            ),
        ],
        onChanged: (value) => setState(() => _backend = value),
      ),
      FilledButton(
        key: const Key('delegation-backend-save'),
        onPressed:
            _maBool(
              () => rust_ma.maBackendSaveDisabled(
                busy: _busy,
                backendPresent: _backend != null,
              ),
              () => _busy || _backend == null,
            )
            ? null
            : () => _run(() async {
                await _admin.selectDelegationBackend(_backend!, [
                  for (final backend in _backends)
                    if (_maBool(
                          () => rust_ma.maBackendKept(
                            availableIsTrue: backend['available'] == true,
                            nameIsString: backend['name'] is String,
                          ),
                          () =>
                              backend['available'] == true &&
                              backend['name'] is String,
                        ) &&
                        backend['name'] is String)
                      backend['name'] as String,
                ]);
                final plan = _ma2Plan(
                  () => rust_ma.ma2DelegationSavePlan(
                    action: 0,
                    mounted: mounted,
                  ),
                  () => mounted ? 1 : 0,
                  1,
                );
                if (plan & 1 != 0) {
                  setState(
                    () => _notice = l.rel_admin_delegation_backend_saved,
                  );
                }
              }),
        child: Text(l.rel_admin_save_backend),
      ),
      TextField(
        controller: _iterations,
        decoration: InputDecoration(labelText: l.rel_admin_max_iterations),
        keyboardType: TextInputType.number,
      ),
      TextField(
        controller: _children,
        decoration: InputDecoration(
          labelText: l.rel_admin_max_concurrent_children,
        ),
        keyboardType: TextInputType.number,
      ),
      TextField(
        controller: _timeout,
        decoration: InputDecoration(
          labelText: l.rel_admin_child_timeout_seconds,
        ),
        keyboardType: TextInputType.number,
      ),
      DropdownButton<String>(
        key: const Key('delegation-effort'),
        isExpanded: true,
        value: _limitEffort,
        hint: Text(l.rel_admin_delegation_effort_leave_unchanged),
        items: [
          for (final effort in reasoningEffortLevels)
            DropdownMenuItem(value: effort, child: Text(_effortLabel(effort))),
        ],
        onChanged: (value) => setState(() => _limitEffort = value),
      ),
      FilledButton(
        key: const Key('delegation-limits-save'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                await _admin.saveLimits(
                  DelegationLimits(
                    maxIterations: int.tryParse(_iterations.text.trim()),
                    maxConcurrentChildren: int.tryParse(_children.text.trim()),
                    childTimeoutSeconds: int.tryParse(_timeout.text.trim()),
                    reasoningEffort: _limitEffort,
                  ),
                );
                final plan = _ma2Plan(
                  () => rust_ma.ma2DelegationSavePlan(
                    action: 1,
                    mounted: mounted,
                  ),
                  () => mounted ? 1 : 0,
                  1,
                );
                if (plan & 1 != 0) {
                  setState(() => _notice = l.rel_admin_delegation_limits_saved);
                }
              }),
        child: Text(l.rel_admin_save_limits),
      ),
      for (final route in _routes)
        ListTile(
          title: Text(
            '${route['name']} · ${route['provider'] ?? ''} · ${route['model']}',
          ),
          trailing: IconButton(
            tooltip: l.rel_admin_remove_route,
            onPressed: () => setState(() {
              final plan = _ma2Plan(
                () => rust_ma.ma2RouteEditPlan(
                  action: 0,
                  flagA: _defaultRoute == route['name'],
                  flagB: false,
                ),
                () => 1 | (_defaultRoute == route['name'] ? 2 : 0),
                15,
              );
              if (plan & 1 != 0) {
                _routes = [
                  for (final item in _routes)
                    if (item['name'] != route['name']) item,
                ];
              }
              if (plan & 2 != 0) _defaultRoute = null;
            }),
            icon: const Icon(Icons.delete_outline),
          ),
        ),
      TextField(
        controller: _routeName,
        decoration: InputDecoration(labelText: l.rel_admin_route_name),
      ),
      TextField(
        controller: _routeProvider,
        decoration: InputDecoration(labelText: l.rel_admin_route_provider),
      ),
      TextField(
        controller: _routeModel,
        decoration: InputDecoration(labelText: l.rel_admin_route_model),
      ),
      DropdownButton<String>(
        isExpanded: true,
        value: _routeEffort,
        items: [
          DropdownMenuItem(
            value: '',
            child: Text(l.rel_admin_route_effort_unchanged),
          ),
          for (final effort in reasoningEffortLevels)
            DropdownMenuItem(value: effort, child: Text(_effortLabel(effort))),
        ],
        onChanged: (value) => setState(() => _routeEffort = value ?? ''),
      ),
      TextButton(
        key: const Key('delegation-route-add'),
        onPressed: () => setState(() {
          final plan = _ma2Plan(
            () => rust_ma.ma2RouteEditPlan(
              action: 1,
              flagA: _routeEffort.isNotEmpty,
              flagB: false,
            ),
            () => 1 | (_routeEffort.isNotEmpty ? 4 : 0),
            15,
          );
          if (plan & 1 != 0) {
            _routes = [
              ..._routes,
              {
                'name': _routeName.text.trim(),
                'provider': _routeProvider.text.trim(),
                'model': _routeModel.text.trim(),
                'description': '',
                if (plan & 4 != 0) 'reasoning_effort': _routeEffort,
              },
            ];
          }
        }),
        child: Text(l.rel_admin_add_route),
      ),
      DropdownButton<String>(
        key: const Key('delegation-default'),
        isExpanded: true,
        value:
            _maCode(
                  () => rust_ma.maDropdownKeepCode(
                    inList: _routes.any(
                      (route) => route['name'] == _defaultRoute,
                    ),
                  ),
                  () => _routes.any((route) => route['name'] == _defaultRoute)
                      ? 0
                      : 1,
                ) ==
                0
            ? _defaultRoute
            : null,
        hint: Text(l.rel_admin_default_route),
        items: [
          for (final route in _routes)
            if (route['name'] is String)
              DropdownMenuItem(
                value: route['name'] as String,
                child: Text(route['name'] as String),
              ),
        ],
        onChanged: (value) => setState(() => _defaultRoute = value),
      ),
      FilledButton(
        key: const Key('delegation-routes-save'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                await _admin.saveModelRoutes(
                  routes: _routes,
                  defaultRoute: _defaultRoute,
                );
                final plan = _ma2Plan(
                  () => rust_ma.ma2DelegationSavePlan(
                    action: 2,
                    mounted: mounted,
                  ),
                  () => mounted ? 1 : 0,
                  1,
                );
                if (plan & 1 != 0) {
                  setState(() => _notice = l.rel_admin_delegation_routes_saved);
                }
              }),
        child: Text(l.rel_admin_save_routes),
      ),
      for (final name in _hostProfiles)
        CheckboxListTile(
          key: Key('profile-route-$name'),
          title: Text(name),
          value: _profileRoutes.any((route) => route['name'] == name),
          onChanged: (checked) => setState(() {
            final existing = _profileRoutes
                .where((route) => route['name'] == name)
                .firstOrNull;
            final plan = _ma2Plan(
              () => rust_ma.ma2RouteEditPlan(
                action: 2,
                flagA: checked == true,
                flagB: existing != null,
              ),
              () => checked != true ? 0 : (1 | (existing != null ? 8 : 0)),
              15,
            );
            _profileRoutes = [
              for (final route in _profileRoutes)
                if (route['name'] != name) route,
              if (plan & 1 != 0)
                (plan & 8 != 0 ? existing : null) ??
                    {'name': name, 'description': ''},
            ];
          }),
        ),
      FilledButton(
        key: const Key('profile-routes-save'),
        onPressed: _busy
            ? null
            : () => _run(() async {
                await _admin.saveProfileRoutes(
                  profiles: _profileRoutes,
                  defaultProfile:
                      _profileRoutes.any(
                        (route) => route['name'] == _defaultProfile,
                      )
                      ? _defaultProfile
                      : null,
                );
                final plan = _ma2Plan(
                  () => rust_ma.ma2DelegationSavePlan(
                    action: 3,
                    mounted: mounted,
                  ),
                  () => mounted ? 1 : 0,
                  1,
                );
                if (plan & 1 != 0) {
                  setState(() => _notice = l.rel_admin_profile_routes_saved);
                }
              }),
        child: Text(l.rel_admin_save_profile_routes),
      ),
    ];
  }

  List<Widget> _mixtureSection() {
    final l = context.sharedL10n;
    return [
      if (_mixture == null) Text(l.rel_admin_no_mixture_is_loaded),
      SwitchListTile(
        key: const Key('moa-enabled'),
        title: Text(l.rel_admin_mixture_enabled),
        value: _mixtureEnabled,
        onChanged: (value) => setState(() => _mixtureEnabled = value),
      ),
      DropdownButton<String>(
        key: const Key('moa-policy'),
        isExpanded: true,
        value: _policy,
        items: [
          DropdownMenuItem(
            value: 'loud',
            child: Text(l.rel_admin_loud_degraded_references),
          ),
          DropdownMenuItem(
            value: 'silent',
            child: Text(l.rel_admin_silent_degraded_references),
          ),
        ],
        onChanged: (value) => setState(() => _policy = value ?? 'loud'),
      ),
      Text(
        l.rel_admin_aggregator,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      TextField(
        controller: _aggregator.provider,
        decoration: InputDecoration(labelText: l.rel_admin_aggregator_provider),
      ),
      TextField(
        key: const Key('moa-aggregator-model'),
        controller: _aggregator.model,
        decoration: InputDecoration(labelText: l.rel_admin_aggregator_model),
      ),
      for (var index = 0; index < _references.length; index++) ...[
        Text(l.rel_admin_reference_number('${index + 1}')),
        TextField(
          controller: _references[index].provider,
          decoration: InputDecoration(
            labelText: l.rel_admin_reference_provider,
          ),
        ),
        TextField(
          controller: _references[index].model,
          decoration: InputDecoration(labelText: l.rel_admin_reference_model),
        ),
      ],
      TextButton(
        onPressed: () =>
            setState(() => _references = [..._references, _SlotFields()]),
        child: Text(l.rel_admin_add_reference_model),
      ),
      FilledButton(
        key: const Key('moa-save'),
        onPressed:
            _maBool(
              () => rust_ma.maMixtureSaveDisabled(
                busy: _busy,
                mixturePresent: _mixture != null,
              ),
              () => _busy || _mixture == null,
            )
            ? null
            : () => _run(() async {
                final entryPlan = _ma2Plan(
                  () => rust_ma.ma2MixtureSavePlan(
                    stage: 0,
                    busy: _busy,
                    mixturePresent: _mixture != null,
                    mounted: mounted,
                  ),
                  () => _mixture != null ? 1 : 0,
                  3,
                );
                if (entryPlan & 1 == 0 || _mixture == null) return;
                final source = Map<String, dynamic>.from(_mixture!);
                final preset =
                    source['presets'] is Map &&
                        source['active_preset'] is String
                    ? (source['presets'] as Map)[source['active_preset']]
                    : null;
                final baseReferences =
                    preset is Map && preset['reference_models'] is List
                    ? preset['reference_models'] as List
                    : const [];
                final edited = editActiveMixture(
                  source,
                  enabled: _mixtureEnabled,
                  policy: _policy,
                  aggregator: _aggregator.toSlot(
                    base: preset is Map && preset['aggregator'] is Map
                        ? Map<String, dynamic>.from(preset['aggregator'] as Map)
                        : null,
                  ),
                  references: [
                    for (var index = 0; index < _references.length; index++)
                      _references[index].toSlot(
                        base:
                            index < baseReferences.length &&
                                baseReferences[index] is Map
                            ? Map<String, dynamic>.from(
                                baseReferences[index] as Map,
                              )
                            : null,
                      ),
                  ],
                );
                await _admin.saveMixture(edited);
                final plan = _ma2Plan(
                  () => rust_ma.ma2MixtureSavePlan(
                    stage: 1,
                    busy: _busy,
                    mixturePresent: _mixture != null,
                    mounted: mounted,
                  ),
                  () => mounted ? 2 : 0,
                  3,
                );
                if (plan & 2 != 0) {
                  setState(() => _notice = l.rel_admin_mixture_saved);
                }
              }),
        child: Text(l.rel_admin_save_mixture),
      ),
    ];
  }

  void _clearPreview() {
    _previewTier = null;
    _previewEffect = null;
    _previewName = null;
    _previewPrice = null;
    _previewWhen = null;
  }

  String? _nonEmpty(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  String _usdLabel(Object? display, Object? raw) {
    const dollar = r'$';
    final shown = display?.toString().trim() ?? '';
    final amount = raw?.toString().trim() ?? '';
    final rawBase = amount.startsWith(dollar) ? amount : '$dollar$amount';
    final base = shown.isNotEmpty ? shown : rawBase;
    final code = _maCode(
      () => rust_ma.maUsdLabelCode(
        displayEmpty: shown.isEmpty,
        rawEmpty: amount.isEmpty,
        rawHasDollar: amount.startsWith(dollar),
        baseContainsUsd: base.toUpperCase().contains('USD'),
      ),
      () {
        final kind = shown.isNotEmpty
            ? 1
            : (amount.isEmpty ? 0 : (amount.startsWith(dollar) ? 2 : 3));
        return kind == 0 || base.toUpperCase().contains('USD')
            ? kind
            : kind + 4;
      },
    );
    if (code % 4 == 0) return '';
    return code >= 4 ? '$base USD' : base;
  }

  String _autoReloadConfirm(bool enabled, Map<dynamic, dynamic> reload) {
    final l = context.sharedL10n;
    final threshold = _usdLabel(
      reload['threshold_display'],
      reload['threshold_usd'],
    );
    final amount = _usdLabel(
      reload['reload_to_display'],
      reload['reload_to_usd'],
    );
    if (enabled) {
      return l.rel_admin_reload_enable_confirm(amount, threshold);
    }
    return l.rel_admin_reload_disable_confirm(amount, threshold);
  }

  String _planConfirmBody() {
    final l = context.sharedL10n;
    final name = (_previewName ?? _previewTier ?? l.rel_admin_this_plan).trim();
    final price = (_previewPrice ?? '').trim();
    final when = (_previewWhen ?? '').trim();
    final code = _maCode(
      () => rust_ma.maPlanConfirmCode(
        priceEmpty: price.isEmpty,
        whenEmpty: when.isEmpty,
      ),
      () => price.isEmpty ? (when.isEmpty ? 0 : 1) : (when.isEmpty ? 2 : 3),
    );
    return switch (code) {
      0 => l.rel_admin_plan_confirm(name),
      1 => l.rel_admin_plan_confirm_when(name, when),
      2 => l.rel_admin_plan_confirm_price(name, price),
      _ => l.rel_admin_plan_confirm_price_when(name, price, when),
    };
  }

  Future<void> _buyCredits(String amount, {required bool retry}) async {
    final l = context.sharedL10n;
    final stored = _chargeKey?.trim() ?? '';
    final gateCode = _maCode(
      () => rust_ma.maChargeGateCode(
        chargeUnknown: _chargeUnknown,
        retry: retry,
        storedNonEmpty: stored.isNotEmpty,
      ),
      () => _chargeUnknown && !retry ? 0 : (retry && stored.isNotEmpty ? 1 : 2),
    );
    final gatePlan = _ma2Plan(
      () => rust_ma.ma2BuyCreditsPlan(
        stage: 0,
        gateCode: gateCode,
        mounted: mounted,
        chargePresent: false,
        ambiguous: false,
      ),
      () => gateCode == 0 ? 0 : ((gateCode == 1 ? 1 : 2) | (mounted ? 4 : 0)),
      511,
    );
    if (gatePlan == 0) return;
    final key = gatePlan & 1 != 0 ? stored : newIdempotencyKey();
    if (gatePlan & 4 != 0) {
      setState(() {
        _chargeKey = key;
        _chargeAmount = amount;
      });
    }
    try {
      final result = await _admin.buyCredits(amount, idempotencyKey: key);
      final chargeId = result['charge_id']?.toString().trim() ?? '';
      final resultPlan = _ma2Plan(
        () => rust_ma.ma2BuyCreditsPlan(
          stage: 1,
          gateCode: gateCode,
          mounted: mounted,
          chargePresent: chargeId.isNotEmpty,
          ambiguous: false,
        ),
        () => !mounted ? 0 : (chargeId.isNotEmpty ? 8 : 16),
        511,
      );
      if (resultPlan == 0) return;
      if (resultPlan & 8 != 0) {
        final watched = await _admin.watchCharge(chargeId);
        final watchPlan = _ma2Plan(
          () => rust_ma.ma2BuyCreditsPlan(
            stage: 2,
            gateCode: gateCode,
            mounted: mounted,
            chargePresent: true,
            ambiguous: false,
          ),
          () => mounted ? 32 : 0,
          511,
        );
        if (watchPlan & 32 == 0) return;
        setState(() => _applyWatchedCharge(watched, key, amount));
        return;
      }
      if (resultPlan & 16 == 0) return;
      setState(() {
        _chargeUnknown = false;
        _chargeKey = null;
        _notice = result['ok'] == true
            ? l.rel_admin_credit_purchase_submitted
            : safeBillingMessage(result['message'] ?? result['error'], l: l);
      });
    } catch (error) {
      final ambiguous = chargeSendIsAmbiguous(error);
      final failPlan = _ma2Plan(
        () => rust_ma.ma2BuyCreditsPlan(
          stage: 3,
          gateCode: gateCode,
          mounted: mounted,
          chargePresent: false,
          ambiguous: ambiguous,
        ),
        () => ambiguous ? (mounted ? 256 : 0) : ((mounted ? 64 : 0) | 128),
        511,
      );
      if (failPlan & 128 != 0) {
        if (failPlan & 64 != 0) {
          setState(() {
            _chargeUnknown = false;
            _chargeKey = null;
          });
        }
        rethrow;
      }
      if (failPlan & 256 == 0) return;
      setState(() {
        _chargeUnknown = true;
        _chargeKey = key;
        _chargeAmount = amount;
      });
    }
  }

  void _applyWatchedCharge(
    Map<String, dynamic> watched,
    String key,
    String amount,
  ) {
    final l = context.sharedL10n;
    final outcome = watched['outcome']?.toString();
    final outcomeCode = _maCode(
      () => rust_ma.maWatchedChargeCode(
        isSettled: outcome == 'settled',
        isUnknown: outcome == 'unknown',
      ),
      () => outcome == 'settled' ? 0 : (outcome == 'unknown' ? 1 : 2),
    );
    final plan = _ma2Plan(
      () => rust_ma.ma2WatchedChargePlan(outcomeCode: outcomeCode),
      () => outcomeCode == 0 ? 3 : (outcomeCode == 1 ? 4 : 9),
      15,
    );
    if (plan & 4 != 0) {
      _chargeUnknown = true;
      _chargeKey = key;
      _chargeAmount = amount;
      return;
    }
    if (plan & 1 != 0) {
      _chargeUnknown = false;
      _chargeKey = null;
    }
    if (plan & 2 != 0) {
      _notice = l.rel_admin_credit_purchase_settled;
    } else if (plan & 8 != 0) {
      _notice = safeBillingMessage(
        watched['message'] ?? watched['reason'] ?? watched['error'],
        l: l,
      );
    }
  }

  List<Widget> _billingSection() {
    final l = context.sharedL10n;
    final billing = _billing;
    final subscription = _subscription;
    final tiers = [
      for (final tier
          in subscription?['tiers'] is List
              ? subscription!['tiers'] as List
              : const [])
        if (tier is Map) Map<String, dynamic>.from(tier),
    ];
    final reload = billing?['auto_reload'];
    final keepGoing = billing?['keep_going_on_credits'];
    return [
      Text(l.rel_admin_credit_and_plan_changes_wait_for_confirmation_a_plan),
      if (billing != null)
        Text(l.rel_admin_balance('${billing['balance_display'] ?? '—'}')),
      if (billing != null && creditsPurchasable(billing)) ...[
        DropdownButton<String>(
          key: const Key('billing-amount'),
          isExpanded: true,
          value: _amount,
          items: [
            for (final amount in _amounts(billing))
              DropdownMenuItem(value: amount, child: Text('\$$amount')),
          ],
          onChanged: (value) => setState(() => _amount = value),
        ),
        FilledButton(
          key: const Key('billing-buy'),
          onPressed:
              _maBool(
                () => rust_ma.maBuyDisabled(
                  busy: _busy,
                  amountPresent: _amount != null,
                  chargeUnknown: _chargeUnknown,
                ),
                () => _busy || _amount == null || _chargeUnknown,
              )
              ? null
              : () => _run(() async {
                  final amount = _amount!;
                  final agreed = await _confirm(
                    l.rel_admin_buy_credits,
                    l.rel_admin_buy_confirm(amount),
                  );
                  if (!agreed) return;
                  await _buyCredits(amount, retry: false);
                }),
          child: Text(l.rel_admin_buy_credits),
        ),
        if (_chargeUnknown) ...[
          Text(
            l.rel_admin_charge_unknown,
            key: const Key('billing-charge-unknown'),
          ),
          TextButton(
            key: const Key('billing-charge-retry'),
            onPressed:
                _maBool(
                  () => rust_ma.maRetryDisabled(
                    busy: _busy,
                    keyPresent: _chargeKey != null,
                    amountPresent: _chargeAmount != null,
                  ),
                  () => _busy || _chargeKey == null || _chargeAmount == null,
                )
                ? null
                : () => _run(() async {
                    final agreed = await _confirm(
                      l.rel_admin_retry_same_charge,
                      l.rel_admin_retry_the_same_credit_charge_this_does_not_start,
                    );
                    if (!agreed) return;
                    await _buyCredits(_chargeAmount!, retry: true);
                  }),
            child: Text(l.rel_admin_retry_same_charge),
          ),
        ],
      ] else if (billing != null)
        Text(
          l.rel_admin_credit_purchases_are_not_available_for_this_account,
          key: Key('billing-unavailable'),
        ),
      if (_maBool(
            () => rust_ma.maAutoReloadShown(
              reloadIsMap: reload is Map,
              thresholdIsString:
                  reload is Map && reload['threshold_usd'] is String,
              reloadToIsString:
                  reload is Map && reload['reload_to_usd'] is String,
            ),
            () =>
                reload is Map &&
                reload['threshold_usd'] is String &&
                reload['reload_to_usd'] is String,
          ) &&
          reload is Map) ...[
        SwitchListTile(
          key: const Key('billing-auto-reload'),
          title: Text(l.rel_admin_auto_reload),
          subtitle: billing != null && autoReloadEditable(billing)
              ? null
              : Text(l.rel_admin_read_only_until_this_account_can_charge),
          value: reload['enabled'] == true,
          onChanged: _busy || billing == null || !autoReloadEditable(billing)
              ? null
              : (enabled) => _run(() async {
                  final agreed = await _confirm(
                    l.rel_admin_auto_reload,
                    _autoReloadConfirm(enabled, reload),
                  );
                  final gatePlan = _ma2Plan(
                    () => rust_ma.ma2BillingTogglePlan(
                      action: 0,
                      stage: 0,
                      agreed: agreed,
                      mounted: mounted,
                      okTrue: false,
                    ),
                    () => agreed ? 1 : 0,
                    7,
                  );
                  if (gatePlan & 1 == 0) return;
                  final result = await _admin.setAutoReload(
                    enabled: enabled,
                    thresholdUsd: reload['threshold_usd'] as String,
                    reloadToUsd: reload['reload_to_usd'] as String,
                  );
                  // HEAD does not refetch billing after a toggle.
                  final plan = _ma2Plan(
                    () => rust_ma.ma2BillingTogglePlan(
                      action: 0,
                      stage: 1,
                      agreed: agreed,
                      mounted: mounted,
                      okTrue: result['ok'] == true,
                    ),
                    () => !mounted ? 0 : (result['ok'] == true ? 2 : 4),
                    7,
                  );
                  if (plan == 0) return;
                  setState(() {
                    _notice = plan & 2 != 0
                        ? l.rel_admin_auto_reload_updated
                        : safeBillingMessage(
                            result['message'] ?? result['error'],
                            l: l,
                          );
                  });
                }),
        ),
        if (billing == null || !autoReloadEditable(billing))
          Text(
            l.rel_admin_reload_portal(billingPortalUrl(billing)),
            key: const Key('billing-portal'),
          ),
      ],
      if (keepGoing is bool)
        SwitchListTile(
          key: const Key('billing-keep-going'),
          title: Text(l.rel_admin_keep_going_on_credits),
          value: keepGoing,
          onChanged: _busy
              ? null
              : (enabled) => _run(() async {
                  final agreed = await _confirm(
                    l.rel_admin_keep_going_on_credits,
                    enabled
                        ? l.rel_admin_continue_on_credits_when_the_plan_window_is_used_up
                        : l.rel_admin_stop_continuing_on_credits_when_the_plan_window_is_used_up,
                  );
                  final gatePlan = _ma2Plan(
                    () => rust_ma.ma2BillingTogglePlan(
                      action: 1,
                      stage: 0,
                      agreed: agreed,
                      mounted: mounted,
                      okTrue: false,
                    ),
                    () => agreed ? 1 : 0,
                    7,
                  );
                  if (gatePlan & 1 == 0) return;
                  final result = await _admin.setKeepGoing(enabled);
                  final plan = _ma2Plan(
                    () => rust_ma.ma2BillingTogglePlan(
                      action: 1,
                      stage: 1,
                      agreed: agreed,
                      mounted: mounted,
                      okTrue: result['ok'] == true,
                    ),
                    () => !mounted ? 0 : (result['ok'] == true ? 2 : 4),
                    7,
                  );
                  if (plan == 0) return;
                  setState(() {
                    _notice = plan & 2 != 0
                        ? l.rel_admin_credit_continuation_updated
                        : safeBillingMessage(
                            result['message'] ?? result['error'],
                            l: l,
                          );
                  });
                }),
        ),
      if (plansChangeInApp(subscription))
        for (final tier in tiers)
          if (_maBool(
                () => rust_ma.maTierShown(
                  plansInApp: true,
                  isEnabledTrue: tier['is_enabled'] == true,
                  isCurrentTrue: tier['is_current'] == true,
                  tierIdIsString: tier['tier_id'] is String,
                ),
                () =>
                    tier['is_enabled'] == true &&
                    tier['is_current'] != true &&
                    tier['tier_id'] is String,
              ) &&
              tier['tier_id'] is String)
            ListTile(
              title: Text(
                tier['name']?.toString() ?? tier['tier_id'] as String,
              ),
              trailing: TextButton(
                key: Key('plan-${tier['tier_id']}'),
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        final id = tier['tier_id'] as String;
                        final entryPlan = _ma2Plan(
                          () => rust_ma.ma2PlanChangePlan(
                            stage: 0,
                            mounted: mounted,
                            agreed: false,
                            committable: false,
                            okTrue: false,
                          ),
                          () => mounted ? 1 : 0,
                          63,
                        );
                        if (entryPlan & 1 != 0) setState(_clearPreview);
                        final preview = await _admin.previewPlan(id);
                        if (!mounted) return;
                        final effect = preview['effect']?.toString();
                        final committable = _maBool(
                          () => rust_ma.maPlanCommittable(
                            okIsTrue: preview['ok'] == true,
                            canCommit: planChangeCanCommit(effect),
                          ),
                          () =>
                              preview['ok'] == true &&
                              planChangeCanCommit(effect),
                        );
                        final previewPlan = _ma2Plan(
                          () => rust_ma.ma2PlanChangePlan(
                            stage: 1,
                            mounted: mounted,
                            agreed: false,
                            committable: committable,
                            okTrue: false,
                          ),
                          () => committable ? 2 : 4,
                          63,
                        );
                        setState(() {
                          if (previewPlan & 4 != 0) {
                            _clearPreview();
                            _notice = preview['ok'] == true
                                ? l.rel_admin_this_plan_change_is_not_confirmed_from_ares
                                : safeBillingMessage(
                                    preview['message'] ?? preview['error'],
                                    l: l,
                                  );
                            return;
                          }
                          _previewTier = id;
                          _previewEffect = effect;
                          _previewName =
                              _nonEmpty(preview['target_tier_name']) ??
                              _nonEmpty(tier['name']) ??
                              id;
                          _previewPrice = _nonEmpty(
                            tier['dollars_per_month_display'],
                          );
                          _previewWhen =
                              _nonEmpty(preview['effective_display']) ??
                              _nonEmpty(preview['effective_at']);
                          _notice = l
                              .rel_admin_this_change_is_scheduled_confirm_to_apply_it;
                        });
                      }),
                child: Text(l.rel_admin_preview_plan),
              ),
            ),
      if (subscription?['context'] == 'team')
        Text(
          l.rel_admin_team_portal(billingPortalUrl(billing)),
          key: const Key('plan-portal'),
        ),
      if (_maBool(
            () => rust_ma.maPlanConfirmShown(
              canCommit: planChangeCanCommit(_previewEffect),
              tierPresent: _previewTier != null,
            ),
            () => planChangeCanCommit(_previewEffect) && _previewTier != null,
          ) &&
          _previewTier != null)
        FilledButton(
          key: const Key('plan-confirm'),
          onPressed: _busy
              ? null
              : () => _run(() async {
                  final agreed = await _confirm(
                    l.rel_admin_schedule_plan_change,
                    _planConfirmBody(),
                  );
                  final gatePlan = _ma2Plan(
                    () => rust_ma.ma2PlanChangePlan(
                      stage: 2,
                      mounted: mounted,
                      agreed: agreed,
                      committable: false,
                      okTrue: false,
                    ),
                    () => agreed ? 8 : 0,
                    63,
                  );
                  if (gatePlan & 8 == 0) return;
                  final result = await _admin.schedulePlan(
                    _previewTier!,
                    _previewEffect,
                  );
                  final plan = _ma2Plan(
                    () => rust_ma.ma2PlanChangePlan(
                      stage: 3,
                      mounted: mounted,
                      agreed: agreed,
                      committable: false,
                      okTrue: result['ok'] == true,
                    ),
                    () => !mounted ? 0 : (result['ok'] == true ? 16 : 32),
                    63,
                  );
                  if (plan == 0) return;
                  setState(() {
                    _clearPreview();
                    _notice = plan & 16 != 0
                        ? l.rel_admin_plan_change_scheduled
                        : safeBillingMessage(
                            result['message'] ?? result['error'],
                            l: l,
                          );
                  });
                }),
          child: Text(l.rel_admin_confirm_scheduled_plan_change),
        ),
    ];
  }
}
