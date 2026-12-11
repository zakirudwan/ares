import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../models/fallback_config.dart';
import '../services/connection_manager.dart';

import '../../src/rust/api/fallback_models.dart' as rust_fbm;
import '../../src/rust/api/fallback_speed.dart' as rust_fs;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustFsInitStarted = false;
void _rustFsFallbackInit() {
  if (_rustFsInitStarted) return;
  _rustFsInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

T? _rustFs<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    _rustFsFallbackInit();
    return null;
  }
}

/// Draft-only editor. Saving replaces the complete ordered primary chain after
/// validation; legacy fallbacks remain separately visible and untouched.
class FallbackModels extends StatefulWidget {
  final DashboardClient client;
  final bool enabled;
  final int refreshToken;
  final int authorityToken;
  final ValueChanged<bool>? onSavingChanged;
  const FallbackModels({
    required this.client,
    this.enabled = true,
    this.refreshToken = 0,
    this.authorityToken = 0,
    this.onSavingChanged,
    super.key,
  });
  @override
  State<FallbackModels> createState() => _FallbackModelsState();
}

class _FallbackModelsState extends State<FallbackModels> {
  FallbackConfig? _config;
  List<FallbackEntry> _rows = [];
  Map<String, List<String>> _models = {};
  bool _loading = true;
  bool _optionsLoading = true;
  bool _loadFailed = false;
  bool _optionsFailed = false;
  bool _saveFailed = false;
  bool _saved = false;
  bool _saving = false;
  int _generation = 0;
  int _configRequest = 0;
  int _optionsRequest = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant FallbackModels oldWidget) {
    super.didUpdateWidget(oldWidget);
    final update =
        _rustFs(
          () => rust_fs.fallbackUpdateCode(
            clientSame: identical(oldWidget.client, widget.client),
            authoritySame: oldWidget.authorityToken == widget.authorityToken,
            refreshSame: oldWidget.refreshToken == widget.refreshToken,
            saving: _saving,
          ),
        ) ??
        (!identical(oldWidget.client, widget.client) ||
                oldWidget.authorityToken != widget.authorityToken
            ? 1
            : oldWidget.refreshToken != widget.refreshToken && !_saving
            ? 2
            : 0);
    if (update == 1) {
      _generation++;
      _config = null;
      _rows = [];
      _models = {};
      _saving = false;
      _reload();
    } else if (update == 2) {
      _reload();
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  bool get _editable {
    final code = _rustFs(
      () => rust_fs.fallbackEditableCode(
        enabled: widget.enabled,
        loading: _loading,
        saving: _saving,
        hasConfig: _config != null,
      ),
    );
    if (code != null) return code == 1;
    return widget.enabled && !_loading && !_saving && _config != null;
  }

  bool _current(int generation) {
    final code = _rustFs(
      () => rust_fs.fallbackCurrentCode(
        mounted: mounted,
        generation: generation,
        current: _generation,
      ),
    );
    if (code != null) return code == 1;
    return mounted && generation == _generation;
  }

  bool _requestCurrent(int generation, int request, int currentRequest) {
    final code = _rustFs(
      () => rust_fbm
          .fbmRequestCode(
            mounted: mounted,
            generation: generation,
            currentGeneration: _generation,
            request: request,
            currentRequest: currentRequest,
          )
          .toInt(),
    );
    if (code == 0 || code == 1) return code == 1;
    return mounted && generation == _generation && request == currentRequest;
  }

  int _saveStep(
    int phase,
    int generation, {
    bool accepted = false,
    bool confirms = false,
  }) {
    final current = _current(generation);
    final code = _rustFs(
      () => rust_fbm
          .fbmSaveStepCode(
            phase: phase,
            current: current,
            accepted: accepted,
            confirms: confirms,
          )
          .toInt(),
    );
    if (code != null && code >= 0 && code <= 6) return code;
    return switch (phase) {
      1 =>
        !current
            ? 0
            : !accepted
            ? 2
            : 1,
      2 =>
        !current
            ? 0
            : !confirms
            ? 3
            : 4,
      3 => current ? 5 : 0,
      _ => current ? 6 : 0,
    };
  }

  void _reload() {
    _loadConfig();
    _loadOptions();
  }

  Future<void> _loadConfig() async {
    if (_saving) return;
    final generation = _generation;
    final request = ++_configRequest;
    final client = widget.client;
    setState(() {
      _loading = true;
      _loadFailed = false;
      _saveFailed = false;
      _saved = false;
    });
    try {
      final config = await client.getFallbackConfig();
      if (!_requestCurrent(generation, request, _configRequest)) return;
      setState(() {
        _config = config;
        _rows = config.entries.toList();
        _loading = false;
      });
    } catch (_) {
      if (!_requestCurrent(generation, request, _configRequest)) return;
      setState(() {
        // Malformed persisted input must not leave a partially writable chain.
        _config = null;
        _rows = [];
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  Future<void> _loadOptions() async {
    if (_saving) return;
    final generation = _generation;
    final request = ++_optionsRequest;
    final client = widget.client;
    setState(() {
      _optionsLoading = true;
      _optionsFailed = false;
    });
    try {
      final data = await client.getModelOptions();
      if (!_requestCurrent(generation, request, _optionsRequest)) return;
      final providers = data['providers'];
      if (providers is! List) throw const FormatException('Missing discovery');
      final models = <String, List<String>>{};
      for (final provider in providers.whereType<Map>()) {
        final slug = provider['slug'] ?? provider['id'];
        final raw = provider['models'];
        final keep =
            _rustFs(
              () => rust_fbm
                  .fbmProviderKeepCode(
                    slugIsString: slug is String,
                    slugNonempty: slug is String && slug.isNotEmpty,
                    slugExcluded:
                        slug is String &&
                        {'auto', 'custom', 'local'}.contains(slug),
                    rawIsList: raw is List,
                    userDefined: provider['is_user_defined'] == true,
                    apiUrlBlocks: (provider['api_url'] ?? '') != '',
                    baseUrlBlocks: (provider['base_url'] ?? '') != '',
                  )
                  .toInt(),
            ) ??
            (slug is String &&
                    slug.isNotEmpty &&
                    raw is List &&
                    !{'auto', 'custom', 'local'}.contains(slug) &&
                    provider['is_user_defined'] != true &&
                    (provider['api_url'] ?? '') == '' &&
                    (provider['base_url'] ?? '') == ''
                ? 1
                : 0);
        final keepCode = keep == 0 || keep == 1
            ? keep
            : (slug is String &&
                      slug.isNotEmpty &&
                      raw is List &&
                      !{'auto', 'custom', 'local'}.contains(slug) &&
                      provider['is_user_defined'] != true &&
                      (provider['api_url'] ?? '') == '' &&
                      (provider['base_url'] ?? '') == ''
                  ? 1
                  : 0);
        if (keepCode != 1) {
          continue;
        }
        final rawList = raw as List;
        final extracted = rawList
            .map(
              (m) => m is String
                  ? m
                  : m is Map
                  ? m['id']
                  : null,
            )
            .toList();
        final seenIds = <String>{};
        final firstOccurrence = [
          for (final m in extracted)
            m is String && m.trim().isNotEmpty ? seenIds.add(m) : false,
        ];
        final idsPlan = _rustFs(
          () => rust_fbm
              .fbmModelIdsPlan(
                present: [for (final m in extracted) m is String],
                trimNonempty: [
                  for (final m in extracted) m is String && m.trim().isNotEmpty,
                ],
                firstOccurrence: firstOccurrence,
              )
              .map((index) => index.toInt())
              .toList(),
        );
        var planValid = idsPlan != null && idsPlan.length <= extracted.length;
        if (planValid) {
          var previous = -1;
          for (final index in idsPlan) {
            if (index <= previous || index >= extracted.length) {
              planValid = false;
              break;
            }
            previous = index;
          }
        }
        final ids = planValid
            ? [for (final index in idsPlan!) extracted[index] as String]
            : extracted
                  .whereType<String>()
                  .where((m) => m.trim().isNotEmpty)
                  .toSet()
                  .toList();
        if (ids.isNotEmpty) models[slug] = ids;
      }
      if (models.isEmpty) {
        throw const FormatException('No standard model options');
      }
      setState(() {
        _models = models;
        _optionsLoading = false;
      });
    } catch (_) {
      if (!_requestCurrent(generation, request, _optionsRequest)) return;
      setState(() {
        _models = {};
        _optionsLoading = false;
        _optionsFailed = true;
      });
    }
  }

  void _edit(VoidCallback change) {
    if (!_editable) return;
    setState(() {
      change();
      _saveFailed = false;
      _saved = false;
    });
  }

  Future<void> _save() async {
    final saveGate =
        _rustFs(
          () => rust_fs.fallbackSaveCode(
            editable: _editable,
            optionsLoading: _optionsLoading,
            anyIncomplete: _rows.any((e) => !e.complete),
          ),
        ) ??
        (!_editable || _optionsLoading || _rows.any((e) => !e.complete)
            ? 0
            : 1);
    if (saveGate != 1) return;
    final generation = _generation;
    final client = widget.client;
    final before = _config!;
    final expected = List<FallbackEntry>.of(_rows);
    setState(() {
      _saving = true;
      _saveFailed = false;
      _saved = false;
    });
    widget.onSavingChanged?.call(true);
    try {
      final accepted = await client.setFallbackProviders(expected);
      final afterSet = _saveStep(1, generation, accepted: accepted);
      if (afterSet == 0) return;
      if (afterSet == 2) {
        throw const FormatException('Fallback save rejected');
      }
      final actual = await client.getFallbackConfig();
      // confirms (deep-equal over secret-bearing maps) is evaluated
      // only here, after accepted + current, exactly as before: the
      // phase-2 step re-checks currency, so guard the evaluation.
      final confirms = _current(generation)
          ? actual.confirms(expected, before)
          : false;
      final afterReadback = _saveStep(2, generation, confirms: confirms);
      if (afterReadback == 0) return;
      if (afterReadback == 3) {
        throw const FormatException('Fallback readback mismatch');
      }
      setState(() {
        _config = actual;
        _rows = actual.entries.toList();
        _saving = false;
        _saved = true;
      });
    } catch (_) {
      if (_saveStep(3, generation) == 0) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
    }
    if (_saveStep(4, generation) == 6) widget.onSavingChanged?.call(false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final editor = _config != null && !_loading;
    final buildPlan = _rustFs(
      () => rust_fbm
          .fbmBuildPlan(
            loading: _loading,
            saving: _saving,
            loadFailed: _loadFailed,
            hasConfig: _config != null,
            optionsLoading: _optionsLoading,
            optionsFailed: _optionsFailed,
            rowsEmpty: _rows.isEmpty,
            anyIncomplete: editor && _rows.any((e) => !e.complete),
            saveFailed: _saveFailed,
            saved: _saved,
            legacyNonempty: editor && _config!.legacyEntries.isNotEmpty,
          )
          .map((slot) => slot.toInt())
          .toList(),
    );
    final plan =
        buildPlan != null &&
            buildPlan.length == 10 &&
            buildPlan.every((slot) => slot == 0 || slot == 1)
        ? buildPlan
        : [
            _loading || _saving ? 1 : 0,
            _loadFailed ? 1 : 0,
            editor ? 1 : 0,
            editor && _optionsLoading ? 1 : 0,
            editor && _optionsFailed ? 1 : 0,
            editor && _rows.isEmpty ? 1 : 0,
            editor && _rows.any((e) => !e.complete) ? 1 : 0,
            editor && _saveFailed ? 1 : 0,
            editor && _saved ? 1 : 0,
            editor && _config!.legacyEntries.isNotEmpty ? 1 : 0,
          ];
    return Column(
      key: const ValueKey('fallback-editor'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.fallback_title,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text(l10n.fallback_notice),
        if (plan[0] == 1) const LinearProgressIndicator(),
        if (plan[1] == 1) ...[
          Text(l10n.fallback_unavailable),
          TextButton(
            key: const ValueKey('fallback-retry'),
            onPressed:
                (_rustFs(
                          () => rust_fs.fallbackRetryCode(
                            enabled: widget.enabled,
                            saving: _saving,
                          ),
                        ) ??
                        (widget.enabled && !_saving ? 1 : 0)) ==
                    1
                ? _loadConfig
                : null,
            child: Text(l10n.retry),
          ),
        ],
        if (plan[2] == 1) ...[
          if (plan[3] == 1) const LinearProgressIndicator(),
          if (plan[4] == 1) ...[
            Text(l10n.fallback_discovery_unavailable),
            TextButton(
              key: const ValueKey('fallback-discovery-retry'),
              onPressed: _editable ? _loadOptions : null,
              child: Text(l10n.retry),
            ),
          ],
          if (plan[5] == 1) Text(l10n.fallback_empty),
          for (var i = 0; i < _rows.length; i++) _row(i),
          if (plan[6] == 1) Text(l10n.fallback_incomplete),
          OutlinedButton.icon(
            key: const ValueKey('fallback-add'),
            onPressed: _editable
                ? () => _edit(() => _rows.add(FallbackEntry.blank()))
                : null,
            icon: const Icon(Icons.add),
            label: Text(l10n.fallback_add),
          ),
          FilledButton.icon(
            key: const ValueKey('fallback-save'),
            onPressed:
                (_rustFs(
                          () => rust_fs.fallbackSaveButtonCode(
                            editable: _editable,
                            optionsLoading: _optionsLoading,
                            allComplete: _rows.every((e) => e.complete),
                          ),
                        ) ??
                        (_editable &&
                                !_optionsLoading &&
                                _rows.every((e) => e.complete)
                            ? 1
                            : 0)) ==
                    1
                ? _save
                : null,
            icon: const Icon(Icons.save_outlined),
            label: Text(l10n.fallback_save),
          ),
          if (plan[7] == 1) Text(l10n.fallback_save_failed),
          if (plan[8] == 1) Text(l10n.fallback_saved),
          if (plan[9] == 1) ...[
            const SizedBox(height: 12),
            Text(
              l10n.fallback_legacy_title,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(l10n.fallback_legacy_notice),
            for (final entry in _config!.legacyEntries)
              Text('${entry.provider} / ${entry.model}'),
          ],
        ],
      ],
    );
  }

  Widget _row(int index) {
    final entry = _rows[index];
    final l10n = context.l10n;
    final rowPlan = _rustFs(
      () => rust_fs.fallbackRowPlan(
        hasMetadata: entry.hasMetadata,
        providerNonempty: entry.provider.isNotEmpty,
        providerKnown: _models.containsKey(entry.provider),
        editable: _editable,
        optionsLoading: _optionsLoading,
        optionsFailed: _optionsFailed,
      ),
    );
    final readOnly = rowPlan != null
        ? rowPlan[0] == 1
        : entry.hasMetadata ||
              (entry.provider.isNotEmpty &&
                  !_models.containsKey(entry.provider));
    final pick = rowPlan != null
        ? rowPlan[1] == 1
        : _editable && !_optionsLoading && !_optionsFailed && !readOnly;
    final providers = <String>{
      ..._models.keys,
      if (entry.provider.isNotEmpty) entry.provider,
    };
    final models = <String>{
      ...?_models[entry.provider],
      if (entry.model.isNotEmpty) entry.model,
    };
    final movePlan = _rustFs(
      () => rust_fs.fallbackMovePlan(
        editable: _editable,
        index: index,
        length: _rows.length,
      ),
    );
    final canUp = movePlan != null ? movePlan[0] == 1 : _editable && index > 0;
    final canDown = movePlan != null
        ? movePlan[1] == 1
        : _editable && index < _rows.length - 1;
    final canDelete = movePlan != null ? movePlan[2] == 1 : _editable;
    return Card(
      key: ValueKey('fallback-row-$index'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.fallback_priority('${index + 1}')),
            if (readOnly) ...[
              Text('${entry.provider} / ${entry.model}'),
              Text(l10n.fallback_routing_read_only),
            ] else ...[
              DropdownButtonFormField<String>(
                key: ValueKey('fallback-provider-$index:${entry.provider}'),
                initialValue: entry.provider.isEmpty ? null : entry.provider,
                isExpanded: true,
                decoration: InputDecoration(labelText: l10n.provider),
                items: providers
                    .map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(p, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: pick
                    ? (p) {
                        if (p != null) {
                          _edit(() => _rows[index] = entry.select(p, ''));
                        }
                      }
                    : null,
              ),
              DropdownButtonFormField<String>(
                key: ValueKey(
                  'fallback-model-$index:${entry.provider}:${entry.model}',
                ),
                initialValue: entry.model.isEmpty ? null : entry.model,
                isExpanded: true,
                decoration: InputDecoration(labelText: l10n.model),
                items: models
                    .map(
                      (m) => DropdownMenuItem(
                        value: m,
                        child: Text(m, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: pick && entry.provider.isNotEmpty
                    ? (m) {
                        if (m != null) {
                          _edit(
                            () =>
                                _rows[index] = entry.select(entry.provider, m),
                          );
                        }
                      }
                    : null,
              ),
            ],
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                IconButton(
                  key: ValueKey('fallback-up-$index'),
                  tooltip: l10n.fallback_move_up,
                  onPressed: canUp
                      ? () => _edit(() {
                          _rows.removeAt(index);
                          _rows.insert(index - 1, entry);
                        })
                      : null,
                  icon: const Icon(Icons.arrow_upward),
                ),
                IconButton(
                  key: ValueKey('fallback-down-$index'),
                  tooltip: l10n.fallback_move_down,
                  onPressed: canDown
                      ? () => _edit(() {
                          _rows.removeAt(index);
                          _rows.insert(index + 1, entry);
                        })
                      : null,
                  icon: const Icon(Icons.arrow_downward),
                ),
                IconButton(
                  key: ValueKey('fallback-delete-$index'),
                  tooltip: l10n.delete,
                  onPressed: canDelete
                      ? () => _edit(() => _rows.removeAt(index))
                      : null,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
