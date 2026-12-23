import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/hermes_theme.dart';
import '../composer/context_status.dart';
import 'generation_speed.dart';
import 'prompt_cache_status.dart';

import '../../src/rust/api/composer_context_status.dart' as rust_ccst;

final class _CcstPlanError extends StateError {
  _CcstPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _ccstBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _CcstPlanError('composer_context_status plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _ccstCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _CcstPlanError('composer_context_status plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _CcstPlanError(
      'composer_context_status plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// A static context gauge, not a task/loading indicator. No animation timer
/// runs for unknown usage or after its owner is disposed.
class ContextUsageBar extends StatelessWidget {
  const ContextUsageBar({
    super.key,
    required this.value,
    required this.color,
    required this.backgroundColor,
    this.label,
    this.percent,
  });

  final double value;
  final Color color;
  final Color backgroundColor;

  /// Optional accessible name (dormant managed-server leaf passes
  /// its progress label/percent verbatim from v5.5.2); existing
  /// callers pass neither and keep the bare gauge.
  final String? label;
  final String? percent;

  @override
  Widget build(BuildContext context) {
    final bar = SizedBox(
      height: 5,
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: ColoredBox(
          color: backgroundColor,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FractionallySizedBox(
              widthFactor: value.clamp(0, 1),
              heightFactor: 1,
              child: ColoredBox(color: color),
            ),
          ),
        ),
      ),
    );
    final name = label;
    if (name == null) return bar;
    final pct = percent;
    return Semantics(
      label: pct == null || pct.isEmpty ? name : '$name $pct',
      child: bar,
    );
  }
}

/// Persistent live context meter and customisable status items. The context
/// meter stays visible above the composer; optional diagnostic items stay off
/// until chosen.
///
/// The prompt-cache row ([cacheStatus], or [promptCacheWarmUntil] built
/// here) sits immediately above the meter, governed by its own
/// preference. Deviation from upstream v5.5.2: its showMeter gating and
/// collapse-to-zero-height status bar are NOT imported -- this fork's
/// meter is always shown, so [cacheStatus] is simply the first row.
///
/// It sits above the composer, so its height is bounded by [maxHeight]
/// (the caller passes its keyboard-aware share) and it scrolls inside. With
/// [showMenu] false the Status control lives in the composer's own menu
/// ([showComposerStatusSheet]). On a [compact] (narrow) pane the context
/// breakdown starts folded.
class ComposerContextStatus extends StatefulWidget {
  const ComposerContextStatus({
    super.key,
    required this.layout,
    required this.usage,
    required this.onLayout,
    this.breakdown,
    this.breakdownLoading = false,
    this.preferUsageContext = false,
    this.runningSinceMs,
    this.sessionSinceMs,
    this.nowMs,
    this.compact = false,
    this.cacheStatus,
    this.promptCacheWarmUntil,
    this.cacheNow = DateTime.now,
    this.showMenu = true,
    this.maxHeight = double.infinity,
  });

  final StatusBarLayout layout;
  final UsageReading usage;
  final ContextReading? breakdown;
  final bool breakdownLoading;
  final bool preferUsageContext;
  final int? runningSinceMs;
  final int? sessionSinceMs;
  final int? nowMs;
  final ValueChanged<StatusBarLayout> onLayout;
  final bool compact;
  final Widget? cacheStatus;
  final DateTime? promptCacheWarmUntil;
  final DateTime Function() cacheNow;
  final bool showMenu;
  final double maxHeight;

