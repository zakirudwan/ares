/// Adopt a server folder that exists but is not a Project yet (issue #232).
///
/// Hermes Projects are *records* in the gateway's projects database, so a
/// directory created by the TUI (or by hand) never shows up in `projects.list`
/// and therefore never shows up in the app. This sheet lists the directories
/// under the configured Projects root through the dashboard's existing
/// `GET /api/fs/list` route, marks the ones already claimed by a Project, and
/// registers the chosen one through the existing `projects.create` /
/// `projects.add_folder` contract.
///
/// Nothing here invents a server interface. When the connection cannot list
/// server folders at all, the sheet says so and falls back to typing the
/// absolute path of an existing folder — which goes through exactly the same
/// registration contract.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../models/hermes_project.dart';
import '../services/project_folder_discovery.dart';
import '../services/projects_repository.dart';
import '../theme/hermes_theme.dart';
import 'hermes_components.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/adopt_project_folder_sheet.dart' as rust_apf;

final class _ApfPlanError extends StateError {
  _ApfPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _apfBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _ApfPlanError('adopt_project_folder_sheet.dart plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _apfCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _ApfPlanError('adopt_project_folder_sheet.dart plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _ApfPlanError(
      'adopt_project_folder_sheet.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust count validated non-negative; decline/negative throws.
int _apfCount(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _ApfPlanError('adopt_project_folder_sheet.dart plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0) {
    throw _ApfPlanError(
      'adopt_project_folder_sheet.dart plan decline/negative: $code',
    );
  }
  return code;
}

/// Registers [path] as a Project named [name].
typedef ProjectFolderAdopter =
    Future<HermesProject> Function({
      required String name,
      required String path,
    });

/// Opens the adoption sheet. Returns the adopted Project, or null.
Future<HermesProject?> showAdoptProjectFolderSheet(
  BuildContext context, {
  required ProjectFolderDiscovery discovery,
  required Iterable<HermesProject> registered,
  required ProjectFolderAdopter adopt,
}) {
  final snapshot = List<HermesProject>.of(registered);
  return showModalBottomSheet<HermesProject>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: 0.85,
          child: AdoptProjectFolderSheet(
            discovery: discovery,
            registered: snapshot,
            adopt: adopt,
          ),
        ),
      ),
    ),
  );
}

class AdoptProjectFolderSheet extends StatefulWidget {
  final ProjectFolderDiscovery discovery;
  final List<HermesProject> registered;
  final ProjectFolderAdopter adopt;

  const AdoptProjectFolderSheet({
    required this.discovery,
    required this.registered,
    required this.adopt,
    super.key,
  });

  @override
  State<AdoptProjectFolderSheet> createState() =>
      _AdoptProjectFolderSheetState();
}

class _AdoptProjectFolderSheetState extends State<AdoptProjectFolderSheet> {
  /// Fences held reads: a scan started before the sheet was rebuilt for a
  /// different connection (or disposed) must not apply its result.
  int _generation = 0;

  final _pathController = TextEditingController();
  final _nameController = TextEditingController();

  ProjectFolderDiscoveryResult? _result;
  bool _loading = true;
  bool _adopting = false;
  String? _failure;
  String? _pathIssue;

  @override
  void initState() {
    super.initState();
    unawaited(_scan());
  }

  @override
  void dispose() {
    _generation++;
    _pathController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final generation = _generation = _apfCount(
      () => rust_apf.apfGenerationNext(current: _generation),
    );
    setState(() {
      _loading = true;
      _failure = null;
    });
    final result = await widget.discovery.scan(registered: widget.registered);
    if (!mounted ||
        !_apfBool(
          () => rust_apf.apfGenerationApply(
            mounted: mounted,
            generation: generation,
            current: _generation,
          ),
        )) {
      return;
    }
    setState(() {
      _loading = false;
      _result = result;
    });
  }

  Future<void> _adopt({required String name, required String path}) async {
    final generation = _generation;
    setState(() {
      _adopting = true;
      _failure = null;
    });
    try {
      final project = await widget.adopt(name: name, path: path);
      if (!mounted ||
          !_apfBool(
            () => rust_apf.apfGenerationApply(
              mounted: mounted,
              generation: generation,
              current: _generation,
            ),
          )) {
        return;
      }
      Navigator.of(context).pop(project);
    } on ProjectFolderAdoptionException catch (error) {
      // The Project exists but holds no folder. Never reported as success:
      // Hermes derives membership from the working folder.
      if (!mounted ||
          !_apfBool(
            () => rust_apf.apfGenerationApply(
              mounted: mounted,
              generation: generation,
              current: _generation,
            ),
          )) {
        return;
      }
      setState(() {
        _adopting = false;
        _failure = context.l10n.adopt_folder_folderless(error.project.name);
      });
    } catch (error) {
      if (error is _ApfPlanError) rethrow;
      if (!mounted ||
          !_apfBool(
            () => rust_apf.apfGenerationApply(
              mounted: mounted,
              generation: generation,
              current: _generation,
            ),
          )) {
        return;
      }
      setState(() {
        _adopting = false;
        _failure = context.l10n.adopt_folder_error('$error');
      });
    }
  }

