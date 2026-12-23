import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../workspace/profile_presentation_store.dart';
import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';
import '../services/desktop_gateway_client.dart';
import '../services/connection_manager.dart';
import 'profile_admin_panel.dart';
import '../../src/rust/api/workspace_profiles_screen.dart' as rust_wpr;

final class _WprPlanError extends StateError {
  _WprPlanError(super.message);
}

/// Rust-only plan code validated to min..max; native failure throws
/// fail-loud, no Dart fallback.
int _wprPlan(int Function() c, int max, {int min = 0}) {
  final int code;
  try {
    code = c();
  } on _WprPlanError {
    rethrow;
  } catch (e) {
    throw _WprPlanError('workspace_profiles_screen.dart plan failed: $e');
  }
  if (code < min || code > max) {
    throw _WprPlanError(
      'workspace_profiles_screen.dart plan decline: $code (min $min max $max)',
    );
  }
  return code;
}

/// Administration has its own selection; it never switches the active chat.
class WorkspaceProfilesScreen extends StatefulWidget {
  const WorkspaceProfilesScreen({
    super.key,
    required this.owner,
    required this.route,
    required this.label,
    required this.connection,
    this.nextGen = false,
  });
  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  final String label;
  final SavedConnection connection;
  final bool nextGen;

  @override
  State<WorkspaceProfilesScreen> createState() =>
      _WorkspaceProfilesScreenState();
}

class _WorkspaceProfilesScreenState extends State<WorkspaceProfilesScreen> {
  late WorkspacePane _pane;
  late Future<ProfileRoster> _snapshot;
  DesktopGatewayClient? _scoped;
  WorkspacePane? _settingsPane;
  Future<RemoteProfileAdmin>? _settings;
  String? _selected;
  Object? _account;
  ProfilePresentationStore? _styles;

  void _bind() {
    _pane = widget.owner.pane();
    _account = ConnectionMutationBarrier.capture(widget.route.connectionId);
    _startRead();
  }

  void _startRead() {
    _clearSelection();
    _snapshot = _load();
    // A synchronous owner refusal can settle before FutureBuilder subscribes.
    // Its builder still receives the failure on the original future.
    _snapshot.ignore();
  }

  @override
  void initState() {
    super.initState();
    _bind();
    SharedPreferences.getInstance().then((p) {
      if (mounted) {
        // fence plain: listener/future tidak plan-gated
        setState(() => _styles = ProfilePresentationStore(p));
      }
    });
    ConnectionMutationBarrier.addListener(_accountChanged);
  }

  void _accountChanged() {
    final isCurrent = ConnectionMutationBarrier.isCurrent(
      widget.route.connectionId,
      _account,
    );
    if (isCurrent) {
      // fence plain: listener tidak plan-gated
      return;
    }
    _pane.invalidate();
    if (mounted) setState(_startRead);
  }

  @override
  void didUpdateWidget(WorkspaceProfilesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ownerEqual = widget.owner == oldWidget.owner;
    final routeEqual = ownerEqual ? widget.route == oldWidget.route : false;
    if (_wprPlan(
          () => rust_wpr.wprRebindCode(
            ownerEqual: ownerEqual,
            routeEqual: routeEqual,
          ),
          1,
        ) ==
        1) {
      _pane.close();
      _bind();
    }
  }

  void _clearSelection() {
    _settingsPane?.close();
    _settingsPane = null;
    _scoped?.close();
    _scoped = null;
    _settings = null;
    _selected = null;
  }

  void _select(ProfileRoster roster, String name) {
    final targetCurrent = roster.target.isCurrent;
    final idEqual = targetCurrent
        ? widget.connection.id == widget.owner.connectionId
        : false;
    final baseUrlEqual = idEqual
        ? DesktopGatewayClient.normalizedGatewayBaseUrl(widget.connection) ==
              widget.owner.expectedBaseUrl
        : false;
    if (_wprPlan(
          () => rust_wpr.wprSelectGuardCode(
            targetCurrent: targetCurrent,
            connectionIdEqual: idEqual,
            baseUrlEqual: baseUrlEqual,
          ),
          1,
        ) ==
        1) {
      roster.chooseAgain();
      setState(_startRead);
      return;
    }
    _clearSelection();
    final owner = (_scoped = DesktopGatewayClient.fromConnection(
      widget.connection.copyWith(gatewayProfile: name),
    )).workspace;
    final pane = _settingsPane = owner.pane();
    _selected = name;
    _settings = pane
        .bind(owner.route())
        .then((t) => roster.settings(t, name))
        .then((admin) {
          admin.check();
          roster.rememberSettings(name);
          return admin;
        });
    _settings!.ignore();
    setState(() {});
  }

  Future<ProfileRoster> _load() async {
    final target = await _pane.bind(widget.route);
    final roster = await ProfileRoster.read(target);
    target.checkCurrent();
    final remembered = roster.appliesTo;
    if (_wprPlan(
          () => rust_wpr.wprRememberedCode(
            mounted: mounted,
            rememberedPresent: remembered != null,
          ),
          1,
        ) ==
        0) {
      _select(roster, remembered!);
    }
    return roster;
  }

