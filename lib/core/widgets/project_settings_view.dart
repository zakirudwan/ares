import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';

import '../../src/rust/api/project_settings_view.dart' as rust_psv;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _psvBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _notePsv();
    return f();
  }
}

int _psvInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _notePsv();
    return f();
  }
}

bool _psvInit = false;
void _notePsv() {
  if (!_psvInit) {
    _psvInit = true;
    RustLib.init().catchError((_) {});
  }
}

const _projectGlyphs = <String, IconData>{
  'folder-library': Icons.folder_copy_outlined,
  'repo': Icons.source_outlined,
  'rocket': Icons.rocket_launch_outlined,
  'star-full': Icons.star,
  'book': Icons.menu_book,
  'terminal': Icons.terminal,
};

// Use Desktop's swatch spelling so both pickers recognise the selected colour.
String _swatch(int hue) => 'hsl($hue 68% 58%)';
final _swatchColors = {
  for (final hue in [210, 120, 30, 270])
    _swatch(hue): HSLColor.fromAHSL(1, hue.toDouble(), .68, .58).toColor(),
};

/// The card and settings picker use the same glyph and colour vocabulary.
IconData projectGlyph(String? name) => switch (_psvInt(
  () => rust_psv.psvGlyphCode(
    eqFolderLibrary: name == 'folder-library',
    eqRepo: name == 'repo',
    eqRocket: name == 'rocket',
    eqStarFull: name == 'star-full',
    eqBook: name == 'book',
    eqTerminal: name == 'terminal',
    pickerContext: false,
  ),
  () => _projectGlyphs.containsKey(name)
      ? const [
          'folder-library',
          'repo',
          'rocket',
          'star-full',
          'book',
          'terminal',
        ].indexOf(name!)
      : 6,
)) {
  0 => Icons.folder_copy_outlined,
  1 => Icons.source_outlined,
  2 => Icons.rocket_launch_outlined,
  3 => Icons.star,
  4 => Icons.menu_book,
  5 => Icons.terminal,
  _ => Icons.folder_rounded,
};
Color? projectSwatch(String? name) => switch (_psvInt(
  () => rust_psv.psvSwatchCode(
    eqBlue210: name == _swatch(210),
    eqGreen120: name == _swatch(120),
    eqOrange30: name == _swatch(30),
    eqPurple270: name == _swatch(270),
  ),
  () => name == _swatch(210)
      ? 0
      : name == _swatch(120)
      ? 1
      : name == _swatch(30)
      ? 2
      : name == _swatch(270)
      ? 3
      : 4,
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

  @override
  void initState() {
    super.initState();
    ConnectionMutationBarrier.addListener(_accountChanged);
    _bind();
  }

  void _bind() {
    _pane = widget.owner.pane();
    _account = ConnectionMutationBarrier.capture(widget.route.connectionId);
    _busy = false;
    _refresh(_pane);
  }

  @override
  void didUpdateWidget(ProjectSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_psvBool(
      () => rust_psv.psvRebindNeeded(
        ownerEqual: oldWidget.owner == widget.owner,
        routeEqual: oldWidget.route == widget.route,
        projectIdEqual: oldWidget.projectId == widget.projectId,
      ),
      () =>
          oldWidget.owner != widget.owner ||
          oldWidget.route != widget.route ||
          oldWidget.projectId != widget.projectId,
    )) {
      _pane.close();
      _paths.clear();
      _bind();
    }
  }

  void _accountChanged() {
    if (!_psvBool(
      () => rust_psv.psvAccountStale(
        isCurrent: ConnectionMutationBarrier.isCurrent(
          widget.route.connectionId,
          _account,
        ),
      ),
      () => !ConnectionMutationBarrier.isCurrent(
        widget.route.connectionId,
        _account,
      ),
    )) {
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
      () => !mounted || pane != _pane || _busy,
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
        () => !mounted || pane != _pane,
      )) {
        return;
      }
      target.checkCurrent();
      setState(() {
        _target = target;
        _settings = settings;
        _busy = false;
      });
    } on WorkspaceException catch (error) {
      if (_psvBool(
        () => rust_psv.psvRefreshStale(
          mounted: mounted,
          paneEqual: pane == _pane,
        ),
        () => !mounted || pane != _pane,
      )) {
        return;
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
      () => !mounted || _busy || target != _target || displayed != _settings,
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
    } on WorkspaceException catch (error) {
      if (_psvBool(
        () => rust_psv.psvChangeStale(
          mounted: mounted,
          targetEqual: target == _target,
        ),
        () => !mounted || target != _target,
      )) {
        return;
      }
      ProjectSettingsSnapshot? observed;
      if (_psvBool(
        () => rust_psv.psvReconcileAllowed(targetCurrent: target.isCurrent),
        () => target.isCurrent,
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
        () => !mounted || target != _target,
      )) {
        return;
      }
      setState(() {
        _settings =
            _psvBool(
              () => rust_psv.psvReconciledSettingsKept(
                targetCurrent: target.isCurrent,
                observedPresent: observed != null,
              ),
              () => target.isCurrent && observed != null,
            )
            ? observed
            : null;
        _failure =
            _psvInt(
                  () => rust_psv.psvReconciledFailureCode(
                    targetCurrent: target.isCurrent,
                  ),
                  () => target.isCurrent ? 0 : 1,
                ) ==
                0
            ? error.reason
            : WorkspaceFailure.stale;
        _busy = false;
      });
      return;
    }
    if (_psvBool(
      () => rust_psv.psvChangeStale(
        mounted: mounted,
        targetEqual: target == _target,
      ),
      () => !mounted || target != _target,
    )) {
      return;
    }
    if (_psvBool(
      () => rust_psv.psvClearPaths(clearPaths: clearPaths),
      () => clearPaths,
    )) {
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
          () => target != null && target.isCurrent && _settings != null,
        )
        ? _settings
        : null;
    final forcedStale = _psvBool(
      () => rust_psv.psvFailureForcedStale(
        targetPresent: target != null,
        targetCurrent: target?.isCurrent ?? false,
      ),
      () => target != null && !target.isCurrent,
    );
    final failure = forcedStale ? WorkspaceFailure.stale : _failure;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context
              .sharedL10n
              .release_core_project_settings_view_project_settings,
        ),
        actions: [
          IconButton(
            tooltip: l.refresh,
            icon: const Icon(Icons.refresh),
            onPressed:
                _psvBool(
                  () => rust_psv.psvRefreshEnabled(busy: _busy),
                  () => !_busy,
                )
                ? () => _refresh(pane)
                : null,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_psvBool(
              () => rust_psv.psvProgressShown(busy: _busy),
              () => _busy,
            ))
              const LinearProgressIndicator(),
            if (_psvBool(
              () => rust_psv.psvFailureShown(
                forcedStale: forcedStale,
                failurePresent: _failure != null,
              ),
              () => forcedStale || _failure != null,
            ))
              Semantics(
                liveRegion: true,
                child: Text(switch (_psvInt(
                  () => rust_psv.psvFailureTextCode(
                    isStale: failure == WorkspaceFailure.stale,
                    isDenied: failure == WorkspaceFailure.denied,
                    isUnsupported: failure == WorkspaceFailure.unsupported,
                    isMismatch: failure == WorkspaceFailure.mismatch,
                    isInvalid: failure == WorkspaceFailure.invalid,
                  ),
                  () => switch (failure) {
                    WorkspaceFailure.stale => 0,
                    WorkspaceFailure.denied => 1,
                    WorkspaceFailure.unsupported => 2,
                    WorkspaceFailure.mismatch => 3,
                    WorkspaceFailure.invalid => 4,
                    _ => 5,
                  },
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
              () => target != null && settings != null,
            )) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(settings!.name),
                subtitle: Text(settings.id),
                trailing:
                    _psvInt(
                          () => rust_psv.psvActiveTrailingCode(
                            isActive: settings.isActive,
                          ),
                          () => settings.isActive ? 0 : 1,
                        ) ==
                        0
                    ? Chip(label: Text(l.active))
                    : OutlinedButton(
                        onPressed:
                            _psvBool(
                              () => rust_psv.psvSetActiveEnabled(busy: _busy),
                              () => !_busy,
                            )
                            ? () => _change(
                                target!,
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
              const Divider(),
              Text(
                l.appearance,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              _picker(
                label:
                    context.sharedL10n.release_core_project_settings_view_icon,
                current: settings.icon,
                mark: (key) => Icon(switch (_psvInt(
                  () => rust_psv.psvGlyphCode(
                    eqFolderLibrary: key == 'folder-library',
                    eqRepo: key == 'repo',
                    eqRocket: key == 'rocket',
                    eqStarFull: key == 'star-full',
                    eqBook: key == 'book',
                    eqTerminal: key == 'terminal',
                    pickerContext: true,
                  ),
                  () => _projectGlyphs.containsKey(key)
                      ? const [
                          'folder-library',
                          'repo',
                          'rocket',
                          'star-full',
                          'book',
                          'terminal',
                        ].indexOf(key)
                      : 7,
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
                  'folder-library': context
                      .sharedL10n
                      .release_core_project_settings_view_folder,
                  'repo': context
                      .sharedL10n
                      .release_core_project_settings_view_repository,
                  'rocket': context
                      .sharedL10n
                      .release_core_project_settings_view_rocket,
                  'star-full': context
                      .sharedL10n
                      .release_core_project_settings_view_star,
                  'book': context
                      .sharedL10n
                      .release_core_project_settings_view_book,
                  'terminal': context
                      .sharedL10n
                      .release_core_project_settings_view_terminal,
                },
                onSelected: (icon) => _change(
                  target!,
                  settings,
                  () => target.setProjectAppearance(settings.id, icon: icon),
                ),
              ),
              _picker(
                label: context
                    .sharedL10n
                    .release_core_project_settings_view_colour,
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
                  target!,
                  settings,
                  () => target.setProjectAppearance(settings.id, color: color),
                ),
              ),
              const Divider(),
              Text(l.folders, style: Theme.of(context).textTheme.titleMedium),
              for (final folder in settings.folders)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _psvInt(
                              () => rust_psv.psvFolderIconCode(
                                isPrimary: folder.isPrimary,
                              ),
                              () => folder.isPrimary ? 0 : 1,
                            ) ==
                            0
                        ? Icons.folder_special_outlined
                        : Icons.folder_outlined,
                    semanticLabel:
                        _psvBool(
                          () => rust_psv.psvFolderSemanticShown(
                            isPrimary: folder.isPrimary,
                          ),
                          () => folder.isPrimary,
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
                        () => folder.label != null,
                      )
                      ? Text(folder.label!)
                      : null,
                ),
              const SizedBox(height: 8),
              TextField(
                controller: _paths,
                enabled: _psvBool(
                  () => rust_psv.psvPathsFieldEnabled(busy: _busy),
                  () => !_busy,
                ),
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
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: Text(
                      context
                          .sharedL10n
                          .release_core_project_settings_view_add_folders,
                    ),
                    onPressed:
                        _psvBool(
                          () => rust_psv.psvAddFoldersEnabled(
                            busy: _busy,
                            trimmedEmpty: value.text.trim().isEmpty,
                          ),
                          () => !_busy && value.text.trim().isNotEmpty,
                        )
                        ? () {
                            final paths = _paths.text
                                .split(RegExp(r'\r?\n'))
                                .where(
                                  (p) => _psvBool(
                                    () => rust_psv.psvPathLineIncluded(
                                      lineEmpty: p.isEmpty,
                                    ),
                                    () => p.isNotEmpty,
                                  ),
                                );
                            _change(
                              target!,
                              settings,
                              () =>
                                  target.addProjectFolders(settings.id, paths),
                              clearPaths: true,
                            );
                          }
                        : null,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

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
          () => current == null || current.isEmpty,
        )
        ? ''
        : current!;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: mark(selected),
      title: Text(label),
      subtitle: Text(
        _psvInt(
                  () => rust_psv.psvPickerSubtitleCode(
                    selectedKnown: choices.containsKey(selected),
                  ),
                  () => choices.containsKey(selected) ? 0 : 1,
                ) ==
                0
            ? choices[selected]!
            : selected,
      ),
      trailing: PopupMenuButton<String>(
        // PopupMenuButton resolves onSelected from its latest widget when the
        // menu closes. Don't let an open menu borrow a later target/row.
        key: ValueKey((_target, _settings, label)),
        enabled: _psvBool(
          () => rust_psv.psvPickerEnabled(busy: _busy),
          () => !_busy,
        ),
        tooltip: context.sharedL10n.release_core_project_settings_view_choose(
          label,
        ),
        icon: const Icon(Icons.edit_outlined),
        initialValue: selected,
        onSelected: onSelected,
        itemBuilder: (_) => [
          for (final choice in choices.entries)
            PopupMenuItem(
              value: choice.key,
              child: Row(
                children: [
                  mark(choice.key),
                  const SizedBox(width: 12),
                  Flexible(child: Text(choice.value)),
                  if (_psvBool(
                    () => rust_psv.psvPickerCheckShown(
                      selectedEqualChoice: selected == choice.key,
                    ),
                    () => selected == choice.key,
                  ))
                    const Icon(Icons.check, size: 18),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
