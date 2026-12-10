import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/service_strings.dart';
import '../l10n/workspace_strings.dart';

import '../../nextgen/data/chat_controller.dart';
import '../../nextgen/ui/connect_screen.dart';
import '../services/gateway_fleet.dart';
import '../services/remote_workspace.dart';
import 'fleet_managed_ssh_screen.dart';
import 'fleet_webapp_screen.dart';
import 'fleet_ssh_screen.dart';
import 'fleet_updates_screen.dart';

import '../../src/rust/api/fleet_screen.dart' as rust_flt;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _fltInit = false;
void _noteFlt() {
  if (!_fltInit) {
    _fltInit = true;
    RustLib.init().catchError((_) {});
  }
}

bool _fltBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteFlt();
    return f();
  }
}

int _fltInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteFlt();
    return f();
  }
}

/// Owned above navigation: switching visible gateways doesn't reroute or close
/// an attached conversation. Only explicit disconnect/account edits end it.
class FleetScope extends InheritedWidget {
  const FleetScope({super.key, required this.fleet, required super.child});
  final GatewayFleet fleet;
  static GatewayFleet of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FleetScope>()!.fleet;
  @override
  bool updateShouldNotify(FleetScope oldWidget) => _fltBool(
    () => rust_flt.fltScopeNotify(fleetChanged: fleet != oldWidget.fleet),
    () => fleet != oldWidget.fleet,
  );
}

String fleetError(Object e, [AppLocalizations? strings]) {
  final l10n = strings ?? serviceStrings;
  final reason = e is WorkspaceException ? e.reason : null;
  final code = _fltInt(
    () => rust_flt.fltErrorCode(
      unsupported: reason == WorkspaceFailure.unsupported,
      denied: reason == WorkspaceFailure.denied,
      insecure: reason == WorkspaceFailure.insecure,
      staleOrMismatch:
          reason == WorkspaceFailure.stale ||
          reason == WorkspaceFailure.mismatch,
    ),
    () => switch (reason) {
      WorkspaceFailure.unsupported => 0,
      WorkspaceFailure.denied => 1,
      WorkspaceFailure.insecure => 2,
      WorkspaceFailure.stale || WorkspaceFailure.mismatch => 3,
      _ => 4,
    },
  );
  return switch (code) {
    0 =>
      l10n.release_core_fleet_screen_this_gateway_does_not_offer_this_service,
    1 =>
      l10n.release_core_fleet_screen_sign_in_or_permission_required_on_this_gateway,
    2 => l10n.release_core_fleet_screen_a_secure_gateway_address_is_required,
    3 =>
      l10n.release_core_fleet_screen_the_owner_changed_refresh_before_continuing,
    _ =>
      l10n.release_core_fleet_screen_could_not_verify_the_operation_check_the_gateway,
  };
}

void _notice(BuildContext context, Object e) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(fleetError(e, context.sharedL10n))));

Future<void> enrollFleetAddress(
  BuildContext context,
  GatewayFleet fleet, {
  Uri? address,
  String? label,
}) async {
  // A discovered URL only pre-fills the ordinary new-account flow. Never pass
  // the discovery gateway's SavedConnection, certificate or Portal session.
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (ctx) => NgConnectScreen(
        connManager: fleet.manager,
        firstRun: false,
        fleetEnrollment: true,
        initialAddress: address,
        initialLabel: label,
        onCancel: () => Navigator.pop(ctx),
        onConnected: (_) => Navigator.pop(ctx),
      ),
    ),
  );
}

class FleetScreen extends StatefulWidget {
  const FleetScreen({super.key, required this.serving, required this.label});
  final RemoteWorkspaceOwner? serving;
  final String label;
  @override
  State<FleetScreen> createState() => _FleetScreenState();
}

