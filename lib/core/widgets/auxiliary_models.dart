import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../services/connection_manager.dart';
import '../../src/rust/api/auxiliary_models.dart' as rust_axm;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _axmInitStarted = false;
void _axmFallbackInit() {
  if (_axmInitStarted) return;
  _axmInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

T? _axm<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    _axmFallbackInit();
    return null;
  }
}

/// Validated 0/1 plan, or null to decline to the Dart expression.
List<bool>? _axmPlan(List<int>? plan, int length) {
  if (plan == null || plan.length != length) return null;
  if (plan.any((slot) => slot != 0 && slot != 1)) return null;
  return plan.map((slot) => slot == 1).toList();
}

/// Dashboard-owned assignments. No local provider credentials or API-server RPCs.
class AuxiliaryModels extends StatefulWidget {
  final DashboardClient client;
  final bool enabled;
  final int refreshToken;
  final int authorityToken;
  final ValueChanged<bool>? onSavingChanged;
  const AuxiliaryModels({
    required this.client,
    this.enabled = true,
    this.refreshToken = 0,
    this.authorityToken = 0,
    this.onSavingChanged,
    super.key,
  });
  @override
  State<AuxiliaryModels> createState() => _AuxiliaryModelsState();
}

class _AuxiliaryModelsState extends State<AuxiliaryModels> {
  List<Map<String, dynamic>> _tasks = [];
  Map<String, List<String>> _models = {};
  bool _busy = true;
  bool _failed = false;
  int _generation = 0;

  bool _isCurrent(int generation) {
    final code = _axm(
      () => rust_axm.axmRequestCode(
        mounted: mounted,
        generation: generation,
        currentGeneration: _generation,
      ),
    )?.toInt();
    if (code == 0 || code == 1) return code == 1;
    return mounted && generation == _generation;
  }

