/// The decision layer behind Home's global **New** button.
///
/// The roadmap's Home offers exactly two creation modes — **Project chat** and
/// **Quick chat** — and they are not symmetric:
///
/// - a Project chat is durable, belongs to a server-owned Project, and
///   inherits that Project's context;
/// - a Quick chat is deliberately *unfiled*: it starts with no Project even
///   when one is active, is marked `Quick`, and auto-archives after
///   [kQuickChatRetention]. It never suppresses normal Hermes/Hindsight
///   memory — ephemeral is an organization state, not a memory policy.
///
/// Two rules are encoded here rather than in the widget, so they can be
/// asserted without pumping a frame:
///
/// 1. **Nothing is hidden.** A mode that cannot run right now is returned
///    disabled *with a reason*, per the roadmap's capability-discovery rule.
///    A gateway that has not been probed yet says so instead of claiming
///    Projects are unsupported.
/// 2. **Quick chat never inherits a Project.** Passing an active project is
///    silently ignored for [NewChatMode.quickChat] rather than quietly
///    polluting a durable Project list.
///
/// See `docs/ANDROID_DAILY_DRIVER_ROADMAP.md`.
library;

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/new_chat.dart' as rust_new_chat;

import '../models/hermes_project.dart';
import '../models/session.dart';
import '../services/projects_repository.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only the documented non-ASCII draft decline.
final class NewChatPlanError extends StateError {
  NewChatPlanError(super.message);
}

T _newChatPlan<T>(T Function() call) {
  try {
    return call();
  } on NewChatPlanError {
    rethrow;
  } catch (err) {
    throw NewChatPlanError('new chat plan failed: $err');
  }
}

/// How long a Quick chat stays out of the archive. Validated default: 72 h.
const Duration kQuickChatRetention = Duration(hours: 72);

/// The model a drafted chat uses when the caller pins none.
const String kDefaultChatModel = 'hermes-agent';

/// The two validated creation modes of the global New button.
enum NewChatMode {
  /// A durable chat inside a server-owned Project.
  projectChat,

  /// An unfiled, clearly marked chat that auto-archives after 72 hours.
  quickChat;

  String label(AppLocalizations l10n) {
    switch (this) {
      case NewChatMode.projectChat:
        return l10n.project_chat;
      case NewChatMode.quickChat:
        return l10n.quick_chat;
    }
  }

  String description(AppLocalizations l10n) {
    switch (this) {
      case NewChatMode.projectChat:
        return l10n
            .durable_work_inside_one_of_your_projects_shared_with_desktop;
      case NewChatMode.quickChat:
        return l10n.quick_chat_description;
    }
  }
}

/// One entry of the New sheet, enabled or disabled with a stated reason.
class NewChatOption {
  final NewChatMode mode;
  final bool enabled;

  /// Why this mode cannot run right now. Always null when [enabled].
  final String? disabledReason;

  const NewChatOption({
    required this.mode,
    required this.enabled,
    this.disabledReason,
  });

  String label(AppLocalizations l10n) => mode.label(l10n);

  String description(AppLocalizations l10n) => mode.description(l10n);
}

/// Builds the New sheet entries for the current Projects state.
///
/// [projects] is the *active* (non-archived) listing; [isStale] means it came
/// from the offline cache, which deliberately does not disable anything — the
/// user may still start work in a project they already know about.
List<NewChatOption> buildNewChatOptions({
  required ProjectsSupport support,
  required List<HermesProject> projects,
  bool isStale = false,
  required AppLocalizations l10n,
}) {
  final usable = projects.where((project) => !project.archived).toList();
  final want = switch (support) {
    ProjectsSupport.unknown => 0,
    ProjectsSupport.unsupported => 1,
    ProjectsSupport.native => usable.isEmpty ? 2 : -1,
  };
  final plan = _newChatPlan(
    () => rust_new_chat.newChatBlockerPlan(
      supportCode: support.index,
      archived: [for (final project in projects) project.archived],
    ),
  );
  if (plan != want) {
    throw NewChatPlanError('blocker plan mismatch: $plan');
  }
  final projectChatBlocker = switch (plan) {
    0 => l10n.still_loading_your_projects,
    1 => l10n.this_gateway_does_not_host_projects_yet_update_the_gateway,
    2 => l10n.create_a_project_first_then_chats_can_live_inside_it,
    _ => null,
  };
  return [
    NewChatOption(
      mode: NewChatMode.projectChat,
      enabled: projectChatBlocker == null,
      disabledReason: projectChatBlocker,
    ),
    // Quick chat needs no project and no `projects.*` family, so a legacy
    // gateway must still be able to start work from Home.
    const NewChatOption(mode: NewChatMode.quickChat, enabled: true),
  ];
}

/// Convenience over [buildNewChatOptions] reading a [ProjectsView] directly,
/// so a caller cannot drift from the repository's own view of support.
List<NewChatOption> buildNewChatOptionsFor(
  AppLocalizations l10n,
  ProjectsView view,
) {
  return buildNewChatOptions(
    support: view.support,
    projects: view.projects,
    isStale: view.isStale,
    l10n: l10n,
  );
}

