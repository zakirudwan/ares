/// The read-only Spaces → Projects migration preview.
///
/// The roadmap requires the local Spaces prototype to be migrated onto
/// server-owned Projects *only* after the user has seen exactly what would
/// happen. This widget renders [SpaceMigrationPlan] — which never writes
/// anything — so the preview is honest by construction: it shows matches,
/// the projects that would have to be created, and how many chats are
/// involved, while stating plainly that nothing has moved.
///
/// See `docs/ANDROID_DAILY_DRIVER_ROADMAP.md` ("Migration of the current
/// Spaces prototype").
library;

import 'package:flutter/material.dart';

import '../services/projects_repository.dart';
import '../theme/hermes_theme.dart';
import 'hermes_components.dart';

import 'package:hermes_android/core/l10n/l10n.dart';
import '../../src/rust/api/space_migration_preview.dart' as rust_smp;

final class _SmpPlanError extends StateError {
  _SmpPlanError(super.message);
}

/// Rust-only code/count; decline (negative) or native failure throws [_SmpPlanError].
int _smpInt(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _SmpPlanError('space_migration plan native failure: $e');
  }
  if (code < 0) {
    throw _SmpPlanError('space_migration plan decline: $code');
  }
  return code;
}

int _smpTri(bool? v) => v == null ? -1 : (v ? 1 : 0);

class SpaceMigrationPreview extends StatefulWidget {
  final SpaceMigrationPlan plan;
  final VoidCallback? onDismiss;
  final Future<SpaceMigrationResult> Function()? onMigrate;

  const SpaceMigrationPreview({
    required this.plan,
    this.onDismiss,
    this.onMigrate,
    super.key,
  });

  @override
  State<SpaceMigrationPreview> createState() => _SpaceMigrationPreviewState();
}

class _SpaceMigrationPreviewState extends State<SpaceMigrationPreview> {
  bool _migrating = false;
  SpaceMigrationResult? _result;
  Object? _error;

  String _chats(int count) => context.l10n.chats_count(count);

  String get _summary {
    final plan = widget.plan;
    final spaces = context.l10n.spaces_count(plan.entries.length);
    final toCreate = plan.projectsToCreate;
    final projects =
        _smpInt(
              () => rust_smp.smpSummaryProjectsCode(projectsToCreate: toCreate),
            ) ==
            0
        ? context.l10n.no_new_projects_needed
        : context.l10n.projects_to_create(toCreate);
    return '$spaces · ${_chats(plan.sessionsToLink)} · $projects';
  }