  int _applyStep(
    int phase, {
    bool current = false,
    bool accepted = false,
    bool confirms = false,
  }) {
    final code = _axm(
      () => rust_axm.axmApplyStepCode(
        phase: phase,
        busy: _busy,
        enabled: widget.enabled,
        current: current,
        accepted: accepted,
        confirms: confirms,
      ),
    )?.toInt();
    final valid = switch (phase) {
      0 => code == 0 || code == 1,
      1 => code == 0 || code == 1 || code == 2,
      2 => code == 0 || code == 3 || code == 4,
      3 => code == 0 || code == 5,
      _ => false,
    };
    if (valid) return code!;
    return switch (phase) {
      0 => (_busy || !widget.enabled) ? 0 : 1,
      1 => !current ? 0 : (!accepted ? 2 : 1),
      2 => !current ? 0 : (!confirms ? 3 : 4),
      _ => !current ? 0 : 5,
    };
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AuxiliaryModels oldWidget) {
    super.didUpdateWidget(oldWidget);
    final code = _axm(
      () => rust_axm.axmUpdateCode(
        clientNotIdentical: !identical(oldWidget.client, widget.client),
        authorityNeq: oldWidget.authorityToken != widget.authorityToken,
        refreshNeq: oldWidget.refreshToken != widget.refreshToken,
      ),
    )?.toInt();
    final updateCode = (code == 0 || code == 1 || code == 2)
        ? code!
        : (!identical(oldWidget.client, widget.client) ||
              oldWidget.authorityToken != widget.authorityToken)
        ? 2
        : (oldWidget.refreshToken != widget.refreshToken ? 1 : 0);
    if (updateCode == 2) {
      _tasks = [];
      _models = {};
      _load();
    } else if (updateCode == 1) {
      _load();
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  List<String> _modelIds(List<dynamic> raw) {
    // One extraction per entry; ids themselves stay in Dart.
    final extracted = raw
        .map((m) => m is String ? m : (m is Map ? m['id'] : null))
        .toList();
    final seen = <String>{};
    final present = <bool>[];
    final nonempty = <bool>[];
    final first = <bool>[];
    for (final entry in extracted) {
      final isString = entry is String;
      final notEmpty = entry is String && entry.isNotEmpty;
      present.add(isString);
      nonempty.add(notEmpty);
      first.add(notEmpty && seen.add(entry));
    }
    final plan = _axm(
      () => rust_axm.axmModelIdsPlan(
        present: present,
        nonempty: nonempty,
        firstOccurrence: first,
      ),
    )?.map((index) => index.toInt()).toList();
    if (plan != null && plan.length <= extracted.length) {
      var valid = true;
      for (var i = 0; i < plan.length; i++) {
        if (plan[i] < 0 ||
            plan[i] >= extracted.length ||
            (i > 0 && plan[i] <= plan[i - 1])) {
          valid = false;
          break;
        }
      }
      if (valid) {
        return plan.map((index) => extracted[index] as String).toList();
      }
    }
    return extracted
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final client = widget.client;
    try {
      final data = await Future.wait([
        client.getAuxiliaryModels(),
        client.getModelOptions(),
      ]);
      if (!_isCurrent(generation)) return;
      final tasks = data[0]['tasks'];
      final providers = data[1]['providers'];
      if (tasks is! List || providers is! List) {
        throw const FormatException('Invalid auxiliary model options');
      }
      final models = <String, List<String>>{};
      for (final provider in providers.whereType<Map>()) {
        final slug = provider['slug'] ?? provider['id'];
        final raw = provider['models'];
        final slugExcluded =
            slug is String && {'auto', 'custom', 'local'}.contains(slug);
        final apiBlocks = (provider['api_url'] ?? '') != '';
        final baseBlocks =
            provider['base_url'] != null && provider['base_url'] != '';
        final keep = _axm(
          () => rust_axm.axmProviderKeepCode(
            slugIsString: slug is String,
            slugExcluded: slugExcluded,
            rawIsList: raw is List,
            userDefinedTrue: provider['is_user_defined'] == true,
            apiUrlBlocks: apiBlocks,
            baseUrlBlocks: baseBlocks,
          ),
        )?.toInt();
        final keepCode = (keep == 0 || keep == 1)
            ? keep!
            : (slug is String &&
                  !slugExcluded &&
                  raw is List &&
                  provider['is_user_defined'] != true &&
                  !apiBlocks &&
                  !baseBlocks)
            ? 1
            : 0;
        if (keepCode != 1) continue;
        final ids = _modelIds(raw as List);
        if (ids.isNotEmpty) models[slug] = ids;
      }
      setState(() {
        _tasks = tasks
            .whereType<Map<String, dynamic>>()
            .where(
              (t) => t['task'] is String && (t['task'] as String).isNotEmpty,
            )
            .toList();
        _models = models;
        _busy = false;
      });
    } on Exception {
      if (!_isCurrent(generation)) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  Future<void> _apply(String task, String provider, String model) async {
    if (_applyStep(0) == 0) return;
    widget.onSavingChanged?.call(true);
    final client = widget.client;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      // The backend may return HTTP 200 with ok:false for expensive-model
      // confirmation. Do not bypass that guard or claim it was saved.
      final result = await client.setAuxiliaryModel(
        task: task,
        provider: provider,
        model: model,
      );
      final step1 = _applyStep(
        1,
        current: _isCurrent(generation),
        accepted: result['ok'] == true,
      );
      if (step1 == 0) return;
      if (step1 == 2) {
        throw const FormatException('Assignment not confirmed');
      }
      final data = await client.getAuxiliaryModels();
      final current = _isCurrent(generation);
      final tasks = data['tasks'];
      final confirms =
          current &&
          tasks is List &&
          tasks.whereType<Map>().any(
            (t) =>
                t['task'] == task &&
                t['provider'] == provider &&
                t['model'] == model,
          );
      final step2 = _applyStep(2, current: current, confirms: confirms);
      if (step2 == 0) return;
      if (step2 == 3) {
        throw const FormatException('Assignment read-back did not match');
      }
      setState(() {
        _tasks = (tasks as List).whereType<Map<String, dynamic>>().toList();
        _busy = false;
      });
      widget.onSavingChanged?.call(false);
    } on Exception {
      if (_applyStep(3, current: _isCurrent(generation)) == 0) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
      widget.onSavingChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan =
        _axmPlan(
          _axm(
            () => rust_axm.axmBuildPlan(
              busy: _busy,
              failed: _failed,
              enabled: widget.enabled,
            ),
          )?.map((slot) => slot.toInt()).toList(),
          4,
        ) ??
        [_busy, _failed, !_busy && widget.enabled, _busy || !widget.enabled];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.l10n.auxiliary_models,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(context.l10n.auxiliary_notice),
        if (plan[0]) const LinearProgressIndicator(),
        if (plan[1]) ...[
          Text(context.l10n.auxiliary_unavailable),
          TextButton(
            onPressed: plan[2] ? _load : null,
            child: Text(context.l10n.retry),
          ),
        ],
        for (final task in _tasks)
          _AuxiliaryTask(
            key: ValueKey<String>(task['task'] as String),
            task: task,
            models: _models,
            busy: plan[3],
            onApply: _apply,
          ),
      ],
    );
  }
}

class _AuxiliaryTask extends StatefulWidget {
  final Map<String, dynamic> task;
  final Map<String, List<String>> models;
  final bool busy;
  final Future<void> Function(String, String, String) onApply;
  const _AuxiliaryTask({
    required this.task,
    required this.models,
    required this.busy,
    required this.onApply,
    super.key,
  });
  @override
  State<_AuxiliaryTask> createState() => _AuxiliaryTaskState();
}

class _AuxiliaryTaskState extends State<_AuxiliaryTask> {
  late String _provider;
  late String _model;
  void _reset() {
    _provider = widget.task['provider'] is String
        ? widget.task['provider'] as String
        : 'auto';
    _model = widget.task['model'] is String
        ? widget.task['model'] as String
        : '';
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant _AuxiliaryTask oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.task, oldWidget.task)) _reset();
  }