  @override
  void dispose() {
    ConnectionMutationBarrier.removeListener(_accountChanged);
    _pane.close();
    _clearSelection();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.ng_profiles),
        actions: [
          IconButton(
            tooltip: l.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => setState(_startRead),
          ),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            title: Text(widget.label),
            subtitle:
                _wprPlan(
                      () => rust_wpr.wprRouteSubtitleCode(
                        profilePresent: widget.route.profile != null,
                      ),
                      1,
                    ) ==
                    0
                ? null
                : Text(widget.route.profile!),
          ),
          Expanded(
            child: FutureBuilder<ProfileRoster>(
              future: _snapshot,
              builder: (context, snapshot) {
                final futureCode = _wprPlan(
                  () => rust_wpr.wprFutureCode(
                    done: snapshot.connectionState == ConnectionState.done,
                    hasError: snapshot.hasError,
                  ),
                  2,
                );
                if (futureCode == 0) {
                  return Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: context.sharedL10n.loading,
                    ),
                  );
                }
                if (futureCode == 1) {
                  final error = snapshot.error;
                  final why = error is WorkspaceException
                      ? error.reason
                      : WorkspaceFailure.unavailable;
                  return Center(
                    child: Text(switch (_wprPlan(
                      () => rust_wpr.wprErrorCode(
                        denied: why == WorkspaceFailure.denied,
                        unsupported: why == WorkspaceFailure.unsupported,
                        stale: why == WorkspaceFailure.stale,
                        mismatch: why == WorkspaceFailure.mismatch,
                        insecure: why == WorkspaceFailure.insecure,
                      ),
                      4,
                    )) {
                      0 => l.ng_notify_permission_denied,
                      1 => l.ng_unsupported,
                      2 => l.ng_the_gateway_connection_dropped_try_again,
                      3 => 'HTTPS · ${l.check_the_connection_and_try_again}',
                      _ => l.check_the_connection_and_try_again,
                    }),
                  );
                }
                final roster = snapshot.requireData;
                if (_wprPlan(
                      () => rust_wpr.wprBodyCode(
                        settingsPresent: _settings != null,
                      ),
                      1,
                    ) ==
                    0) {
                  return Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.arrow_back),
                        title: Text(
                          context.sharedL10n
                              .release_core_workspace_profiles_screen_applies_to(
                                (_selected).toString(),
                              ),
                        ),
                        subtitle: Text(
                          context
                              .sharedL10n
                              .release_core_workspace_profiles_screen_choose_another_profile,
                        ),
                        onTap: () {
                          roster.chooseAgain();
                          setState(_startRead);
                        },
                      ),
                      Expanded(
                        child: FutureBuilder<RemoteProfileAdmin>(
                          future: _settings,
                          builder: (_, s) {
                            final settingsCode = _wprPlan(
                              () => rust_wpr.wprFutureCode(
                                done: s.connectionState == ConnectionState.done,
                                hasError: s.hasError,
                              ),
                              2,
                            );
                            if (settingsCode == 0) {
                              return Center(
                                child: CircularProgressIndicator(
                                  semanticsLabel: context.sharedL10n.loading,
                                ),
                              );
                            }
                            if (settingsCode == 1) {
                              return Center(
                                child: Text(
                                  context
                                      .sharedL10n
                                      .release_core_workspace_profiles_screen_could_not_verify_the_selected_profile_on_this,
                                ),
                              );
                            }
                            return ProfileAdminPanel(
                              key: ValueKey(s.requireData),
                              admin: s.requireData,
                              connection: widget.connection.copyWith(
                                gatewayProfile: _selected,
                              ),
                              nextGen: widget.nextGen,
                              label: widget.label,
                              onRosterChanged: () {
                                roster.chooseAgain();
                                setState(_startRead);
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  );
                }
                final names = roster.names.keys.toList();
                return ListView.builder(
                  itemCount: _wprPlan(
                    () => rust_wpr.wprItemCount(namesLen: names.length),
                    names.length + 1,
                    min: names.length + 1,
                  ),
                  itemBuilder: (_, i) =>
                      _wprPlan(
                            () => rust_wpr.wprItemCode(
                              index: i,
                              namesLen: names.length,
                            ),
                            1,
                          ) ==
                          0
                      ? ListTile(
                          leading: const Icon(Icons.person_add_alt),
                          title: Text(
                            context
                                .sharedL10n
                                .release_core_workspace_profiles_screen_create_profile,
                          ),
                          onTap: () async {
                            final newName = await profileInput(
                              context,
                              context
                                  .sharedL10n
                                  .release_core_workspace_profiles_screen_create_profile,
                              context
                                  .sharedL10n
                                  .release_core_workspace_profiles_screen_new_profile_id,
                              widget.label,
                            );
                            if (_wprPlan(
                                  () => rust_wpr.wprCreateCode(
                                    newNamePresent: newName != null,
                                    mounted: mounted,
                                  ),
                                  1,
                                ) ==
                                1) {
                              return;
                            }
                            try {
                              await roster.create(newName!);
                              if (mounted) {
                                // fence plain: post-await tidak plan-gated
                                setState(_startRead);
                              }
                            } catch (e) {
                              if (mounted) {
                                // fence plain: catch tidak plan-gated
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(content: Text(profileError(e))),
                                );
                              }
                            }
                          },
                        )
                      : ListTile(
                          leading: Icon(
                            Icons.person_outline,
                            color: _styles
                                ?.read(
                                  widget.connection.copyWith(
                                    gatewayProfile: names[i],
                                  ),
                                )
                                ?.style
                                .rail,
                          ),
                          title: Text(names[i]),
                          subtitle:
                              _wprPlan(
                                    () => rust_wpr.wprProfileSubtitleCode(
                                      descriptionLen:
                                          roster.names[names[i]]!.length,
                                    ),
                                    1,
                                  ) ==
                                  0
                              ? null
                              : Text(roster.names[names[i]]!),
                          onTap: () => _select(roster, names[i]),
                        ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
