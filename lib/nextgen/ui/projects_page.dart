// Classic's server-owned Projects browser on the selected NextGen connection.
// Keep its nested navigation and repository in one gateway-owned subtree: a
// changed connection/profile discards both drill-in routes and pending reads.

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/hermes_project.dart';
import '../../core/models/session.dart';
import '../../core/services/project_folder_discovery.dart';
import '../../core/services/projects_repository.dart';
import '../../core/widgets/project_detail_screen.dart';
import '../../core/widgets/projects_pane.dart';
import '../data/nextgen_gateway.dart';
import 'nextgen_scope.dart';

import '../../src/rust/api/projects_page.dart' as rust_ngpp;

final class ProjectsPagePlanError extends StateError {
  ProjectsPagePlanError(super.message);
}

int _ngppInt(int Function() c, int min, int max) {
  final int v;
  try {
    v = c();
  } catch (e) {
    throw ProjectsPagePlanError('projects page plan native failure: $e');
  }
  if (v < min || v > max) {
    throw ProjectsPagePlanError(
      'projects page plan out of range: $v (min $min, max $max)',
    );
  }
  return v;
}

class NgProjectsPage extends StatelessWidget {
  const NgProjectsPage({
    super.key,
    required this.onOpenSession,
    required this.onNewProjectChat,
  });

  final ValueChanged<Session> onOpenSession;
  final ValueChanged<HermesProject>? onNewProjectChat;

  @override
  Widget build(BuildContext context) {
    final scope = NgScope.of(context);
    return _ProjectsBrowser(
      key: ObjectKey(scope.gateway),
      gateway: scope.gateway,
      preferences: scope.prefs,
      onOpenSession: onOpenSession,
      onNewProjectChat: onNewProjectChat,
      onBack: () => Navigator.of(context).pop(),
    );
  }
}

class _ProjectsBrowser extends StatefulWidget {
  const _ProjectsBrowser({
    super.key,
    required this.gateway,
    required this.preferences,
    required this.onOpenSession,
    required this.onNewProjectChat,
    required this.onBack,
  });

  final NextGenGateway gateway;
  final SharedPreferences preferences;
  final ValueChanged<Session> onOpenSession;
  final ValueChanged<HermesProject>? onNewProjectChat;
  final VoidCallback onBack;

  @override
  State<_ProjectsBrowser> createState() => _ProjectsBrowserState();
}

class _ProjectsBrowserState extends State<_ProjectsBrowser> {
  final _navigator = GlobalKey<NavigatorState>();
  late final ProjectsRepository _repository;
  late final ProjectFolderDiscovery _folderDiscovery;

  // mounted short-circuits: the scope lookup must not run unmounted, so
  // gatewayIdentical is computed inside the closures, never eagerly.
  bool get _isCurrent =>
      mounted &&
      _ngppInt(
            () => rust_ngpp.ngppCurrentCode(
              mounted: mounted,
              gatewayIdentical: identical(
                NgScope.of(context).gateway,
                widget.gateway,
              ),
            ),
            0,
            1,
          ) ==
          1;

  @override
  void initState() {
    super.initState();
    final projects = widget.gateway.projects(widget.preferences);
    _repository = projects.repository;
    _folderDiscovery = projects.folderDiscovery;
  }

  void _openSession(Session session) {
    if (_ngppInt(
          () => rust_ngpp.ngppOpenSessionCode(current: _isCurrent),
          0,
          1,
        ) ==
        0) {
      return;
    }
    // The normal main-page owner retains its cached controllers, notifications
    // and stored-id routing. Do not mount a second chat under the browser.
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.onOpenSession(session);
  }

  Future<void> _newChat(HermesProject project) async {
    if (_ngppInt(
          () => rust_ngpp.ngppNewChatGateCode(
            current: _isCurrent,
            hasNewProjectChat: widget.onNewProjectChat != null,
          ),
          0,
          1,
        ) ==
        0) {
      return;
    }
    if (_ngppInt(
          () => rust_ngpp.ngppNewChatFolderCode(
            hasWorkingDir: project.workingDirectory?.trim().isNotEmpty == true,
          ),
          0,
          1,
        ) ==
        0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.this_project_has_no_folder_to_open_the_chat_in,
          ),
          duration: Duration(
            seconds: _ngppInt(
              () => rust_ngpp.ngppNoFolderSnackbarSeconds(),
              6,
              6,
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    widget.onNewProjectChat!(project);
  }

  Future<void> _openProject(String projectId) async {
    if (_ngppInt(
          () => rust_ngpp.ngppOpenProjectGateCode(current: _isCurrent),
          0,
          1,
        ) ==
        0) {
      return;
    }
    final project = _repository.current.projects
        .where((project) => project.id == projectId)
        .firstOrNull;
    if (_ngppInt(
          () => rust_ngpp.ngppProjectFoundCode(projectPresent: project != null),
          0,
          1,
        ) ==
        0) {
      return;
    }
    // Guard code above guarantees non-null; Rust code loses Dart promotion.
    final found = project!;
    await _navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) {
          final callbacksCode = _ngppInt(
            () => rust_ngpp.ngppDetailCallbacksCode(
              hasNewProjectChat: widget.onNewProjectChat != null,
            ),
            0,
            1,
          );
          return ProjectDetailScreen(
            workspace: widget.gateway.workspace,
            onNewLaneChat: callbacksCode == 0
                ? null
                : (path) => _newChat(found.inLane(path)),
            projectId: found.id,
            projectName: found.name,
            createFilesClient: widget.gateway.createFilesClient,
            loadSessions: ({required refresh}) =>
                _repository.projectSessions(found.id, refresh: refresh),
            onOpenSession: _openSession,
            onNewChat: callbacksCode == 0 ? null : () => _newChat(found),
            projects: _repository.current.projects,
            onMoveSession: (session, destination) =>
                _repository.moveSessionToProject(session.id, destination),
            onRenameProject: (name) => _repository.rename(found.id, name),
            onArchiveProject: () => _repository.archive(found.id),
            onDeleteProject: () => _repository.delete(found.id),
          );
        },
      ),
    );
    // ProjectsPane refreshes the overview after this future completes, just
    // as it does in Classic (the detail's chat count is a separate read).
  }

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
    onPopWithResult: (_) {
      if (_ngppInt(
            () => rust_ngpp.ngppPopCode(
              hasNavigatorState: _navigator.currentState != null,
            ),
            0,
            1,
          ) ==
          1) {
        _navigator.currentState?.maybePop();
      }
    },
    child: Navigator(
      key: _navigator,
      onGenerateInitialRoutes: (_, _) => [
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              leading: BackButton(onPressed: widget.onBack),
              title: Semantics(
                header: true,
                label: context.l10n.projects,
                child: ExcludeSemantics(child: Text(context.l10n.projects)),
              ),
            ),
            body: ProjectsPane(
              workspace: widget.gateway.workspace,
              repository: _repository,
              folderDiscovery: _folderDiscovery,
              onProjectSelected: _openProject,
            ),
          ),
        ),
      ],
    ),
  );
}
