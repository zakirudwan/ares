import 'package:flutter/material.dart';

import '../models/gateway_insight.dart';
import '../theme/hermes_theme.dart';
import 'delegated_task_labels.dart';

import 'package:hermes_android/core/l10n/l10n.dart';
import '../../src/rust/api/gateway_insight_card.dart' as rust_gic;

final class _GicPlanError extends StateError {
  _GicPlanError(super.message);
}

int _gicCode(int Function() c, int max) {
  final int v;
  try {
    v = c();
  } on _GicPlanError {
    rethrow;
  } catch (e) {
    throw _GicPlanError('gic plan native failure: $e');
  }
  if (v < 0 || v > max) {
    throw _GicPlanError('gic plan code out of range: $v (max $max)');
  }
  return v;
}

int _gicTri(bool? v) => v == null ? -1 : (v ? 1 : 0);

class GatewayReasoningCard extends StatefulWidget {
  final String text;
  final bool initiallyExpanded;
  final String? id;
  final bool? pinnedExpansion;
  final ValueChanged<bool>? onPinChanged;

  const GatewayReasoningCard({
    required this.text,
    this.initiallyExpanded = false,
    this.id,
    this.pinnedExpansion,
    this.onPinChanged,
    super.key,
  });

  @override
  State<GatewayReasoningCard> createState() => _GatewayReasoningCardState();
}

