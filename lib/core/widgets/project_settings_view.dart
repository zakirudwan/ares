import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';

import '../../src/rust/api/project_settings_view.dart' as rust_psv;

final class _PsvPlanError extends StateError {
  _PsvPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _psvBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _PsvPlanError('project_settings_view plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _psvCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _PsvPlanError('project_settings_view plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _PsvPlanError(
      'project_settings_view plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

// Use Desktop's swatch spelling so both pickers recognise the selected colour.
String _swatch(int hue) => 'hsl($hue 68% 58%)';
final _swatchColors = {
  for (final hue in [210, 120, 30, 270])
    _swatch(hue): HSLColor.fromAHSL(1, hue.toDouble(), .68, .58).toColor(),
};

/// The card and settings picker use the same glyph and colour vocabulary.
IconData projectGlyph(String? name) => switch (_psvCode(
  () => rust_psv.psvGlyphCode(
    eqFolderLibrary: name == 'folder-library',
    eqRepo: name == 'repo',
    eqRocket: name == 'rocket',
    eqStarFull: name == 'star-full',
    eqBook: name == 'book',
    eqTerminal: name == 'terminal',
    pickerContext: false,
  ),
  6,
)) {
  0 => Icons.folder_copy_outlined,
  1 => Icons.source_outlined,
  2 => Icons.rocket_launch_outlined,
  3 => Icons.star,
  4 => Icons.menu_book,
  5 => Icons.terminal,
  _ => Icons.folder_rounded,
};
Color? projectSwatch(String? name) => switch (_psvCode(
  () => rust_psv.psvSwatchCode(
    eqBlue210: name == _swatch(210),
    eqGreen120: name == _swatch(120),
    eqOrange30: name == _swatch(30),
    eqPurple270: name == _swatch(270),
  ),
  4,
)) {
  0 => _swatchColors[_swatch(210)],
  1 => _swatchColors[_swatch(120)],
  2 => _swatchColors[_swatch(30)],
  3 => _swatchColors[_swatch(270)],
  _ => null,
};

/// Settings for a project on the owner that
/// supplied the row; never look up a replacement gateway by connection ID.
class ProjectSettingsView extends StatefulWidget {
  const ProjectSettingsView({
    super.key,
    required this.owner,
    required this.route,
    required this.projectId,
    this.onChanged,
  });

  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final String projectId;
  final ValueChanged<ProjectSettingsSnapshot>? onChanged;

  @override
  State<ProjectSettingsView> createState() => _ProjectSettingsViewState();
}

class _ProjectSettingsViewState extends State<ProjectSettingsView> {
  final _paths = TextEditingController();
  late WorkspacePane _pane;
  Object? _account;
  WorkspaceTarget? _target;
  ProjectSettingsSnapshot? _settings;
  WorkspaceFailure? _failure;
  bool _busy = false;
  // One menu key per picker label so the semantics tap can open
  // the same menu the visual button opens (WCAG 4.1.2).
  final _pickerKeys =
      <(String, Object?, Object?), GlobalKey<PopupMenuButtonState<String>>>{};

  @override
  void initState() {
    super.initState();
    ConnectionMutationBarrier.addListener(_accountChanged);
    _bind();
  }

  void _bind() {
    _pane = widget.owner.pane();
    _account = ConnectionMutationBarrier.capture(widget.route.connectionId);
    _target = null;
    _settings = null;
    _failure = null;
    _busy = false;
    _refresh(_pane);
  }

  @override
  void didUpdateWidget(ProjectSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool rebind;
    try {
      rebind = _psvBool(
        () => rust_psv.psvRebindNeeded(
          ownerEqual: oldWidget.owner == widget.owner,
          routeEqual: oldWidget.route == widget.route,
          projectIdEqual: oldWidget.projectId == widget.projectId,
        ),
      );
    } on _PsvPlanError {
      // Plain fence equal to the normal rebind path, minus the new bind:
      // never leave the old project's pane under new props.
      if (oldWidget.owner != widget.owner ||
          oldWidget.route != widget.route ||
          oldWidget.projectId != widget.projectId) {
        _pane.close();
        _paths.clear();
        _target = null;
        _settings = null;
        _busy = false;
        _failure = WorkspaceFailure.stale;
      }
      rethrow;
    }
    if (rebind) {
      _pane.close();
      _paths.clear();
      _bind();
    }
  }

  void _accountChanged() {
    final bool stale;
    try {
      stale = _psvBool(
        () => rust_psv.psvAccountStale(
          isCurrent: ConnectionMutationBarrier.isCurrent(
            widget.route.connectionId,
            _account,
          ),
        ),
      );
    } on _PsvPlanError {
      if (!ConnectionMutationBarrier.isCurrent(
        widget.route.connectionId,
        _account,
      )) {
        _pane.close();
        _paths.clear();
        setState(() {
          _target = null;
          _settings = null;
          _busy = false;
          _failure = WorkspaceFailure.stale;
        });
      }
      rethrow;
    }
    if (!stale) {
      return;
    }
    _pane.close();
    _paths.clear();
    setState(() {
      _target = null;
      _settings = null;
      _busy = false;
      _failure = WorkspaceFailure.stale;
    });
  }

  @override
  void dispose() {
    _pane.close();
    ConnectionMutationBarrier.removeListener(_accountChanged);
    _paths.dispose();
    super.dispose();
  }

  Future<void> _refresh(WorkspacePane pane) async {
    if (_psvBool(
      () => rust_psv.psvRefreshBlocked(
        mounted: mounted,
        paneEqual: pane == _pane,
        busy: _busy,
      ),
    )) {
      return;
    }
    final id = widget.projectId;
    setState(() {
      _target = null;
      _settings = null;
      _failure = null;
      _busy = true;
    });
    try {
      final target = await pane.bind(widget.route);
      final settings = await target.readProjectSettings(id);
      if (_psvBool(
        () => rust_psv.psvRefreshStale(
          mounted: mounted,
          paneEqual: pane == _pane,
        ),
      )) {
        return;
      }
      target.checkCurrent();
      setState(() {
        _target = target;
        _settings = settings;
        _busy = false;
      });
    } on _PsvPlanError {
      if (mounted && pane == _pane) {
        setState(() {
          _busy = false;
          _failure = WorkspaceFailure.stale;
        });
      }
      rethrow;
    } on WorkspaceException catch (error) {
      try {
        if (_psvBool(
          () => rust_psv.psvRefreshStale(
            mounted: mounted,
            paneEqual: pane == _pane,
          ),
        )) {
          return;
        }
      } on _PsvPlanError {
        if (mounted && pane == _pane) {
          setState(() {
            _busy = false;
            _failure = WorkspaceFailure.stale;
          });
        }
        rethrow;
      }
      setState(() {
        _failure = error.reason;
        _busy = false;
      });
    }
  }

  Future<void> _change(
    WorkspaceTarget target,
    ProjectSettingsSnapshot displayed,
    Future<ProjectSettingsSnapshot> Function() change, {
    bool clearPaths = false,
  }) async {
    // A menu can return after a project/owner transition, even an A→B→A.
    if (_psvBool(
      () => rust_psv.psvChangeBlocked(
        mounted: mounted,
        busy: _busy,
        targetEqual: target == _target,
        displayedEqual: displayed == _settings,
      ),
    )) {
      return;
    }
    setState(() {
      _busy = true;
      _failure = null;
    });
    late ProjectSettingsSnapshot confirmed;
    try {
      confirmed = await change();
      target.checkCurrent();
    } on _PsvPlanError {
      // change() may have partially applied; never replay it. Null the
      // displayed settings so no gesture re-enables on a stale snapshot.
      if (mounted && target == _target) {
        _paths.clear();
        setState(() {
          _settings = null;
          _busy = false;
          _failure = WorkspaceFailure.stale;
        });
      }
      rethrow;
    } on WorkspaceException catch (error) {
      try {
        if (_psvBool(
          () => rust_psv.psvChangeStale(
            mounted: mounted,
            targetEqual: target == _target,
          ),
        )) {
          return;
        }
        ProjectSettingsSnapshot? observed;
        if (_psvBool(
          () => rust_psv.psvReconcileAllowed(targetCurrent: target.isCurrent),
        )) {
          // A lost reply or partial batch may already have changed the project.
          // Reconcile by reading, not by replaying any part of the gesture.
          try {
            observed = await target.readProjectSettings(displayed.id);
          } on WorkspaceException {
            // No verified snapshot; the Refresh action is still available.
          }
        }
        if (_psvBool(
          () => rust_psv.psvChangeStale(
            mounted: mounted,
            targetEqual: target == _target,
          ),
        )) {
          return;
        }
        final kept = _psvBool(
          () => rust_psv.psvReconciledSettingsKept(
            targetCurrent: target.isCurrent,
            observedPresent: observed != null,
          ),
        );
        final failureCode = _psvCode(
          () => rust_psv.psvReconciledFailureCode(
            targetCurrent: target.isCurrent,
          ),
          1,
        );
        setState(() {
          _settings = kept ? observed : null;
          _failure = failureCode == 0 ? error.reason : WorkspaceFailure.stale;
          _busy = false;
        });
        return;
      } on _PsvPlanError {
        // Plain reconciliation fence; do not replay change() or re-read.
        if (mounted && target == _target) {
          _paths.clear();
          setState(() {
            _settings = null;
            _failure = WorkspaceFailure.stale;
            _busy = false;
          });
        }
        rethrow;
      }
    }
    final bool staleAfter;
    final bool clear;
    try {
      staleAfter = _psvBool(
        () => rust_psv.psvChangeStale(
          mounted: mounted,
          targetEqual: target == _target,
        ),
      );
      clear = _psvBool(() => rust_psv.psvClearPaths(clearPaths: clearPaths));
    } on _PsvPlanError {
      // Change already confirmed: apply it plainly, never replay.
      if (mounted && target == _target) {
        if (clearPaths) _paths.clear();
        setState(() {
          _settings = confirmed;
          _busy = false;
        });
        widget.onChanged?.call(confirmed);
      }
      rethrow;
    }
    if (staleAfter) {
      // Busy belongs to the rebind/account change that superseded us.
      return;
    }
    if (clear) {
      _paths.clear();
    }
    setState(() {
      _settings = confirmed;
      _busy = false;
    });
    widget.onChanged?.call(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.sharedL10n;
    final pane = _pane;
    final target = _target;
    final settings =
        _psvBool(
          () => rust_psv.psvSettingsVisible(
            targetPresent: target != null,
            targetCurrent: target?.isCurrent ?? false,
            settingsPresent: _settings != null,
          ),
        )
        ? _settings
        : null;
    final forcedStale = _psvBool(
      () => rust_psv.psvFailureForcedStale(
        targetPresent: target != null,
        targetCurrent: target?.isCurrent ?? false,
      ),
    );
    final failure = forcedStale ? WorkspaceFailure.stale : _failure;
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          container: true,
          header: true,
          label: context
              .sharedL10n
              .release_core_project_settings_view_project_settings,
          child: ExcludeSemantics(
            child: Text(
              context
                  .sharedL10n
                  .release_core_project_settings_view_project_settings,
            ),
          ),
        ),
        actions: [
          // Tooltip alone leaves the node label empty; name the
          // button and give it the same handler (WCAG 4.1.2).
          Semantics(
            container: true,
            button: true,
            enabled: _psvBool(() => rust_psv.psvRefreshEnabled(busy: _busy)),
            label: l.refresh,
            onTap: _psvBool(() => rust_psv.psvRefreshEnabled(busy: _busy))
                ? () => _refresh(pane)
                : null,
            child: ExcludeSemantics(
              child: IconButton(
                tooltip: l.refresh,
                icon: const Icon(Icons.refresh),
                onPressed:
                    _psvBool(() => rust_psv.psvRefreshEnabled(busy: _busy))
                    ? () => _refresh(pane)
                    : null,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_psvBool(() => rust_psv.psvProgressShown(busy: _busy)))
              LinearProgressIndicator(semanticsLabel: l.loading),
            if (_psvBool(
              () => rust_psv.psvFailureShown(
                forcedStale: forcedStale,
                failurePresent: _failure != null,
              ),
            ))
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(switch (_psvCode(
                  () => rust_psv.psvFailureTextCode(
                    isStale: failure == WorkspaceFailure.stale,
                    isDenied: failure == WorkspaceFailure.denied,
                    isUnsupported: failure == WorkspaceFailure.unsupported,
                    isMismatch: failure == WorkspaceFailure.mismatch,
                    isInvalid: failure == WorkspaceFailure.invalid,
                  ),
                  5,
                )) {
                  0 => l.ng_the_gateway_connection_dropped_try_again,
                  1 => l.ng_notify_permission_denied,
                  2 => l.ng_unsupported,
                  3 =>
                    context
                        .sharedL10n
                        .release_core_project_settings_view_the_gateway_did_not_confirm_the_selected_project,
                  4 =>
                    context
                        .sharedL10n
                        .release_core_project_settings_view_could_not_verify_these_settings_use_one_absolute,
                  _ => l.check_the_connection_and_try_again,
                }),
              ),
            if (_psvBool(
              () => rust_psv.psvContentShown(
                targetPresent: target != null,
                settingsVisible: settings != null,
              ),
            ))
              ..._content(context, l, target!, settings!),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    AppLocalizations l,
    WorkspaceTarget target,
    ProjectSettingsSnapshot settings,
  ) => [
    // Identity is one node; Active joins it instead of
    // a separate chip node, and Set active names the
    // project it acts on (WCAG 1.3.1/4.1.2). The button
    // stays beside the identity so the row keeps its height.
    Row(
      children: [
        Expanded(
          child: Semantics(
            container: true,
            label:
                _psvCode(
                      () => rust_psv.psvActiveTrailingCode(
                        isActive: settings.isActive,
                      ),
                      1,
                    ) ==
                    0
                ? '${settings.name} · ${settings.id} · ${l.active}'
                : '${settings.name} · ${settings.id}',
            child: ExcludeSemantics(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(settings.name),
                subtitle: Text(settings.id),
                trailing:
                    _psvCode(
                          () => rust_psv.psvActiveTrailingCode(
                            isActive: settings.isActive,
                          ),
                          1,
                        ) ==
                        0
                    ? Chip(label: Text(l.active))
                    : null,
              ),
            ),
          ),
        ),
        if (_psvCode(
              () => rust_psv.psvActiveTrailingCode(isActive: settings.isActive),
              1,
            ) !=
            0)
          Semantics(
            container: true,
            button: true,
            enabled: _psvBool(() => rust_psv.psvSetActiveEnabled(busy: _busy)),
            label:
                '${context.sharedL10n.release_core_project_settings_view_set_active} · ${settings.name}',
            onTap: _psvBool(() => rust_psv.psvSetActiveEnabled(busy: _busy))
                ? () => _change(
                    target,
                    settings,
                    () => target.setProjectActive(settings.id),
                  )
                : null,
            child: ExcludeSemantics(
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed:
                    _psvBool(() => rust_psv.psvSetActiveEnabled(busy: _busy))
                    ? () => _change(
                        target,
                        settings,
                        () => target.setProjectActive(settings.id),
                      )
                    : null,
                child: Text(
                  context
                      .sharedL10n
                      .release_core_project_settings_view_set_active,
                ),
              ),
            ),
          ),
      ],
    ),
    const Divider(),
    Semantics(
      container: true,
      header: true,
      label: l.appearance,
      child: ExcludeSemantics(
        child: Text(
          l.appearance,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    ),
    _picker(
      label: context.sharedL10n.release_core_project_settings_view_icon,
      current: settings.icon,
      mark: (key) => Icon(switch (_psvCode(
        () => rust_psv.psvGlyphCode(
          eqFolderLibrary: key == 'folder-library',
          eqRepo: key == 'repo',
          eqRocket: key == 'rocket',
          eqStarFull: key == 'star-full',
          eqBook: key == 'book',
          eqTerminal: key == 'terminal',
          pickerContext: true,
        ),
        7,
      )) {
        0 => Icons.folder_copy_outlined,
        1 => Icons.source_outlined,
        2 => Icons.rocket_launch_outlined,
        3 => Icons.star,
        4 => Icons.menu_book,
        5 => Icons.terminal,
        _ => Icons.folder_outlined,
      }),
      choices: {
        '': l.ng_default,
        'folder-library':
            context.sharedL10n.release_core_project_settings_view_folder,
        'repo':
            context.sharedL10n.release_core_project_settings_view_repository,
        'rocket': context.sharedL10n.release_core_project_settings_view_rocket,
        'star-full': context.sharedL10n.release_core_project_settings_view_star,
        'book': context.sharedL10n.release_core_project_settings_view_book,
        'terminal':
            context.sharedL10n.release_core_project_settings_view_terminal,
      },
      onSelected: (icon) => _change(
        target,
        settings,
        () => target.setProjectAppearance(settings.id, icon: icon),
      ),
    ),
    _picker(
      label: context.sharedL10n.release_core_project_settings_view_colour,
      current: settings.color,
      mark: (key) => Icon(Icons.circle, color: projectSwatch(key)),
      choices: {
        '': l.ng_default,
        _swatch(210): l.theme_palette_blue,
        _swatch(120): l.theme_palette_green,
        _swatch(30): l.theme_palette_orange,
        _swatch(270): l.theme_palette_purple,
      },
      onSelected: (color) => _change(
        target,
        settings,
        () => target.setProjectAppearance(settings.id, color: color),
      ),
    ),
    const Divider(),
    Semantics(
      container: true,
      header: true,
      label: l.folders,
      child: ExcludeSemantics(
        child: Text(l.folders, style: Theme.of(context).textTheme.titleMedium),
      ),
    ),
    for (final folder in settings.folders)
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          _psvCode(
                    () =>
                        rust_psv.psvFolderIconCode(isPrimary: folder.isPrimary),
                    1,
                  ) ==
                  0
              ? Icons.folder_special_outlined
              : Icons.folder_outlined,
          semanticLabel:
              _psvBool(
                () => rust_psv.psvFolderSemanticShown(
                  isPrimary: folder.isPrimary,
                ),
              )
              ? context
                    .sharedL10n
                    .release_core_project_settings_view_primary_folder
              : null,
        ),
        title: Text(folder.path),
        subtitle:
            _psvBool(
              () => rust_psv.psvFolderLabelShown(
                labelPresent: folder.label != null,
              ),
            )
            ? Text(folder.label!)
            : null,
      ),
    const SizedBox(height: 8),
    TextField(
      controller: _paths,
      enabled: _psvBool(() => rust_psv.psvPathsFieldEnabled(busy: _busy)),
      minLines: 2,
      maxLines: 5,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.multiline,
      decoration: InputDecoration(
        border: OutlineInputBorder(),
        labelText: context
            .sharedL10n
            .release_core_project_settings_view_server_folder_paths,
        helperText: context
            .sharedL10n
            .release_core_project_settings_view_one_absolute_path_per_line_existing_folders_are,
        helperMaxLines: 2,
      ),
    ),
    const SizedBox(height: 8),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: _paths,
        builder: (context, value, _) => FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: const ExcludeSemantics(
            child: Icon(Icons.create_new_folder_outlined),
          ),
          label: Text(
            context.sharedL10n.release_core_project_settings_view_add_folders,
          ),
          onPressed:
              _psvBool(
                () => rust_psv.psvAddFoldersEnabled(
                  busy: _busy,
                  trimmedEmpty: value.text.trim().isEmpty,
                ),
              )
              ? () {
                  // Materialize now: plan throws before busy,
                  // not lazily inside _change.
                  final paths = _paths.text
                      .split(RegExp(r'\r?\n'))
                      .where(
                        (p) => _psvBool(
                          () => rust_psv.psvPathLineIncluded(
                            lineEmpty: p.isEmpty,
                          ),
                        ),
                      )
                      .toList();
                  _change(
                    target,
                    settings,
                    () => target.addProjectFolders(settings.id, paths),
                    clearPaths: true,
                  );
                }
              : null,
        ),
      ),
    ),
  ];

