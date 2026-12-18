import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/connection_mutation_barrier.dart';
import '../services/remote_workspace.dart';

import '../../src/rust/api/workspace_discovery_view.dart' as rust_wdv;

final class _WdvPlanError extends StateError {
  _WdvPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _wdvBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _WdvPlanError('workspace_discovery_view plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _wdvInt(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _WdvPlanError('workspace_discovery_view plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _WdvPlanError(
      'workspace_discovery_view plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust count validated to 0..max; out-of-range throws.
int _wdvCount(Object Function() call, int max) => _wdvInt(call, max);

/// A read/modify/write is shared across panes addressing the same physical
/// preference. An old pane must not overwrite a sibling's hidden roots.
class DiscoveryFilterPreferences {
  DiscoveryFilterPreferences(this.target);
  final WorkspaceTarget target;
  static final _pending = <String, Future<void>>{};

  Future<WorkspaceRepoFilters> read() => _access();

  Future<WorkspaceRepoFilters> setHidden(String path, bool hide) =>
      _access((current) {
        final hidden = {...current.hidden};
        hide ? hidden.add(path) : hidden.remove(path);
        return WorkspaceRepoFilters(
          roots: current.roots,
          exclusions: current.exclusions,
          hidden: hidden,
        );
      });

  Future<WorkspaceRepoFilters> setSubtrees(
    WorkspaceRepoFilters displayed,
    Iterable<String> roots,
    Iterable<String> exclusions,
  ) => _access((current) {
    if (!setEquals(current.roots, displayed.roots) ||
        !setEquals(current.exclusions, displayed.exclusions)) {
      throw const WorkspaceException(WorkspaceFailure.mismatch);
    }
    return WorkspaceRepoFilters(
      roots: roots,
      exclusions: exclusions,
      hidden: current.hidden,
    );
  });

  Future<WorkspaceRepoFilters> _access([
    WorkspaceRepoFilters Function(WorkspaceRepoFilters)? change,
  ]) async {
    final scope = target.discoveryPreferenceScope;
    final key = 'repo_discovery.v1.${sha256.convert(utf8.encode(scope))}';
    final before = _pending[key];
    final operation = () async {
      if (before != null) await before;
      target.checkCurrent();
      final storage = SharedPreferencesAsync();
      final raw = await storage.getString(key);
      target.checkCurrent();
      final current = raw == null ? WorkspaceRepoFilters() : _decode(raw);
      if (change == null) return current;
      final next = change(current);
      final encoded = jsonEncode({
        'roots': next.roots.toList(),
        'exclusions': next.exclusions.toList(),
        'hidden': next.hidden.toList(),
      });
      target.checkCurrent();
      await storage.setString(key, encoded);
      target.checkCurrent();
      final confirmed = await storage.getString(key);
      target.checkCurrent();
      if (confirmed != encoded) {
        throw const WorkspaceException(WorkspaceFailure.mismatch);
      }
      return _decode(confirmed!);
    }();
    final tail = _pending[key] = operation.then<void>(
      (_) {},
      onError: (_, _) {},
    );
    try {
      return await operation;
    } on WorkspaceException {
      rethrow;
    } catch (_) {
      target.checkCurrent();
      throw const WorkspaceException(WorkspaceFailure.unavailable);
    } finally {
      if (identical(_pending[key], tail)) _pending.remove(key);
    }
  }

  static WorkspaceRepoFilters _decode(String encoded) {
    final data = jsonDecode(encoded);
    return WorkspaceRepoFilters(
      roots: (data['roots'] as List).cast<String>(),
      exclusions: (data['exclusions'] as List).cast<String>(),
      hidden: (data['hidden'] as List).cast<String>(),
    );
  }
}

/// Both Projects layouts use the gateway that supplied their route.
class WorkspaceDiscoveryView extends StatelessWidget {
  const WorkspaceDiscoveryView({
    super.key,
    required this.owner,
    required this.route,
  });
  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;

  @override
  Widget build(BuildContext context) =>
      _DiscoveryPane(key: ValueKey((owner, route)), owner: owner, route: route);
}

class _DiscoveryPane extends StatefulWidget {
  const _DiscoveryPane({
    required super.key,
    required this.owner,
    required this.route,
  });
  final RemoteWorkspaceOwner owner;
  final WorkspaceRoute route;
  @override
  State<_DiscoveryPane> createState() => _DiscoveryPaneState();
}

class _DiscoveryPaneState extends State<_DiscoveryPane> {
  late final _pane = widget.owner.pane();
  late final Object? _account;
  final _roots = TextEditingController();
  final _exclusions = TextEditingController();
  WorkspaceTarget? _target;
  WorkspaceRepoDiscovery? _snapshot;
  WorkspaceRepoFilters? _filters;
  WorkspaceFailure? _failure;
  bool _busy = false;
  bool _filtersExpanded = false;
  bool _hiddenExpanded = false;

  @override
  void initState() {
    super.initState();
    _account = ConnectionMutationBarrier.capture(widget.route.connectionId);
    ConnectionMutationBarrier.addListener(_accountChanged);
    _load();
  }

  void _accountChanged() {
    // Plain fence: revocation cleanup must never be gated by a plan.
    if (ConnectionMutationBarrier.isCurrent(
      widget.route.connectionId,
      _account,
    )) {
      return;
    }
    _pane.close();
    _roots.clear();
    _exclusions.clear();
    if (!mounted) return;
    setState(() {
      _target = null;
      _snapshot = null;
      _filters = null;
      _failure = WorkspaceFailure.stale;
      _busy = false;
    });
  }

  @override
  void dispose() {
    try {
      _pane.close();
    } finally {
      try {
        ConnectionMutationBarrier.removeListener(_accountChanged);
      } finally {
        try {
          _roots.dispose();
        } finally {
          try {
            _exclusions.dispose();
          } finally {
            super.dispose();
          }
        }
      }
    }
  }

  /// A refresh may bind a fresh socket. A Scan gesture may only act upon
  /// the exact target whose policy was on screen when the user requested it.
  Future<void> _load({WorkspaceTarget? scanTarget}) async {
    if (_wdvBool(
      () => rust_wdv.wdvLoadBlocked(
        mounted: mounted,
        busy: _busy,
        scanPresent: scanTarget != null,
        scanMismatch: scanTarget != null && scanTarget != _target,
      ),
    )) {
      return;
    }
    // Plan evaluated before any mutation: a plan failure must not leave
    // _busy set with no finally to clear it.
    final loadClears = _wdvBool(
      () => rust_wdv.wdvLoadClears(scanPresent: scanTarget != null),
    );
    final scanFlag = _wdvBool(
      () => rust_wdv.wdvScanFlag(scanPresent: scanTarget != null),
    );
    setState(() {
      _busy = true;
      _failure = null;
      if (loadClears) {
        _target = null;
        _snapshot = null;
        _filters = null;
      }
    });
    try {
      final target = scanTarget ?? await _pane.bind(widget.route);
      final snapshot = await target.discoverRepositories(scan: scanFlag);
      final filters = await DiscoveryFilterPreferences(target).read();
      // Plain fence post-side-effect: applying finished work must not be
      // gated by a plan.
      if (!mounted) return;
      target.checkCurrent();
      setState(() {
        _target = target;
        _snapshot = snapshot;
        _showFilters(filters);
      });
    } on WorkspaceException catch (e) {
      // Plain fence: the original error must never be masked by a plan.
      if (!mounted) return;
      setState(() {
        _failure = e.reason;
        _snapshot = null;
        _target = null;
        _filters = null;
      });
    } finally {
      // Plain fence: _busy must clear and the original error must win.
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showFilters(WorkspaceRepoFilters filters) {
    _filters = filters;
    _roots.text = filters.roots.join('\n');
    _exclusions.text = filters.exclusions.join('\n');
  }

  Future<void> _edit(
    WorkspaceTarget target,
    WorkspaceRepoFilters displayed,
    Future<WorkspaceRepoFilters> Function(DiscoveryFilterPreferences) change, {
    bool updateFields = false,
  }) async {
    if (_wdvBool(
      () => rust_wdv.wdvEditBlocked(
        mounted: mounted,
        busy: _busy,
        targetMismatch: target != _target,
        displayedMismatch: displayed != _filters,
      ),
    )) {
      return;
    }
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final filters = await change(DiscoveryFilterPreferences(target));
      // Plain fence post-persistence: applying the stored result must not
      // be gated by a plan, or the pane wedges on stale filters.
      if (!mounted) return;
      target.checkCurrent();
      final bool showFields;
      try {
        showFields = _wdvBool(
          () => rust_wdv.wdvEditShowFields(
            updateFields: updateFields,
            rootsSame: setEquals(displayed.roots, filters.roots),
            exclusionsSame: setEquals(displayed.exclusions, filters.exclusions),
          ),
        );
      } on _WdvPlanError {
        final plainShow =
            updateFields ||
            !setEquals(displayed.roots, filters.roots) ||
            !setEquals(displayed.exclusions, filters.exclusions);
        setState(() {
          if (plainShow) {
            _showFilters(filters);
          } else {
            _filters = filters;
          }
        });
        rethrow;
      }
      setState(() {
        if (showFields) {
          _showFilters(filters);
        } else {
          _filters = filters;
        }
      });
    } on WorkspaceException catch (e) {
      // Plain fence: the original error must never be masked by a plan.
      if (!mounted) return;
      final bool failureClears;
      try {
        failureClears = _wdvBool(
          () => rust_wdv.wdvEditFailureClears(
            isInvalid: e.reason == WorkspaceFailure.invalid,
          ),
        );
      } on _WdvPlanError {
        setState(() {
          _failure = e.reason;
          if (e.reason != WorkspaceFailure.invalid) {
            _snapshot = null;
            _filters = null;
          }
        });
        rethrow;
      }
      setState(() {
        _failure = e.reason;
        if (failureClears) {
          _snapshot = null;
          _filters = null;
        }
      });
    } finally {
      // Plain fence: _busy must clear and the original error must win.
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final target = _target;
    final stale = _wdvBool(
      () => rust_wdv.wdvStale(
        targetNull: target == null,
        isCurrent: target?.isCurrent ?? false,
      ),
    );
    final snapshot = _wdvBool(() => rust_wdv.wdvSnapshotShown(stale: stale))
        ? _snapshot
        : null;
    final filters = _filters;
    final repos =
        snapshot?.repos.where((r) => filters!.shows(r.root)).toList() ?? [];
    final failure = switch (_wdvInt(
      () =>
          rust_wdv.wdvFailureCode(stale: stale, failureNull: _failure == null),
      2,
    )) {
      0 => WorkspaceFailure.stale,
      2 => _failure,
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          container: true,
          header: true,
          label: context
              .sharedL10n
              .release_core_workspace_discovery_view_repository_discovery,
          child: ExcludeSemantics(
            child: Text(
              context
                  .sharedL10n
                  .release_core_workspace_discovery_view_repository_discovery,
            ),
          ),
        ),
        actions: [
          Semantics(
            container: true,
            button: true,
            enabled: _wdvBool(() => rust_wdv.wdvRefreshEnabled(busy: _busy)),
            label: context
                .sharedL10n
                .release_core_workspace_discovery_view_refresh_results,
            onTap: _wdvBool(() => rust_wdv.wdvRefreshEnabled(busy: _busy))
                ? () => _load()
                : null,
            child: ExcludeSemantics(
              child: IconButton(
                tooltip: context
                    .sharedL10n
                    .release_core_workspace_discovery_view_refresh_results,
                icon: const Icon(Icons.refresh),
                onPressed:
                    _wdvBool(() => rust_wdv.wdvRefreshEnabled(busy: _busy))
                    ? () => _load()
                    : null,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: _wdvCount(
            () => rust_wdv.wdvItemCount(reposCount: repos.length),
            repos.length + 1,
          ),
          itemBuilder: (context, index) {
            if (_wdvBool(() => rust_wdv.wdvRepoRow(index: index))) {
              final repo =
                  repos[_wdvInt(
                    () => rust_wdv.wdvRepoIndex(index: index),
                    index - 1,
                  )];
              return ListTile(
                // >=48dp row even at small text scale (WCAG 2.5.5).
                minTileHeight: 48,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _wdvInt(
                            () => rust_wdv.wdvLabelCode(
                              labelEmpty: repo.label.isEmpty,
                            ),
                            1,
                          ) ==
                          0
                      ? repo.root
                      : repo.label,
                ),
                subtitle: Text(
                  context.sharedL10n.release_core_discovery_repository_sessions(
                    repo.root,
                    repo.sessions,
                  ),
                ),
                trailing: Semantics(
                  container: true,
                  button: true,
                  enabled: _wdvBool(() => rust_wdv.wdvHideEnabled(busy: _busy)),
                  label: context.sharedL10n
                      .release_core_workspace_discovery_view_hide(
                        (repo.root).toString(),
                      ),
                  onTap: _wdvBool(() => rust_wdv.wdvHideEnabled(busy: _busy))
                      ? () => _edit(
                          target!,
                          filters!,
                          (store) => store.setHidden(repo.root, true),
                        )
                      : null,
                  child: ExcludeSemantics(
                    child: IconButton(
                      tooltip: context.sharedL10n
                          .release_core_workspace_discovery_view_hide(
                            (repo.root).toString(),
                          ),
                      icon: const Icon(Icons.visibility_off_outlined),
                      onPressed:
                          _wdvBool(() => rust_wdv.wdvHideEnabled(busy: _busy))
                          ? () => _edit(
                              target!,
                              filters!,
                              (store) => store.setHidden(repo.root, true),
                            )
                          : null,
                    ),
                  ),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_wdvBool(() => rust_wdv.wdvBusyShown(busy: _busy)))
                  LinearProgressIndicator(
                    semanticsLabel: context.sharedL10n.loading,
                  ),
                if (_wdvBool(
                  () => rust_wdv.wdvFailureShown(failureNull: failure == null),
                ))
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Text(switch (_wdvInt(
                      () => rust_wdv.wdvFailureMessageCode(
                        isInvalid: failure == WorkspaceFailure.invalid,
                        isUnsupported: failure == WorkspaceFailure.unsupported,
                        isDenied: failure == WorkspaceFailure.denied,
                        isStale: failure == WorkspaceFailure.stale,
                        isMismatch: failure == WorkspaceFailure.mismatch,
                      ),
                      5,
                    )) {
                      0 =>
                        context
                            .sharedL10n
                            .release_core_workspace_discovery_view_invalid_path_or_discovery_data_use_absolute_server,
                      1 =>
                        context
                            .sharedL10n
                            .release_core_workspace_discovery_view_this_gateway_does_not_support_repository_discovery,
                      2 =>
                        context
                            .sharedL10n
                            .release_core_workspace_discovery_view_the_gateway_denied_access_to_repository_discovery,
                      3 =>
                        context
                            .sharedL10n
                            .release_core_workspace_discovery_view_the_connection_changed_reopen_discovery_on_the_current,
                      4 =>
                        context
                            .sharedL10n
                            .release_core_workspace_discovery_view_the_displayed_settings_have_changed_refresh_before_trying,
                      _ =>
                        context
                            .sharedL10n
                            .release_core_workspace_discovery_view_could_not_load_or_verify_discovery_settings_refresh,
                    }),
                  ),
                if (_wdvBool(
                  () => rust_wdv.wdvContentShown(
                    snapshotNull: snapshot == null,
                    targetNull: target == null,
                    filtersNull: filters == null,
                  ),
                )) ...[
                  _hostPolicy(snapshot!, target!),
                  _localSettings(filters!, target),
                  const Divider(),
                  Semantics(
                    container: true,
                    header: true,
                    label: context.sharedL10n
                        .release_core_workspace_discovery_view_repositories_shown_of(
                          repos.length,
                          snapshot.repos.length,
                        ),
                    child: ExcludeSemantics(
                      child: Text(
                        context.sharedL10n
                            .release_core_workspace_discovery_view_repositories_shown_of(
                              repos.length,
                              snapshot.repos.length,
                            ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ),
                  if (_wdvInt(
                        () => rust_wdv.wdvEmptyCode(
                          reposEmpty: snapshot.repos.isEmpty,
                          shownEmpty: repos.isEmpty,
                        ),
                        2,
                      ) ==
                      0)
                    Semantics(
                      container: true,
                      liveRegion: true,
                      label: context
                          .sharedL10n
                          .release_core_workspace_discovery_view_the_gateway_returned_no_repositories,
                      child: ExcludeSemantics(
                        child: Text(
                          context
                              .sharedL10n
                              .release_core_workspace_discovery_view_the_gateway_returned_no_repositories,
                        ),
                      ),
                    )
                  else if (_wdvInt(
                        () => rust_wdv.wdvEmptyCode(
                          reposEmpty: snapshot.repos.isEmpty,
                          shownEmpty: repos.isEmpty,
                        ),
                        2,
                      ) ==
                      1)
                    Semantics(
                      container: true,
                      liveRegion: true,
                      label: context
                          .sharedL10n
                          .release_core_workspace_discovery_view_no_repositories_match_your_device_filters,
                      child: ExcludeSemantics(
                        child: Text(
                          context
                              .sharedL10n
                              .release_core_workspace_discovery_view_no_repositories_match_your_device_filters,
                        ),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _hostPolicy(WorkspaceRepoDiscovery snapshot, WorkspaceTarget target) {
    final policy = snapshot.policy;
    final l = context.sharedL10n;
    final scanning =
        _wdvInt(() => rust_wdv.wdvPolicyCode(policyNull: policy == null), 1) ==
            0
        ? l.release_core_workspace_discovery_view_this_gateway_did_not_report_a_scan_policy
        : l.release_core_discovery_scanning(
            _wdvInt(
                      () => rust_wdv.wdvPolicyEnabledCode(
                        enabled: policy!.enabled,
                      ),
                      1,
                    ) ==
                    0
                ? l.release_core_discovery_enabled
                : l.release_core_discovery_disabled,
          );
    final roots = policy == null
        ? null
        : l.release_core_discovery_roots(
            _wdvInt(
                      () => rust_wdv.wdvRootsCode(
                        rootsEmpty: policy.roots.isEmpty,
                      ),
                      1,
                    ) ==
                    0
                ? l.release_core_discovery_none
                : policy.roots.join('\n'),
          );
    final excluded = policy == null
        ? null
        : l.release_core_discovery_excluded(
            _wdvInt(
                      () => rust_wdv.wdvExcludedCode(
                        excludedEmpty: policy.excludedSubtrees.isEmpty,
                      ),
                      1,
                    ) ==
                    0
                ? l.release_core_discovery_none
                : policy.excludedSubtrees.join('\n'),
          );
    final hint =
        policy != null &&
            _wdvBool(
              () => rust_wdv.wdvConfigureHint(
                rootsEmpty: policy.roots.isEmpty,
                enabled: policy.enabled,
              ),
            )
        ? l.release_core_workspace_discovery_view_to_scan_folders_configure_repository_scanning_in_the
        : null;
    final cached = l
        .release_core_workspace_discovery_view_results_can_include_cached_repositories_and_repositories_with;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          container: true,
          header: true,
          label: l.release_core_workspace_discovery_view_gateway_scan_policy,
          child: ExcludeSemantics(
            child: Text(
              l.release_core_workspace_discovery_view_gateway_scan_policy,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        // The policy facts are one grouped node, not a run of
        // loose text nodes (WCAG 1.3.1); Scan stays separate.
        Semantics(
          container: true,
          label: [scanning, ?roots, ?excluded, ?hint, cached].join(' · '),
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(scanning),
                if (roots != null) Text(roots),
                if (excluded != null) Text(excluded),
                if (hint != null) Text(hint),
                const SizedBox(height: 8),
                Text(cached),
              ],
            ),
          ),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed:
              _wdvBool(
                () => rust_wdv.wdvScanEnabled(
                  busy: _busy,
                  policyNull: policy == null,
                  enabled: policy?.enabled ?? false,
                  rootsEmpty: policy?.roots.isEmpty ?? true,
                ),
              )
              ? () {
                  if (_wdvBool(
                    () => rust_wdv.wdvScanTapProceed(
                      snapshotSame: _snapshot == snapshot,
                    ),
                  )) {
                    _load(scanTarget: target);
                  }
                }
              : null,
          icon: const ExcludeSemantics(child: Icon(Icons.search)),
          label: Text(
            l.release_core_workspace_discovery_view_scan_gateway_roots,
          ),
        ),
      ],
    );
  }

  Widget _localSettings(
    WorkspaceRepoFilters filters,
    WorkspaceTarget target,
  ) => Column(
    children: [
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        minTileHeight: 48,
        onExpansionChanged: (expanded) =>
            setState(() => _filtersExpanded = expanded),
        // Title semantics merge into the tile node, giving it
        // button + expanded; children stay reachable (4.1.2).
        title: Semantics(
          button: true,
          expanded: _filtersExpanded,
          label:
              '${context.sharedL10n.release_core_workspace_discovery_view_filter_results_on_this_device} · ${context.sharedL10n.release_core_workspace_discovery_view_only_this_discovery_list_changes_not_the_gateway}',
          child: ExcludeSemantics(
            child: Text(
              context
                  .sharedL10n
                  .release_core_workspace_discovery_view_filter_results_on_this_device,
            ),
          ),
        ),
        subtitle: ExcludeSemantics(
          child: Text(
            context
                .sharedL10n
                .release_core_workspace_discovery_view_only_this_discovery_list_changes_not_the_gateway,
          ),
        ),
        children: [
          _pathField(
            _roots,
            context
                .sharedL10n
                .release_core_workspace_discovery_view_include_subtrees_empty_all,
          ),
          _pathField(
            _exclusions,
            context
                .sharedL10n
                .release_core_workspace_discovery_view_exclude_subtrees,
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _wdvBool(() => rust_wdv.wdvApplyEnabled(busy: _busy))
                ? () => _edit(
                    target,
                    filters,
                    (store) => store.setSubtrees(
                      filters,
                      _lines(_roots),
                      _lines(_exclusions),
                    ),
                    updateFields: true,
                  )
                : null,
            child: Text(
              context
                  .sharedL10n
                  .release_core_workspace_discovery_view_apply_filters,
            ),
          ),
        ],
      ),
      if (_wdvBool(
        () => rust_wdv.wdvHiddenShown(hiddenEmpty: filters.hidden.isEmpty),
      ))
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          minTileHeight: 48,
          onExpansionChanged: (expanded) =>
              setState(() => _hiddenExpanded = expanded),
          title: Semantics(
            button: true,
            expanded: _hiddenExpanded,
            label: context.sharedL10n
                .release_core_workspace_discovery_view_hidden_repositories(
                  filters.hidden.length,
                ),
            child: ExcludeSemantics(
              child: Text(
                context.sharedL10n
                    .release_core_workspace_discovery_view_hidden_repositories(
                      filters.hidden.length,
                    ),
              ),
            ),
          ),
          children: [
            for (final path in filters.hidden)
              ListTile(
                minTileHeight: 48,
                contentPadding: EdgeInsets.zero,
                title: Text(path),
                trailing: Semantics(
                  container: true,
                  button: true,
                  enabled: _wdvBool(() => rust_wdv.wdvUndoEnabled(busy: _busy)),
                  label:
                      '${context.sharedL10n.release_core_workspace_discovery_view_undo_hide} · $path',
                  onTap: _wdvBool(() => rust_wdv.wdvUndoEnabled(busy: _busy))
                      ? () => _edit(
                          target,
                          filters,
                          (store) => store.setHidden(path, false),
                        )
                      : null,
                  child: ExcludeSemantics(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed:
                          _wdvBool(() => rust_wdv.wdvUndoEnabled(busy: _busy))
                          ? () => _edit(
                              target,
                              filters,
                              (store) => store.setHidden(path, false),
                            )
                          : null,
                      child: Text(
                        context
                            .sharedL10n
                            .release_core_workspace_discovery_view_undo_hide,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
    ],
  );

  Widget _pathField(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      controller: controller,
      enabled: _wdvBool(() => rust_wdv.wdvPathEnabled(busy: _busy)),
      minLines: 1,
      maxLines: 4,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.multiline,
      decoration: InputDecoration(
        labelText: label,
        helperText: context
            .sharedL10n
            .release_core_workspace_discovery_view_one_absolute_server_path_per_line,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  List<String> _lines(TextEditingController c) => const LineSplitter()
      .convert(c.text)
      .where(
        (line) => _wdvBool(() => rust_wdv.wdvLineKept(lineEmpty: line.isEmpty)),
      )
      .toList();
}
