import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/workspace_strings.dart';

import '../services/connection_manager.dart';
import '../services/remote_workspace.dart';
import '../../src/rust/api/memory_graph.dart' as rust_mg;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _mgBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteMg();
    return f();
  }
}

int _mgInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteMg();
    return f();
  }
}

double _mgDouble(double Function() c, double Function() f) {
  try {
    return c();
  } catch (_) {
    _noteMg();
    return f();
  }
}

bool _mgInit = false;
void _noteMg() {
  if (!_mgInit) {
    _mgInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// Timeline of learned skills and memories, with edits on the bound profile.
class MemoryGraphScreen extends StatefulWidget {
  const MemoryGraphScreen({
    super.key,
    required this.owner,
    required this.route,
    required this.connection,
  });

  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final SavedConnection connection;

  @override
  State<MemoryGraphScreen> createState() => _MemoryGraphScreenState();
}

class _MemoryGraphScreenState extends State<MemoryGraphScreen> {
  WorkspacePane? _pane;
  WorkspaceTarget? _target;
  MemoryGraph? _graph;
  MemoryLayerStatus? _layers;
  MemoryProviderConfig? _provider;
  var _layout = const MemoryLayout(
    zoom: 1,
    playback: 1000,
    kind: 'all',
    pinnedOnly: false,
  );
  final _filter = TextEditingController();
  final _code = TextEditingController();
  final _providerValues = <String, TextEditingController>{};
  var _busy = false;
  Object? _error;
  Timer? _play;

  @override
  void initState() {
    super.initState();
    _code.text = _layout.encode();
    _open();
  }

  @override
  void dispose() {
    _play?.cancel();
    _filter.dispose();
    _code.dispose();
    for (final controller in _providerValues.values) {
      controller.dispose();
    }
    _pane?.close();
    super.dispose();
  }

  Future<WorkspaceTarget> _bound() async {
    final current = _target;
    if (_mgBool(
      () => rust_mg.mgBoundReuse(
        hasTarget: current != null,
        isCurrent: current?.isCurrent ?? false,
      ),
      () => current != null && current.isCurrent,
    )) {
      return current!;
    }
    _pane?.close();
    final pane = _pane = widget.owner.pane();
    final target = await pane.bind(widget.route);
    _target = target;
    return target;
  }

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final target = await _bound();
      final graph = await target.memoryGraph();
      final layers = await target.memoryLayers();
      if (!mounted) return;
      setState(() {
        _graph = graph;
        _layers = layers;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<MemoryGraphNode> get _visible {
    final graph = _graph;
    if (graph == null) return const [];
    final stamps = [
      for (final node in graph.nodes)
        if (node.timestamp != null) node.timestamp!,
    ];
    final min = _mgInt(
      () => rust_mg.mgStampBound(
        empty: stamps.isEmpty,
        extreme: stamps.isEmpty ? 0 : stamps.reduce((a, b) => a < b ? a : b),
      ),
      () => stamps.isEmpty ? 0 : stamps.reduce((a, b) => a < b ? a : b),
    );
    final max = _mgInt(
      () => rust_mg.mgStampBound(
        empty: stamps.isEmpty,
        extreme: stamps.isEmpty ? 0 : stamps.reduce((a, b) => a > b ? a : b),
      ),
      () => stamps.isEmpty ? 0 : stamps.reduce((a, b) => a > b ? a : b),
    );
    final cutoff = _mgInt(
      () => rust_mg.mgCutoff(min: min, max: max, playback: _layout.playback),
      () => min + ((max - min) * _layout.playback / 1000).round(),
    );
    final query = _filter.text.trim().toLowerCase();
    return [
      for (final node in graph.nodes)
        if (_mgBool(
          () => rust_mg.mgNodeVisible(
            layoutAll: _layout.kind == 'all',
            kindEq: node.kind == _layout.kind,
            pinnedOnly: _layout.pinnedOnly,
            nodePinned: node.pinned,
            hasTs: node.timestamp != null,
            tsLeCutoff: node.timestamp != null && node.timestamp! <= cutoff,
            queryEmpty: query.isEmpty,
            labelMatch: node.label.toLowerCase().contains(query),
            categoryMatch: node.category.toLowerCase().contains(query),
          ),
          () =>
              (_layout.kind == 'all' || node.kind == _layout.kind) &&
              (!_layout.pinnedOnly || node.pinned) &&
              (node.timestamp == null || node.timestamp! <= cutoff) &&
              (query.isEmpty ||
                  node.label.toLowerCase().contains(query) ||
                  node.category.toLowerCase().contains(query)),
        ))
          node,
    ];
  }

  void _setLayout(MemoryLayout layout) {
    setState(() {
      _layout = layout;
      _code.text = layout.encode();
    });
  }

  void _playTimeline() {
    _play?.cancel();
    _play = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (_mgBool(
        () => rust_mg.mgPlayTickCancel(
          mounted: mounted,
          playback: _layout.playback,
        ),
        () => !mounted || _layout.playback >= 1000,
      )) {
        timer.cancel();
        return;
      }
      _setLayout(
        MemoryLayout(
          zoom: _layout.zoom,
          playback: _mgInt(
            () => rust_mg.mgPlaybackNext(playback: _layout.playback),
            () => (_layout.playback + 50).clamp(0, 1000),
          ),
          kind: _layout.kind,
          pinnedOnly: _layout.pinnedOnly,
        ),
      );
    });
  }

  Future<void> _edit(MemoryGraphNode node) async {
    final target = _target;
    if (_mgInt(
          () => rust_mg.mgPresentCode(has: target != null),
          () => target != null ? 1 : 0,
        ) ==
        0) {
      return;
    }
    final MemoryNodeDetail detail;
    try {
      detail = await target!.memoryNode(node.id);
    } on WorkspaceException catch (error) {
      if (_mgInt(
            () => rust_mg.mgErrorCode(isWorkspace: true, isFormat: false),
            () => 0,
          ) ==
          0) {
        if (mounted) setState(() => _error = error);
      }
      return;
    } on FormatException catch (error) {
      if (_mgInt(
            () => rust_mg.mgErrorCode(isWorkspace: false, isFormat: true),
            () => 1,
          ) ==
          1) {
        if (mounted) setState(() => _error = error);
      }
      return;
    }
    if (!mounted) return;
    final controller = TextEditingController(text: detail.content);
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          context.sharedL10n.release_core_memory_graph_screen_edit(
            (detail.label).toString(),
          ),
        ),
        content: TextField(
          controller: controller,
          maxLines: 8,
          decoration: InputDecoration(
            labelText:
                context.sharedL10n.release_core_memory_graph_screen_content,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.sharedL10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.sharedL10n.save),
          ),
        ],
      ),
    );
    final content = controller.text;
    controller.dispose();
    if (!_mgBool(
      () => rust_mg.mgEditProceed(saveTrue: save == true, mounted: mounted),
      () => save == true && mounted,
    )) {
      return;
    }
    await _guard(() async {
      await (await _bound()).saveMemoryNode(node.id, content);
      await _open();
    });
  }

  Future<void> _remove(MemoryGraphNode node) async {
    final kindCode = _mgInt(
      () => rust_mg.mgKindCode(
        isSkill: node.kind == 'skill',
        isMemory: node.kind == 'memory',
      ),
      () => node.kind == 'skill'
          ? 0
          : node.kind == 'memory'
          ? 1
          : 2,
    );
    final verb = kindCode == 0
        ? context.sharedL10n.release_core_memory_graph_screen_archive_skill
        : context.sharedL10n.release_core_memory_graph_screen_delete_memory;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(verb),
        content: Text(
          kindCode == 0
              ? context.sharedL10n
                    .release_core_memory_graph_screen_archive_on_it_can_be_restored_on_the(
                      (node.label).toString(),
                      (widget.route.profile).toString(),
                    )
              : context.sharedL10n
                    .release_core_memory_graph_screen_delete_from_this_removes_that_memory(
                      (node.label).toString(),
                      (widget.route.profile).toString(),
                    ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.sharedL10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(verb),
          ),
        ],
      ),
    );
    if (!_mgBool(
      () => rust_mg.mgRemoveProceed(agreedTrue: agreed == true),
      () => agreed == true,
    )) {
      return;
    }
    await _guard(() async {
      await (await _bound()).removeMemoryNode(node.id);
      await _open();
    });
  }

  Future<void> _loadProvider(String name) async {
    await _guard(() async {
      final config = await (await _bound()).memoryProviderConfig(name);
      for (final controller in _providerValues.values) {
        controller.dispose();
      }
      _providerValues.clear();
      for (final field in config.fields) {
        _providerValues[field.key] = TextEditingController(
          text:
              _mgInt(
                    () => rust_mg.mgProviderInitialCode(
                      isSecret: field.kind == 'secret',
                    ),
                    () => field.kind == 'secret' ? 0 : 1,
                  ) ==
                  0
              ? ''
              : field.value,
        );
      }
      _provider = config;
    });
  }

  Future<void> _saveProvider() async {
    final config = _provider;
    if (config == null) return;
    final values = <String, String>{};
    for (final field in config.fields) {
      final text = _providerValues[field.key]?.text ?? '';
      // Unchanged fields stay stored. A blank must not clear, falsify or
      // default a value the user did not replace.
      if (_mgInt(
            () => rust_mg.mgProviderSaveCode(
              isSecret: field.kind == 'secret',
              textEmpty: text.isEmpty,
              textEqValue: text == field.value,
            ),
            () => field.kind == 'secret'
                ? (text.isNotEmpty ? 1 : 0)
                : (text == field.value || text.isEmpty ? 0 : 1),
          ) ==
          1) {
        values[field.key] = text;
      }
    }
    await _guard(() async {
      await (await _bound()).saveMemoryProvider(config.name, values);
    });
  }

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on WorkspaceException catch (error) {
      if (_mgInt(
            () => rust_mg.mgErrorCode(isWorkspace: true, isFormat: false),
            () => 0,
          ) ==
          0) {
        _error = error;
      }
    } on FormatException catch (error) {
      if (_mgInt(
            () => rust_mg.mgErrorCode(isWorkspace: false, isFormat: true),
            () => 1,
          ) ==
          1) {
        _error = error;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final layers = _layers;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.sharedL10n.release_core_more_pane_memory_graph),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            context.sharedL10n.release_core_memory_profile_summary(
              _mgBool(
                    () => rust_mg.mgProfileFallback(
                      hasProfile: widget.route.profile != null,
                    ),
                    () => widget.route.profile == null,
                  )
                  ? context.sharedL10n.release_core_memory_gateway_profile
                  : widget.route.profile!,
              widget.connection.label,
            ),
          ),
          if (_mgInt(
                () => rust_mg.mgPresentCode(has: _error != null),
                () => _error != null ? 1 : 0,
              ) ==
              1)
            Text(
              workspaceErrorText(context.sharedL10n, _error!),
              key: const Key('memory-error'),
            ),
          if (_mgInt(
                () => rust_mg.mgLayersCode(
                  hasLayers: layers != null,
                  activeEmpty: layers?.active.isEmpty ?? true,
                ),
                () => layers == null
                    ? 0
                    : layers.active.isEmpty
                    ? 1
                    : 2,
              ) !=
              0)
            Text(
              context.sharedL10n.release_core_memory_layers_summary(
                layers!.memoryBytes,
                layers.userBytes,
                _mgInt(
                          () => rust_mg.mgLayersCode(
                            hasLayers: true,
                            activeEmpty: layers.active.isEmpty,
                          ),
                          () => layers.active.isEmpty ? 1 : 2,
                        ) ==
                        1
                    ? context.sharedL10n.release_core_schedule_builtin
                    : layers.active,
              ),
              key: const Key('memory-layers'),
            ),
          TextField(
            key: const Key('memory-filter'),
            controller: _filter,
            decoration: InputDecoration(
              labelText:
                  context.sharedL10n.release_core_memory_graph_screen_filter,
            ),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final kind in ['all', 'skill', 'memory'])
                ChoiceChip(
                  label: Text(switch (kind) {
                    'all' => context.sharedL10n.release_core_memory_kind_all,
                    'skill' =>
                      context.sharedL10n.release_core_memory_kind_skill,
                    _ => context.sharedL10n.release_core_memory_kind_memory,
                  }),
                  selected: _mgBool(
                    () => rust_mg.mgChipSelected(eq: _layout.kind == kind),
                    () => _layout.kind == kind,
                  ),
                  onSelected: (_) => _setLayout(
                    MemoryLayout(
                      zoom: _layout.zoom,
                      playback: _layout.playback,
                      kind: kind,
                      pinnedOnly: _layout.pinnedOnly,
                    ),
                  ),
                ),
              FilterChip(
                label: Text(context.sharedL10n.pinned_chats),
                selected: _mgBool(
                  () => rust_mg.mgChipSelected(eq: _layout.pinnedOnly),
                  () => _layout.pinnedOnly,
                ),
                onSelected: (value) => _setLayout(
                  MemoryLayout(
                    zoom: _layout.zoom,
                    playback: _layout.playback,
                    kind: _layout.kind,
                    pinnedOnly: value,
                  ),
                ),
              ),
            ],
          ),
          Slider(
            key: const Key('memory-time'),
            value: _mgDouble(
              () => rust_mg.mgSliderValue(playback: _layout.playback),
              () => _layout.playback.toDouble(),
            ),
            max: 1000,
            label: context.sharedL10n.release_core_memory_graph_screen_timeline,
            onChanged: (value) => _setLayout(
              MemoryLayout(
                zoom: _layout.zoom,
                playback: value.round(),
                kind: _layout.kind,
                pinnedOnly: _layout.pinnedOnly,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                key: const Key('memory-play'),
                onPressed: _playTimeline,
                child: Text(
                  context
                      .sharedL10n
                      .release_core_memory_graph_screen_play_timeline,
                ),
              ),
              for (final zoom in MemoryLayout.zooms)
                ChoiceChip(
                  label: Text('${zoom}x'),
                  selected: _mgBool(
                    () => rust_mg.mgChipSelected(eq: _layout.zoom == zoom),
                    () => _layout.zoom == zoom,
                  ),
                  onSelected: (_) => _setLayout(
                    MemoryLayout(
                      zoom: zoom,
                      playback: _layout.playback,
                      kind: _layout.kind,
                      pinnedOnly: _layout.pinnedOnly,
                    ),
                  ),
                ),
            ],
          ),
          TextField(
            key: const Key('memory-layout-code'),
            controller: _code,
            decoration: InputDecoration(
              labelText: context
                  .sharedL10n
                  .release_core_memory_graph_screen_layout_code,
            ),
            onSubmitted: (value) {
              try {
                _setLayout(MemoryLayout.decode(value.trim()));
              } on FormatException catch (error) {
                setState(() => _error = error);
              }
            },
          ),
          Transform.scale(
            scale: _layout.zoom,
            alignment: Alignment.topLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final node in visible)
                  ListTile(
                    key: Key('memory-node-${node.id}'),
                    title: Text(node.label),
                    subtitle: Text(
                      '${_mgInt(() => rust_mg.mgKindCode(isSkill: node.kind == 'skill', isMemory: node.kind == 'memory'), () => node.kind == 'skill'
                                  ? 0
                                  : node.kind == 'memory'
                                  ? 1
                                  : 2) == 0
                          ? context.sharedL10n.release_core_memory_kind_skill
                          : _mgInt(() => rust_mg.mgKindCode(isSkill: node.kind == 'skill', isMemory: node.kind == 'memory'), () => node.kind == 'skill'
                                    ? 0
                                    : node.kind == 'memory'
                                    ? 1
                                    : 2) == 1
                          ? context.sharedL10n.release_core_memory_kind_memory
                          : node.kind} · ${node.category}',
                    ),
                    onTap:
                        _mgBool(
                          () => rust_mg.mgBusyDisabled(busy: _busy),
                          () => _busy,
                        )
                        ? null
                        : () => _edit(node),
                    trailing: IconButton(
                      key: Key('memory-remove-${node.id}'),
                      tooltip:
                          _mgInt(
                                () => rust_mg.mgKindCode(
                                  isSkill: node.kind == 'skill',
                                  isMemory: node.kind == 'memory',
                                ),
                                () => node.kind == 'skill'
                                    ? 0
                                    : node.kind == 'memory'
                                    ? 1
                                    : 2,
                              ) ==
                              0
                          ? context
                                .sharedL10n
                                .release_core_memory_graph_screen_archive_skill
                          : context
                                .sharedL10n
                                .release_core_memory_graph_screen_delete_memory,
                      onPressed:
                          _mgBool(
                            () => rust_mg.mgBusyDisabled(busy: _busy),
                            () => _busy,
                          )
                          ? null
                          : () => _remove(node),
                      icon: Icon(
                        _mgInt(
                                  () => rust_mg.mgKindCode(
                                    isSkill: node.kind == 'skill',
                                    isMemory: node.kind == 'memory',
                                  ),
                                  () => node.kind == 'skill'
                                      ? 0
                                      : node.kind == 'memory'
                                      ? 1
                                      : 2,
                                ) ==
                                0
                            ? Icons.archive_outlined
                            : Icons.delete_outline,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            context
                .sharedL10n
                .release_core_memory_graph_screen_external_memory_providers,
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final provider
                  in layers?.providers ?? const <MemoryProviderSummary>[])
                ActionChip(
                  label: Text('${provider.name} (${provider.status})'),
                  onPressed:
                      _mgBool(
                        () => rust_mg.mgBusyDisabled(busy: _busy),
                        () => _busy,
                      )
                      ? null
                      : () => _loadProvider(provider.name),
                ),
            ],
          ),
          if (_mgInt(
                () => rust_mg.mgPresentCode(has: _provider != null),
                () => _provider != null ? 1 : 0,
              ) ==
              1) ...[
            Text(_provider!.label),
            for (final field in _provider!.fields)
              TextField(
                key: Key('provider-field-${field.key}'),
                controller: _providerValues[field.key],
                obscureText: field.kind == 'secret',
                decoration: InputDecoration(
                  labelText: field.label,
                  helperText:
                      _mgInt(
                            () => rust_mg.mgFieldHelperCode(
                              isSecret: field.kind == 'secret',
                              isSet: field.isSet,
                            ),
                            () => field.kind == 'secret' && field.isSet ? 0 : 1,
                          ) ==
                          0
                      ? context
                            .sharedL10n
                            .release_core_memory_graph_screen_a_value_is_stored_leave_blank_to_keep
                      : field.kind,
                ),
              ),
            FilledButton(
              key: const Key('provider-save'),
              onPressed:
                  _mgBool(
                    () => rust_mg.mgBusyDisabled(busy: _busy),
                    () => _busy,
                  )
                  ? null
                  : _saveProvider,
              child: Text(
                context
                    .sharedL10n
                    .release_core_memory_graph_screen_save_provider,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