  void _adoptManual() {
    final validation = _validatePath(_pathController.text);
    if (!_apfBool(
      () => rust_apf.apfManualProceed(validationPresent: validation != null),
    )) {
      setState(() => _pathIssue = validation);
      return;
    }
    final path = _pathController.text.trim();
    final typedName = _nameController.text.trim();
    final segment = typedName.isEmpty
        ? path.split('/').where((part) => part.isNotEmpty).lastOrNull
        : null;
    final nameCode = _apfCode(
      () => rust_apf.apfNameSourceCode(
        typedEmpty: typedName.isEmpty,
        hasSegment: segment != null,
      ),
      2,
    );
    final name = nameCode == 0 ? typedName : (nameCode == 1 ? segment! : path);
    setState(() => _pathIssue = null);
    unawaited(_adopt(name: name, path: path));
  }

  /// Syntactic only: the app has no interface that proves a server directory
  /// exists without trying to use it, so a wrong path surfaces as the server's
  /// own error on registration rather than a fake local check.
  String? _validatePath(String raw) {
    final trimmed = raw.trim();
    final l10n = context.l10n;
    final code = _apfCode(
      () => rust_apf.apfValidateCode(
        trimmedEmpty: trimmed.isEmpty,
        startsWithSlash: trimmed.startsWith('/'),
      ),
      2,
    );
    if (code == 1) return l10n.projects_root_invalid_empty;
    if (code == 2) return l10n.projects_root_invalid_absolute;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = HermesTokens.of(context);
    final result = _result;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            HermesSpacing.lg,
            HermesSpacing.lg,
            HermesSpacing.lg,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  header: true,
                  label: l10n.adopt_folder_action,
                  child: ExcludeSemantics(
                    child: Text(
                      l10n.adopt_folder_action,
                      style: tokens.typography.section.copyWith(
                        color: tokens.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
              // Tooltip alone leaves the node label empty (4.1.2).
              Semantics(
                container: true,
                button: true,
                label: l10n.close,
                onTap: () => Navigator.of(context).pop(),
                child: ExcludeSemantics(
                  child: IconButton(
                    tooltip: l10n.close,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              HermesSpacing.lg,
              HermesSpacing.sm,
              HermesSpacing.lg,
              HermesSpacing.lg,
            ),
            children: [
              if (_apfCode(
                    () => rust_apf.apfBodyCode(
                      loading: _loading,
                      resultPresent: result != null,
                    ),
                    2,
                  ) ==
                  0)
                LoadingSkeleton(
                  rows: _apfCode(() => rust_apf.apfSkeletonRows(), 3),
                )
              else if (result != null) ...[
                if (_apfCode(
                      () => rust_apf.apfStatusBranchCode(
                        eqUnsupported:
                            result.status ==
                            ProjectFolderDiscoveryStatus.unsupported,
                        eqFailed:
                            result.status ==
                            ProjectFolderDiscoveryStatus.failed,
                      ),
                      2,
                    ) ==
                    0)
                  _Notice(
                    key: const Key('adopt-folder-unsupported'),
                    icon: Icons.info_outline,
                    message: l10n.adopt_folder_unsupported,
                  )
                else if (_apfCode(
                      () => rust_apf.apfStatusBranchCode(
                        eqUnsupported:
                            result.status ==
                            ProjectFolderDiscoveryStatus.unsupported,
                        eqFailed:
                            result.status ==
                            ProjectFolderDiscoveryStatus.failed,
                      ),
                      2,
                    ) ==
                    1)
                  _Notice(
                    key: const Key('adopt-folder-failed'),
                    icon: Icons.cloud_off_outlined,
                    message: l10n.adopt_folder_failed(
                      _apfBool(
                            () => rust_apf.apfErrorFallback(
                              errorPresent: result.error != null,
                            ),
                          )
                          ? ''
                          : '${result.error!}',
                    ),
                  )
                else ...[
                  Text(
                    l10n.adopt_folder_description(
                      _apfBool(
                            () => rust_apf.apfRootFallback(
                              rootPresent: result.root != null,
                            ),
                          )
                          ? ''
                          : result.root!,
                    ),
                    style: tokens.typography.body.copyWith(color: tokens.muted),
                  ),
                  const SizedBox(height: HermesSpacing.md),
                  if (_apfBool(
                    () => rust_apf.apfNoneNotice(
                      unregisteredCount: result.unregistered.length,
                    ),
                  ))
                    _Notice(
                      key: const Key('adopt-folder-none'),
                      icon: Icons.check_circle_outline,
                      message: l10n.adopt_folder_none,
                    ),
                  for (final folder in result.folders)
                    _FolderTile(
                      folder: folder,
                      enabled: _apfBool(
                        () => rust_apf.apfTileEnabled(
                          adopting: _adopting,
                          registered: folder.registered,
                        ),
                      ),
                      onTap: () => unawaited(
                        _adopt(name: folder.name, path: folder.path),
                      ),
                    ),
                ],
                if (_apfBool(
                  () => rust_apf.apfManualFormShown(
                    loading: _loading,
                    resultPresent: true,
                  ),
                )) ...[
                  const SizedBox(height: HermesSpacing.lg),
                  const Divider(),
                  const SizedBox(height: HermesSpacing.sm),
                  TextField(
                    key: const Key('adopt-folder-path'),
                    controller: _pathController,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: l10n.adopt_folder_manual_label,
                      errorText: _pathIssue,
                      prefixIcon: const Icon(Icons.folder_outlined),
                    ),
                  ),
                  const SizedBox(height: HermesSpacing.sm),
                  TextField(
                    key: const Key('adopt-folder-name'),
                    controller: _nameController,
                    maxLength: _apfCode(() => rust_apf.apfNameMaxLength(), 80),
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: l10n.adopt_folder_name_label,
                    ),
                  ),
                  const SizedBox(height: HermesSpacing.sm),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      key: const Key('adopt-folder-submit'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed:
                          _apfBool(
                            () =>
                                rust_apf.apfSubmitEnabled(adopting: _adopting),
                          )
                          ? _adoptManual
                          : null,
                      child: Text(l10n.adopt_folder_add),
                    ),
                  ),
                ],
              ],
              if (_apfBool(
                () =>
                    rust_apf.apfFailureShown(failurePresent: _failure != null),
              )) ...[
                const SizedBox(height: HermesSpacing.md),
                _Notice(
                  key: const Key('adopt-folder-error'),
                  icon: Icons.error_outline,
                  message: _failure!,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _FolderTile extends StatelessWidget {
  final DiscoveredProjectFolder folder;
  final bool enabled;
  final VoidCallback onTap;

  const _FolderTile({
    required this.folder,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final subtitle =
        _apfCode(
              () => rust_apf.apfTileSubtitleCode(registered: folder.registered),
              1,
            ) ==
            0
        ? context.l10n.adopt_folder_registered(
            _apfBool(
                  () => rust_apf.apfSubtitleNameFallback(
                    namePresent: folder.registeredProjectName != null,
                  ),
                )
                ? folder.name
                : folder.registeredProjectName!,
          )
        : folder.path;
    // One named button node when adoptable; a registered
    // folder is announced disabled, not tappable (4.1.2).
    return Padding(
      padding: const EdgeInsets.only(bottom: HermesSpacing.sm),
      child: Semantics(
        container: true,
        button: enabled,
        enabled: enabled,
        label: '${folder.name} · $subtitle',
        onTap: enabled ? onTap : null,
        child: ExcludeSemantics(
          child: HermesCard(
            onTap:
                _apfCode(() => rust_apf.apfTileTapCode(enabled: enabled), 1) ==
                    1
                ? onTap
                : null,
            padding: const EdgeInsets.all(HermesSpacing.md),
            child: Row(
              children: [
                Icon(
                  _apfCode(
                            () => rust_apf.apfTileIconCode(
                              registered: folder.registered,
                            ),
                            1,
                          ) ==
                          0
                      ? Icons.folder_special_outlined
                      : Icons.drive_folder_upload_outlined,
                  size: 20,
                  color:
                      _apfCode(
                            () => rust_apf.apfTileIconColorCode(
                              registered: folder.registered,
                            ),
                            1,
                          ) ==
                          0
                      ? tokens.muted
                      : tokens.onSurface,
                ),
                const SizedBox(width: HermesSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        folder.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.typography.body.copyWith(
                          color:
                              _apfCode(
                                    () => rust_apf.apfTileNameColorCode(
                                      registered: folder.registered,
                                    ),
                                    1,
                                  ) ==
                                  0
                              ? tokens.muted
                              : tokens.onSurface,
                        ),
                      ),
                      const SizedBox(height: HermesSpacing.xs),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.typography.mono.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final String message;

  const _Notice({required this.icon, required this.message, super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    // Status changes are announced as one live node; the icon
    // is decorative beside the words (4.1.3/1.4.1).
    return Padding(
      padding: const EdgeInsets.only(bottom: HermesSpacing.sm),
      child: Semantics(
        container: true,
        liveRegion: true,
        label: message,
        child: ExcludeSemantics(
          child: HermesCard(
            status: HermesStatus.idle,
            padding: const EdgeInsets.all(HermesSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: tokens.muted),
                const SizedBox(width: HermesSpacing.sm),
                Expanded(
                  child: Text(
                    message,
                    style: tokens.typography.body.copyWith(color: tokens.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