  Future<void> _runMigration() async {
    final migrate = widget.onMigrate;
    if (_smpInt(
          () => rust_smp.smpRunGuardCode(
            hasMigrate: migrate != null,
            migrating: _migrating,
          ),
        ) ==
        0) {
      return;
    }
    setState(() {
      _migrating = true;
      _error = null;
    });
    try {
      final result = await migrate!();
      // Plain fence after the await: no plan call may strand _migrating.
      if (!mounted) return;
      setState(() => _result = result);
    } on _SmpPlanError {
      rethrow;
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() => _migrating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final plan = widget.plan;

    if (_smpInt(() => rust_smp.smpBodyCode(planEmpty: plan.isEmpty)) == 0) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          EmptyState(
            icon: Icons.swap_horiz_rounded,
            title: context.l10n.nothing_to_migrate,
            message: context
                .l10n
                .no_local_spaces_were_found_for_this_connection_so_projects,
          ),
          if (_smpInt(
                () => rust_smp.smpEmptyDismissCode(
                  hasDismiss: widget.onDismiss != null,
                ),
              ) ==
              1)
            TextButton(
              onPressed: widget.onDismiss,
              child: Text(context.l10n.close),
            ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: HermesSpacing.xl),
      children: [
        SectionHeader(title: context.l10n.migration_preview),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
          child: Text(
            _summary,
            style: tokens.typography.body.copyWith(color: tokens.onSurface),
          ),
        ),
        const SizedBox(height: HermesSpacing.sm),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
          child: Text(
            context.l10n.nothing_has_moved_yet_this_is_only_what_a_migration,
            style: tokens.typography.label.copyWith(color: tokens.muted),
          ),
        ),
        if (_smpInt(
              () => rust_smp.smpResultCardCode(hasResult: _result != null),
            ) ==
            1) ...[
          if (_result case final result?) ...[
            const SizedBox(height: HermesSpacing.md),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
              child: HermesCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _smpInt(
                                () => rust_smp.smpResultTitleCode(
                                  isComplete: result.isComplete,
                                ),
                              ) ==
                              0
                          ? context.l10n.migration_complete
                          : context.l10n.migration_incomplete,
                      style: tokens.typography.section.copyWith(
                        color: tokens.onSurface,
                      ),
                    ),
                    const SizedBox(height: HermesSpacing.xs),
                    Text(
                      context.l10n.chats_migrated_projects_created(
                        result.createdProjects,
                        result.linkedSessions,
                      ),
                      style: tokens.typography.body.copyWith(
                        color: tokens.muted,
                      ),
                    ),
                    if (_smpInt(
                          () => rust_smp.smpUnlinkedCode(
                            unlinkedSessions: result.unlinkedSessions,
                          ),
                        ) ==
                        1)
                      Text(
                        context.l10n.chats_stayed_in_local_spaces(
                          result.unlinkedSessions,
                        ),
                        style: tokens.typography.body.copyWith(
                          color: tokens.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
        if (_smpInt(
              () => rust_smp.smpErrorCardCode(hasError: _error != null),
            ) ==
            1) ...[
          const SizedBox(height: HermesSpacing.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
            child: Semantics(
              liveRegion: true,
              child: Text(
                context.l10n.migration_failed_local_spaces_were_kept_unchanged,
                style: tokens.typography.body.copyWith(color: tokens.danger),
              ),
            ),
          ),
        ],
        const SizedBox(height: HermesSpacing.md),
        for (final entry in plan.entries)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HermesSpacing.lg,
              0,
              HermesSpacing.lg,
              HermesSpacing.md,
            ),
            child: _EntryCard(entry: entry),
          ),
        if (_smpInt(
              () => rust_smp.smpMigrateButtonCode(
                hasMigrate: widget.onMigrate != null,
                resultCompleteCode: _smpTri(_result?.isComplete),
              ),
            ) ==
            1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
            child: FilledButton.icon(
              onPressed:
                  _smpInt(
                        () => rust_smp.smpMigrateEnabledCode(
                          migrating: _migrating,
                        ),
                      ) ==
                      1
                  ? _runMigration
                  : null,
              icon:
                  _smpInt(
                        () =>
                            rust_smp.smpMigrateBusyCode(migrating: _migrating),
                      ) ==
                      1
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.swap_horiz_rounded),
              label: Text(
                _smpInt(
                          () => rust_smp.smpMigrateBusyCode(
                            migrating: _migrating,
                          ),
                        ) ==
                        1
                    ? context.l10n.migrating
                    : context.l10n.migrate,
              ),
            ),
          ),
        if (_smpInt(
              () => rust_smp.smpDismissButtonCode(
                hasDismiss: widget.onDismiss != null,
              ),
            ) ==
            1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HermesSpacing.lg),
            child: TextButton(
              onPressed:
                  _smpInt(
                        () => rust_smp.smpDismissEnabledCode(
                          migrating: _migrating,
                        ),
                      ) ==
                      1
                  ? widget.onDismiss
                  : null,
              child: Text(context.l10n.close),
            ),
          ),
      ],
    );
  }
}

class _EntryCard extends StatelessWidget {
  final SpaceMigrationEntry entry;

  const _EntryCard({required this.entry});

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final matched = entry.matchedProject;
    final assigned = context.l10n.assigned_chats(entry.sessionCount);

    return HermesCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  entry.space.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.typography.section.copyWith(
                    color: tokens.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: HermesSpacing.sm),
              StatusChip(
                status:
                    _smpInt(
                          () => rust_smp.smpEntryMatchedCode(
                            matchedNull: matched == null,
                          ),
                        ) ==
                        0
                    ? HermesStatus.blocked
                    : HermesStatus.completed,
                label:
                    _smpInt(
                          () => rust_smp.smpEntryMatchedCode(
                            matchedNull: matched == null,
                          ),
                        ) ==
                        0
                    ? context.l10n.new_project
                    : context.l10n.matched,
              ),
            ],
          ),
          const SizedBox(height: HermesSpacing.xs),
          Text(
            _smpInt(
                      () => rust_smp.smpEntryMatchedCode(
                        matchedNull: matched == null,
                      ),
                    ) ==
                    0
                ? context.l10n.no_server_project_matches_this_name(assigned)
                : context.l10n.matches(assigned, matched!.name),
            style: tokens.typography.body.copyWith(color: tokens.muted),
          ),
        ],
      ),
    );
  }
}