/// A chat about to be opened: the local [Session] plus its organization state.
class NewChatDraft {
  final Session session;
  final NewChatMode mode;

  /// The owning Project, or null for a Quick chat.
  final String? projectId;

  /// Project label carried into the sticky Chat context header.
  final String? projectName;

  /// The owning Project's working directory on the gateway host. Used as the
  /// session `cwd` binding: stock Hermes groups sessions under a project
  /// by cwd via `project_for_path`, so the cwd IS the membership.
  final String? projectWorkingDirectory;

  /// When a Quick chat becomes eligible for auto-archive. Null when durable.
  final DateTime? expiresAt;

  const NewChatDraft({
    required this.session,
    required this.mode,
    this.projectId,
    this.projectName,
    this.projectWorkingDirectory,
    this.expiresAt,
  });

  bool get isQuick => mode == NewChatMode.quickChat;
}

/// Drafts the session a New button tap opens.
///
/// [sessionId] is generated by the caller (`GatewayChatClient.generateSessionId`
/// in the app) so this stays a pure function and the id can be pinned in tests.
NewChatDraft buildNewChatDraft({
  required NewChatMode mode,
  required String sessionId,
  required DateTime now,
  required AppLocalizations l10n,
  HermesProject? project,
  String? model,
}) {
  final plan = _newChatPlan(
    () => rust_new_chat.newChatDraftPlan(
      modeCode: mode.index,
      sessionId: sessionId,
      hasProject: project != null,
      projectName: project?.name ?? '',
    ),
  );
  // Decline sah: non-ASCII id/name keeps Dart Unicode trim below.
  final declined =
      sessionId.codeUnits.any((unit) => unit > 127) ||
      (project != null && project.name.codeUnits.any((unit) => unit > 127));
  if (plan.isEmpty && !declined) {
    throw NewChatPlanError('draft plan declined plain input');
  }
  if (plan.isNotEmpty) {
    final isQuickMode = mode == NewChatMode.quickChat;
    final trimmedId = sessionId.trim();
    final trimmedName = project?.name.trim() ?? '';
    final want = trimmedId.isEmpty
        ? ['1', '', '0', '']
        : (!isQuickMode && project == null)
        ? ['2', trimmedId, '0', '']
        : [
            '0',
            trimmedId,
            isQuickMode ? '0' : (trimmedName.isEmpty ? '1' : '2'),
            (isQuickMode || trimmedName.isEmpty) ? '' : trimmedName,
          ];
    if (plan.length != 4 ||
        plan[0] != want[0] ||
        plan[1] != want[1] ||
        plan[2] != want[2] ||
        plan[3] != want[3]) {
      throw NewChatPlanError('draft plan mismatch: $plan');
    }
    if (plan[0] == '1') {
      throw ArgumentError.value(sessionId, 'sessionId', 'must not be blank');
    }
    if (plan[0] == '2') {
      throw ArgumentError.notNull('project');
    }
  }
  final draftPlan = plan.isEmpty ? null : plan;
  if (draftPlan != null) {
    final isQuick = mode == NewChatMode.quickChat;
    final projectName = draftPlan[3];
    return NewChatDraft(
      session: Session(
        id: draftPlan[1],
        title: switch (draftPlan[2]) {
          '0' => l10n.quick_chat,
          '2' => l10n.new_chat_3(projectName),
          '1' => l10n.new_chat_2,
          _ => throw NewChatPlanError('draft title mismatch'),
        },
        model: model ?? kDefaultChatModel,
        source: 'mobile',
        messageCount: 0,
        isActive: true,
        preview: '',
        startedAt: now.millisecondsSinceEpoch / 1000.0,
        isLocalDraft: true,
      ),
      mode: mode,
      projectId: isQuick ? null : project!.id,
      projectName: projectName.isEmpty ? null : projectName,
      projectWorkingDirectory: isQuick ? null : project!.workingDirectory,
      expiresAt: isQuick ? now.add(kQuickChatRetention) : null,
    );
  }
  final id = sessionId.trim();
  if (id.isEmpty) {
    throw ArgumentError.value(sessionId, 'sessionId', 'must not be blank');
  }

  final isQuick = mode == NewChatMode.quickChat;
  if (!isQuick && project == null) {
    throw ArgumentError.notNull('project');
  }

  final projectName = project?.name.trim() ?? '';
  final title = isQuick
      ? l10n.quick_chat
      : (projectName.isEmpty ? l10n.new_chat_2 : l10n.new_chat_3(projectName));

  return NewChatDraft(
    session: Session(
      id: id,
      title: title,
      model: model ?? kDefaultChatModel,
      source: 'mobile',
      messageCount: 0,
      isActive: true,
      preview: '',
      startedAt: now.millisecondsSinceEpoch / 1000.0,
      isLocalDraft: true,
    ),
    mode: mode,
    // A Quick chat never inherits the active project, even when one is passed.
    projectId: isQuick ? null : project!.id,
    projectName: isQuick || projectName.isEmpty ? null : projectName,
    projectWorkingDirectory: isQuick ? null : project!.workingDirectory,
    expiresAt: isQuick ? now.add(kQuickChatRetention) : null,
  );
}
