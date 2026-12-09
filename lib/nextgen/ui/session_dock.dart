// What sits above the composer: one card with a folding row per thing going
// on (the goal with its loop and heartbeat, running subagents, the agent's
// task list, the Kanban cards the chat sent to the board), each opening to
// its details.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/services/chat_kanban_dock.dart';
import '../../core/widgets/kanban_dock.dart';
import '../data/chat_controller.dart';
import '../data/session_control.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import 'widgets.dart';
import '../../src/rust/api/session_dock.dart' as rust_sd;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustSdInitStarted = false;

void _noteRustSdFailure() {
  if (!_rustSdInitStarted) {
    _rustSdInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _sdBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustSdFailure();
    return fallback();
  }
}

int _sdCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustSdFailure();
    return fallback();
  }
}

/// The card above the composer: a row each for the goal, running subagents,
/// the task list and the chat's Kanban cards, when there are any. Each row
/// folds open to its details.
class NgSessionDock extends StatelessWidget {
  const NgSessionDock({super.key, required this.chat, this.available});
  final NgChatController chat;

  /// The chat body's height (keyboard already removed), when known.
  final double? available;

  /// Opens the board on [card], or on all of this chat's cards, through the
  /// chat's own gateway. A chat closed or switched meanwhile opens nothing.
  Future<void> _openKanban(BuildContext context, [ChatKanbanCard? card]) =>
      openChatKanban(
        context,
        dock: chat.kanban,
        owner: chat.kanbanOwner,
        connection: chat.gateway.connection,
        card: card,
        isCurrent: () => context.mounted && chat.draftOwnerCurrent,
        explain: (reason) => ngToast(context, reason),
      );

  @override
  Widget build(BuildContext context) => NgDock(
    control: chat.control,
    todos: chat.todos,
    todosLive: chat.todosLive,
    subagents: chat.dockSubagents,
    kanban: chat.kanban,
    onOpenKanbanCard: (card) => unawaited(_openKanban(context, card)),
    onShowAllKanban: () => unawaited(_openKanban(context)),
    onOpenControl: () =>
        showNgSheet<void>(context, builder: (_) => NgControlSheet(chat: chat)),
    onStopSubagent: chat.stopSubagent,
    available: available,
  );
}

enum _DockSection { goal, subagents, tasks, kanban }

class NgDock extends StatefulWidget {
  const NgDock({
    super.key,
    this.control,
    this.todos,
    this.todosLive = false,
    this.subagents = const [],
    this.kanban,
    this.onOpenKanbanCard,
    this.onShowAllKanban,
    required this.onOpenControl,
    required this.onStopSubagent,
    this.available,
  });

  /// The chat body's height (keyboard already removed), when known.
  final double? available;
  final NgSessionControl? control;
  final NgTodoList? todos;
  final bool todosLive;
  final List<NgSubagent> subagents;

  /// The chat's Kanban cards. The dock follows the board only while it is
  /// on screen, and lets go when the chat is closed or switched, covered by
  /// a route or in a hidden pane.
  final ChatKanbanDockController? kanban;
  final ValueChanged<ChatKanbanCard>? onOpenKanbanCard;
  final VoidCallback? onShowAllKanban;
  final VoidCallback onOpenControl;
  final Future<void> Function(NgSubagent agent) onStopSubagent;

  @override
  State<NgDock> createState() => _NgDockState();
}

class _NgDockState extends State<NgDock> with KanbanDockAttachment<NgDock> {
  final Set<_DockSection> _open = {};

  void _toggle(_DockSection s) => setState(() {
    final wasOpen = _open.contains(s);
    final add = _sdBool(
      () => rust_sd.sdToggleAdd(wasOpen: wasOpen),
      () => !wasOpen,
    );
    if (add) {
      _open.add(s);
    } else {
      _open.remove(s);
    }
  });

  /// Attached only while the chat is on screen: a route over it (the board
  /// it opened, a sheet) or a hidden pane lets go of the board.
  @override
  ChatKanbanDockController? get attachedKanban => widget.kanban;

  @override
  Widget build(BuildContext context) {
    final kanban = widget.kanban;
    if (kanban == null) return _build(context, null);
    return ListenableBuilder(
      listenable: kanban,
      builder: (context, _) => _build(context, kanban),
    );
  }

