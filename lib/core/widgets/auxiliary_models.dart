import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../services/connection_manager.dart';
import '../../src/rust/api/auxiliary_models.dart' as rust_auxm;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _auxmBool(bool Function() c, bool Function() f) {
  try { return c(); } catch (_) { _noteAuxm(); return f(); }
}
int _auxmInt(int Function() c, int Function() f) {
  try { return c(); } catch (_) { _noteAuxm(); return f(); }
}
bool _auxmInit = false;
void _noteAuxm() {
  if (!_auxmInit) { _auxmInit = true; RustLib.init().catchError((_) {}); }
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AuxiliaryModels oldWidget) {
    super.didUpdateWidget(oldWidget);
    final updateCode = _auxmInt(() => rust_auxm.auxmUpdateCode(clientNotIdentical: !identical(oldWidget.client, widget.client), authorityNeq: oldWidget.authorityToken != widget.authorityToken, refreshNeq: oldWidget.refreshToken != widget.refreshToken), () => (!identical(oldWidget.client, widget.client) || oldWidget.authorityToken != widget.authorityToken) ? 2 : (oldWidget.refreshToken != widget.refreshToken ? 1 : 0));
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
      if (_auxmBool(() => rust_auxm.auxmStale(mounted: mounted, generationEq: generation == _generation), () => !mounted || generation != _generation)) return;
      final tasks = data[0]['tasks'];
      final providers = data[1]['providers'];
      if (_auxmBool(() => rust_auxm.auxmLoadPayloadInvalid(tasksIsList: tasks is List, providersIsList: providers is List), () => tasks is! List || providers is! List)) {
        throw const FormatException('Invalid auxiliary model options');
      }
      final models = <String, List<String>>{};
      for (final provider in providers.whereType<Map>()) {
        final slug = provider['slug'] ?? provider['id'];
        final raw = provider['models'];
        if (_auxmBool(() => rust_auxm.auxmProviderSkip(slugIsString: slug is String, modelsIsList: raw is List, slugIsAuto: slug == 'auto', slugIsCustom: slug == 'custom', slugIsLocal: slug == 'local', userDefinedTrue: provider['is_user_defined'] == true, apiUrlNonempty: (provider['api_url'] ?? '') != '', baseUrlNonempty: provider['base_url'] != null && provider['base_url'] != ''), () => slug is! String || raw is! List || slug == 'auto' || slug == 'custom' || slug == 'local' || provider['is_user_defined'] == true || (provider['api_url'] ?? '') != '' || provider['base_url'] != null && provider['base_url'] != '')) {
          continue;
        }
        final ids = raw
            .map(
              (m) => _auxmInt(() => rust_auxm.auxmModelEntryCode(entryIsString: m is String, entryIsMap: m is Map), () => m is String ? 0 : m is Map ? 1 : 2) == 0
                  ? m
                  : _auxmInt(() => rust_auxm.auxmModelEntryCode(entryIsString: m is String, entryIsMap: m is Map), () => m is String ? 0 : m is Map ? 1 : 2) == 1
                  ? (m as Map)['id']
                  : null,
            )
            .whereType<String>()
            .where((id) => _auxmBool(() => rust_auxm.auxmModelIdKeep(idIsString: true, idNotEmpty: id.isNotEmpty), () => id.isNotEmpty))
            .toSet()
            .toList();
        if (_auxmBool(() => rust_auxm.auxmProviderStore(idsCount: ids.length), () => ids.isNotEmpty)) models[slug] = ids;
      }
      setState(() {
        _tasks = tasks
            .whereType<Map<String, dynamic>>()
            .where(
              (t) => _auxmBool(() => rust_auxm.auxmTaskKeepLoad(taskIsString: t['task'] is String, taskNotEmpty: t['task'] is String && (t['task'] as String).isNotEmpty), () => t['task'] is String && (t['task'] as String).isNotEmpty),
            )
            .toList();
        _models = models;
        _busy = false;
      });
    } on Exception {
      if (_auxmBool(() => rust_auxm.auxmStale(mounted: mounted, generationEq: generation == _generation), () => !mounted || generation != _generation)) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  Future<void> _apply(String task, String provider, String model) async {
    if (_auxmBool(() => rust_auxm.auxmBusyOrDisabled(busy: _busy, enabled: widget.enabled), () => _busy || !widget.enabled)) return;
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
      if (_auxmBool(() => rust_auxm.auxmStale(mounted: mounted, generationEq: generation == _generation), () => !mounted || generation != _generation)) return;
      if (_auxmBool(() => rust_auxm.auxmNotConfirmed(okIsTrue: result['ok'] == true), () => result['ok'] != true)) {
        throw const FormatException('Assignment not confirmed');
      }
      final data = await client.getAuxiliaryModels();
      if (_auxmBool(() => rust_auxm.auxmStale(mounted: mounted, generationEq: generation == _generation), () => !mounted || generation != _generation)) return;
      final tasks = data['tasks'];
      if (_auxmBool(() => rust_auxm.auxmReadbackMismatch(tasksIsList: tasks is List, anyMatch: tasks is List && tasks.whereType<Map>().any((t) => t['task'] == task && t['provider'] == provider && t['model'] == model)), () => tasks is! List || !tasks.whereType<Map>().any((t) => t['task'] == task && t['provider'] == provider && t['model'] == model))) {
        throw const FormatException('Assignment read-back did not match');
      }
      setState(() {
        _tasks = tasks.whereType<Map<String, dynamic>>().toList();
        _busy = false;
      });
      widget.onSavingChanged?.call(false);
    } on Exception {
      if (_auxmBool(() => rust_auxm.auxmStale(mounted: mounted, generationEq: generation == _generation), () => !mounted || generation != _generation)) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
      widget.onSavingChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        context.l10n.auxiliary_models,
        style: Theme.of(context).textTheme.titleSmall,
      ),
      Text(context.l10n.auxiliary_notice),
      if (_auxmBool(() => rust_auxm.auxmBusyVisible(busy: _busy), () => _busy)) const LinearProgressIndicator(),
      if (_auxmBool(() => rust_auxm.auxmFailedVisible(failed: _failed), () => _failed)) ...[
        Text(context.l10n.auxiliary_unavailable),
        TextButton(
          onPressed: _auxmBool(() => rust_auxm.auxmBusyOrDisabled(busy: _busy, enabled: widget.enabled), () => _busy || !widget.enabled) ? null : _load,
          child: Text(context.l10n.retry),
        ),
      ],
      for (final task in _tasks)
        _AuxiliaryTask(
          key: ValueKey<String>(task['task'] as String),
          task: task,
          models: _models,
          busy: _auxmBool(() => rust_auxm.auxmBusyOrDisabled(busy: _busy, enabled: widget.enabled), () => _busy || !widget.enabled),
          onApply: _apply,
        ),
    ],
  );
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
    _provider = _auxmInt(() => rust_auxm.auxmProviderSourceCode(providerIsString: widget.task['provider'] is String), () => widget.task['provider'] is String ? 0 : 1) == 0
        ? widget.task['provider'] as String
        : 'auto';
    _model = _auxmInt(() => rust_auxm.auxmModelSourceCode(modelIsString: widget.task['model'] is String), () => widget.task['model'] is String ? 0 : 1) == 0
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
    if (_auxmBool(() => rust_auxm.auxmResetNeeded(taskIdentical: identical(widget.task, oldWidget.task)), () => !identical(widget.task, oldWidget.task))) _reset();
  }

  @override
  Widget build(BuildContext context) {
    final custom = _auxmBool(() => rust_auxm.auxmCustom(baseUrlNonempty: (widget.task['base_url'] ?? '') != '', providerIsCustom: _provider == 'custom', providerIsLocal: _provider == 'local'), () => (widget.task['base_url'] ?? '') != '' || _provider == 'custom' || _provider == 'local');
    final providers = <String>{
      'auto',
      ...widget.models.keys,
      _provider,
    }.toList();
    final models = <String>{
      ...widget.models[_provider] ?? [],
      if (_auxmBool(() => rust_auxm.auxmIncludeCurrentModel(modelNotEmpty: _model.isNotEmpty), () => _model.isNotEmpty)) _model,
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
              _auxmInt(() => rust_auxm.auxmLabelCode(labelIsString: widget.task['label'] is String), () => widget.task['label'] is String ? 0 : 1) == 0
                  ? widget.task['label'] as String
                  : widget.task['task'] as String,
            ),
            Text('${widget.task['provider']} / ${widget.task['model']}'),
            if (custom)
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
                          _auxmBool(() => rust_auxm.auxmProviderAuto(providerIsAuto: p == 'auto'), () => p == 'auto') ? context.l10n.auxiliary_inherit : p,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _auxmBool(() => rust_auxm.auxmDropdownDisabled(busy: widget.busy), () => widget.busy)
                    ? null
                    : (p) {
                        if (_auxmBool(() => rust_auxm.auxmProviderChangeAccepted(valueNotNull: p != null), () => p != null)) {
                          setState(() {
                            _provider = p!;
                            _model = '';
                          });
                        }
                      },
              ),
              if (!_auxmBool(() => rust_auxm.auxmProviderAuto(providerIsAuto: _provider == 'auto'), () => _provider == 'auto'))
                DropdownButtonFormField<String>(
                  key: ValueKey('model:$_provider:$_model'),
                  initialValue: _auxmInt(() => rust_auxm.auxmModelInitialCode(modelNotEmpty: _model.isNotEmpty), () => _model.isNotEmpty ? 0 : 1) == 0 ? _model : null,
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
                  onChanged: _auxmBool(() => rust_auxm.auxmDropdownDisabled(busy: widget.busy), () => widget.busy)
                      ? null
                      : (m) {
                          if (_auxmBool(() => rust_auxm.auxmModelChangeAccepted(valueNotNull: m != null), () => m != null)) setState(() => _model = m!);
                        },
                ),
              FilledButton(
                onPressed:
                    _auxmBool(() => rust_auxm.auxmSaveDisabled(busy: widget.busy, providerIsAuto: _provider == 'auto', modelIsEmpty: _model.isEmpty), () => widget.busy || (_provider != 'auto' && _model.isEmpty))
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
