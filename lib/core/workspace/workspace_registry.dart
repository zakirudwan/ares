import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../l10n/service_strings.dart';
import 'package:flutter/services.dart';

import '../models/connection.dart';
import '../models/session.dart';
import '../services/remote_workspace.dart' as remote;
import '../render/contributions_page.dart';
import '../render/render_scope.dart';
import 'terminal_chat_link.dart';
import 'terminal_page.dart';
import '../../src/rust/api/bundle_registry.dart' as rust_br;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustBrInitStarted = false;
void _rustBrFallbackInit() {
  if (_rustBrInitStarted) return;
  _rustBrInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

T? _rustBr<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    _rustBrFallbackInit();
    return null;
  }
}

/// Runtime-only context for trusted, compiled-in client features. Recheck
/// [current] after awaiting consent or resolving a remote capability. A page
/// must never substitute a globally selected account for [connection].
class WorkspaceTarget {
  const WorkspaceTarget(
    this.connection,
    this.session,
    this.nextGen,
    this.current, [
    this.chatLink,
    this.cli,
  ]);
  final SavedConnection connection;
  final Session? session;
  final bool nextGen;
  final bool Function() current;
  final TerminalChatLink? chatLink;

  /// Only the More → Hermes CLI page sets this, with no session or chat.
  final HostCliLaunch? cli;
}

/// The Hermes CLI page's one session-less gateway shell. After the usual
/// host confirmation it opens in the gateway's default folder and [command]
/// is typed into that shell only.
class HostCliLaunch {
  const HostCliLaunch(this.owner, {this.command = 'hermes'});
  final remote.RemoteWorkspaceOwner owner;
  final String command;
}

typedef WorkspaceAvailability = String? Function(WorkspaceTarget);
typedef WorkspacePageBuilder = Widget Function(BuildContext, WorkspaceTarget);
typedef WorkspaceActionHandler =
    FutureOr<void> Function(BuildContext, WorkspaceTarget);

sealed class WorkspaceContribution {
  const WorkspaceContribution(
    this.id,
    this.label,
    this.icon, {
    this.requiresSession = true,
    this.unavailable,
  });
  final String id;
  final String label;
  String localizedLabel(AppLocalizations l10n) =>
      switch (_rustBr(() => rust_br.registryLabelCode(id: id))) {
        0 => l10n.release_core_workspace_label_terminals,
        1 => l10n.release_core_workspace_registry_chat_details,
        2 => l10n.release_core_workspace_label_copy_id,
        3 => l10n.release_core_workspace_label_contributions,
        -1 => label,
        _ => switch (id) {
          'chat.terminals' => l10n.release_core_workspace_label_terminals,
          'chat.details' => l10n.release_core_workspace_registry_chat_details,
          'chat.copy-id' => l10n.release_core_workspace_label_copy_id,
          'extensions.contributions' =>
            l10n.release_core_workspace_label_contributions,
          _ => label,
        },
      };
  final IconData icon;
  final bool requiresSession;
  final WorkspaceAvailability? unavailable;
  String? reason(WorkspaceTarget target, [AppLocalizations? strings]) {
    final current = target.current();
    return switch (_rustBr(
      () => rust_br.registryReasonCode(
        current: current,
        requiresSession: requiresSession,
        hasSession: target.session != null,
        hasUnavailable: unavailable != null,
      ),
    )) {
      0 => (strings ?? serviceStrings).release_core_workspace_owner_inactive,
      1 => (strings ?? serviceStrings).release_core_workspace_select_chat,
      2 => unavailable?.call(target),
      3 => null,
      _ =>
        !current
            ? (strings ?? serviceStrings).release_core_workspace_owner_inactive
            : requiresSession && target.session == null
            ? (strings ?? serviceStrings).release_core_workspace_select_chat
            : unavailable?.call(target),
    };
  }
}

class WorkspacePage extends WorkspaceContribution {
  const WorkspacePage(
    super.id,
    super.label,
    super.icon,
    this.build, {
    super.requiresSession,
    super.unavailable,
  });
  final WorkspacePageBuilder build;
}

class WorkspaceAction extends WorkspaceContribution {
  const WorkspaceAction(
    super.id,
    super.label,
    super.icon,
    this.run, {
    super.requiresSession,
    super.unavailable,
  });
  final WorkspaceActionHandler run;
}

/// Construct once at the composition root. IDs are stable persistence keys;
/// duplicate IDs are errors in release builds too. This is not a script or
/// plugin loader, and remote strings cannot register callbacks.
class WorkspaceRegistry {
  WorkspaceRegistry(Iterable<WorkspaceContribution> entries) {
    for (final entry in entries) {
      if (!(_rustBr(() => rust_br.registryIdCode(id: entry.id) == 1) ??
              RegExp(r'^[a-z][a-z0-9.-]{0,95}$').hasMatch(entry.id)) ||
          _entries.containsKey(entry.id)) {
        throw ArgumentError(
          'Invalid or duplicate workspace contribution: ${entry.id}',
        );
      }
      _entries[entry.id] = entry;
    }
  }
  final _entries = <String, WorkspaceContribution>{};
  Iterable<WorkspaceContribution> get entries => _entries.values;
  WorkspacePage? page(String id) => switch (_entries[id]) {
    final WorkspacePage p => p,
    _ => null,
  };
}

Future<void> _copySession(BuildContext context, WorkspaceTarget target) async {
  final l10n = context.sharedL10n;
  await Clipboard.setData(ClipboardData(text: target.session!.id));
  if (context.mounted && target.current()) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l10n.release_core_workspace_registry_session_id_copied),
      ),
    );
  }
}

Widget _sessionDetails(BuildContext context, WorkspaceTarget target) {
  final row = target.session!;
  return ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Text(
        context.sharedL10n.release_core_workspace_registry_chat_details,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      for (final field in [
        (context.sharedL10n.connection_section, target.connection.label),
        (
          context.sharedL10n.profile,
          target.connection.gatewayProfile ??
              context.sharedL10n.release_core_workspace_registry_server_default,
        ),
        (context.sharedL10n.release_core_workspace_registry_session_id, row.id),
        (context.sharedL10n.release_core_workspace_registry_title, row.title),
        (context.sharedL10n.model, row.model),
        (context.sharedL10n.markdown_source, row.source),
        if (row.hasKnownMessageCount)
          (context.sharedL10n.history_messages, '${row.messageCount}'),
      ])
        if (field.$2.isNotEmpty)
          ListTile(title: Text(field.$1), subtitle: SelectableText(field.$2)),
    ],
  );
}

Widget _contributionsPage(BuildContext context, WorkspaceTarget target) {
  return ContributionsPage(scope: renderConnectionKey(target.connection));
}

final aresWorkspaceRegistry = WorkspaceRegistry(const [
  WorkspacePage(
    'chat.terminals',
    'Terminals',
    Icons.terminal,
    buildTerminalPage,
  ),
  WorkspacePage(
    'chat.details',
    'Chat details',
    Icons.info_outline,
    _sessionDetails,
  ),
  WorkspaceAction('chat.copy-id', 'Copy session ID', Icons.copy, _copySession),
  WorkspacePage(
    'extensions.contributions',
    'Contributions',
    Icons.extension_outlined,
    _contributionsPage,
    requiresSession: false,
  ),
]);