  @override
  Widget build(BuildContext context) {
    final baseUrlNonempty = (widget.task['base_url'] ?? '') != '';
    final providerCustom = _provider == 'custom';
    final providerLocal = _provider == 'local';
    final providerAuto = _provider == 'auto';
    final modelEmpty = _model.isEmpty;
    final custom = baseUrlNonempty || providerCustom || providerLocal;
    final plan =
        _axmPlan(
          _axm(
            () => rust_axm.axmTaskPlan(
              baseUrlNonempty: baseUrlNonempty,
              providerCustom: providerCustom,
              providerLocal: providerLocal,
              providerAuto: providerAuto,
              modelEmpty: modelEmpty,
              busy: widget.busy,
            ),
          )?.map((slot) => slot.toInt()).toList(),
          5,
        ) ??
        [
          custom,
          !custom && !providerAuto,
          !custom && (widget.busy || (!providerAuto && modelEmpty)),
          !custom && widget.busy,
          !custom && !modelEmpty,
        ];
    final providers = <String>{
      'auto',
      ...widget.models.keys,
      _provider,
    }.toList();
    final models = <String>{
      ...widget.models[_provider] ?? [],
      if (_model.isNotEmpty) _model,
    }.toList();
    // Unsupported custom endpoints remain read-only; changing a dropdown must
    // not silently clear a stored endpoint or select an arbitrary catalogue model.
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.task['label'] is String
                  ? widget.task['label'] as String
                  : widget.task['task'] as String,
            ),
            Text('${widget.task['provider']} / ${widget.task['model']}'),
            if (plan[0])
              Text(context.l10n.auxiliary_notice)
            else ...[
              DropdownButtonFormField<String>(
                key: ValueKey('provider:$_provider'),
                initialValue: _provider,
                isExpanded: true,
                decoration: InputDecoration(labelText: context.l10n.provider),
                items: providers
                    .map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(
                          p == 'auto' ? context.l10n.auxiliary_inherit : p,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: plan[3]
                    ? null
                    : (p) {
                        if (p != null) {
                          setState(() {
                            _provider = p;
                            _model = '';
                          });
                        }
                      },
              ),
              if (plan[1])
                DropdownButtonFormField<String>(
                  key: ValueKey('model:$_provider:$_model'),
                  initialValue: _model.isNotEmpty ? _model : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.l10n.model),
                  items: models
                      .map(
                        (m) => DropdownMenuItem(
                          value: m,
                          child: Text(m, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: plan[3]
                      ? null
                      : (m) {
                          if (m != null) setState(() => _model = m);
                        },
                ),
              FilledButton(
                onPressed: plan[2]
                    ? null
                    : () => widget.onApply(
                        widget.task['task'] as String,
                        _provider,
                        _model,
                      ),
                child: Text(context.l10n.save),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