  Widget _build(BuildContext context, ChatKanbanDockController? kanban) {
    final c = NgColors.of(context);
    final control = widget.control;
    final todos = widget.todos;
    final agents = widget.subagents;
    final cards = kanban?.cards ?? const <ChatKanbanCard>[];
    final sectionMask = _sdCode(
      () => rust_sd.sdSectionMask(
        controlPresent: control != null,
        agentCount: agents.length,
        todosPresent: todos != null,
        todoItemCount: todos?.items.length ?? 0,
        kanbanPresent: kanban != null,
        cardCount: cards.length,
      ),
      () =>
          (control != null ? 1 : 0) |
          (agents.isNotEmpty ? 2 : 0) |
          (todos != null && todos.items.isNotEmpty ? 4 : 0) |
          (kanban != null && cards.isNotEmpty ? 8 : 0),
    );
    final sections = <Widget>[
      if (sectionMask & 1 != 0) _goalSection(context, c, control!),
      if (sectionMask & 2 != 0) _subagentSection(c, agents),
      if (sectionMask & 4 != 0) _taskSection(c, todos!),
      if (sectionMask & 8 != 0) _kanbanSection(c, kanban!, cards),
    ];
    // Never more than about half the visible screen, so the transcript stays
    // usable on a small phone at large text; the dock scrolls beyond that.
    // With the keyboard up it takes at most a quarter of what is left above
    // the keyboard, so the composer is never pushed underneath it.
    final cap = ngAboveComposerMaxHeight(
      context,
      available: widget.available ?? double.infinity,
      fraction: 0.45,
      withKeyboard: 0.25,
    );
    // Folding and unfolding animate; the cap does not. AnimatedSize would
    // keep the old height for the first frame after the keyboard opens and
    // overflow the chat column, so the cap sits outside it and applies at
    // once.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: sections.isEmpty ? double.infinity : cap + 6,
      ),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        alignment: Alignment.bottomCenter,
        child: sections.isEmpty
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Container(
                  key: const ValueKey('ng-dock'),
                  constraints: BoxConstraints(maxHeight: cap),
                  decoration: _panelDecoration(c),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: sections,
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _section({
    required _DockSection id,
    required NgColors c,
    required IconData icon,
    required Color tint,
    required String label,
    String? detail,
    Widget? trailing,
    required String showLabel,
    required String hideLabel,
    required Widget body,
  }) {
    final open = _open.contains(id);
    final detailNonempty = detail?.trim().isNotEmpty ?? false;
    final rowMask = _sdCode(
      () => rust_sd.sdSectionRowMask(
        open: open,
        trailingPresent: trailing != null,
        detailPresent: detail != null,
        detailTrimNonemptyGuarded: detailNonempty,
      ),
      () =>
          (open ? 1 : 0) |
          (trailing != null ? 2 : 0) |
          (detail != null && detailNonempty && !open ? 4 : 8),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          label: rowMask & 1 != 0 ? hideLabel : showLabel,
          child: InkWell(
            key: ValueKey('ng-dock-${id.name}'),
            onTap: () => _toggle(id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: rowMask & 1 != 0 ? 0.25 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(Icons.chevron_right, size: 18, color: c.text3),
                  ),
                  const SizedBox(width: 6),
                  Icon(icon, size: 17, color: tint),
                  const SizedBox(width: 10),
                  Flexible(
                    flex: 3,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NgType.label.copyWith(color: c.text2),
                    ),
                  ),
                  if (rowMask & 2 != 0) ...[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                  if (rowMask & 4 != 0) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: Text(
                        detail!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NgType.bodySmall.copyWith(color: c.text3),
                      ),
                    ),
                  ] else
                    const Spacer(),
                ],
              ),
            ),
          ),
        ),
        if (rowMask & 1 != 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(44, 0, 12, 8),
            child: body,
          ),
      ],
    );
  }

  Widget _goalSection(BuildContext context, NgColors c, NgSessionControl ctl) {
    final goal = ctl.goal;
    final loop = ctl.loop;
    final hb = ctl.heartbeat;
    final loopActive = loop?.status == 'active';
    final loopDeferred = loop?.deferredByGoal ?? false;
    final hbPaused = goal == null && loop == null
        ? hb!.status == 'paused'
        : false;
    final headerCode = _sdCode(
      () => rust_sd.sdGoalHeaderCode(
        goalPresent: goal != null,
        loopPresent: loop != null,
        loopActiveGuarded: loopActive,
        loopDeferredGuarded: loopDeferred,
        hbPausedGuarded: hbPaused,
      ),
      () => goal != null
          ? 0
          : loop != null
          ? 1 | (loopActive && !loopDeferred ? 4 : 0)
          : 2 | (!hbPaused ? 4 : 0),
    );
    final (
      IconData icon,
      Color tint,
      String label,
      String detail,
    ) = switch (headerCode & 3) {
      0 => (
        Icons.track_changes,
        _phaseTint(c, goal!.phase),
        [
          ngDockGoalLabel(goal.phase),
          ?ngDockTurnLabel(goal.turnsUsed, goal.maxTurns),
        ].join(' · '),
        goal.title,
      ),
      1 => (
        Icons.repeat,
        headerCode & 4 != 0 ? c.accentText : c.text2,
        _loopLine(context, loop!),
        loop.prompt,
      ),
      _ => (
        Icons.monitor_heart_outlined,
        headerCode & 4 != 0 ? c.accentText : c.text2,
        _heartbeatLine(hb!),
        hb.prompt,
      ),
    };
    Widget line(IconData icon, Color tint, String text, String detail) =>
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 14, color: tint),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: text,
                        style: NgType.label.copyWith(color: c.text2),
                      ),
                      if (detail.trim().isNotEmpty)
                        TextSpan(
                          text: '\n$detail',
                          style: NgType.bodySmall.copyWith(color: c.text3),
                        ),
                    ],
                  ),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
    final bodyMask = _sdCode(
      () => rust_sd.sdGoalBodyMask(
        goalPresent: goal != null,
        waitPresentGuarded: goal?.waitBarrier != null,
        subgoalCountGuarded: goal?.subgoals.length ?? 0,
        loopPresent: loop != null,
        hbPresent: hb != null,
      ),
      () =>
          (goal != null ? 1 : 0) |
          (goal?.waitBarrier != null ? 2 : 0) |
          ((goal?.subgoals.length ?? 0) > 0 ? 4 : 0) |
          (loop != null && goal != null ? 8 : 0) |
          (hb != null && (goal != null || loop != null) ? 16 : 0),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (bodyMask & 1 != 0) ...[
          Text(
            goal!.title,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: NgType.bodySmall.copyWith(color: c.text),
          ),
          if (bodyMask & 2 != 0)
            if (goal.waitBarrier case final w?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _waitLabel(context, w),
                  style: NgType.caption.copyWith(color: c.warning),
                ),
              ),
          if (bodyMask & 4 != 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${ngL.ng_subgoals} · ${goal.subgoals.length}',
                style: NgType.caption.copyWith(color: c.text3),
              ),
            ),
        ],
        if (bodyMask & 8 != 0)
          line(Icons.repeat, c.text2, _loopLine(context, loop!), loop.prompt),
        if (bodyMask & 16 != 0)
          line(
            Icons.monitor_heart_outlined,
            c.text2,
            _heartbeatLine(hb!),
            hb.prompt,
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('ng-dock-manage'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: widget.onOpenControl,
            icon: const Icon(Icons.tune, size: 16),
            label: Text(ngL.ng_dock_manage),
          ),
        ),
      ],
    );
    return _section(
      id: _DockSection.goal,
      c: c,
      icon: icon,
      tint: tint,
      label: label,
      detail: detail,
      showLabel: ngL.ng_control_open,
      hideLabel: ngL.ng_control_open,
      body: body,
    );
  }

  String _loopLine(BuildContext context, NgLoop loop) {
    final shown =
        loop.status == 'active' && !loop.deferredByGoal && loop.nextDueAt > 0;
    final dueNow =
        shown && loop.nextDueAt * 1000 <= DateTime.now().millisecondsSinceEpoch;
    final dueCode = _sdCode(
      () => rust_sd.sdLoopDueCode(
        statusActive: loop.status == 'active',
        deferred_: loop.deferredByGoal,
        nextDuePositive: loop.nextDueAt > 0,
        dueNowGuarded: dueNow,
      ),
      () => !shown ? 0 : (dueNow ? 1 : 2),
    );
    return [
      ngL.ng_loop,
      ngLoopStateLabel(loop),
      ?ngRunsLabel(loop.ticksFired, loop.times),
      if (dueCode == 1) ngL.ng_loop_due_now,
      if (dueCode == 2) ngL.ng_loop_next(_clock(context, loop.nextDueAt)),
    ].join(' · ');
  }

  String _heartbeatLine(NgHeartbeat hb) {
    final paused = hb.status == 'paused';
    final mask = _sdCode(
      () => rust_sd.sdHeartbeatLineMask(
        paused: paused,
        intervalSeconds: hb.intervalSeconds,
        fireCount: hb.fireCount,
      ),
      () =>
          (paused ? 1 : 0) |
          (!paused && hb.intervalSeconds > 0 ? 2 : 0) |
          (!paused && hb.fireCount > 0 ? 4 : 0),
    );
    return [
      ngL.ng_heartbeat,
      if (mask & 1 != 0) ngL.ng_paused,
      if (mask & 2 != 0) ?ngEveryLabel(hb.intervalSeconds.toDouble()),
      if (mask & 4 != 0) ngL.ng_heartbeat_fired(hb.fireCount),
    ].join(' · ');
  }

  Widget _subagentSection(NgColors c, List<NgSubagent> agents) {
    final done = agents.where((a) => !a.status.live).length;
    final liveAgents = agents.where((a) => a.status.live).toList();
    final current = liveAgents.firstOrNull;
    final summaryMask = _sdCode(
      () => rust_sd.sdSubagentSummaryMask(
        doneCount: done,
        liveCount: liveAgents.length,
      ),
      () => (done > 0 ? 1 : 0) | (liveAgents.isNotEmpty ? 2 : 0),
    );
    return _section(
      id: _DockSection.subagents,
      c: c,
      icon: Icons.hub_outlined,
      tint: c.accentText,
      label: [
        ngL.ng_dock_subagents(agents.length),
        if (summaryMask & 1 != 0) ngL.ng_dock_subagents_done(done),
      ].join(' · '),
      trailing: _TeamDots(agents: agents),
      detail: summaryMask & 2 != 0 ? current?.goal : null,
      showLabel: ngL.ng_show_subagents,
      hideLabel: ngL.ng_hide_subagents,
      body: Column(
        children: [
          for (final a in agents)
            _SubagentRow(
              key: ValueKey('ng-subagent-${a.id}'),
              agent: a,
              onStop: () => widget.onStopSubagent(a),
            ),
        ],
      ),
    );
  }

  Widget _taskSection(NgColors c, NgTodoList todos) {
    final live = widget.todosLive;
    final taskMask = _sdCode(
      () => rust_sd.sdTaskSectionMask(
        live: live,
        currentPresent: todos.current != null,
        totalCount: todos.total,
      ),
      () =>
          (live ? 1 : 0) |
          (live && todos.current != null ? 2 : 0) |
          (todos.total != 0 ? 4 : 0),
    );
    return _section(
      id: _DockSection.tasks,
      c: c,
      icon: Icons.checklist,
      tint: taskMask & 1 != 0 ? c.accentText : c.text3,
      label: taskMask & 1 != 0
          ? ngL.ng_dock_tasks(todos.done, todos.total)
          : ngL.ng_dock_previous_tasks(todos.done, todos.total),
      detail: taskMask & 2 != 0 ? todos.current?.content : null,
      showLabel: ngL.ng_show_tasks,
      hideLabel: ngL.ng_hide_tasks,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(NgRadii.full),
              child: TweenAnimationBuilder<double>(
                tween: Tween(
                  end: taskMask & 4 == 0 ? 0.0 : todos.done / todos.total,
                ),
                duration: const Duration(milliseconds: 300),
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: 3,
                  backgroundColor: c.surface3,
                  color: taskMask & 1 != 0 ? c.accent : c.textMuted,
                ),
              ),
            ),
          ),
          for (final (item, depth) in todos.tree())
            _TodoRow(item: item, depth: depth, live: live),
        ],
      ),
    );
  }

  Widget _kanbanSection(
    NgColors c,
    ChatKanbanDockController dock,
    List<ChatKanbanCard> cards,
  ) {
    final style = KanbanDockStyle(
      title: NgType.bodySmall,
      meta: NgType.caption,
      text: c.text,
      dim: c.text3,
      accent: c.accentText,
      success: c.success,
      warning: c.warning,
      danger: c.danger,
    );
    final unsettled = cards.where((card) => !card.settled).toList();
    final current = unsettled.firstOrNull;
    final kanbanMask = _sdCode(
      () => rust_sd.sdKanbanSectionMask(
        unsettledCount: unsettled.length,
        onOpenPresent: widget.onOpenKanbanCard != null,
        onShowAllPresent: widget.onShowAllKanban != null,
      ),
      () =>
          (unsettled.isNotEmpty ? 1 : 0) |
          (widget.onOpenKanbanCard != null ? 2 : 0) |
          (widget.onShowAllKanban != null ? 4 : 0),
    );
    return _section(
      id: _DockSection.kanban,
      c: c,
      icon: Icons.view_kanban_outlined,
      tint: kanbanMask & 1 == 0 ? c.text3 : c.accentText,
      label: kanbanDockLabel(ngL, cards),
      trailing: KanbanDockDots(cards: cards, style: style),
      detail: current?.title,
      showLabel: ngL.ng_show_kanban,
      hideLabel: ngL.ng_hide_kanban,
      body: KanbanDockRows(
        dock: dock,
        style: style,
        onOpen: kanbanMask & 2 != 0 ? widget.onOpenKanbanCard! : (_) {},
        onShowAll: kanbanMask & 4 != 0 ? widget.onShowAllKanban! : () {},
      ),
    );
  }
}

