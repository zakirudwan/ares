import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/workspace_strings.dart';

import '../services/connection_mutation_barrier.dart';
import '../services/gateway_fleet.dart';
import '../services/remote_workspace.dart';
import 'fleet_screen.dart' show enrollFleetAddress, fleetError;
import '../../src/rust/api/fleet_webapp_screen.dart' as rust_fwa;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _fwaBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteFwa();
    return f();
  }
}

int _fwaInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteFwa();
    return f();
  }
}

bool _fwaInit = false;
void _noteFwa() {
  if (!_fwaInit) {
    _fwaInit = true;
    RustLib.init().catchError((_) {});
  }
}

class FleetWebappScreen extends StatefulWidget {
  const FleetWebappScreen({
    super.key,
    required this.owner,
    required this.label,
    required this.fleet,
  });
  final RemoteWorkspaceOwner owner;
  final String label;
  final GatewayFleet fleet;
  @override
  State<FleetWebappScreen> createState() => _FleetWebappScreenState();
}

class _FleetWebappScreenState extends State<FleetWebappScreen> {
  late final pane = widget.owner.pane();
  late final epoch = ConnectionMutationBarrier.capture(
    widget.owner.connectionId,
  );
  WorkspaceTarget? target;
  String Function(AppLocalizations)? message;
  CloudInventory? cloud;
  WebappRegistry? registry;
  WebappDirection? direction;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    ConnectionMutationBarrier.addListener(changed);
  }

  void changed() {
    final isCurrent = ConnectionMutationBarrier.isCurrent(
      widget.owner.connectionId,
      epoch,
    );
    final code = _fwaInt(
      () => rust_fwa.fwaChangedCode(isCurrent: isCurrent, mounted: mounted),
      () => isCurrent ? 0 : (!mounted ? 1 : 2),
    );
    if (code != 0) {
      pane.invalidate();
      if (code == 2) {
        setState(() {
          cloud = null;
          target = null;
          registry = null;
          direction = null;
          message = (l10n) => l10n
              .release_core_fleet_webapp_screen_account_changed_reopen_this_page;
        });
      }
    }
  }

  @override
  void dispose() {
    ConnectionMutationBarrier.removeListener(changed);
    pane.close();
    super.dispose();
  }

  Future<void> run(
    Future<void> Function(WorkspaceTarget) job, {
    bool fresh = false,
  }) async {
    final startCode = _fwaInt(
      () => rust_fwa.fwaRunStartCode(busy: busy, fresh: fresh),
      () => busy ? 0 : (fresh ? 2 : 1),
    );
    if (startCode == 0) return;
    setState(() {
      busy = true;
      message = null;
      if (startCode == 2) {
        cloud = null;
        registry = null;
        direction = null;
        target = null;
      }
    });
    try {
      final t =
          _fwaBool(
            () => rust_fwa.fwaNeedsBind(hasTarget: target != null),
            () => target == null,
          )
          ? await pane.bind(widget.owner.route())
          : target!;
      t.checkCurrent();
      target = t;
      await job(t);
      t.checkCurrent();
    } catch (e) {
      final targetCurrent = target?.isCurrent == true;
      final errorCode = _fwaInt(
        () => rust_fwa.fwaRunErrorCode(
          mounted: mounted,
          targetCurrent: targetCurrent,
        ),
        () => !mounted ? 0 : (targetCurrent ? 1 : 2),
      );
      if (errorCode != 0) {
        setState(() {
          message = (l10n) => fleetError(e, l10n);
          if (errorCode == 2) {
            cloud = null;
            registry = null;
            direction = null;
            target = null;
          }
        });
      }
    } finally {
      if (_fwaInt(
            () => rust_fwa.fwaRunFinishCode(mounted: mounted),
            () => mounted ? 1 : 0,
          ) ==
          1) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> confirmPrimary(WorkspaceTarget t, WebappGateway row) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          context
              .sharedL10n
              .release_core_fleet_webapp_screen_set_the_webapp_s_primary_gateway,
        ),
        content: Text(
          context.sharedL10n
              .release_core_fleet_webapp_screen_this_changes_the_shared_registry_not_the_last(
                (widget.label).toString(),
                (row.label).toString(),
                (row.id).toString(),
              ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.sharedL10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              context.sharedL10n.release_core_fleet_webapp_screen_set_primary,
            ),
          ),
        ],
      ),
    );
    if (_fwaInt(
          () =>
              rust_fwa.fwaConfirmCode(yesIsTrue: yes == true, mounted: mounted),
          () => yes != true ? 0 : (!mounted ? 1 : 2),
        ) !=
        2) {
      return;
    }
    t.checkCurrent();
    registry = await t.setWebappPrimary(row);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.sharedL10n.release_core_fleet_screen_cloud_and_desktop_webapp,
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ListTile(
          title: Text(widget.label),
          subtitle: Text(
            _fwaInt(
                      () => rust_fwa.fwaProfileCode(
                        hasProfile: widget.owner.profile != null,
                      ),
                      () => widget.owner.profile != null ? 1 : 0,
                    ) ==
                    1
                ? widget.owner.profile!
                : context
                      .sharedL10n
                      .release_core_fleet_webapp_screen_serving_profile,
          ),
        ),
        Text(context.sharedL10n.release_core_fleet_webapp_screen_hermes_cloud),
        TextButton(
          onPressed:
              _fwaBool(() => rust_fwa.fwaActionEnabled(busy: busy), () => !busy)
              ? () => run((t) async {
                  cloud = await t.discoverCloud();
                }, fresh: true)
              : null,
          child: Text(
            context
                .sharedL10n
                .release_core_fleet_webapp_screen_discover_signed_in_agents,
          ),
        ),
        if (_fwaBool(
          () => rust_fwa.fwaCloudVisible(has: cloud != null),
          () => cloud != null,
        ))
          if (cloud case final c?) ...[
            if (_fwaBool(
              () => rust_fwa.fwaOrgVisible(has: c.org != null),
              () => c.org != null,
            ))
              if (c.org case final org?)
                ListTile(
                  title: Text(
                    context.sharedL10n
                        .release_core_fleet_webapp_screen_organisation(
                          (org.name).toString(),
                        ),
                  ),
                ),
            for (final o in c.choices)
              ListTile(
                leading: const Icon(Icons.groups_outlined),
                title: Text(o.name),
                subtitle: Text(o.id),
                onTap:
                    _fwaBool(
                      () => rust_fwa.fwaActionEnabled(busy: busy),
                      () => !busy,
                    )
                    ? () => run((t) async {
                        cloud = null;
                        cloud = await t.discoverCloud(orgId: o.id);
                      })
                    : null,
              ),
            for (final a in c.agents)
              ListTile(
                title: Text(a.name),
                subtitle: Text(
                  [
                    cloudAgentStatusLabel(context.sharedL10n, a.status),
                    _fwaInt(
                              () => rust_fwa.fwaAgentAddressCode(
                                hasAddress: a.address != null,
                              ),
                              () => a.address != null ? 1 : 0,
                            ) ==
                            1
                        ? a.address!.toString()
                        : context.sharedL10n.release_core_fleet_no_address,
                  ].join(' · '),
                ),
                onTap:
                    _fwaBool(
                      () => rust_fwa.fwaAgentTapEnabled(
                        busy: busy,
                        hasAddress: a.address != null,
                      ),
                      () => a.address != null && !busy,
                    )
                    ? () => run((t) async {
                        final latest = await t.discoverCloud(orgId: c.org?.id);
                        t.checkCurrent();
                        final orgEqual = latest.org?.id == c.org?.id;
                        final agentContained = latest.agents.contains(a);
                        final enrollCode = _fwaInt(
                          () => rust_fwa.fwaEnrollCode(
                            orgEqual: orgEqual,
                            agentContained: agentContained,
                            contextMounted: context.mounted,
                          ),
                          () => !(orgEqual && agentContained)
                              ? 0
                              : (!context.mounted ? 1 : 2),
                        );
                        if (enrollCode == 0) {
                          throw const WorkspaceException(
                            WorkspaceFailure.mismatch,
                          );
                        }
                        if (enrollCode == 2 && context.mounted) {
                          await enrollFleetAddress(
                            context,
                            widget.fleet,
                            address: a.address,
                            label: a.name,
                          );
                        }
                      })
                    : null,
              ),
            if (_fwaBool(
              () => rust_fwa.fwaCloudEmpty(
                agentsCount: c.agents.length,
                choicesCount: c.choices.length,
              ),
              () => c.agents.isEmpty && c.choices.isEmpty,
            ))
              Text(
                context
                    .sharedL10n
                    .release_core_fleet_webapp_screen_no_agents_available,
              ),
          ],
        const Divider(),
        Text(
          context
              .sharedL10n
              .release_core_fleet_webapp_screen_existing_desktop_webapp,
        ),
        TextButton(
          onPressed:
              _fwaBool(() => rust_fwa.fwaActionEnabled(busy: busy), () => !busy)
              ? () => run((t) async {
                  final d = await t.fleetDiagnostics();
                  t.checkCurrent();
                  message = (l10n) =>
                      l10n.release_core_fleet_diagnostics(d.version, d.access);
                }, fresh: true)
              : null,
          child: Text(
            context
                .sharedL10n
                .release_core_fleet_webapp_screen_check_gateway_and_web_access_status,
          ),
        ),
        Text(
          context
              .sharedL10n
              .release_core_fleet_webapp_screen_these_settings_belong_to_the_machine_serving_this,
        ),
        TextButton(
          onPressed:
              _fwaBool(() => rust_fwa.fwaActionEnabled(busy: busy), () => !busy)
              ? () => run((t) async {
                  registry = await t.webappRegistry();
                }, fresh: true)
              : null,
          child: Text(
            context
                .sharedL10n
                .release_core_fleet_webapp_screen_read_webapp_gateway_registry,
          ),
        ),
        if (_fwaBool(
          () => rust_fwa.fwaRegistryVisible(has: registry != null),
          () => registry != null,
        ))
          if (registry case final r?)
            for (final entry in r.entries)
              Builder(
                builder: (context) {
                  final isLastUsed = r.lastUsed == entry.id;
                  final isPrimary = r.primary == entry.id;
                  final badgeCode = _fwaInt(
                    () => rust_fwa.fwaEntryBadgeCode(
                      isLastUsed: isLastUsed,
                      isPrimary: isPrimary,
                    ),
                    () => (isLastUsed ? 1 : 0) + (isPrimary ? 2 : 0),
                  );
                  return ListTile(
                    title: Text(entry.label),
                    subtitle: Text(
                      [
                        entry.kind,
                        entry.id,
                        if (badgeCode == 1 || badgeCode == 3)
                          context
                              .sharedL10n
                              .release_core_fleet_webapp_screen_last_used,
                        if (badgeCode == 2 || badgeCode == 3)
                          context
                              .sharedL10n
                              .release_core_fleet_webapp_screen_primary,
                      ].join(' · '),
                    ),
                    trailing: IconButton(
                      tooltip: context.sharedL10n
                          .release_core_fleet_webapp_screen_set_primary_2(
                            (entry.label).toString(),
                          ),
                      icon: Icon(
                        _fwaBool(
                              () => rust_fwa.fwaEntryStar(isPrimary: isPrimary),
                              () => isPrimary,
                            )
                            ? Icons.star
                            : Icons.star_border,
                      ),
                      onPressed:
                          _fwaBool(
                            () => rust_fwa.fwaPrimaryEnabled(
                              busy: busy,
                              isPrimary: isPrimary,
                            ),
                            () => !busy && !isPrimary,
                          )
                          ? () => run((t) => confirmPrimary(t, entry))
                          : null,
                    ),
                  );
                },
              ),
        TextButton(
          onPressed:
              _fwaBool(() => rust_fwa.fwaActionEnabled(busy: busy), () => !busy)
              ? () => run((t) async {
                  direction = await t.webappDirection();
                }, fresh: true)
              : null,
          child: Text(
            context
                .sharedL10n
                .release_core_fleet_webapp_screen_read_shared_display_preferences,
          ),
        ),
        if (_fwaBool(
          () => rust_fwa.fwaDirectionVisible(has: direction != null),
          () => direction != null,
        ))
          if (direction case final value?)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context
                      .sharedL10n
                      .release_core_fleet_webapp_screen_chat_text_direction_on_this_webapp_and_desktop,
                ),
                Wrap(
                  children: [
                    for (final d in WebappDirection.values)
                      Builder(
                        builder: (context) {
                          final isAuto = d.name == 'auto';
                          final isSelected = _fwaBool(
                            () => rust_fwa.fwaDirectionSelected(
                              valueIndex: value.index,
                              chipIndex: d.index,
                            ),
                            () => value == d,
                          );
                          return ChoiceChip(
                            label: Text(
                              _fwaInt(
                                        () => rust_fwa.fwaDirectionLabelCode(
                                          isAuto: isAuto,
                                        ),
                                        () => isAuto ? 1 : 0,
                                      ) ==
                                      1
                                  ? context.sharedL10n.appearance_automatic
                                  : d.name.toUpperCase(),
                            ),
                            selected: isSelected,
                            onSelected:
                                _fwaBool(
                                  () => rust_fwa.fwaDirectionChipEnabled(
                                    busy: busy,
                                    isSelected: isSelected,
                                  ),
                                  () => !busy && !isSelected,
                                )
                                ? (_) => run((t) async {
                                    direction = await t.setWebappDirection(d);
                                  })
                                : null,
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
        if (_fwaBool(
          () => rust_fwa.fwaBusyIndicatorVisible(busy: busy),
          () => busy,
        ))
          const LinearProgressIndicator(),
        if (_fwaBool(
          () => rust_fwa.fwaMessageVisible(has: message != null),
          () => message != null,
        ))
          if (message case final msg?) Text(msg(context.sharedL10n)),
      ],
    ),
  );
}
