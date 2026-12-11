import 'package:flutter/material.dart';

import '../models/gateway_insight.dart';
import '../theme/hermes_theme.dart';
import 'delegated_task_labels.dart';

import 'package:hermes_android/core/l10n/l10n.dart';
import '../../src/rust/api/gateway_insight_card.dart' as rust_gic;
import '../../src/rust/frb_generated.dart' show RustLib;

int _gicInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteGic();
    return f();
  }
}

bool _gicInit = false;
void _noteGic() {
  if (!_gicInit) {
    _gicInit = true;
    RustLib.init().catchError((_) {});
  }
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
    if (_gicInt(
          () => rust_gic.gicPinnedChangedCode(
            pinnedChanged: widget.pinnedExpansion != oldWidget.pinnedExpansion,
          ),
          () => widget.pinnedExpansion != oldWidget.pinnedExpansion ? 1 : 0,
        ) ==
        1) {
      _userExpanded = widget.pinnedExpansion;
    }
    final syncCode = _gicInt(
      () => rust_gic.gicReasoningSyncCode(
        userExpandedNonnull: _userExpanded != null,
        controllerExpanded: _controller.isExpanded,
        initiallyExpanded: widget.initiallyExpanded,
      ),
      () =>
          (_userExpanded != null ||
              _controller.isExpanded == widget.initiallyExpanded)
          ? 0
          : (widget.initiallyExpanded ? 1 : 2),
    );
    if (syncCode == 0) {
      return;
    }
    _syncing = true;
    if (syncCode == 1) {
      _controller.expand();
    } else {
      _controller.collapse();
    }
    _syncing = false;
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
            _gicInt(
              () => rust_gic.gicReasoningInitialCode(
                userExpandedCode: _gicTri(_userExpanded),
                initiallyExpanded: widget.initiallyExpanded,
              ),
              () => (_userExpanded ?? widget.initiallyExpanded) ? 1 : 0,
            ) ==
            1,
        onExpansionChanged: (expanded) {
          if (_gicInt(
                () => rust_gic.gicExpansionChangedCode(syncing: _syncing),
                () => _syncing ? 0 : 1,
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
    final noticeIconCode = _gicInt(
      () => rust_gic.gicNoticeIconCode(kindIdx: notice.kind.index),
      () => notice.kind == GatewayNoticeKind.background ? 0 : 1,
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
    final statusColorCode = _gicInt(
      () => rust_gic.gicSubagentStatusColorCode(
        hasFailures: hasFailures,
        hasInterruptedStatus: hasInterrupted,
        hasCancelledStatus: hasCancelled,
        allSucceeded: allSucceeded,
        complete: complete,
      ),
      () => hasFailures
          ? 0
          : hasInterrupted
          ? 1
          : hasCancelled
          ? 2
          : allSucceeded
          ? 3
          : complete
          ? 2
          : 4,
    );
    final statusColor = switch (statusColorCode) {
      0 => tokens.danger,
      1 => tokens.warning,
      3 => tokens.success,
      4 => tokens.running,
      _ => tokens.muted,
    };
    final leadingIconCode = _gicInt(
      () => rust_gic.gicSubagentLeadingIconCode(
        anyFailed: activities.any((task) => task.failed),
        anyInterrupted: activities.any((task) => task.interrupted),
        complete: complete,
      ),
      () => activities.any((task) => task.failed)
          ? 0
          : activities.any((task) => task.interrupted)
          ? 1
          : complete
          ? 2
          : 3,
    );
    final titleCode = _gicInt(
      () => rust_gic.gicSubagentTitleCode(
        complete: complete,
        everySucceeded: activities.every((task) => task.succeeded),
      ),
      () => complete ? (activities.every((task) => task.succeeded) ? 0 : 1) : 2,
    );
    final tapCode = _gicInt(
      () => rust_gic.gicSubagentTapCode(hasOnOpenTask: onOpenTask != null),
      () => onOpenTask != null ? 1 : 0,
    );
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ExpansionTile(
        initiallyExpanded:
            _gicInt(
              () => rust_gic.gicSubagentInitialCode(
                pinnedExpansionCode: _gicTri(pinnedExpansion),
              ),
              () => (pinnedExpansion ?? false) ? 1 : 0,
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
    final code = _gicInt(
      () => rust_gic.gicActivityLeadingCode(
        isComplete: activity.isComplete,
        failed: activity.failed,
        cancelledStatus: activity.status == 'cancelled',
        interrupted: activity.interrupted,
        succeeded: activity.succeeded,
      ),
      () => !activity.isComplete
          ? 0
          : activity.failed
          ? 1
          : activity.status == 'cancelled'
          ? 2
          : activity.interrupted
          ? 3
          : activity.succeeded
          ? 4
          : 5,
    );
    if (code == 0) {
      return SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: _statusColor(tokens, activity),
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
    final code = _gicInt(
      () => rust_gic.gicActivityStatusColorCode(
        failed: activity.failed,
        cancelledStatus: activity.status == 'cancelled',
        interrupted: activity.interrupted,
        succeeded: activity.succeeded,
        isComplete: activity.isComplete,
      ),
      () => activity.failed
          ? 0
          : activity.status == 'cancelled'
          ? 1
          : activity.interrupted
          ? 2
          : activity.succeeded
          ? 3
          : activity.isComplete
          ? 1
          : 4,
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