String ngDockGoalLabel(NgGoalPhase phase) => switch (phase) {
  NgGoalPhase.active => ngL.ng_dock_goal_active,
  NgGoalPhase.paused => ngL.ng_dock_goal_paused,
  NgGoalPhase.waiting => ngL.ng_dock_goal_waiting,
  NgGoalPhase.blocked => ngL.ng_dock_goal_blocked,
  NgGoalPhase.done => ngL.ng_dock_goal_done,
};

String? ngDockTurnLabel(int used, int max) {
  final code = _sdCode(
    () => rust_sd.sdCountLabelCode(usedOrFired: used, maxOrTimes: max),
    () => used <= 0 ? 0 : (max > 0 ? 1 : 2),
  );
  return switch (code) {
    0 => null,
    1 => ngL.ng_dock_turn_of(used, max),
    _ => ngL.ng_dock_turn(used),
  };
}

BoxDecoration _panelDecoration(NgColors c) => BoxDecoration(
  color: c.surface,
  borderRadius: BorderRadius.circular(NgRadii.lg),
  border: Border.all(color: c.strokeStrong),
);

// ---- Labels -------------------------------------------------------------

String ngGoalPhaseLabel(NgGoalPhase phase) => switch (phase) {
  NgGoalPhase.active => ngL.ng_goal_working,
  NgGoalPhase.paused => ngL.ng_paused,
  NgGoalPhase.waiting => ngL.ng_goal_waiting,
  NgGoalPhase.blocked => ngL.ng_goal_blocked,
  NgGoalPhase.done => ngL.ng_goal_done,
};

