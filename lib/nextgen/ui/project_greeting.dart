// Kyllene-style pending-chat place picker; no remote mutation until first send.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/hermes_project.dart';
import '../data/chat_controller.dart';
import '../data/nextgen_projects.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import 'nextgen_scope.dart';

import '../../src/rust/api/project_greeting.dart' as rust_ngpg;
import '../../src/rust/frb_generated.dart' show RustLib;

int _ngpgInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteNgpg();
    return f();
  }
}

bool _ngpgInit = false;
void _noteNgpg() {
  if (!_ngpgInit) {
    _ngpgInit = true;
    RustLib.init().catchError((_) {});
  }
}

class NgProjectGreeting extends StatefulWidget {
  const NgProjectGreeting({super.key, required this.chat});
  final NgChatController chat;

  @override
  State<NgProjectGreeting> createState() => _NgProjectGreetingState();
}

class _NgProjectGreetingState extends State<NgProjectGreeting> {
  NgProjects? _projects;
  StreamSubscription<dynamic>? _changes;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = NgScope.of(context);
    final projects = scope.gateway.projects(scope.prefs);
    if (_ngpgInt(
          () => rust_ngpg.ngpgProjectsRebindCode(
            identicalProjects: identical(projects, _projects),
          ),
          () => identical(projects, _projects) ? 0 : 1,
        ) ==
        0) {
      return;
    }
    unawaited(_changes?.cancel());
    _projects = projects;
    _changes = projects.repository.changes.listen((_) {
      if (_ngpgInt(
            () => rust_ngpg.ngpgChangeRebuildCode(mounted: mounted),
            () => mounted ? 1 : 0,
          ) ==
          1) {
        setState(() {});
      }
    });
    unawaited(projects.load());
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  bool _samePath(String a, String b) =>
      a.replaceFirst(RegExp(r'[/\\]+$'), '') ==
      b.replaceFirst(RegExp(r'[/\\]+$'), '');

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    final c = NgColors.of(context);
    final projects =
        _projects?.repository.current.projects
            .where(
              (p) =>
                  !p.archived &&
                  _ngpgInt(
                        () => rust_ngpg.ngpgProjectEligibleCode(
                          archived: p.archived,
                          hasNonblankWorkingDir:
                              p.workingDirectory?.trim().isNotEmpty == true,
                        ),
                        () => p.workingDirectory?.trim().isNotEmpty == true
                            ? 1
                            : 0,
                      ) ==
                      1,
            )
            .toList() ??
        const <HermesProject>[];
    final cwd = chat.workingDirectory;
    // canPickProject short-circuits: the scope lookup must not run when it
    // is false, so gatewayIdentical is computed inside the closures.
    final canPick = chat.canPickProject;
    final enabled =
        canPick &&
        _ngpgInt(
              () => rust_ngpg.ngpgPickerEnabledCode(
                canPickProject: canPick,
                gatewayIdentical: identical(
                  chat.gateway,
                  NgScope.of(context).gateway,
                ),
              ),
              () =>
                  identical(chat.gateway, NgScope.of(context).gateway) ? 1 : 0,
            ) ==
            1;
    final show =
        _ngpgInt(
          () => rust_ngpg.ngpgPickerShowCode(
            enabled: enabled,
            hasProjects: projects.isNotEmpty,
            hasCwd: cwd != null,
          ),
          () => enabled && (projects.isNotEmpty || cwd != null) ? 1 : 0,
        ) ==
        1;
    // Label is computed even when the picker is hidden; matched is found
    // once, first duplicate wins, archived/blank projects never match.
    final matched = cwd == null
        ? null
        : projects
              .where((p) => _samePath(p.workingDirectory!, cwd))
              .firstOrNull;
    final label = switch (_ngpgInt(
      () => rust_ngpg.ngpgLabelSourceCode(
        hasCwd: cwd != null,
        hasMatchedProject: matched != null,
      ),
      () => cwd == null ? 0 : (matched != null ? 1 : 2),
    )) {
      0 => ngL.ng_project_home,
      1 => matched!.name,
      _ =>
        cwd!.replaceFirst(RegExp(r'[/\\]+$'), '').split(RegExp(r'[/\\]')).last,
    };

    final projectLabel =
        _ngpgInt(
              () => rust_ngpg.ngpgLabelFallbackCode(labelEmpty: label.isEmpty),
              () => label.isEmpty ? 1 : 0,
            ) ==
            1
        ? cwd!
        : label;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        Text(
          ngL.ng_what_should_we_work_on,
          textAlign: TextAlign.center,
          style: NgType.heading.copyWith(color: c.text),
        ),
        if (show)
          PopupMenuButton<String>(
            key: const Key('nextgen-project-picker'),
            tooltip: ngL.ng_choose_project,
            onSelected: (folder) {
              // A popup can outlive its greeting, selected profile or session.
              // mounted short-circuits: never touch the scope unmounted.
              if (!mounted ||
                  _ngpgInt(
                        () => rust_ngpg.ngpgSelectionGateCode(
                          mounted: mounted,
                          gatewayIdentical: identical(
                            chat.gateway,
                            NgScope.of(context).gateway,
                          ),
                        ),
                        () =>
                            identical(chat.gateway, NgScope.of(context).gateway)
                            ? 1
                            : 0,
                      ) ==
                      0) {
                return;
              }
              chat.startIn(
                _ngpgInt(
                          () => rust_ngpg.ngpgSelectionFolderCode(
                            folderEmpty: folder.isEmpty,
                          ),
                          () => folder.isEmpty ? 0 : 1,
                        ) ==
                        0
                    ? null
                    : folder,
              );
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: '',
                checked:
                    _ngpgInt(
                      () => rust_ngpg.ngpgHomeCheckedCode(hasCwd: cwd != null),
                      () => cwd == null ? 1 : 0,
                    ) ==
                    1,
                child: Text(ngL.ng_project_home),
              ),
              for (final project in projects)
                CheckedPopupMenuItem(
                  value: project.workingDirectory!,
                  checked:
                      cwd != null &&
                      _ngpgInt(
                            () => rust_ngpg.ngpgProjectCheckedCode(
                              // Guard above guarantees cwd non-null here.
                              hasCwd: true,
                              samePath: _samePath(
                                project.workingDirectory!,
                                cwd,
                              ),
                            ),
                            () => _samePath(project.workingDirectory!, cwd)
                                ? 1
                                : 0,
                          ) ==
                          1,
                  child: Text(project.name),
                ),
            ],
            child: Container(
              constraints: const BoxConstraints(maxWidth: 260, minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(100),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      projectLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NgType.heading.copyWith(color: c.accentText),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.expand_more, color: c.accentText, size: 20),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