  @override
  State<ComposerContextStatus> createState() => _ComposerContextStatusState();
}

/// The Status choices as a sheet: the composer menu's entry on a compact
/// pane, where an always-visible Status control would crowd the editor.
Future<void> showComposerStatusSheet({
  required BuildContext context,
  required StatusBarLayout layout,
  required UsageReading usage,
  required ContextReading? breakdown,
  required int? runningSinceMs,
  required int? sessionSinceMs,
  required ValueChanged<StatusBarLayout> onLayout,
}) async {
  final l10n = context.sharedL10n;
  var current = layout;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheet) {
        void toggle(String id) {
          current = current.setVisible(
            id,
            _ccstBool(
              () => rust_ccst.ccstToggleValue(visible: current.visible(id)),
            ),
          );
          setSheet(() {});
          onLayout(current);
        }

        final items = _statusItems(
          l10n,
          usage: usage,
          breakdown: breakdown,
          runningSinceMs: runningSinceMs,
          sessionSinceMs: sessionSinceMs,
        );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  container: true,
                  header: true,
                  label: l10n.composer_status,
                  child: ExcludeSemantics(
                    child: ListTile(title: Text(l10n.composer_status)),
                  ),
                ),
                for (final item in items)
                  // CheckboxListTile splits title and checked
                  // into two nodes; one named checked node here
                  // (WCAG 4.1.2), same toggle handler.
                  Semantics(
                    container: true,
                    checked: _ccstBool(
                      () => rust_ccst.ccstCheckboxValue(
                        visible: current.visible(item.id),
                      ),
                    ),
                    label:
                        _ccstBool(
                          () => rust_ccst.ccstNotReportedShown(
                            reported: item.reported,
                          ),
                        )
                        ? '${item.label} · ${l10n.composer_status_not_reported}'
                        : item.label,
                    onTap: () => toggle(item.id),
                    child: ExcludeSemantics(
                      child: CheckboxListTile(
                        key: ValueKey('composer-status-${item.id}'),
                        value: _ccstBool(
                          () => rust_ccst.ccstCheckboxValue(
                            visible: current.visible(item.id),
                          ),
                        ),
                        title: Text(item.label),
                        subtitle:
                            _ccstBool(
                              () => rust_ccst.ccstNotReportedShown(
                                reported: item.reported,
                              ),
                            )
                            ? Text(l10n.composer_status_not_reported)
                            : null,
                        onChanged: (_) => toggle(item.id),
                      ),
                    ),
                  ),
                ListTile(
                  minTileHeight: 48,
                  title: Text(l10n.composer_status_reset),
                  onTap: () {
                    current = current.reset();
                    setSheet(() {});
                    onLayout(current);
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// The Status control on its own, for a row the composer already has (the
/// Classic model row), so it adds no height.
class ComposerStatusMenu extends StatefulWidget {
  const ComposerStatusMenu({
    super.key,
    required this.layout,
    required this.usage,
    required this.onLayout,
    this.breakdown,
    this.runningSinceMs,
    this.sessionSinceMs,
  });

  final StatusBarLayout layout;
  final UsageReading usage;
  final ContextReading? breakdown;
  final int? runningSinceMs;
  final int? sessionSinceMs;
  final ValueChanged<StatusBarLayout> onLayout;

  @override
  State<ComposerStatusMenu> createState() => _ComposerStatusMenuState();
}

class _ComposerStatusMenuState extends State<ComposerStatusMenu> {
  // Lets the semantics tap open the same menu (WCAG 4.1.2).
  final _menuKey = GlobalKey<PopupMenuButtonState<String>>();

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final layout = widget.layout;
    return Semantics(
      key: const ValueKey('composer-status-menu'),
      container: true,
      button: true,
      label: l10n.composer_status,
      onTap: () => _menuKey.currentState?.showButtonMenu(),
      child: ExcludeSemantics(
        child: PopupMenuButton<String>(
          key: _menuKey,
          tooltip: l10n.composer_status,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Align(
                widthFactor: 1,
                child: Text(l10n.composer_status, overflow: TextOverflow.fade),
              ),
            ),
          ),
          itemBuilder: (context) => [
            for (final item in _statusItems(
              l10n,
              usage: widget.usage,
              breakdown: widget.breakdown,
              runningSinceMs: widget.runningSinceMs,
              sessionSinceMs: widget.sessionSinceMs,
            ))
              PopupMenuItem(
                value: item.id,
                // The check mark is visual only; announce the
                // checked state on the item node (1.4.1/4.1.2).
                child: Semantics(
                  checked: _ccstBool(
                    () => rust_ccst.ccstCheckShown(
                      visible: layout.visible(item.id),
                    ),
                  ),
                  label:
                      _ccstBool(
                        () => rust_ccst.ccstNotReportedShown(
                          reported: item.reported,
                        ),
                      )
                      ? '${item.label} · ${l10n.composer_status_not_reported}'
                      : item.label,
                  child: ExcludeSemantics(
                    child: Text(
                      '${item.label} ${_ccstBool(() => rust_ccst.ccstCheckShown(visible: layout.visible(item.id))) ? '\u2713' : ''}'
                      '${_ccstBool(() => rust_ccst.ccstNotReportedShown(reported: item.reported)) ? ' \u00b7 ${l10n.composer_status_not_reported}' : ''}',
                    ),
                  ),
                ),
              ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'reset',
              child: Text(l10n.composer_status_reset),
            ),
          ],
          onSelected: (id) {
            if (_ccstBool(
              () => rust_ccst.ccstResetSelected(isReset: id == 'reset'),
            )) {
              widget.onLayout(layout.reset());
              return;
            }
            widget.onLayout(
              layout.setVisible(
                id,
                _ccstBool(
                  () => rust_ccst.ccstToggleValue(visible: layout.visible(id)),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

typedef _StatusItem = ({String id, String label, bool reported});

/// The Status choices. The session timer is offered only when the gateway
/// reports when the session started.
List<_StatusItem> _statusItems(
  AppLocalizations l10n, {
  required UsageReading usage,
  required ContextReading? breakdown,
  required int? runningSinceMs,
  required int? sessionSinceMs,
}) => [
  (
    id: 'context-usage',
    label: l10n.composer_status_context,
    reported: _ccstBool(
      () => rust_ccst.ccstContextReported(
        breakdownPresent: breakdown != null,
        breakdownUsable: breakdown?.usable ?? false,
        summaryNonempty: (breakdown != null && breakdown.usable)
            ? false
            : contextSummary(usage).isNotEmpty,
        percentPresent: (breakdown != null && breakdown.usable)
            ? false
            : contextUsagePercent(usage) != null,
      ),
    ),
  ),
  (
    id: 'cache-hit-rate',
    label: l10n.composer_status_cache,
    reported: _ccstBool(
      () => rust_ccst.ccstCacheReported(
        labelNonempty: cacheHitLabel(usage.cacheHitPct).isNotEmpty,
      ),
    ),
  ),
  (
    id: 'tokens-per-second',
    label: l10n.composer_status_throughput,
    reported: _ccstBool(
      () => rust_ccst.ccstTpsReported(
        labelNonempty: tokensPerSecondLabel(usage.avgTps).isNotEmpty,
      ),
    ),
  ),
  (
    id: 'running-timer',
    label: l10n.composer_status_running,
    reported: _ccstBool(
      () => rust_ccst.ccstRunningReported(present: runningSinceMs != null),
    ),
  ),
  if (_ccstBool(
    () => rust_ccst.ccstSessionItemShown(present: sessionSinceMs != null),
  ))
    (id: 'session-timer', label: l10n.composer_status_session, reported: true),
];

class _ComposerContextStatusState extends State<ComposerContextStatus> {
  Timer? _tick;
  int _now = 0;
  bool? _expanded;

  @override
  void initState() {
    super.initState();
    _now = widget.nowMs ?? DateTime.now().millisecondsSinceEpoch;
    _arm();
  }

  @override
  void didUpdateWidget(covariant ComposerContextStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_ccstBool(
      () => rust_ccst.ccstNowFromWidget(nowPresent: widget.nowMs != null),
    )) {
      _now = widget.nowMs!;
    }
    if (_ccstBool(
      () => rust_ccst.ccstExpandedReset(
        oldVisible: oldWidget.layout.visible('context-usage'),
        newVisible: widget.layout.visible('context-usage'),
      ),
    )) {
      _expanded = null;
    }
    _arm();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _arm() {
    final bool live;
    try {
      live = _ccstBool(
        () => rust_ccst.ccstTimerLive(
          nowNull: widget.nowMs == null,
          runningVisible: widget.nowMs == null
              ? widget.layout.visible('running-timer')
              : false,
          runningPresent: widget.runningSinceMs != null,
          sessionVisible:
              widget.nowMs == null &&
                  !(widget.layout.visible('running-timer') &&
                      widget.runningSinceMs != null)
              ? widget.layout.visible('session-timer')
              : false,
          sessionPresent: widget.sessionSinceMs != null,
        ),
      );
    } on _CcstPlanError {
      _tick?.cancel();
      _tick = null;
      rethrow;
    }
    final bool cancel;
    try {
      cancel = _ccstBool(() => rust_ccst.ccstTimerCancel(live: live));
    } on _CcstPlanError {
      _tick?.cancel();
      _tick = null;
      rethrow;
    }
    if (cancel) {
      _tick?.cancel();
      _tick = null;
      return;
    }
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
      // Plain fence first: never let a plan failure escape a timer callback
      // or keep firing after dispose.
      if (!mounted) {
        _tick?.cancel();
        _tick = null;
        return;
      }
      final bool apply;
      try {
        apply = _ccstBool(() => rust_ccst.ccstTickApply(mounted: mounted));
      } on _CcstPlanError {
        _tick?.cancel();
        _tick = null;
        rethrow;
      }
      if (!apply) {
        return;
      }
      setState(() => _now = DateTime.now().millisecondsSinceEpoch);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.sharedL10n;
    final speed = GenerationSpeedScope.of(context);
    final reading = resolveContextUsageReading(
      usage: widget.usage,
      breakdown: widget.breakdown,
      preferUsageContext: widget.preferUsageContext,
    );
    final percent = contextUsagePercent(reading);
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = HermesTokens.of(context);
    // Quiet green below compression's 65% warning, amber at the threshold,
    // and red near exhaustion. Unknown usage is deliberately neutral.
    final meterColor = switch (_ccstCode(
      () => rust_ccst.ccstMeterColorCode(
        percentPresent: percent != null,
        percent: percent ?? 0,
      ),
      3,
    )) {
      1 => tokens.danger,
      2 => tokens.warning,
      3 => tokens.success,
      _ => colorScheme.onSurfaceVariant,
    };
    final percentText = switch (_ccstCode(
      () => rust_ccst.ccstPercentTextCode(
        percentPresent: percent != null,
        estimated: reading.estimated,
      ),
      2,
    )) {
      1 => '$percent%',
      2 => '~$percent%',
      _ => '—',
    };
    final percentColor =
        _ccstCode(
              () => rust_ccst.ccstPercentColorCode(
                percentPresent: percent != null,
              ),
              1,
            ) ==
            1
        ? meterColor
        : colorScheme.onSurfaceVariant;
    final meterTooltip = '${l10n.composer_status_context} $percentText';
    final chips = <Widget>[
      if (_ccstBool(
        () => rust_ccst.ccstCacheChipShown(
          visible: widget.layout.visible('cache-hit-rate'),
          labelNonempty: widget.layout.visible('cache-hit-rate')
              ? cacheHitLabel(reading.cacheHitPct).isNotEmpty
              : false,
        ),
      ))
        _chip(l10n.composer_status_cache, cacheHitLabel(reading.cacheHitPct)),
      if (_ccstBool(
        () => rust_ccst.ccstTpsChipShown(
          visible: widget.layout.visible('tokens-per-second'),
          labelNonempty: widget.layout.visible('tokens-per-second')
              ? tokensPerSecondLabel(reading.avgTps).isNotEmpty
              : false,
        ),
      ))
        _chip(
          l10n.composer_status_throughput,
          tokensPerSecondLabel(reading.avgTps),
        ),
      if (_ccstBool(
        () => rust_ccst.ccstRunningChipShown(
          visible: widget.layout.visible('running-timer'),
          present: widget.runningSinceMs != null,
        ),
      ))
        _chip(
          l10n.composer_status_running,
          formatDuration(_now - widget.runningSinceMs!),
        ),
      if (_ccstBool(
        () => rust_ccst.ccstSessionChipShown(
          visible: widget.layout.visible('session-timer'),
          present: widget.sessionSinceMs != null,
        ),
      ))
        _chip(
          l10n.composer_status_session,
          formatDuration(_now - widget.sessionSinceMs!),
        ),
    ];
    const showBreakdown = true;
    final expanded = _ccstBool(
      () => rust_ccst.ccstExpanded(
        expandedPresent: _expanded != null,
        expandedValue: _expanded ?? false,
        contextVisible: _expanded == null
            ? widget.layout.visible('context-usage')
            : false,
        compact: widget.compact,
      ),
    );
    final above =
        widget.cacheStatus ??
        (widget.promptCacheWarmUntil != null
            ? PromptCacheStatus(
                until: widget.promptCacheWarmUntil,
                now: widget.cacheNow,
              )
            : null);
    final bar = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?above,
        MergeSemantics(
          child: Semantics(
            button: true,
            expanded: expanded,
            child: Tooltip(
              message: meterTooltip,
              excludeFromSemantics: true,
              child: InkWell(
                key: const ValueKey('composer-context-breakdown-toggle'),
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  final next = _ccstBool(
                    () => rust_ccst.ccstToggleExpanded(expanded: expanded),
                  );
                  setState(() => _expanded = next);
                },
                child: Container(
                  key: const ValueKey('composer-context-meter'),
                  color: Colors.transparent,
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  // Context label + percentage + bar run from the start inset
                  // up to the tok/s readout, which is end-aligned beside the
                  // chevron. The readout always keeps its slot (even for
                  // '— tok/s') and is capped so the bar keeps a usable width:
                  // on narrow panes the label truncates first, then tok/s
                  // ellipsizes.
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      const gap = 12.0, chevronGap = 4.0, chevron = 16.0;
                      // Keep a usable bar, and never squeeze the percentage:
                      // the tok/s readout gives way first.
                      final percentStyle = DefaultTextStyle.of(
                        context,
                      ).style.copyWith(color: percentColor);
                      final percentPainter = TextPainter(
                        text: TextSpan(text: percentText, style: percentStyle),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                        maxLines: 1,
                      )..layout();
                      final minContext = math.max(
                        96.0,
                        percentPainter.width.ceilToDouble() + 8,
                      );
                      percentPainter.dispose();
                      final speedMax =
                          (constraints.maxWidth -
                                  minContext -
                                  gap -
                                  chevronGap -
                                  chevron)
                              .clamp(0.0, double.infinity);
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        l10n.composer_status_context,
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      percentText,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(color: percentColor),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                ExcludeSemantics(
                                  child: ContextUsageBar(
                                    value: percent == null ? 0 : percent / 100,
                                    color: meterColor,
                                    backgroundColor:
                                        colorScheme.surfaceContainerHighest,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: gap),
                          ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: speedMax),
                            child: GenerationSpeedLabel(speed: speed),
                          ),
                          const SizedBox(width: chevronGap),
                          ExcludeSemantics(
                            child: Icon(
                              _ccstCode(
                                        () => rust_ccst.ccstChevronCode(
                                          expanded: expanded,
                                        ),
                                        1,
                                      ) ==
                                      0
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: chevron,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_ccstBool(
          () => rust_ccst.ccstWrapShown(
            chipsEmpty: chips.isEmpty,
            showMenu: widget.showMenu,
          ),
        ))
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              ...chips,
              if (_ccstBool(
                () => rust_ccst.ccstMenuShown(showMenu: widget.showMenu),
              ))
                _menu(l10n),
            ],
          ),
      ],
    );
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      child: SingleChildScrollView(
        key: const ValueKey('composer-context-status'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            if (showBreakdown &&
                _ccstBool(
                  () => rust_ccst.ccstBreakdownSectionShown(expanded: expanded),
                ))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _breakdown(l10n),
                    GenerationSpeedBreakdown(speed: speed),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _menu(AppLocalizations l10n) => ComposerStatusMenu(
    layout: widget.layout,
    usage: widget.usage,
    breakdown: widget.breakdown,
    runningSinceMs: widget.runningSinceMs,
    sessionSinceMs: widget.sessionSinceMs,
    onLayout: widget.onLayout,
  );

  Widget _breakdown(AppLocalizations l10n) {
    final breakdown = widget.breakdown;
    final code = _ccstCode(
      () => rust_ccst.ccstBreakdownCode(
        loading: widget.breakdownLoading,
        breakdownPresent: breakdown != null,
        usable: breakdown?.usable ?? false,
        categoriesEmpty: breakdown?.categories.isEmpty ?? true,
      ),
      2,
    );
    if (code == 0) {
      return Semantics(
        container: true,
        liveRegion: true,
        label: l10n.composer_status_loading,
        child: ExcludeSemantics(child: Text(l10n.composer_status_loading)),
      );
    }
    if (code == 1) {
      return Semantics(
        container: true,
        liveRegion: true,
        label: l10n.composer_status_empty,
        child: ExcludeSemantics(child: Text(l10n.composer_status_empty)),
      );
    }
    return Column(
      key: const ValueKey('composer-context-breakdown'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final category in breakdown!.categories)
          Text('${category.label} ${category.tokens}'),
      ],
    );
  }

  Widget _chip(String label, String value) =>
      Chip(label: Text('$label $value'));
}