String? ngTurnsLabel(int used, int max) {
  final code = _sdCode(
    () => rust_sd.sdCountLabelCode(usedOrFired: used, maxOrTimes: max),
    () => used <= 0 ? 0 : (max > 0 ? 1 : 2),
  );
  return switch (code) {
    0 => null,
    1 => ngL.ng_goal_turns_of(used, max),
    _ => ngL.ng_goal_turn(used),
  };
}

String? ngRunsLabel(int fired, int times) {
  final code = _sdCode(
    () => rust_sd.sdCountLabelCode(usedOrFired: fired, maxOrTimes: times),
    () => fired <= 0 ? 0 : (times > 0 ? 1 : 2),
  );
  return switch (code) {
    0 => null,
    1 => ngL.ng_loop_runs_of(fired, times),
    _ => ngL.ng_loop_runs(fired),
  };
}

String? ngEveryLabel(double intervalSeconds) {
  final s = intervalSeconds.toInt();
  final code = _sdCode(
    () => rust_sd.sdEveryLabelCode(secondsCount: s),
    () => s <= 0
        ? 0
        : s < 60
        ? 1
        : s < 3600
        ? 2
        : s % 3600 == 0
        ? 3
        : 4,
  );
  return switch (code) {
    0 => null,
    1 => ngL.ng_every_seconds(s),
    2 => ngL.ng_every_minutes(s ~/ 60),
    3 => ngL.ng_every_hours(s ~/ 3600),
    _ => ngL.ng_every_hours_minutes(s ~/ 3600, (s % 3600) ~/ 60),
  };
}

String ngLoopStateLabel(NgLoop loop) {
  final code = _sdCode(
    () => rust_sd.sdLoopStateCode(
      deferred_: loop.deferredByGoal,
      statusActive: loop.status == 'active',
      statusPaused: loop.status == 'paused',
      statusDone: loop.status == 'done',
    ),
    () => loop.deferredByGoal && loop.status == 'active'
        ? 0
        : loop.status == 'paused'
        ? 1
        : loop.status == 'done'
        ? 2
        : 3,
  );
  return switch (code) {
    0 => ngL.ng_loop_held,
    1 => ngL.ng_paused,
    2 => ngL.ng_loop_finished,
    _ => ngL.ng_loop_running,
  };
}

String _clock(BuildContext context, double epochSeconds) {
  final time = DateTime.fromMillisecondsSinceEpoch(
    (epochSeconds * 1000).round(),
  );
  return MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(time),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
}

String _waitLabel(BuildContext context, NgWaitBarrier barrier) {
  final typeCode = barrier.type == 'until'
      ? 0
      : barrier.type == 'session'
      ? 1
      : 2;
  final untilFuture =
      typeCode == 0 &&
      barrier.untilAt! * 1000 > DateTime.now().millisecondsSinceEpoch;
  final code = _sdCode(
    () => rust_sd.sdWaitLabelCode(
      typeCode: typeCode,
      untilFutureGuarded: untilFuture,
      reasonNonempty: barrier.reason.isNotEmpty,
    ),
    () =>
        (typeCode == 0
            ? (untilFuture ? 0 : 1)
            : typeCode == 1
            ? 2
            : 3) +
        (barrier.reason.isNotEmpty ? 4 : 0),
  );
  final label = switch (code & 3) {
    0 => ngL.ng_wait_until(_clock(context, barrier.untilAt!)),
    1 => ngL.ng_wait_resume,
    2 => ngL.ng_wait_other_chat,
    _ => ngL.ng_wait_process(barrier.target ?? ''),
  };
  return code & 4 == 0 ? label : '$label: ${barrier.reason}';
}

/// A plain user pause says `user-paused`; the Paused label says that.
String? _pausedReason(String? reason) {
  final r = reason?.trim();
  return r == null || r.isEmpty || r == 'user-paused' ? null : r;
}

Color _phaseTint(NgColors c, NgGoalPhase phase) {
  final code = _sdCode(
    () => rust_sd.sdPhaseTintCode(phaseCode: phase.index),
    () => switch (phase) {
      NgGoalPhase.active => 0,
      NgGoalPhase.paused || NgGoalPhase.waiting => 1,
      NgGoalPhase.blocked => 2,
      NgGoalPhase.done => 3,
    },
  );
  return switch (code) {
    0 => c.accentText,
    1 => c.warning,
    2 => c.danger,
    _ => c.textMuted,
  };
}

// ---- Task list -----------------------------------------------------------

