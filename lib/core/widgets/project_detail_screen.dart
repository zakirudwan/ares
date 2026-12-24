/// The project detail screen: Overview and Chats for one server-owned project.
///
/// `ProjectsRepository.projectSessions` and the `projects.project_sessions`
/// RPC beneath it were both delivered before anything rendered them, so a
/// project card in [ProjectsPane] had nowhere to go. This screen is that
/// destination.
///
/// Two decisions are worth stating because they are easy to get wrong later:
///
/// * **Counts come from the server, never from the rows on screen.** The
///   overview tier of `projects.tree` deliberately ships lanes with their
///   session rows emptied, so deriving a count from what is rendered would
///   make every project report zero chats.
/// * **A failed re-read is not a failed screen.** The first read owns the
///   error state; every later failure keeps the chats already visible behind
///   an offline notice, because losing the network must never blank a screen
///   the user is reading.
///
/// See `docs/ANDROID_DAILY_DRIVER_ROADMAP.md` (Phase 1).
library;

import 'package:flutter/material.dart';

import '../models/hermes_project.dart';
import '../models/project_sessions_tree.dart';
import '../models/session.dart';
import '../screens/files_screen.dart';
import '../services/projects_repository.dart';
import '../services/remote_files_client.dart';
import '../services/remote_workspace.dart';
import 'project_settings_view.dart';
import 'git_review_pane.dart';
import '../theme/hermes_theme.dart';
import '../utils/project_session_filter.dart';
import '../utils/relative_time.dart';
import 'hermes_components.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/project_detail.dart' as rust_pd;

/// Rust-only plan failure: native throw or out-of-range code.
/// Fail-loud; catch sites fence busy flags and rethrow, never treat a
/// plan failure as a load/move/manage failure worth retrying.
class _PdPlanError extends StateError {
  _PdPlanError(super.message);
}

bool _pdBool(bool Function() call) {
  try {
    return call();
  } on _PdPlanError {
    rethrow;
  } catch (e) {
    throw _PdPlanError('pd bool plan failed: $e');
  }
}

int _pdCode(int Function() call, int max) {
  final int value;
  try {
    value = call();
  } on _PdPlanError {
    rethrow;
  } catch (e) {
    throw _PdPlanError('pd code plan failed: $e');
  }
  if (value < 0 || value > max) {
    throw _PdPlanError('pd code out of range: $value (max $max)');
  }
  return value;
}

/// Reads one project's chats. Mirrors `ProjectsRepository.projectSessions` so
/// the screen can be driven by a fake in tests without a gateway.
typedef ProjectSessionsLoader =
    Future<ProjectSessionsView> Function({required bool refresh});
typedef ProjectSessionMover =
    Future<String?> Function(Session session, String? projectId);
typedef ProjectRenamer = Future<void> Function(String name);
typedef ProjectArchiver = Future<void> Function();
typedef ProjectDeleter = Future<void> Function();

const kProjectNewChatButtonKey = Key('project-detail-new-chat');
const kProjectSearchFieldKey = Key('project-detail-search');

class ProjectDetailScreen extends StatefulWidget {
  final String projectId;

  /// Shown in the app bar before the first read lands, so the screen never
  /// opens on the word "Untitled".
  final String projectName;

  final ProjectSessionsLoader loadSessions;
  final RemoteWorkspaceOwner? workspace;
  final ValueChanged<String>? onNewLaneChat;
  final RemoteFilesClient Function()? createFilesClient;

  /// Opens one chat. When null the rows are drawn inert rather than
  /// fake-tappable.
  final ValueChanged<Session>? onOpenSession;

  /// Starts a chat already scoped to this Project.
  final Future<void> Function()? onNewChat;

  /// Server Projects offered as move destinations for existing chats.
  final List<HermesProject> projects;
  final ProjectSessionMover? onMoveSession;

  /// Reversible Project administration backed by the Gateway.
  final ProjectRenamer? onRenameProject;
  final ProjectArchiver? onArchiveProject;

  /// Permanently removes this server Project. Its chat sessions survive and
  /// become Unassigned because the Gateway deletes only their assignments.
  final ProjectDeleter? onDeleteProject;