  Widget _picker({
    required String label,
    required String? current,
    required Widget Function(String key) mark,
    required Map<String, String> choices,
    required ValueChanged<String> onSelected,
  }) {
    final selected =
        _psvBool(
          () => rust_psv.psvPickerSelectedDefault(
            currentPresent: current != null,
            currentEmpty: current?.isEmpty ?? true,
          ),
        )
        ? ''
        : current!;
    final valueText =
        _psvCode(
              () => rust_psv.psvPickerSubtitleCode(
                selectedKnown: choices.containsKey(selected),
              ),
              1,
            ) ==
            0
        ? choices[selected]!
        : selected;
    // PopupMenuButton resolves onSelected from its latest widget when the
    // menu closes. Key by target/settings/label so an open menu cannot
    // borrow a later target/row; the GlobalKey also lets the semantics
    // tap open the same menu (WCAG 4.1.2).
    final keyId = (label, _target, _settings);
    _pickerKeys.removeWhere((id, _) => id.$1 == label && id != keyId);
    final menuKey = _pickerKeys.putIfAbsent(
      keyId,
      GlobalKey<PopupMenuButtonState<String>>.new,
    );
    final enabled = _psvBool(() => rust_psv.psvPickerEnabled(busy: _busy));
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ExcludeSemantics(child: mark(selected)),
      title: Text(label),
      subtitle: Text(valueText),
      trailing: Semantics(
        container: true,
        button: true,
        enabled: enabled,
        label:
            '${context.sharedL10n.release_core_project_settings_view_choose(label)} · $valueText',
        onTap: enabled ? () => menuKey.currentState?.showButtonMenu() : null,
        child: ExcludeSemantics(
          child: PopupMenuButton<String>(
            key: menuKey,
            enabled: enabled,
            tooltip: context.sharedL10n
                .release_core_project_settings_view_choose(label),
            icon: const Icon(Icons.edit_outlined),
            initialValue: selected,
            onSelected: onSelected,
            itemBuilder: (_) => [
              for (final choice in choices.entries)
                PopupMenuItem(
                  value: choice.key,
                  // The check mark is visual only; announce the
                  // selected choice on the item node (1.4.1/4.1.2).
                  child: Semantics(
                    selected: _psvBool(
                      () => rust_psv.psvPickerCheckShown(
                        selectedEqualChoice: selected == choice.key,
                      ),
                    ),
                    label: choice.value,
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          mark(choice.key),
                          const SizedBox(width: 12),
                          Flexible(child: Text(choice.value)),
                          if (_psvBool(
                            () => rust_psv.psvPickerCheckShown(
                              selectedEqualChoice: selected == choice.key,
                            ),
                          ))
                            const Icon(Icons.check, size: 18),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