class _TodoRow extends StatelessWidget {
  const _TodoRow({required this.item, required this.depth, required this.live});
  final NgTodoItem item;
  final int depth;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final rowCode = _sdCode(
      () => rust_sd.sdTodoRowCode(statusCode: item.status.index, live: live),
      () {
        final icon = switch (item.status) {
          NgTodoStatus.inProgress when live => 0,
          NgTodoStatus.inProgress => 1,
          NgTodoStatus.pending => 2,
          NgTodoStatus.completed => 3,
          NgTodoStatus.cancelled => 4,
        };
        final colour = switch (item.status) {
          NgTodoStatus.inProgress => 0,
          NgTodoStatus.pending => 1,
          _ => 2,
        };
        return icon |
            (colour << 3) |
            (item.status == NgTodoStatus.cancelled ? 32 : 0);
      },
    );
    // A past plan's step isn't still running, whatever it was marked.
    final Widget icon = switch (rowCode & 7) {
      0 => SizedBox(
        width: 13,
        height: 13,
        child: CircularProgressIndicator(strokeWidth: 2, color: c.accentText),
      ),
      1 => Icon(Icons.timelapse, size: 15, color: c.text3),
      2 => Icon(Icons.radio_button_unchecked, size: 15, color: c.text3),
      3 => Icon(Icons.check_circle, size: 15, color: c.success),
      _ => Icon(Icons.block, size: 15, color: c.text3),
    };
    final color = switch ((rowCode >> 3) & 3) {
      0 => c.text,
      1 => c.text2,
      _ => c.text3,
    };
    return Padding(
      padding: EdgeInsets.only(left: depth * 20.0, top: 3, bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 16, height: 18, child: Center(child: icon)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              item.content,
              style: NgType.bodySmall.copyWith(
                color: color,
                decoration: rowCode & 32 != 0
                    ? TextDecoration.lineThrough
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Subagents ----------------------------------------------------------

Color _subagentColor(NgColors c, NgSubagentStatus s) => switch (s) {
  NgSubagentStatus.queued => c.textMuted,
  NgSubagentStatus.running => c.accent,
  NgSubagentStatus.done => c.success,
  NgSubagentStatus.failed => c.danger,
  NgSubagentStatus.interrupted => c.warning,
};

class _TeamDots extends StatelessWidget {
  const _TeamDots({required this.agents});
  final List<NgSubagent> agents;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    const max = 4;
    final extra = agents.length - max;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final a in agents.take(max))
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(right: 3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _subagentColor(c, a.status),
            ),
          ),
        if (extra > 0)
          Text('+$extra', style: NgType.caption.copyWith(color: c.text3)),
      ],
    );
  }
}

class _SubagentRow extends StatefulWidget {
  const _SubagentRow({super.key, required this.agent, required this.onStop});
  final NgSubagent agent;
  final Future<void> Function() onStop;

  @override
  State<_SubagentRow> createState() => _SubagentRowState();
}

class _SubagentRowState extends State<_SubagentRow> {
  bool _stopping = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.agent.status.live) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _elapsed(NgSubagent a) {
    final seconds =
        a.durationSeconds?.round() ??
        (a.finishedAt ?? DateTime.now()).difference(a.startedAt).inSeconds;
    final s = seconds < 0 ? 0 : seconds;
    final code = _sdCode(
      () => rust_sd.sdElapsedCode(rawSeconds: seconds),
      () => s >= 60 ? 1 : 0,
    );
    return code == 1
        ? ngL.ng_release_elapsed_minutes_seconds(s ~/ 60, s % 60)
        : ngL.ng_release_elapsed_seconds(s);
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final a = widget.agent;
    final Widget icon = switch (a.status) {
      NgSubagentStatus.running => SizedBox(
        width: 13,
        height: 13,
        child: CircularProgressIndicator(strokeWidth: 2, color: c.accentText),
      ),
      NgSubagentStatus.queued => Icon(Icons.schedule, size: 15, color: c.text3),
      NgSubagentStatus.done => Icon(
        Icons.check_circle,
        size: 15,
        color: c.success,
      ),
      NgSubagentStatus.failed => Icon(
        Icons.error_outline,
        size: 15,
        color: c.danger,
      ),
      NgSubagentStatus.interrupted => Icon(
        Icons.stop_circle_outlined,
        size: 15,
        color: c.warning,
      ),
    };
    final currentOnce = a.current;
    final lineCode = _sdCode(
      () => rust_sd.sdSubagentLineCode(
        statusCode: a.status.index,
        currentPresent: currentOnce != null,
        summaryPresent: a.summary != null,
      ),
      () => switch (a.status) {
        NgSubagentStatus.queued => 0,
        NgSubagentStatus.running => currentOnce != null ? 1 : 2,
        _ => a.summary != null ? 3 : (currentOnce != null ? 4 : 5),
      },
    );
    final line = switch (lineCode) {
      0 => ngL.ng_subagent_queued,
      1 => currentOnce!,
      2 => ngL.ng_subagent_starting,
      3 => a.summary!,
      4 => currentOnce!,
      _ => ngSubagentStatusLabel(a.status),
    };
    final metaMask = _sdCode(
      () => rust_sd.sdSubagentMetaMask(
        modelPresent: a.model != null,
        toolCountOrZero: a.toolCount ?? 0,
        goalNonempty: a.goal.isNotEmpty,
        live: a.status.live,
        stopping: _stopping,
      ),
      () =>
          (a.model != null ? 1 : 0) |
          ((a.toolCount ?? 0) > 0 ? 2 : 0) |
          (a.goal.isNotEmpty ? 4 : 0) |
          (a.status.live ? 8 : 0) |
          (a.status.live && !_stopping ? 16 : 0) |
          (a.status.live ? 32 : 0),
    );
    final meta = [
      if (metaMask & 1 != 0) a.model!,
      if (metaMask & 2 != 0) ngL.ng_subagent_tools(a.toolCount!),
      _elapsed(a),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 16, height: 20, child: Center(child: icon)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metaMask & 4 == 0 ? ngL.ng_subagent : a.goal,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: NgType.bodySmall.copyWith(
                    color: metaMask & 32 != 0 ? c.text : c.text2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NgType.caption.copyWith(color: c.text2),
                ),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NgType.caption.copyWith(color: c.text3),
                ),
              ],
            ),
          ),
          if (metaMask & 8 != 0)
            IconButton(
              key: ValueKey('ng-subagent-stop-${a.id}'),
              tooltip: ngL.ng_subagent_stop,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              color: c.text2,
              onPressed: metaMask & 16 == 0
                  ? null
                  : () async {
                      setState(() => _stopping = true);
                      await widget.onStop();
                      if (mounted) setState(() => _stopping = false);
                    },
              icon: const Icon(Icons.stop_circle_outlined),
            ),
        ],
      ),
    );
  }
}

String ngSubagentStatusLabel(NgSubagentStatus s) => switch (s) {
  NgSubagentStatus.queued => ngL.ng_subagent_queued,
  NgSubagentStatus.running => ngL.ng_subagent_running,
  NgSubagentStatus.done => ngL.ng_subagent_done,
  NgSubagentStatus.failed => ngL.ng_subagent_failed,
  NgSubagentStatus.interrupted => ngL.ng_subagent_stopped,
};

