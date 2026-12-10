import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/workspace_strings.dart';

import '../services/connection_manager.dart';
import '../services/remote_workspace.dart';
import '../services/scoped_profile_owner.dart';

import '../../src/rust/api/schedule_desk_screen.dart' as rust_sdesk;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _sdeskBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteSdesk();
    return f();
  }
}

int _sdeskInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteSdesk();
    return f();
  }
}

bool _sdeskInit = false;
void _noteSdesk() {
  if (!_sdeskInit) {
    _sdeskInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// All-profile schedules. Mutations are sent to the job's own profile, never
/// to whichever profile happens to be open in chat.
class ScheduleDeskScreen extends StatefulWidget {
  const ScheduleDeskScreen({
    super.key,
    required this.owner,
    required this.route,
    required this.connection,
  });

  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final SavedConnection connection;

  @override
  State<ScheduleDeskScreen> createState() => _ScheduleDeskScreenState();
}

class _ScheduleDeskScreenState extends State<ScheduleDeskScreen> {
  WorkspacePane? _pane;
  WorkspaceTarget? _catalog;
  var _busy = false;
  Object? _error;
  String Function(AppLocalizations)? _output;
  List<RemoteCronJob> _jobs = const [];
  List<RemoteBlueprint> _blueprints = const [];
  String? _blueprintProfile;
  final _slots = <String, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    for (final controller in _slots.values) {
      controller.dispose();
    }
    _pane?.close();
    super.dispose();
  }

  Future<WorkspaceTarget> _boundCatalog() async {
    final current = _catalog;
    if (_sdeskBool(
      () => rust_sdesk.sdeskCatalogReuse(
        currentNull: current == null,
        isCurrent: current?.isCurrent ?? false,
      ),
      () => current != null && current.isCurrent,
    )) {
      return current!;
    }
    _pane?.close();
    final pane = _pane = widget.owner.pane();
    final target = await pane.bind(widget.route);
    _catalog = target;
    return target;
  }

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    String? profile;
    try {
      final catalog = await _boundCatalog();
      final jobs = await catalog.allSchedules();
      profile = switch (_sdeskInt(
        () => rust_sdesk.sdeskOpenProfileCode(
          blueprintNull: _blueprintProfile == null,
          routeNull: widget.route.profile == null,
        ),
        () => _blueprintProfile != null
            ? 0
            : widget.route.profile != null
            ? 1
            : 2,
      )) {
        0 => _blueprintProfile,
        1 => widget.route.profile,
        _ => null,
      };
      if (!_sdeskBool(
        () => rust_sdesk.sdeskApplyMounted(mounted: mounted),
        () => mounted,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _jobs = jobs);
    } catch (error) {
      if (_sdeskBool(
        () => rust_sdesk.sdeskErrorApply(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _error = error);
      }
    } finally {
      if (_sdeskBool(
        () => rust_sdesk.sdeskBusyClear(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _busy = false);
      }
    }
    if (_sdeskBool(
      () => rust_sdesk.sdeskLoadBlueprintsAfter(
        profileNull: profile == null,
        mounted: mounted,
      ),
      () => profile != null && mounted,
    )) {
      try {
        await _loadBlueprints(profile!);
      } on WorkspaceException catch (error) {
        if (_sdeskBool(
          () => rust_sdesk.sdeskErrorApply(mounted: mounted),
          () => mounted,
        )) {
          setState(() => _error = error);
        }
      }
    }
  }

  Future<void> _loadBlueprints(String profile) async {
    final blueprints = await withProfileOwner(
      widget.connection,
      profile,
      (target) => target.blueprints(),
    );
    if (!_sdeskBool(
      () => rust_sdesk.sdeskApplyMounted(mounted: mounted),
      () => mounted,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _blueprintProfile = profile;
      _blueprints = blueprints;
    });
  }

  Future<void> _onOwner(
    RemoteCronJob job,
    Future<void> Function(WorkspaceTarget target) action,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await withProfileOwner(widget.connection, job.profile, action);
      final catalog = await _boundCatalog();
      final jobs = await catalog.allSchedules();
      if (!_sdeskBool(
        () => rust_sdesk.sdeskApplyMounted(mounted: mounted),
        () => mounted,
      )) {
        return;
      }
      if (!mounted) return;
      setState(() => _jobs = jobs);
    } on WorkspaceException catch (error) {
      if (_sdeskBool(
        () => rust_sdesk.sdeskErrorApply(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _error = error);
      }
    } finally {
      if (_sdeskBool(
        () => rust_sdesk.sdeskBusyClear(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _create(RemoteBlueprint blueprint) async {
    final profile = _blueprintProfile;
    if (!_sdeskBool(
      () => rust_sdesk.sdeskCreateProceed(profileNull: profile == null),
      () => profile != null,
    )) {
      return;
    }
    final values = {
      for (final field in blueprint.fields)
        field.name: (_slots[field.name]?.text ?? field.defaultValue ?? '')
            .trim(),
    };
    setState(() => _busy = true);
    try {
      final job = await withProfileOwner(
        widget.connection,
        profile!,
        (target) => target.instantiateBlueprint(blueprint.key, values),
      );
      if (!_sdeskBool(
        () => rust_sdesk.sdeskApplyMounted(mounted: mounted),
        () => mounted,
      )) {
        return;
      }
      if (!mounted) return;
      setState(
        () => _output = (l10n) =>
            l10n.release_core_schedule_desk_screen_created_on(
              (job.name).toString(),
              (job.profile).toString(),
            ),
      );
      await _open();
    } on WorkspaceException catch (error) {
      if (_sdeskBool(
        () => rust_sdesk.sdeskErrorApply(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _error = error);
      }
    } finally {
      if (_sdeskBool(
        () => rust_sdesk.sdeskBusyClear(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profiles = {
      if (widget.route.profile != null) widget.route.profile!,
      for (final job in _jobs) job.profile,
    }.toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.sharedL10n.release_core_more_pane_schedules),
        actions: [
          IconButton(
            tooltip: context.sharedL10n.refresh,
            onPressed:
                _sdeskBool(
                  () => rust_sdesk.sdeskRefreshEnabled(busy: _busy),
                  () => !_busy,
                )
                ? _open
                : null,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            context
                .sharedL10n
                .release_core_schedule_desk_screen_the_list_covers_every_profile_on_this_gateway,
          ),
          if (_sdeskBool(
            () => rust_sdesk.sdeskErrorShown(errorNull: _error == null),
            () => _error != null,
          ))
            Text(
              workspaceErrorText(context.sharedL10n, _error!),
              key: const Key('schedule-error'),
            ),
          Text(
            _output?.call(context.sharedL10n) ?? '',
            key: const Key('schedule-output'),
          ),
          for (final job in _jobs)
            Card(
              key: ValueKey('${job.profile}/${job.id}'),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${job.profile} · ${job.name}',
                      key: Key('schedule-job-${job.profile}-${job.id}'),
                    ),
                    Text(
                      _sdeskInt(
                                () => rust_sdesk.sdeskRunLabelCode(
                                  runInFlight: job.runInFlight,
                                ),
                                () => job.runInFlight ? 0 : 1,
                              ) ==
                              0
                          ? context
                                .sharedL10n
                                .release_core_schedule_desk_screen_a_run_is_in_progress
                          : context
                                .sharedL10n
                                .release_core_schedule_desk_screen_no_current_run,
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (_sdeskBool(
                          () => rust_sdesk.sdeskStopShown(
                            runInFlight: job.runInFlight,
                          ),
                          () => job.runInFlight,
                        ))
                          FilledButton(
                            key: Key('schedule-stop-${job.profile}-${job.id}'),
                            onPressed:
                                _sdeskBool(
                                  () =>
                                      rust_sdesk.sdeskStopEnabled(busy: _busy),
                                  () => !_busy,
                                )
                                ? () => _onOwner(job, (target) async {
                                    final cancelled = await target
                                        .stopCurrentRun(job);
                                    _output = (l10n) =>
                                        _sdeskInt(
                                              () => rust_sdesk
                                                  .sdeskStopOutputCode(
                                                    cancelled: cancelled,
                                                  ),
                                              () => cancelled ? 0 : 1,
                                            ) ==
                                            0
                                        ? l10n.release_core_schedule_desk_screen_stop_requested_for(
                                            (job.name).toString(),
                                          )
                                        : l10n.release_core_schedule_desk_screen_no_run_was_in_flight_for(
                                            (job.name).toString(),
                                          );
                                  })
                                : null,
                            child: Text(
                              context
                                  .sharedL10n
                                  .release_core_schedule_desk_screen_stop_current_run,
                            ),
                          ),
                        OutlinedButton(
                          key: Key('schedule-pause-${job.profile}-${job.id}'),
                          onPressed:
                              _sdeskBool(
                                () => rust_sdesk.sdeskPauseEnabled(busy: _busy),
                                () => !_busy,
                              )
                              ? () => _onOwner(
                                  job,
                                  (target) => target.setFutureRuns(
                                    job,
                                    resume: _sdeskBool(
                                      () => rust_sdesk.sdeskResumeValue(
                                        enabled: job.enabled,
                                      ),
                                      () => !job.enabled,
                                    ),
                                  ),
                                )
                              : null,
                          child: Text(
                            _sdeskInt(
                                      () => rust_sdesk.sdeskPauseLabelCode(
                                        enabled: job.enabled,
                                      ),
                                      () => job.enabled ? 0 : 1,
                                    ) ==
                                    0
                                ? context
                                      .sharedL10n
                                      .release_core_schedule_desk_screen_pause_future_runs
                                : context
                                      .sharedL10n
                                      .release_core_schedule_desk_screen_resume_future_runs,
                          ),
                        ),
                      ],
                    ),
                    DropdownButton<String>(
                      key: Key('schedule-catchup-${job.id}'),
                      value: switch (_sdeskInt(
                        () => rust_sdesk.sdeskCatchupValueCode(
                          catchUpCode: switch (job.catchUp) {
                            true => 1,
                            false => 0,
                            null => -1,
                          },
                        ),
                        () => switch (job.catchUp) {
                          true => 0,
                          false => 1,
                          null => 2,
                        },
                      )) {
                        0 => 'run',
                        1 => 'skip',
                        _ => 'default',
                      },
                      items: [
                        DropdownMenuItem(
                          value: 'default',
                          child: Text(
                            context
                                .sharedL10n
                                .release_core_schedule_desk_screen_catch_up_default,
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'run',
                          child: Text(
                            context
                                .sharedL10n
                                .release_core_schedule_desk_screen_run_one_missed,
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'skip',
                          child: Text(
                            context
                                .sharedL10n
                                .release_core_schedule_desk_screen_skip_missed,
                          ),
                        ),
                      ],
                      onChanged:
                          _sdeskBool(
                            () => rust_sdesk.sdeskCatchupEnabled(busy: _busy),
                            () => !_busy,
                          )
                          ? (value) {
                              final catchUp = switch (_sdeskInt(
                                () => rust_sdesk.sdeskCatchupFromValueCode(
                                  valueCode: switch (value) {
                                    'run' => 0,
                                    'skip' => 1,
                                    _ => 2,
                                  },
                                ),
                                () => switch (value) {
                                  'run' => 1,
                                  'skip' => 0,
                                  _ => -1,
                                },
                              )) {
                                1 => true,
                                0 => false,
                                _ => null,
                              };
                              _onOwner(
                                job,
                                (target) => target.setCatchUp(job, catchUp),
                              );
                            }
                          : null,
                    ),
                    _DeliveryEditor(
                      key: ValueKey('delivery-${job.profile}-${job.id}'),
                      connection: widget.connection,
                      job: job,
                      busy: _busy,
                      onChanged: (deliver) => _onOwner(
                        job,
                        (target) => target.setDelivery(job, deliver),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          Text(
            context
                .sharedL10n
                .release_core_schedule_desk_screen_blueprint_recipes,
          ),
          DropdownButton<String>(
            key: const Key('schedule-blueprint-profile'),
            value:
                _sdeskBool(
                  () => rust_sdesk.sdeskBlueprintValueShown(
                    contains: profiles.contains(_blueprintProfile),
                  ),
                  () => profiles.contains(_blueprintProfile),
                )
                ? _blueprintProfile
                : null,
            hint: Text(
              context
                  .sharedL10n
                  .release_core_schedule_desk_screen_profile_for_the_new_job,
            ),
            items: [
              for (final profile in profiles)
                DropdownMenuItem(value: profile, child: Text(profile)),
            ],
            onChanged:
                _sdeskBool(
                  () => rust_sdesk.sdeskBlueprintDropdownEnabled(
                    busy: _busy,
                    profilesEmpty: profiles.isEmpty,
                  ),
                  () => !_busy && profiles.isNotEmpty,
                )
                ? (profile) {
                    if (_sdeskBool(
                      () => rust_sdesk.sdeskBlueprintPickProceed(
                        profileNull: profile == null,
                      ),
                      () => profile != null,
                    )) {
                      _loadBlueprints(profile!);
                    }
                  }
                : null,
          ),
          for (final blueprint in _blueprints) ...[
            Text(
              '${blueprint.title} (${_sdeskInt(() => rust_sdesk.sdeskSourceCode(sourceNull: blueprint.source == null), () => blueprint.source == null ? 1 : 0) == 0 ? blueprint.source : context.sharedL10n.release_core_schedule_builtin})',
            ),
            Text(blueprint.description),
            for (final field in blueprint.fields)
              TextField(
                key: Key('blueprint-${blueprint.key}-${field.name}'),
                decoration: InputDecoration(
                  labelText: field.label,
                  helperText: field.help,
                ),
                controller: _slots.putIfAbsent(
                  field.name,
                  () => TextEditingController(text: field.defaultValue ?? ''),
                ),
              ),
            FilledButton(
              key: Key('blueprint-create-${blueprint.key}'),
              onPressed:
                  _sdeskBool(
                    () => rust_sdesk.sdeskCreateEnabled(busy: _busy),
                    () => !_busy,
                  )
                  ? () => _create(blueprint)
                  : null,
              child: Text(
                context.sharedL10n.release_core_schedule_desk_screen_create(
                  (blueprint.title).toString(),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DeliveryEditor extends StatefulWidget {
  const _DeliveryEditor({
    super.key,
    required this.connection,
    required this.job,
    required this.busy,
    required this.onChanged,
  });

  final SavedConnection connection;
  final RemoteCronJob job;
  final bool busy;
  final ValueChanged<String> onChanged;

  @override
  State<_DeliveryEditor> createState() => _DeliveryEditorState();
}

class _DeliveryEditorState extends State<_DeliveryEditor> {
  List<RemoteDeliveryTarget>? _targets;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _DeliveryEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sdeskBool(
      () => rust_sdesk.sdeskDeliveryReload(
        profileChanged: oldWidget.job.profile != widget.job.profile,
        idChanged: oldWidget.job.id != widget.job.id,
      ),
      () =>
          oldWidget.job.profile != widget.job.profile ||
          oldWidget.job.id != widget.job.id,
    )) {
      _targets = null;
      _error = null;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final targets = await withProfileOwner(
        widget.connection,
        widget.job.profile,
        (target) => target.deliveryTargets(),
      );
      if (_sdeskBool(
        () => rust_sdesk.sdeskApplyMounted(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _targets = targets);
      }
    } on WorkspaceException catch (error) {
      if (_sdeskBool(
        () => rust_sdesk.sdeskErrorApply(mounted: mounted),
        () => mounted,
      )) {
        setState(() => _error = error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final targets = _targets;
    if (_sdeskBool(
      () => rust_sdesk.sdeskDeliveryErrorShown(errorNull: _error == null),
      () => _error != null,
    )) {
      return Text(workspaceErrorText(context.sharedL10n, _error!));
    }
    if (_sdeskBool(
      () => rust_sdesk.sdeskDeliveryLoading(targetsNull: targets == null),
      () => targets == null,
    )) {
      return Text(
        context
            .sharedL10n
            .release_core_schedule_desk_screen_loading_delivery_targets,
      );
    }
    final selected = widget.job.deliver.split(',').toSet();
    return Wrap(
      children: [
        for (final target in targets!)
          FilterChip(
            label: Text(
              _sdeskInt(
                        () => rust_sdesk.sdeskDeliveryLabelCode(
                          homeTargetSet: target.homeTargetSet,
                        ),
                        () => target.homeTargetSet ? 0 : 1,
                      ) ==
                      0
                  ? target.name
                  : context.sharedL10n
                        .release_core_schedule_desk_screen_no_home_channel(
                          (target.name).toString(),
                        ),
            ),
            selected: selected.contains(target.id),
            onSelected:
                _sdeskBool(
                  () => rust_sdesk.sdeskDeliveryChipEnabled(busy: widget.busy),
                  () => !widget.busy,
                )
                ? (_) {
                    try {
                      widget.onChanged(
                        toggleDeliveryTarget(widget.job.deliver, target.id),
                      );
                    } on FormatException catch (error) {
                      setState(() => _error = error);
                    }
                  }
                : null,
          ),
      ],
    );
  }
}