class _FleetScreenState extends State<FleetScreen> {
  @override
  Widget build(BuildContext context) {
    final fleet = FleetScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.sharedL10n.release_core_more_pane_gateway_fleet),
      ),
      body: ListenableBuilder(
        listenable: fleet,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(12),
          children: [
            ListTile(
              leading: const Icon(Icons.key_outlined),
              title: Text(
                context.sharedL10n.release_core_fleet_screen_verified_ssh,
              ),
              subtitle: Text(
                context
                    .sharedL10n
                    .release_core_fleet_screen_confirm_a_host_key_inspect_a_remote_service,
              ),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const FleetSshScreen()),
              ),
            ),
            if (widget.serving case final owner?)
              ListTile(
                leading: const Icon(Icons.cloud_sync_outlined),
                title: Text(context.sharedL10n.fleet_managed_ssh_title),
                subtitle: Text(widget.label),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => FleetManagedSshScreen(
                      owner: owner,
                      label: widget.label,
                    ),
                  ),
                ),
              ),
            if (widget.serving case final owner?)
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(
                  context
                      .sharedL10n
                      .release_core_fleet_screen_cloud_and_desktop_webapp,
                ),
                subtitle: Text(widget.label),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => FleetWebappScreen(
                      owner: owner,
                      label: widget.label,
                      fleet: fleet,
                    ),
                  ),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.add_link),
              title: Text(
                context
                    .sharedL10n
                    .release_core_fleet_screen_register_an_existing_gateway_or_webapp,
              ),
              subtitle: Text(
                context
                    .sharedL10n
                    .release_core_fleet_screen_sign_in_to_its_address_nothing_is_hosted,
              ),
              onTap: () async {
                await enrollFleetAddress(context, fleet);
                if (_fltBool(
                  () => rust_flt.fltEnrollSetstate(mounted: mounted),
                  () => mounted,
                )) {
                  setState(() {});
                }
              },
            ),
            const Divider(),
            ListTile(
              title: Text(
                context.sharedL10n.release_core_fleet_screen_fleet_updates,
              ),
              leading: const Icon(Icons.system_update_alt),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => FleetUpdatesScreen(fleet: fleet),
                ),
              ),
            ),
            for (final c in fleet.manager.getConnections())
              if (fleet.host(c.id) case final h?)
                _GatewayGroup(key: ObjectKey(h), host: h, fleet: fleet)
              else
                ListTile(
                  title: Text(c.label),
                  subtitle: Text(c.gatewayProfile ?? c.host),
                  trailing: TextButton(
                    onPressed:
                        _fltBool(
                          () => rust_flt.fltConnectEnabled(
                            hasDashboardAuth: c.hasDashboardAuth,
                          ),
                          () => c.hasDashboardAuth,
                        )
                        ? () async {
                            try {
                              await fleet.attach(c.id);
                            } catch (e) {
                              if (_fltBool(
                                () => rust_flt.fltAttachNotice(
                                  mounted: context.mounted,
                                ),
                                () => context.mounted,
                              )) {
                                if (!context.mounted) return;
                                _notice(context, e);
                              }
                            }
                          }
                        : null,
                    child: Text(context.sharedL10n.connect),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _GatewayGroup extends StatelessWidget {
  const _GatewayGroup({
    super.key,
    required this.host,
    required this.fleet,
    this.childProfile = false,
  });
  final bool childProfile;
  final FleetHost host;
  final GatewayFleet fleet;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: host,
    builder: (context, _) {
      final target = host.target;
      final c = host.gateway.connection;
      return Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(c.label),
              subtitle: Text(
                [
                  c.gatewayProfile ??
                      context
                          .sharedL10n
                          .release_core_fleet_webapp_screen_serving_profile,
                  fleetGatewayStateLabel(
                    context.sharedL10n,
                    host.gateway.state.phase.name,
                  ),
                ].join(' · '),
              ),
              trailing: Wrap(
                children: [
                  IconButton(
                    tooltip: context
                        .sharedL10n
                        .release_core_fleet_screen_refresh_roster,
                    onPressed:
                        _fltBool(
                          () =>
                              rust_flt.fltRefreshEnabled(loading: host.loading),
                          () => !host.loading,
                        )
                        ? host.refresh
                        : null,
                    icon: const Icon(Icons.refresh),
                  ),
                  if (_fltBool(
                    () => rust_flt.fltDisconnectVisible(
                      childProfile: childProfile,
                    ),
                    () => !childProfile,
                  ))
                    IconButton(
                      tooltip: context.sharedL10n
                          .release_core_fleet_screen_disconnect(
                            (c.label).toString(),
                          ),
                      onPressed: () => fleet.detach(c.id),
                      icon: const Icon(Icons.link_off),
                    ),
                ],
              ),
            ),
            if (_fltInt(
                  () => rust_flt.fltPrimaryCode(
                    loading: host.loading,
                    childProfile: childProfile,
                  ),
                  () => host.loading ? 0 : (!childProfile ? 1 : 2),
                ) ==
                0)
              const LinearProgressIndicator()
            else if (_fltInt(
                  () => rust_flt.fltPrimaryCode(
                    loading: host.loading,
                    childProfile: childProfile,
                  ),
                  () => host.loading ? 0 : (!childProfile ? 1 : 2),
                ) ==
                1)
              CheckboxListTile(
                title: Text(
                  context
                      .sharedL10n
                      .release_core_fleet_screen_open_this_gateway_on_launch,
                ),
                subtitle: Text(
                  context
                      .sharedL10n
                      .release_core_fleet_screen_primary_for_ares_does_not_change_the_last,
                ),
                value: GatewayFleet.primaryId(fleet.manager, [c]) == c.id,
                onChanged: (_) async {
                  try {
                    await fleet.togglePrimary(host);
                  } catch (e) {
                    if (context.mounted) _notice(context, e);
                  }
                },
              ),
            if (_fltBool(
              () => rust_flt.fltReconnectVisible(childProfile: childProfile),
              () => !childProfile,
            ))
              SwitchListTile(
                title: Text(
                  context
                      .sharedL10n
                      .release_core_fleet_screen_reconnect_in_fleet_on_launch,
                ),
                value: fleet.remembered(c.id),
                onChanged: (v) async {
                  try {
                    await fleet.remember(host, v);
                  } catch (e) {
                    if (context.mounted) _notice(context, e);
                  }
                },
              ),
            if (_fltInt(
                  () => rust_flt.fltRosterCode(
                    loading: host.loading,
                    hasFailure: host.failure != null,
                    hasTarget: target != null,
                  ),
                  () => host.loading
                      ? 0
                      : (host.failure != null ? 1 : (target != null ? 2 : 3)),
                ) ==
                0)
              const SizedBox.shrink()
            else if (_fltInt(
                  () => rust_flt.fltRosterCode(
                    loading: host.loading,
                    hasFailure: host.failure != null,
                    hasTarget: target != null,
                  ),
                  () => host.loading
                      ? 0
                      : (host.failure != null ? 1 : (target != null ? 2 : 3)),
                ) ==
                1)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  fleetError(
                    WorkspaceException(host.failure!),
                    context.sharedL10n,
                  ),
                ),
              )
            else if (_fltInt(
                  () => rust_flt.fltRosterCode(
                    loading: host.loading,
                    hasFailure: host.failure != null,
                    hasTarget: target != null,
                  ),
                  () => host.loading
                      ? 0
                      : (host.failure != null ? 1 : (target != null ? 2 : 3)),
                ) ==
                2) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child:
                    _fltInt(
                          () => rust_flt.fltProfileHeaderCode(
                            childProfile: childProfile,
                          ),
                          () => childProfile ? 1 : 0,
                        ) ==
                        1
                    ? Text(c.gatewayProfile!)
                    : Wrap(
                        children: [
                          for (final name in host.profiles)
                            ActionChip(
                              label: Text(name),
                              onPressed:
                                  _fltBool(
                                    () => rust_flt.fltChipEnabled(
                                      isCurrent: name == c.gatewayProfile,
                                    ),
                                    () => name != c.gatewayProfile,
                                  )
                                  ? () {
                                      final displayed = target;
                                      if (displayed == null) return;
                                      try {
                                        host.attachProfile(name, displayed);
                                      } catch (e) {
                                        _notice(context, e);
                                      }
                                    }
                                  : null,
                            ),
                        ],
                      ),
              ),
              for (final r in host.sessions)
                ListTile(
                  leading: const Icon(Icons.chat_outlined),
                  title: Text(r.title),
                  subtitle: Text(r.profile),
                  onTap: () async {
                    try {
                      // The default profile can change on the server. Attach a
                      // named owner before opening any conversation on it.
                      if (_fltInt(
                            () => rust_flt.fltSessionOpenCode(
                              hasGatewayProfile: c.gatewayProfile != null,
                            ),
                            () => c.gatewayProfile != null ? 1 : 0,
                          ) ==
                          0) {
                        final displayed = target;
                        if (displayed == null) return;
                        host.attachProfile(r.profile, displayed);
                        return;
                      }
                      final displayed = target;
                      if (displayed == null) return;
                      final chat = await host.openSession(r, displayed);
                      if (_fltBool(
                        () => rust_flt.fltOpenNav(
                          mounted: context.mounted,
                          current: host.current,
                        ),
                        () => context.mounted && host.current,
                      )) {
                        if (!context.mounted) return;
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => _FleetChat(
                              fleet: fleet,
                              host: host,
                              row: r,
                              chat: chat,
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) _notice(context, e);
                    }
                  },
                ),
              if (_fltBool(
                () => rust_flt.fltSessionsEmptyVisible(
                  sessionsEmpty: host.sessions.isEmpty,
                ),
                () => host.sessions.isEmpty,
              ))
                ListTile(
                  title: Text(
                    context
                        .sharedL10n
                        .release_core_fleet_screen_no_sessions_for_this_profile,
                  ),
                ),
              if (_fltBool(
                () => rust_flt.fltMoreVisible(hasMore: host.hasMore),
                () => host.hasMore,
              ))
                TextButton(
                  onPressed: () => host.refresh(more: true),
                  child: Text(
                    context.sharedL10n.release_core_fleet_screen_more_sessions,
                  ),
                ),
            ],
            if (_fltBool(
              () => rust_flt.fltAttachedVisible(childProfile: childProfile),
              () => !childProfile,
            ))
              for (final p in host.attachedProfiles)
                _GatewayGroup(
                  key: ObjectKey(p),
                  host: p,
                  fleet: fleet,
                  childProfile: true,
                ),
          ],
        ),
      );
    },
  );
}