  const ProjectDetailScreen({
    required this.projectId,
    required this.projectName,
    required this.loadSessions,
    this.workspace,
    this.onNewLaneChat,
    this.createFilesClient,
    this.onOpenSession,
    this.onNewChat,
    this.projects = const [],
    this.onMoveSession,
    this.onRenameProject,
    this.onArchiveProject,
    this.onDeleteProject,
    super.key,
  });

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 5, vsync: this);

  ProjectSessionsView? _view;

  /// True until the first read resolves, which is what separates a retryable
  /// first failure from a refresh failure over content.
  bool _loading = true;

  /// Per-Project search: filters the sessions the server already returned.
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _deleting = false;
  bool _managing = false;
  late String _projectName;
  List<ProjectSettingsFolder>? _settingsFolders;

  @override
  void initState() {
    super.initState();
    _projectName = widget.projectName;
    _load(refresh: false);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value);
  }

  Future<void> _load({required bool refresh}) async {
    try {
      final view = await widget.loadSessions(refresh: refresh);
      if (!_pdBool(() => rust_pd.pdLoadApply(mounted: mounted))) {
        return;
      }
      setState(() {
        _view = view;
        _loading = false;
      });
    } on _PdPlanError {
      if (mounted) setState(() => _loading = false);
      rethrow;
    } catch (error) {
      // Plain mounted check: a plan call here could throw inside
      // the catch and leave busy flags stuck.
      if (!mounted) return;
      // The repository already reports failures inside the view; this guards
      // the loader contract itself so a throw cannot leave a stuck skeleton.
      setState(() {
        _view = ProjectSessionsView(projectId: widget.projectId, error: error);
        _loading = false;
      });
    }
  }

  Future<void> _chooseMoveDestination(Session session) async {
    final target = await showModalBottomSheet<_MoveTarget>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                HermesSpacing.lg,
                HermesSpacing.lg,
                HermesSpacing.lg,
                HermesSpacing.sm,
              ),
              child: Text(context.l10n.move_conversation),
            ),
            ListTile(
              leading: const Icon(Icons.inbox_outlined),
              title: Text(context.l10n.unassigned),
              onTap: () => Navigator.pop(
                context,
                _MoveTarget(projectId: null, label: context.l10n.unassigned),
              ),
            ),
            for (final project in widget.projects)
              if (_pdBool(
                () => rust_pd.pdMoveDestinationShown(
                  archived: project.archived,
                  sameProject: project.id == widget.projectId,
                ),
              ))
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(project.name),
                  onTap: () => Navigator.pop(
                    context,
                    _MoveTarget(projectId: project.id, label: project.name),
                  ),
                ),
          ],
        ),
      ),
    );
    if (_pdBool(
      () => rust_pd.pdMoveAbort(targetNull: target == null, mounted: mounted),
    )) {
      return;
    }
    await _moveSession(session, target!);
  }

  Future<void> _moveSession(Session session, _MoveTarget target) async {
    try {
      final reason = await widget.onMoveSession!(session, target.projectId);
      if (!_pdBool(() => rust_pd.pdLoadApply(mounted: mounted))) {
        return;
      }
      if (_pdBool(
        () => rust_pd.pdMoveReasonShown(
          mounted: mounted,
          reasonPresent: reason != null,
        ),
      )) {
        if (!mounted) return;
        // The gateway could not perform this move (e.g. a stock gateway
        // files chats by folder and cannot un-file one). Report the real
        // reason instead of a generic failure with a doomed Retry.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.couldn_t_move_to(target.label, reason!)),
          ),
        );
        return;
      }
      await _load(refresh: true);
      if (!_pdBool(() => rust_pd.pdReloadAfter(mounted: mounted))) {
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.moved_to(target.label))),
      );
    } on _PdPlanError {
      rethrow;
    } catch (_) {
      // Plain mounted check: a plan call here could throw inside
      // the catch and leave busy flags stuck.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          persist: false,
          content: Text(context.l10n.couldn_t_move_conversation),
          action: SnackBarAction(
            label: context.l10n.retry,
            onPressed: () => _moveSession(session, target),
          ),
        ),
      );
    }
  }

  Future<void> _renameProject() async {
    final rename = widget.onRenameProject;
    if (_pdBool(
      () => rust_pd.pdManageGate(
        callbackPresent: rename != null,
        managing: _managing,
      ),
    )) {
      return;
    }
    var draft = _projectName;
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.rename_2(_projectName)),
        content: TextFormField(
          key: const Key('rename-project-name'),
          initialValue: _projectName,
          autofocus: true,
          maxLength: 80,
          decoration: InputDecoration(labelText: context.l10n.name),
          onChanged: (value) => draft = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              final value = draft.trim();
              if (_pdBool(
                () => rust_pd.pdRenameSubmit(trimmedNonempty: value.isNotEmpty),
              )) {
                Navigator.pop(dialogContext, value);
              }
            },
            child: Text(context.l10n.rename),
          ),
        ],
      ),
    );
    if (_pdBool(
      () => rust_pd.pdRenameApplyAbort(
        nameNull: name == null,
        mounted: mounted,
        sameName: name == _projectName,
      ),
    )) {
      return;
    }
    setState(() => _managing = true);
    try {
      await rename!(name!);
      if (_pdBool(() => rust_pd.pdLoadApply(mounted: mounted))) {
        setState(() {
          _projectName = name;
          _managing = false;
        });
      }
    } on _PdPlanError {
      if (mounted) setState(() => _managing = false);
      rethrow;
    } catch (_) {
      // Plain mounted check: a plan call here could throw inside
      // the catch and leave busy flags stuck.
      if (!mounted) return;
      setState(() => _managing = false);
      _showManagementError('rename', _renameProject);
    }
  }

  Future<void> _confirmArchive() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.archive_2(_projectName)),
        content: Text(
          context.l10n.the_project_will_move_to_archived_its_chats_and_files_2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.l10n.archive),
          ),
        ],
      ),
    );
    if (_pdBool(
      () => rust_pd.pdConfirmProceed(
        confirmedTrue: confirmed == true,
        mounted: mounted,
      ),
    )) {
      await _archiveProject();
    }
  }

  Future<void> _archiveProject() async {
    final archive = widget.onArchiveProject;
    if (_pdBool(
      () => rust_pd.pdManageGate(
        callbackPresent: archive != null,
        managing: _managing,
      ),
    )) {
      return;
    }
    setState(() => _managing = true);
    try {
      await archive!();
      if (!_pdBool(() => rust_pd.pdLoadApply(mounted: mounted))) {
        return;
      }
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (_pdCode(() => rust_pd.pdSettleCode(canPop: navigator.canPop()), 1) ==
          0) {
        navigator.pop(true);
      } else {
        setState(() => _managing = false);
      }
    } on _PdPlanError {
      if (mounted) setState(() => _managing = false);
      rethrow;
    } catch (_) {
      // Plain mounted check: a plan call here could throw inside
      // the catch and leave busy flags stuck.
      if (!mounted) return;
      setState(() => _managing = false);
      _showManagementError('archive', _archiveProject);
    }
  }

  void _showManagementError(String action, Future<void> Function() retry) {
    final actionLabel = switch (action) {
      'create' => context.l10n.action_create,
      'rename' => context.l10n.action_rename,
      'archive' => context.l10n.action_archive,
      'restore' => context.l10n.action_restore,
      _ => action,
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        persist: false,
        content: Text(context.l10n.couldn_t_project(actionLabel)),
        action: SnackBarAction(label: context.l10n.retry, onPressed: retry),
      ),
    );
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.l10n.delete_3(_projectName)),
        content: Text(
          context
              .l10n
              .this_permanently_deletes_the_project_chats_will_not_be_deleted,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: Text(context.l10n.delete),
          ),
        ],
      ),
    );
    if (_pdBool(
      () => rust_pd.pdConfirmProceed(
        confirmedTrue: confirmed == true,
        mounted: mounted,
      ),
    )) {
      await _deleteProject();
    }
  }

  Future<void> _deleteProject() async {
    final delete = widget.onDeleteProject;
    if (_pdBool(
      () => rust_pd.pdDeleteGate(
        callbackPresent: delete != null,
        deleting: _deleting,
      ),
    )) {
      return;
    }
    setState(() => _deleting = true);
    try {
      await delete!();
      if (!_pdBool(() => rust_pd.pdLoadApply(mounted: mounted))) {
        return;
      }
      if (!mounted) return;
      final navigator = Navigator.of(context);
      if (_pdCode(() => rust_pd.pdSettleCode(canPop: navigator.canPop()), 1) ==
          0) {
        navigator.pop(true);
      } else {
        // Embedders may mount the detail as their root rather than a route.
        // There is nowhere to return in that case, but the action must still
        // settle instead of leaving an infinite progress indicator.
        setState(() => _deleting = false);
      }
    } on _PdPlanError {
      if (mounted) setState(() => _deleting = false);
      rethrow;
    } catch (_) {
      // Plain mounted check: a plan call here could throw inside
      // the catch and leave busy flags stuck.
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          persist: false,
          content: Text(context.l10n.couldn_t_delete_project),
          action: SnackBarAction(
            label: context.l10n.retry,
            onPressed: () => _deleteProject(),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    final title = _projectName;
    final actionsMask = _pdCode(
      () => rust_pd.pdActionsMask(
        rename: widget.onRenameProject != null,
        archive: widget.onArchiveProject != null,
        delete: widget.onDeleteProject != null,
      ),
      7,
    );
    final hasActions = actionsMask != 0;

    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          header: true,
          label: title,
          child: ExcludeSemantics(child: Text(title)),
        ),
        actions: [
          if (widget.workspace case final owner?)
            IconButton(
              tooltip: context
                  .sharedL10n
                  .release_core_project_settings_view_project_settings,
              icon: const Icon(Icons.tune),
              onPressed: () async {
                final route = owner.route();
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ProjectSettingsView(
                      owner: owner,
                      route: route,
                      projectId: widget.projectId,
                      onChanged: (snapshot) {
                        if (!_pdBool(
                          () => rust_pd.pdSnapshotApply(
                            mounted: mounted,
                            sameProject: snapshot.id == widget.projectId,
                          ),
                        )) {
                          return;
                        }
                        setState(() => _settingsFolders = snapshot.folders);
                      },
                    ),
                  ),
                );
                if (_pdBool(() => rust_pd.pdReloadAfter(mounted: mounted))) {
                  await _load(refresh: true);
                }
              },
            ),
          if (hasActions)
            if (_pdBool(
              () => rust_pd.pdBusy(deleting: _deleting, managing: _managing),
            ))
              Padding(
                padding: const EdgeInsets.all(HermesSpacing.md),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    semanticsLabel: context.l10n.loading,
                  ),
                ),
              )
            else
              PopupMenuButton<String>(
                tooltip: '${context.l10n.project_actions} · $title',
                onSelected: (action) {
                  switch (action) {
                    case 'rename':
                      _renameProject();
                    case 'archive':
                      _confirmArchive();
                    case 'delete':
                      _confirmDelete();
                  }
                },
                itemBuilder: (context) => [
                  if (actionsMask & 1 != 0)
                    PopupMenuItem<String>(
                      value: 'rename',
                      child: Text(context.l10n.rename_project),
                    ),
                  if (actionsMask & 2 != 0)
                    PopupMenuItem<String>(
                      value: 'archive',
                      child: Text(context.l10n.archive_project),
                    ),
                  if (actionsMask & 4 != 0)
                    PopupMenuItem<String>(
                      value: 'delete',
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.delete_outline,
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                          const SizedBox(width: HermesSpacing.sm),
                          Text(
                            context.l10n.delete_project,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: context.l10n.chats),
            Tab(text: context.l10n.overview),
            Tab(text: context.l10n.files),
            Tab(text: context.l10n.assets),
            Tab(text: context.l10n.activity),
          ],
          isScrollable: true,
        ),
      ),
      body: _buildBody(view),
      floatingActionButton:
          !_pdBool(
            () => rust_pd.pdFabShown(callbackPresent: widget.onNewChat != null),
          )
          ? null
          : FloatingActionButton.extended(
              key: kProjectNewChatButtonKey,
              onPressed: () async {
                await widget.onNewChat?.call();
                if (_pdBool(() => rust_pd.pdReloadAfter(mounted: mounted))) {
                  await _load(refresh: true);
                }
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(context.l10n.new_chat_2),
            ),
    );
  }

  Widget _buildBody(ProjectSessionsView? view) {
    final bodyCode = _pdCode(
      () => rust_pd.pdBodyCode(
        loading: _loading,
        viewNull: view == null,
        unsupported: view?.support == ProjectsSupport.unsupported,
        errorPresent: view?.error != null,
        sessionsEmpty: view?.sessions.isEmpty ?? true,
        stale: view?.isStale ?? false,
      ),
      3,
    );
    if (bodyCode == 0) {
      return const Padding(
        padding: EdgeInsets.only(top: HermesSpacing.lg),
        child: LoadingSkeleton(rows: 4),
      );
    }

    // An older gateway is not a crash and not an empty project: saying "no
    // chats" here would state something this gateway cannot actually know.
    if (bodyCode == 1) {
      return ErrorState.unsupported(
        title: context.l10n.project_chats_unavailable,
        message: context
            .l10n
            .this_hermes_gateway_does_not_support_opening_a_project_yet,
      );
    }

    // Only a *first* read with nothing to show is an error screen.
    if (bodyCode == 2) {
      return ErrorState(
        title: context.l10n.could_not_open_this_project,
        message: context
            .l10n
            .check_that_the_gateway_is_running_and_reachable_then_try,
        onRetry: () => _load(refresh: true),
      );
    }

    return TabBarView(
      controller: _tabs,
      children: [
        _buildChats(view!),
        _buildOverview(view),
        _buildFiles(view),
        _buildAssets(view),
        _buildActivity(view),
      ],
    );
  }

  Widget _buildChats(ProjectSessionsView view) {
    final sessions = view.sessions;
    final filtered = filterProjectSessions(sessions, _searchQuery);
    final querying = _pdBool(
      () => rust_pd.pdQuerying(trimmedNonempty: _searchQuery.trim().isNotEmpty),
    );
    final chatsCode = _pdCode(
      () => rust_pd.pdChatsCode(
        sessionsEmpty: sessions.isEmpty,
        filteredEmpty: filtered.isEmpty,
      ),
      2,
    );

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: CustomScrollView(
        // Always scrollable, so pull-to-refresh works on an empty project too.
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (view.isStale) const SliverToBoxAdapter(child: _OfflineNotice()),
          // The search field exists only when there is something to search.
          // An empty project keeps its honest "No chats yet" state.
          if (_pdBool(
            () => rust_pd.pdSearchShown(sessionsEmpty: sessions.isEmpty),
          ))
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  HermesSpacing.lg,
                  HermesSpacing.md,
                  HermesSpacing.lg,
                  HermesSpacing.sm,
                ),
                child: SearchBar(
                  key: kProjectSearchFieldKey,
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  hintText: context.l10n.search_chats,
                  leading: const Icon(Icons.search),
                  trailing: [
                    if (querying)
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: context.l10n.clear_search,
                        onPressed: () {
                          _searchController.clear();
                          _onSearchChanged('');
                        },
                      ),
                  ],
                ),
              ),
            ),
          if (chatsCode == 0)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.forum_outlined,
                title: context.l10n.no_chats_yet,
                message: context
                    .l10n
                    .chats_you_start_in_this_project_will_appear_here_on,
              ),
            )
          else if (chatsCode == 1)
            // A query that matches nothing is not the same as an empty
            // project: saying "No chats yet" would tell the user the chat
            // they are looking for does not exist.
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.search_off,
                liveRegion: true,
                // Static announcement: the visual message embeds
                // the query, which changes per keystroke and would
                // re-announce the live region on every keystroke.
                semanticLabel: context.l10n.no_matches,
                title: context.l10n.no_matches,
                message: context.l10n.no_chats_in_this_project_match(
                  _searchQuery.trim(),
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: filtered.length,
              itemBuilder: (context, index) {
                final session = filtered[index];
                final sessionActions = _pdCode(
                  () => rust_pd.pdSessionActionsMask(
                    openPresent: widget.onOpenSession != null,
                    movePresent: widget.onMoveSession != null,
                  ),
                  3,
                );
                return Padding(
                  padding: const EdgeInsets.fromLTRB(
                    HermesSpacing.lg,
                    HermesSpacing.sm,
                    HermesSpacing.lg,
                    0,
                  ),
                  child: _SessionCard(
                    session: session,
                    onTap: sessionActions & 1 == 0
                        ? null
                        : () => widget.onOpenSession!(session),
                    onMove: sessionActions & 2 == 0
                        ? null
                        : () => _chooseMoveDestination(session),
                  ),
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: HermesSpacing.lg)),
        ],
      ),
    );
  }

  Widget _buildOverview(ProjectSessionsView view) {
    final tree = view.tree;
    final tokens = HermesTokens.of(context);

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: HermesSpacing.xl),
        children: [
          if (view.isStale) const _OfflineNotice(),
          SectionHeader(title: context.l10n.chats),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
            child: HermesCard(
              child: Semantics(
                label:
                    '${context.l10n.conversations_in_this_project} · '
                    '${_pdCode(() => rust_pd.pdCountSource(treePresent: tree != null), 1) == 0 ? tree!.sessionCount : view.sessions.length}',
                child: ExcludeSemantics(
                  child: Row(
                    children: [
                      Icon(Icons.forum_outlined, color: tokens.muted, size: 20),
                      const SizedBox(width: HermesSpacing.md),
                      Expanded(
                        child: Text(
                          context.l10n.conversations_in_this_project,
                          style: tokens.typography.body.copyWith(
                            color: tokens.onSurface,
                          ),
                        ),
                      ),
                      Text(
                        // The server's count, not the rows we happen to hold.
                        '${_pdCode(() => rust_pd.pdCountSource(treePresent: tree != null), 1) == 0 ? tree!.sessionCount : view.sessions.length}',
                        style: tokens.typography.title.copyWith(
                          color: tokens.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_pdBool(
            () => rust_pd.pdReposShown(
              treePresent: tree != null,
              reposEmpty: tree?.repos.isEmpty ?? true,
            ),
          )) ...[
            SectionHeader(title: context.l10n.repositories),
            for (final repo in tree!.repos)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HermesSpacing.lg,
                  0,
                  HermesSpacing.lg,
                  HermesSpacing.md,
                ),
                child: _RepoCard(
                  repo: repo,
                  onOpen: widget.onOpenSession,
                  onNew:
                      _pdCode(
                            () => rust_pd.pdLaneNewCode(
                              stale: view.isStale,
                              callbackPresent: widget.onNewLaneChat != null,
                            ),
                            1,
                          ) ==
                          0
                      ? null
                      : widget.onNewLaneChat,
                  onReview:
                      !_pdBool(
                        () => rust_pd.pdReviewShown(
                          workspacePresent: widget.workspace != null,
                        ),
                      )
                      ? null
                      : (session, path) {
                          final owner = widget.workspace!;
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (routeContext) => GitReviewPane(
                                owner: owner,
                                route: owner.route(storedSessionId: session.id),
                                expectedCwd:
                                    _pdCode(
                                          () => rust_pd.pdReviewCwdCode(
                                            pathPresent: path != null,
                                            safe:
                                                path != null &&
                                                isSafeWorkspacePath(path),
                                          ),
                                          1,
                                        ) ==
                                        0
                                    ? path
                                    : null,
                                turnBaseline:
                                    _pdCode(
                                          () => rust_pd.pdReviewBaselineCode(
                                            pathPresent: path != null,
                                          ),
                                          1,
                                        ) ==
                                        0
                                    ? null
                                    : gitTurnMemory.baselineFor(
                                        ownerId: owner.connectionId,
                                        profile: owner.profile,
                                        sessionId: session.id,
                                        cwd: path!,
                                      ),
                                onClose: () => Navigator.pop(routeContext),
                              ),
                            ),
                          );
                        },
                ),
              ),
          ],
          if (_pdBool(
            () => rust_pd.pdLocationShown(pathPresent: tree?.path != null),
          )) ...[
            SectionHeader(title: context.l10n.location),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
              child: HermesCard(
                child: Text(
                  tree!.path!,
                  style: tokens.typography.mono.copyWith(color: tokens.muted),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The project's folders, exactly as the server described them.
  ///
  /// Merge the registered project folders with the repos/lanes in its tree.
  /// Never scan local storage or invent a path for a folderless project.
  Widget _buildFiles(ProjectSessionsView view) {
    final tokens = HermesTokens.of(context);
    final paths = <String>[];
    void add(String? path) {
      if (_pdBool(
        () => rust_pd.pdAddPath(
          present: path != null,
          trimmedNonempty: path?.trim().isNotEmpty ?? false,
          contains: path != null && paths.contains(path),
        ),
      )) {
        paths.add(path!);
      }
    }

    final tree = view.tree;
    final settingsFolders = _settingsFolders;
    if (_pdCode(
          () => rust_pd.pdFilesSource(settingsPresent: settingsFolders != null),
          1,
        ) ==
        0) {
      for (final folder in settingsFolders!) {
        add(folder.path);
      }
    } else {
      final project = widget.projects
          .where((p) => p.id == widget.projectId)
          .firstOrNull;
      add(project?.primaryPath);
      for (final folder in project?.folders ?? const <ProjectFolder>[]) {
        add(folder.path);
      }
    }
    add(tree?.path);
    for (final repo in tree?.repos ?? const <ProjectRepo>[]) {
      add(repo.path);
      for (final lane in repo.lanes) {
        add(lane.path);
      }
    }

    final createFiles = widget.createFilesClient;
    final filesMask = _pdCode(
      () => rust_pd.pdFilesMask(
        pathsEmpty: paths.isEmpty,
        createPresent: createFiles != null,
      ),
      3,
    );
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: HermesSpacing.xl),
        children: [
          if (view.isStale) const _OfflineNotice(),
          if (filesMask & 1 != 0)
            Padding(
              padding: EdgeInsets.only(top: HermesSpacing.xl),
              child: EmptyState(
                icon: Icons.folder_open_outlined,
                title: context.l10n.no_folders_yet,
                message: context
                    .l10n
                    .the_server_has_not_reported_folders_for_this_project_yet,
              ),
            )
          else ...[
            SectionHeader(title: context.l10n.folders),
            for (final path in paths)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HermesSpacing.lg,
                  0,
                  HermesSpacing.lg,
                  HermesSpacing.sm,
                ),
                child: HermesCard(
                  onTap: filesMask & 2 == 0
                      ? null
                      : () => FilesScreen.open(
                          context,
                          createFiles!(),
                          directory: path,
                        ),
                  child: Semantics(
                    button: filesMask & 2 != 0,
                    label: path,
                    onTap: filesMask & 2 == 0
                        ? null
                        : () => FilesScreen.open(
                            context,
                            createFiles!(),
                            directory: path,
                          ),
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          Icon(
                            Icons.folder_outlined,
                            size: 18,
                            color: tokens.muted,
                          ),
                          const SizedBox(width: HermesSpacing.md),
                          Expanded(
                            child: Text(
                              path,
                              style: tokens.typography.mono.copyWith(
                                color: tokens.onSurface,
                              ),
                            ),
                          ),
                          if (filesMask & 2 != 0)
                            const Icon(Icons.chevron_right),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// Honest capability gate: no server Assets index, no fake gallery.
  Widget _buildAssets(ProjectSessionsView view) {
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: HermesSpacing.xl),
        children: [
          if (view.isStale) const _OfflineNotice(),
          Padding(
            padding: EdgeInsets.only(top: HermesSpacing.xl),
            child: ErrorState.unsupported(
              title: context.l10n.assets_unavailable,
              message: context
                  .l10n
                  .assets_need_a_server_authoritative_assets_index_in_the_hermes,
            ),
          ),
        ],
      ),
    );
  }

  /// The project's own activity: every chat with its current state and when
  /// it was last active, newest first.
  Widget _buildActivity(ProjectSessionsView view) {
    final tokens = HermesTokens.of(context);
    final now = DateTime.now();
    final sessions = [...view.sessions]
      ..sort((a, b) => b.lastActive.compareTo(a.lastActive));

    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: HermesSpacing.xl),
        children: [
          if (view.isStale) const _OfflineNotice(),
          if (_pdCode(
                    () => rust_pd.pdActivityMask(
                      sessionsEmpty: sessions.isEmpty,
                      titleTrimEmpty: false,
                      active: false,
                    ),
                    7,
                  ) &
                  1 !=
              0)
            Padding(
              padding: EdgeInsets.only(top: HermesSpacing.xl),
              child: EmptyState(
                icon: Icons.bolt_outlined,
                title: context.l10n.no_activity_yet,
                message: context
                    .l10n
                    .chats_in_this_project_will_show_their_state_and_last,
              ),
            )
          else
            for (final session in sessions)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HermesSpacing.lg,
                  0,
                  HermesSpacing.lg,
                  HermesSpacing.sm,
                ),
                child: HermesCard(
                  onTap: () => widget.onOpenSession?.call(session),
                  child: Semantics(
                    button: widget.onOpenSession != null,
                    label: [
                      session.title.trim().isEmpty
                          ? context.l10n.untitled_chat
                          : session.title,
                      formatRelativeTime(now, session.lastActive),
                      session.isActive
                          ? context.sharedL10n.status_running
                          : context.sharedL10n.status_done,
                    ].join(' · '),
                    onTap: widget.onOpenSession == null
                        ? null
                        : () => widget.onOpenSession!(session),
                    child: ExcludeSemantics(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _pdCode(
                                                () => rust_pd.pdActivityMask(
                                                  sessionsEmpty: false,
                                                  titleTrimEmpty: session.title
                                                      .trim()
                                                      .isEmpty,
                                                  active: false,
                                                ),
                                                7,
                                              ) &
                                              2 !=
                                          0
                                      ? context.l10n.untitled_chat
                                      : session.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: HermesSpacing.xs),
                                Text(
                                  formatRelativeTime(now, session.lastActive),
                                  style: tokens.typography.label.copyWith(
                                    color: tokens.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusChip(
                            status:
                                _pdCode(
                                          () => rust_pd.pdActivityMask(
                                            sessionsEmpty: false,
                                            titleTrimEmpty: false,
                                            active: session.isActive,
                                          ),
                                          7,
                                        ) &
                                        4 !=
                                    0
                                ? HermesStatus.running
                                : HermesStatus.completed,
                            label:
                                _pdCode(
                                          () => rust_pd.pdActivityMask(
                                            sessionsEmpty: false,
                                            titleTrimEmpty: false,
                                            active: session.isActive,
                                          ),
                                          7,
                                        ) &
                                        4 !=
                                    0
                                ? context.sharedL10n.status_running
                                : context.sharedL10n.status_done,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// States that the content is the last known good copy, not live data.
class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice();

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HermesSpacing.lg,
        HermesSpacing.md,
        HermesSpacing.lg,
        0,
      ),
      child: Semantics(
        liveRegion: true,
        label: context.l10n.offline_showing_the_last_known_chats,
        child: ExcludeSemantics(
          child: Row(
            children: [
              Icon(Icons.cloud_off_outlined, size: 16, color: tokens.warning),
              const SizedBox(width: HermesSpacing.sm),
              Expanded(
                child: Text(
                  context.l10n.offline_showing_the_last_known_chats,
                  style: tokens.typography.label.copyWith(
                    color: tokens.warning,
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

class _MoveTarget {
  final String? projectId;
  final String label;

  const _MoveTarget({required this.projectId, required this.label});
}

class _SessionCard extends StatelessWidget {
  final Session session;
  final VoidCallback? onTap;
  final VoidCallback? onMove;

  const _SessionCard({required this.session, this.onTap, this.onMove});

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final cardMask = _pdCode(
      () => rust_pd.pdCardMask(
        active: session.isActive,
        movePresent: onMove != null,
        previewNonempty: session.preview.isNotEmpty,
      ),
      7,
    );
    // One named node per chat (WCAG 1.3.1/4.1.2); the move
    // action stays outside it, named for this chat.
    final label = [
      session.title,
      if (cardMask & 1 != 0) context.sharedL10n.status_running,
      if (cardMask & 4 != 0) session.preview,
    ].join(' · ');

    return HermesCard(
      onTap: onTap,
      status: cardMask & 1 != 0 ? HermesStatus.running : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Semantics(
              button: onTap != null,
              label: label,
              onTap: onTap,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            session.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tokens.typography.body.copyWith(
                              color: tokens.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (cardMask & 1 != 0) ...[
                          const SizedBox(width: HermesSpacing.sm),
                          const StatusChip(status: HermesStatus.running),
                        ],
                      ],
                    ),
                    if (cardMask & 4 != 0) ...[
                      const SizedBox(height: HermesSpacing.xs),
                      Text(
                        session.preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.typography.label.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (cardMask & 2 != 0) ...[
            const SizedBox(width: HermesSpacing.xs),
            IconButton(
              key: Key('move-session-${session.id}'),
              tooltip: '${context.l10n.move_conversation} · ${session.title}',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: onMove,
              icon: const Icon(Icons.drive_file_move_outline, size: 20),
            ),
          ],
        ],
      ),
    );
  }
}

class _RepoCard extends StatelessWidget {
  final ProjectRepo repo;

  final ValueChanged<Session>? onOpen;
  final ValueChanged<String>? onNew;
  final void Function(Session session, String? path)? onReview;
  const _RepoCard({
    required this.repo,
    required this.onOpen,
    required this.onNew,
    required this.onReview,
  });

  int _laneMask(ProjectLane lane, {bool titleEmpty = false}) => _pdCode(
    () => rust_pd.pdLaneMask(
      isMain: lane.isMain,
      pathPresent: lane.path != null,
      newPresent: onNew != null,
      safe: lane.path != null && isSafeWorkspacePath(lane.path!),
      reviewPresent: onReview != null,
      sessionsEmpty: lane.sessions.isEmpty,
      openPresent: onOpen != null,
      titleEmpty: titleEmpty,
    ),
    63,
  );

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final lanes = repo.lanes;

    return HermesCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            label: '${repo.label} · ${repo.sessionCount}',
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Icon(Icons.folder_outlined, size: 18, color: tokens.muted),
                  const SizedBox(width: HermesSpacing.sm),
                  Expanded(
                    child: Text(
                      repo.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.typography.body.copyWith(
                        color: tokens.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    '${repo.sessionCount}',
                    style: tokens.typography.label.copyWith(
                      color: tokens.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (lanes.isNotEmpty) ...[
            const SizedBox(height: HermesSpacing.sm),
            for (final lane in lanes)
              Material(
                type: MaterialType.transparency,
                child: ExpansionTile(
                  title: Text(
                    _laneMask(lane) & 1 != 0
                        ? context.l10n.branch_main(lane.label)
                        : lane.label,
                  ),
                  subtitle: _laneMask(lane) & 2 == 0 ? null : Text(lane.path!),
                  children: [
                    if (_laneMask(lane) & 4 != 0)
                      ListTile(
                        minTileHeight: 48,
                        leading: const ExcludeSemantics(
                          child: Icon(Icons.add_comment_outlined),
                        ),
                        title: Text(
                          context
                              .sharedL10n
                              .release_core_project_detail_screen_new_chat_in_this_lane,
                        ),
                        onTap: () => onNew!(lane.path!),
                      ),
                    if (_laneMask(lane) & 8 != 0)
                      ListTile(
                        minTileHeight: 48,
                        key: Key('review-git-${lane.id}'),
                        leading: const ExcludeSemantics(
                          child: Icon(Icons.difference_outlined),
                        ),
                        title: Text(
                          context
                              .sharedL10n
                              .release_core_project_detail_screen_review_git,
                        ),
                        onTap: () => onReview!(lane.sessions.first, lane.path),
                      ),
                    for (final session in lane.sessions)
                      ListTile(
                        minTileHeight: 48,
                        title: Text(
                          _laneMask(lane, titleEmpty: session.title.isEmpty) &
                                      32 !=
                                  0
                              ? session.id
                              : session.title,
                        ),
                        onTap: _laneMask(lane) & 16 == 0
                            ? null
                            : () => onOpen!(session),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