class _GatewayReasoningCardState extends State<GatewayReasoningCard> {
  final _controller = ExpansibleController();
  bool? _userExpanded;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _userExpanded = widget.pinnedExpansion;
  }

  @override
  void didUpdateWidget(GatewayReasoningCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_gicCode(
          () => rust_gic.gicPinnedChangedCode(
            pinnedChanged: widget.pinnedExpansion != oldWidget.pinnedExpansion,
          ),
          1,
        ) ==
        1) {
      _userExpanded = widget.pinnedExpansion;
    }
    final syncCode = _gicCode(
      () => rust_gic.gicReasoningSyncCode(
        userExpandedNonnull: _userExpanded != null,
        controllerExpanded: _controller.isExpanded,
        initiallyExpanded: widget.initiallyExpanded,
      ),
      2,
    );
    if (syncCode == 0) {
      return;
    }
    _syncing = true;
    try {
      if (syncCode == 1) {
        _controller.expand();
      } else {
        _controller.collapse();
      }
    } finally {
      _syncing = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        controller: _controller,
        initiallyExpanded:
            _gicCode(
              () => rust_gic.gicReasoningInitialCode(
                userExpandedCode: _gicTri(_userExpanded),
                initiallyExpanded: widget.initiallyExpanded,
              ),
              1,
            ) ==
            1,
        onExpansionChanged: (expanded) {
          if (_gicCode(
                () => rust_gic.gicExpansionChangedCode(syncing: _syncing),
                1,
              ) ==
              0) {
            return;
          }
          _userExpanded = expanded;
          widget.onPinChanged?.call(expanded);
        },
        leading: const Icon(Icons.psychology_outlined),
        title: Text(context.l10n.reasoning),
        subtitle: Text(context.l10n.hermes_reasoning_details),
        children: [
          const Divider(height: 1),
          SelectionArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(widget.text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GatewayNoticeCard extends StatelessWidget {
  final GatewayNotice notice;
  final bool initiallyExpanded;
  final ValueChanged<bool>? onExpansionChanged;

  const GatewayNoticeCard({
    required this.notice,
    this.initiallyExpanded = false,
    this.onExpansionChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final noticeIconCode = _gicCode(
      () => rust_gic.gicNoticeIconCode(kindIdx: notice.kind.index),
      1,
    );
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: ExpansionTile(
        initiallyExpanded: initiallyExpanded,
        onExpansionChanged: onExpansionChanged,
        leading: Icon(
          noticeIconCode == 0
              ? Icons.task_alt_outlined
              : Icons.fact_check_outlined,
          size: 21,
        ),
        title: Text(notice.title),
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: SelectionArea(child: Text(notice.text)),
          ),
        ],
      ),
    );
  }
}

class GatewaySubagentCard extends StatelessWidget {
  final List<GatewaySubagentActivity> activities;
  final ValueChanged<GatewaySubagentActivity>? onOpenTask;
  final bool? pinnedExpansion;
  final ValueChanged<bool>? onPinChanged;

  const GatewaySubagentCard({
    required this.activities,
    this.onOpenTask,
    this.pinnedExpansion,
    this.onPinChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final complete = activities.every((activity) => activity.isComplete);
    final hasFailures = activities.any((task) => task.failed);
    final hasInterrupted = activities.any(
      (task) => task.status == 'interrupted',
    );
    final hasCancelled = activities.any((task) => task.status == 'cancelled');
    final allSucceeded = activities.every((task) => task.succeeded);
    final statusColorCode = _gicCode(
      () => rust_gic.gicSubagentStatusColorCode(
        hasFailures: hasFailures,
        hasInterruptedStatus: hasInterrupted,
        hasCancelledStatus: hasCancelled,
        allSucceeded: allSucceeded,
        complete: complete,
      ),
      4,
    );
    final statusColor = switch (statusColorCode) {
      0 => tokens.danger,
      1 => tokens.warning,
      3 => tokens.success,
      4 => tokens.running,
      _ => tokens.muted,
    };
    final leadingIconCode = _gicCode(
      () => rust_gic.gicSubagentLeadingIconCode(
        anyFailed: activities.any((task) => task.failed),
        anyInterrupted: activities.any((task) => task.interrupted),
        complete: complete,
      ),
      3,
    );
    final titleCode = _gicCode(
      () => rust_gic.gicSubagentTitleCode(
        complete: complete,
        everySucceeded: activities.every((task) => task.succeeded),
      ),
      2,
    );
    final tapCode = _gicCode(
      () => rust_gic.gicSubagentTapCode(hasOnOpenTask: onOpenTask != null),
      1,
    );
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ExpansionTile(
        initiallyExpanded:
            _gicCode(
              () => rust_gic.gicSubagentInitialCode(
                pinnedExpansionCode: _gicTri(pinnedExpansion),
              ),
              1,
            ) ==
            1,
        onExpansionChanged: onPinChanged,
        leading: Icon(switch (leadingIconCode) {
          0 => Icons.error_outline,
          1 => Icons.cancel_outlined,
          2 => Icons.hub_outlined,
          _ => Icons.account_tree_outlined,
        }, color: statusColor),
        title: Text(switch (titleCode) {
          0 => context.l10n.delegated_tasks_completed(activities.length),
          1 => context.l10n.task_tasks_finished(activities.length),
          _ => context.l10n.delegated_tasks_active(
            activities.where((item) => !item.isComplete).length,
          ),
        }),
        children: [
          for (final activity in activities)
            ListTile(
              key: ValueKey('delegated-task-${activity.id}'),
              onTap: tapCode == 0 ? null : () => onOpenTask!(activity),
              trailing: tapCode == 0 ? null : const Icon(Icons.chevron_right),
              dense: true,
              leading: _activityLeading(context, tokens, activity),
              title: Text(
                delegatedTaskGoal(context.l10n, activity),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                [
                  delegatedTaskStatus(context.l10n, activity),
                  if (activity.model != null) activity.model!,
                ].join(' • '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }

  Widget _activityLeading(
    BuildContext context,
    HermesTokens tokens,
    GatewaySubagentActivity activity,
  ) {
    final code = _gicCode(
      () => rust_gic.gicActivityLeadingCode(
        isComplete: activity.isComplete,
        failed: activity.failed,
        cancelledStatus: activity.status == 'cancelled',
        interrupted: activity.interrupted,
        succeeded: activity.succeeded,
      ),
      5,
    );
    if (code == 0) {
      return SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: _statusColor(tokens, activity),
          semanticsLabel: delegatedTaskStatus(context.l10n, activity),
        ),
      );
    }
    return Icon(
      switch (code) {
        1 => Icons.error_outline,
        2 => Icons.cancel_outlined,
        3 => Icons.pause_circle_outline,
        4 => Icons.check_circle_outline,
        _ => Icons.help_outline,
      },
      color: _statusColor(tokens, activity),
      semanticLabel: delegatedTaskStatus(context.l10n, activity),
    );
  }

  Color _statusColor(HermesTokens tokens, GatewaySubagentActivity activity) {
    final code = _gicCode(
      () => rust_gic.gicActivityStatusColorCode(
        failed: activity.failed,
        cancelledStatus: activity.status == 'cancelled',
        interrupted: activity.interrupted,
        succeeded: activity.succeeded,
        isComplete: activity.isComplete,
      ),
      4,
    );
    // A terminal phase alone does not prove that the delegated task succeeded.
    return switch (code) {
      0 => tokens.danger,
      2 => tokens.warning,
      3 => tokens.success,
      4 => tokens.running,
      _ => tokens.muted,
    };
  }
}