class _FleetChat extends StatefulWidget {
  const _FleetChat({
    required this.fleet,
    required this.host,
    required this.row,
    required this.chat,
  });
  final GatewayFleet fleet;
  final FleetHost host;
  final FleetSession row;
  final NgChatController chat;
  @override
  State<_FleetChat> createState() => _FleetChatState();
}

class _FleetChatState extends State<_FleetChat> {
  final input = TextEditingController();
  bool sending = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> send(WorkspaceTarget displayed) async {
    if (_fltBool(
      () => rust_flt.fltSendRefused(
        sending: sending,
        textEmpty: input.text.trim().isEmpty,
      ),
      () => sending || input.text.trim().isEmpty,
    )) {
      return;
    }
    setState(() => sending = true);
    final text = input.text;
    try {
      if (!await widget.host.send(widget.row, widget.chat, text, displayed)) {
        throw const WorkspaceException(WorkspaceFailure.unavailable);
      }
      if (_fltBool(
        () => rust_flt.fltSendClear(
          mounted: mounted,
          textSame: input.text == text,
        ),
        () => mounted && input.text == text,
      )) {
        input.clear();
      }
    } catch (e) {
      if (_fltBool(
        () => rust_flt.fltSendNotice(mounted: mounted),
        () => mounted,
      )) {
        if (!mounted) return;
        _notice(context, e);
      }
    } finally {
      if (_fltBool(
        () => rust_flt.fltSendSettle(mounted: mounted),
        () => mounted,
      )) {
        setState(() => sending = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        '${widget.host.gateway.connection.label} / ${widget.row.profile}',
      ),
    ),
    body: ListenableBuilder(
      listenable: widget.fleet,
      builder: (context, _) {
        if (!_fltBool(
          () => rust_flt.fltChatCurrent(current: widget.host.current),
          () => widget.host.current,
        )) {
          return Center(
            child: Text(
              context
                  .sharedL10n
                  .release_core_fleet_screen_this_gateway_was_disconnected,
            ),
          );
        }
        final chat = widget.chat;
        return ListenableBuilder(
          listenable: Listenable.merge([chat, widget.host]),
          builder: (context, _) => SafeArea(
            child: Column(
              children: [
                ListTile(
                  title: Text(widget.row.title),
                  subtitle: Text(widget.row.id),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final item in chat.items)
                        if (_fltBool(
                          () => rust_flt.fltItemVisible(
                            isUser: item is NgUserItem,
                            isAssistant: item is NgAssistantItem,
                          ),
                          () => item is NgUserItem || item is NgAssistantItem,
                        ))
                          ListTile(
                            title: Text(
                              _fltInt(
                                        () => rust_flt.fltItemRoleCode(
                                          isUser: item is NgUserItem,
                                        ),
                                        () => item is NgUserItem ? 1 : 0,
                                      ) ==
                                      1
                                  ? context.sharedL10n.history_role_user
                                  : context.sharedL10n.task_role_assistant,
                            ),
                            subtitle: SelectableText(
                              item is NgUserItem
                                  ? item.text
                                  : (item as NgAssistantItem).text,
                            ),
                          ),
                      if (_fltBool(
                        () => rust_flt.fltHistoryErrorVisible(
                          hasHistoryError: chat.historyError != null,
                          hasError: chat.error != null,
                        ),
                        () => chat.historyError != null || chat.error != null,
                      ))
                        Text(
                          context
                              .sharedL10n
                              .release_core_fleet_screen_some_conversation_data_could_not_be_loaded,
                        ),
                    ],
                  ),
                ),
                if (_fltBool(
                  () => rust_flt.fltRunningVisible(running: chat.running),
                  () => chat.running,
                ))
                  const LinearProgressIndicator(),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        decoration: InputDecoration(
                          hintText: context
                              .sharedL10n
                              .release_core_fleet_screen_message_this_session,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: context
                          .sharedL10n
                          .release_core_fleet_screen_send_to_this_session,
                      onPressed:
                          _fltBool(
                            () => rust_flt.fltSendEnabled(
                              hasTarget: widget.host.target != null,
                              hasRuntime: chat.runtimeId != null,
                              running: chat.running,
                              sending: sending,
                            ),
                            () =>
                                widget.host.target != null &&
                                chat.runtimeId != null &&
                                !chat.running &&
                                !sending,
                          )
                          ? () {
                              final displayed = widget.host.target;
                              if (displayed != null) send(displayed);
                            }
                          : null,
                      icon: const Icon(Icons.send),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