// ---- Sheet ---------------------------------------------------------------

/// Manage the goal, loop and heartbeat: what they are, how far they've got,
/// and pause/resume/clear, plus the goal's sub-goals.
class NgControlSheet extends StatefulWidget {
  const NgControlSheet({super.key, required this.chat});
  final NgChatController chat;

  @override
  State<NgControlSheet> createState() => _NgControlSheetState();
}

class _NgControlSheetState extends State<NgControlSheet> {
  final _subgoal = TextEditingController();
  String? _submitted;

  NgChatController get chat => widget.chat;

  @override
  void initState() {
    super.initState();
    chat.addListener(_changed);
  }

  @override
  void dispose() {
    chat.removeListener(_changed);
    _subgoal.dispose();
    super.dispose();
  }

  void _changed() {
    final submitted = _submitted;
    final confirmed =
        mounted &&
        submitted != null &&
        (chat.control?.goal?.subgoals.contains(submitted) ?? false);
    final mask = _sdCode(
      () => rust_sd.sdControlChangedMask(
        mounted: mounted,
        submittedPresent: submitted != null,
        confirmedGuarded: confirmed,
        controlPresent: chat.control != null,
      ),
      () => !mounted ? 0 : (confirmed ? 1 : 0) | (chat.control == null ? 2 : 4),
    );
    if (mask == 0) return;
    // A confirmed sub-goal clears the field; a failed add loses nothing.
    if (mask & 1 != 0) {
      _submitted = null;
      _subgoal.clear();
    }
    if (mask & 2 != 0) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {});
  }

  Future<void> _run(NgControlAction action, {String? text, int? index}) =>
      chat.runControl(action, text: text, index: index);

  Future<void> _confirm(
    String title,
    String body,
    String confirm,
    Future<void> Function() then,
  ) async {
    if (await ngConfirm(context, title: title, body: body, confirm: confirm)) {
      await then();
    }
  }

  void _addSubgoal() {
    if (chat.controlBusy != null) return;
    final text = _subgoal.text.trim();
    if (text.isEmpty) return;
    _submitted = text;
    unawaited(_run(NgControlAction.subgoalAdd, text: text));
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final control = chat.control;
    if (control == null) return const SizedBox(height: 120);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              Text(
                ngL.ng_control_title,
                style: NgType.title.copyWith(color: c.text),
              ),
              const SizedBox(height: 4),
              Text(
                ngL.ng_control_subtitle,
                style: NgType.bodySmall.copyWith(color: c.text3),
              ),
              const SizedBox(height: 12),
              if (control.goal case final goal?) _goal(c, goal),
              if (control.loop case final loop?) _loop(c, loop),
              if (control.heartbeat case final hb?) _heartbeat(c, hb),
              if (chat.controlError case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    error,
                    style: NgType.bodySmall.copyWith(color: c.danger),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(NgColors c, String header, List<Widget> children) =>
      Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.surface2,
          borderRadius: BorderRadius.circular(NgRadii.lg),
          border: Border.all(color: c.stroke),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              header.toUpperCase(),
              style: NgType.eyebrow.copyWith(color: c.text3),
            ),
            const SizedBox(height: 8),
            for (final child in children) ...[child, const SizedBox(height: 8)],
          ],
        ),
      );

  Widget _detail(NgColors c, String text) =>
      SelectableText(text, style: NgType.bodySmall.copyWith(color: c.text3));

  Widget _button(
    String label,
    IconData icon,
    NgControlAction action, {
    VoidCallback? onPressed,
    bool outline = false,
  }) {
    final busy = chat.controlBusy;
    final buttonMask = _sdCode(
      () => rust_sd.sdButtonMask(
        busyPresent: busy != null,
        busyIsAction: busy == action,
        onPressedPresent: onPressed != null,
        outline: outline,
      ),
      () =>
          (busy == null ? 1 : 0) |
          (busy == action ? 2 : 0) |
          (busy == null && onPressed != null ? 4 : 0) |
          (outline ? 8 : 0),
    );
    final onTap = buttonMask & 1 == 0
        ? null
        : buttonMask & 4 != 0
        ? onPressed
        : () => unawaited(_run(action));
    final iconWidget = buttonMask & 2 != 0
        ? const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(icon, size: 16);
    return buttonMask & 8 != 0
        ? OutlinedButton.icon(
            onPressed: onTap,
            icon: iconWidget,
            label: Text(label),
          )
        : FilledButton.tonalIcon(
            onPressed: onTap,
            icon: iconWidget,
            label: Text(label),
          );
  }

  Widget _goal(NgColors c, NgGoal goal) {
    final phase = goal.phase;
    final pausedReason = _pausedReason(goal.pausedReason);
    final relevantCode = _sdCode(
      () => rust_sd.sdGoalRelevantCode(
        waitPresent: goal.waitBarrier != null,
        pausedReasonPresent: pausedReason != null,
        lastReasonNonempty: goal.lastReason?.trim().isNotEmpty == true,
      ),
      () => goal.waitBarrier != null
          ? 0
          : pausedReason != null
          ? 1
          : goal.lastReason?.trim().isNotEmpty == true
          ? 2
          : 3,
    );
    final relevant = switch (relevantCode) {
      0 => _waitLabel(context, goal.waitBarrier!),
      1 => pausedReason,
      2 => goal.lastReason,
      _ => null,
    };
    final contract = goal.contract;
    final resumable = goal.status == 'paused';
    return _section(c, ngL.ng_goal, [
      SelectableText(
        goal.title,
        style: NgType.body.copyWith(color: c.text, fontWeight: FontWeight.w500),
      ),
      Text(
        [
          ngGoalPhaseLabel(phase),
          ?ngTurnsLabel(goal.turnsUsed, goal.maxTurns),
        ].join(' · '),
        style: NgType.label.copyWith(color: _phaseTint(c, phase)),
      ),
      if (goal.maxTurns > 0)
        ClipRRect(
          borderRadius: BorderRadius.circular(NgRadii.full),
          child: LinearProgressIndicator(
            value: (goal.turnsUsed / goal.maxTurns).clamp(0.0, 1.0),
            minHeight: 4,
            backgroundColor: c.surface3,
            color: c.accent,
          ),
        ),
      if (relevant != null) _detail(c, relevant),
      if (!contract.isEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (name, value, code) in [
              (ngL.ng_contract_outcome, contract.outcome, false),
              (ngL.ng_contract_verification, contract.verification, true),
              (ngL.ng_contract_constraints, contract.constraints, false),
              (ngL.ng_contract_boundaries, contract.boundaries, false),
              (ngL.ng_contract_stop_when, contract.stopWhen, false),
            ])
              if (value.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: NgType.eyebrow.copyWith(color: c.text3),
                      ),
                      const SizedBox(height: 2),
                      SelectableText(
                        value,
                        style: (code ? NgType.code : NgType.bodySmall).copyWith(
                          color: c.text2,
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ..._subgoals(c, goal),
      if (goal.gates.isNotEmpty) ...[
        Text(
          ngL.ng_goal_checks.toUpperCase(),
          style: NgType.eyebrow.copyWith(color: c.text3),
        ),
        for (final gate in goal.gates)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                gate.command,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: NgType.code.copyWith(color: c.text2, fontSize: 12),
              ),
              Text(
                gate.attempts <= 0
                    ? ngL.ng_gate_not_run
                    : [
                        ngL.ng_gate_attempts(
                          gate.attempts,
                          gate.maxRetries + 1,
                        ),
                        if (gate.lastExitCode != null)
                          ngL.ng_gate_exit(gate.lastExitCode!),
                      ].join(' · '),
                style: NgType.caption.copyWith(color: c.textMuted),
              ),
            ],
          ),
      ],
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ...switch (_sdCode(
            () => rust_sd.sdGoalActionCode(
              phaseCode: phase.index,
              resumablePausedStatus: resumable,
            ),
            () => switch (phase) {
              NgGoalPhase.paused => 0,
              NgGoalPhase.active || NgGoalPhase.blocked => resumable ? 0 : 1,
              NgGoalPhase.waiting => 2,
              NgGoalPhase.done => 3,
            },
          )) {
            0 => [
              _button(
                ngL.ng_resume,
                Icons.play_arrow,
                NgControlAction.goalResume,
              ),
            ],
            1 => [
              _button(ngL.ng_pause, Icons.pause, NgControlAction.goalPause),
            ],
            2 => [
              _button(
                ngL.ng_resume_now,
                Icons.play_arrow,
                NgControlAction.goalUnwait,
              ),
              _button(ngL.ng_pause, Icons.pause, NgControlAction.goalPause),
            ],
            _ => const <Widget>[],
          },
          _button(
            ngL.ng_goal_clear,
            Icons.delete_outline,
            NgControlAction.goalClear,
            outline: true,
            onPressed: () => _confirm(
              ngL.ng_goal_clear_title,
              ngL.ng_goal_clear_message,
              ngL.ng_goal_clear,
              () => _run(NgControlAction.goalClear),
            ),
          ),
        ],
      ),
    ]);
  }

  List<Widget> _subgoals(NgColors c, NgGoal goal) {
    final mask = _sdCode(
      () => rust_sd.sdSubgoalsMask(
        subgoalCount: goal.subgoals.length,
        busyPresent: chat.controlBusy != null,
        phaseDone: goal.phase == NgGoalPhase.done,
        addBusy: chat.controlBusy == NgControlAction.subgoalAdd,
        textTrimNonempty: _subgoal.text.trim().isNotEmpty,
      ),
      () =>
          (goal.subgoals.isNotEmpty ? 1 : 0) |
          (goal.subgoals.length > 1 ? 2 : 0) |
          (chat.controlBusy == null ? 4 : 0) |
          (goal.phase != NgGoalPhase.done ? 8 : 0) |
          (chat.controlBusy == null && _subgoal.text.trim().isNotEmpty
              ? 16
              : 0) |
          (chat.controlBusy == NgControlAction.subgoalAdd ? 32 : 0),
    );
    return [
      if (mask & 1 != 0)
        Row(
          children: [
            Expanded(
              child: Text(
                ngL.ng_subgoals.toUpperCase(),
                style: NgType.eyebrow.copyWith(color: c.text3),
              ),
            ),
            if (mask & 2 != 0)
              TextButton(
                onPressed: mask & 4 == 0
                    ? null
                    : () => _confirm(
                        ngL.ng_subgoals_clear_title,
                        ngL.ng_subgoals_clear_message,
                        ngL.ng_clear_all,
                        () => _run(NgControlAction.subgoalClear),
                      ),
                child: Text(ngL.ng_clear_all),
              ),
          ],
        ),
      for (final text in goal.subgoals)
        Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: NgType.bodySmall.copyWith(color: c.text2),
              ),
            ),
            IconButton(
              tooltip: ngL.ng_subgoal_remove,
              icon: Icon(Icons.close, size: 16, color: c.text3),
              onPressed: mask & 4 == 0
                  ? null
                  : () => _confirm(
                      ngL.ng_subgoal_remove_title,
                      ngL.ng_subgoal_remove_message(text),
                      ngL.ng_remove,
                      () async {
                        // Resolve against the live list; it may have changed.
                        final index =
                            chat.control?.goal?.subgoals.indexOf(text) ?? -1;
                        if (index >= 0) {
                          await _run(
                            NgControlAction.subgoalRemove,
                            index: index + 1,
                          );
                        }
                      },
                    ),
            ),
          ],
        ),
      if (mask & 8 != 0)
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('ng-subgoal-field'),
                controller: _subgoal,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addSubgoal(),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: ngL.ng_subgoal_add_placeholder,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: mask & 16 != 0 ? _addSubgoal : null,
              child: mask & 32 != 0
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(ngL.ng_add),
            ),
          ],
        ),
    ];
  }

  Widget _loop(NgColors c, NgLoop loop) {
    final cadence = loop.selfPaced
        ? ngL.ng_loop_self_paced
        : ngEveryLabel(loop.intervalSeconds);
    return _section(c, ngL.ng_loop, [
      if (loop.prompt.trim().isNotEmpty) _detail(c, loop.prompt),
      Text(
        [
          ngLoopStateLabel(loop),
          ?cadence,
          ?ngRunsLabel(loop.ticksFired, loop.times),
        ].join(' · '),
        style: NgType.label.copyWith(color: c.text2),
      ),
      if (_sdCode(
            () => rust_sd.sdLoopDueCode(
              statusActive: loop.status == 'active',
              deferred_: loop.deferredByGoal,
              nextDuePositive: loop.nextDueAt > 0,
              dueNowGuarded:
                  loop.status == 'active' &&
                  !loop.deferredByGoal &&
                  loop.nextDueAt > 0 &&
                  loop.nextDueAt * 1000 <=
                      DateTime.now().millisecondsSinceEpoch,
            ),
            () =>
                !(loop.status == 'active' &&
                    !loop.deferredByGoal &&
                    loop.nextDueAt > 0)
                ? 0
                : loop.nextDueAt * 1000 <= DateTime.now().millisecondsSinceEpoch
                ? 1
                : 2,
          ) !=
          0)
        _detail(
          c,
          loop.nextDueAt * 1000 <= DateTime.now().millisecondsSinceEpoch
              ? ngL.ng_loop_due_now
              : ngL.ng_loop_next(_clock(context, loop.nextDueAt)),
        ),
      if (loop.until.trim().isNotEmpty)
        _detail(c, ngL.ng_loop_until(loop.until)),
      if (loop.deferredByGoal) _detail(c, ngL.ng_loop_waits_for_goal),
      if (loop.awaitingResponse) _detail(c, ngL.ng_loop_awaiting_reply),
      if (_pausedReason(loop.pausedReason) case final r?) _detail(c, r),
      if (loop.lastStopReason?.trim().isNotEmpty == true)
        _detail(c, ngL.ng_loop_stopped_reason(loop.lastStopReason!)),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ...switch (_sdCode(
            () => rust_sd.sdLoopActionCode(
              statusActive: loop.status == 'active',
              statusPaused: loop.status == 'paused',
              statusDone: loop.status == 'done',
            ),
            () => loop.status == 'active'
                ? 0
                : loop.status == 'paused'
                ? 1
                : loop.status == 'done'
                ? 2
                : 3,
          )) {
            0 => [
              _button(ngL.ng_pause, Icons.pause, NgControlAction.loopPause),
            ],
            1 => [
              _button(
                ngL.ng_resume,
                Icons.play_arrow,
                NgControlAction.loopResume,
              ),
            ],
            _ => const <Widget>[],
          },
          if (loop.status == 'done')
            _button(ngL.ng_dismiss, Icons.close, NgControlAction.loopStop)
          else
            _button(
              ngL.ng_stop,
              Icons.stop,
              NgControlAction.loopStop,
              outline: true,
              onPressed: () => _confirm(
                ngL.ng_loop_stop_title,
                ngL.ng_wont_fire_again,
                ngL.ng_stop,
                () => _run(NgControlAction.loopStop),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _heartbeat(NgColors c, NgHeartbeat hb) {
    final paused = hb.status == 'paused';
    final mask = _sdCode(
      () => rust_sd.sdHeartbeatLineMask(
        paused: paused,
        intervalSeconds: hb.intervalSeconds,
        fireCount: hb.fireCount,
      ),
      () =>
          (paused ? 1 : 0) |
          (!paused && hb.intervalSeconds > 0 ? 2 : 0) |
          (!paused && hb.fireCount > 0 ? 4 : 0),
    );
    return _section(c, ngL.ng_heartbeat, [
      if (hb.prompt.trim().isNotEmpty) _detail(c, hb.prompt),
      Text(
        mask & 1 != 0
            ? ngL.ng_paused
            : [
                if (mask & 2 != 0) ?ngEveryLabel(hb.intervalSeconds.toDouble()),
                if (mask & 4 != 0) ngL.ng_heartbeat_fired(hb.fireCount),
              ].join(' · '),
        style: NgType.label.copyWith(color: c.text2),
      ),
      if (hb.lastFiredAt > 0)
        _detail(
          c,
          ngL.ng_heartbeat_last_fired(_clock(context, hb.lastFiredAt)),
        ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (mask & 1 != 0)
            _button(
              ngL.ng_resume,
              Icons.play_arrow,
              NgControlAction.heartbeatResume,
            )
          else
            _button(ngL.ng_pause, Icons.pause, NgControlAction.heartbeatPause),
          _button(
            ngL.ng_clear,
            Icons.delete_outline,
            NgControlAction.heartbeatClear,
            outline: true,
            onPressed: () => _confirm(
              ngL.ng_heartbeat_clear_title,
              ngL.ng_wont_fire_again,
              ngL.ng_clear,
              () => _run(NgControlAction.heartbeatClear),
            ),
          ),
        ],
      ),
    ]);
  }
}

/// The tallest a card stacked above the composer may be.
///
/// [available] is the height the chat body really has: Scaffold has already
/// taken the on-screen keyboard off it. Never use the window height: it does
/// not shrink when the keyboard opens, and Scaffold also removes the keyboard
/// from the MediaQuery its body sees, so a share of the window pushed the
/// composer under the keyboard. The keyboard itself is read from the View,
/// which Scaffold leaves untouched. With no bounded [available] (a card shown
/// on its own), the window less the keyboard and status bar is used.
double ngAboveComposerMaxHeight(
  BuildContext context, {
  double available = double.infinity,
  required double fraction,
  double? withKeyboard,
}) {
  final media = MediaQuery.of(context);
  final view = View.maybeOf(context);
  final viewKeyboard = view == null
      ? 0.0
      : view.viewInsets.bottom / view.devicePixelRatio;
  final keyboard = math.max(media.viewInsets.bottom, viewKeyboard);
  final height = available.isFinite
      ? available
      : math.max(0.0, media.size.height - keyboard - media.padding.top);
  return height * (keyboard > 0 ? (withKeyboard ?? fraction) : fraction);
}

/// The tallest the strip under the transcript (dock, cards and composer)
/// may be, from [available], the chat body's height with the keyboard
/// already off it: most of it, leaving the transcript a share, but never
/// less than the composer's own controls need (all of [available] when it
/// is smaller still).
double ngComposerStripMaxHeight(double available) {
  if (!available.isFinite) return double.infinity;
  const composerMinimum = 140.0;
  return math.max(math.min(available, composerMinimum), available * 0.85);
}

/// The tallest the composer's editor may be inside a composer column of
/// [maxHeight]: the send row (48) always fits under it, and the rows above
/// it keep a share. A longer draft scrolls inside the editor.
double ngComposerEditorMaxHeight(double maxHeight) {
  if (!maxHeight.isFinite) return double.infinity;
  const actionRow = 48.0;
  return math.max(40.0, (maxHeight - actionRow) * 0.7);
}
