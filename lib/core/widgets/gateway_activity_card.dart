import 'package:flutter/material.dart';

import '../models/gateway_activity.dart';
import '../l10n/l10n.dart';
import '../render/rich_transcript.dart';
import '../theme/hermes_theme.dart';
import 'hermes_components.dart';
import '../../src/rust/api/gateway_activity_card.dart' as rust_gac;

final class _GacPlanError extends StateError {
  _GacPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _gacBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _GacPlanError('gateway_activity_card.dart plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _gacCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _GacPlanError('gateway_activity_card.dart plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _GacPlanError(
      'gateway_activity_card.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust signed code validated to min..max; decline/out-of-range throws.
int _gacSigned(Object Function() call, int min, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _GacPlanError('gateway_activity_card.dart plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < min || code > max) {
    throw _GacPlanError(
      'gateway_activity_card.dart plan decline/out-of-range: $code ($min..$max)',
    );
  }
  return code;
}

String _localClockTime(DateTime instant) {
  final local = instant.toLocal();
  String two(int value) =>
      _gacBool(() => rust_gac.gacClockPad(value: value)) ? '0$value' : '$value';
  return '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

String _lastActivityTimeLabel(BuildContext context, GatewayToolActivity? item) {
  final at = item?.lastActivityAt;
  final code = _gacCode(
    () => rust_gac.gacTimeLabelCode(
      hasAt: at != null,
      storedResult:
          item?.lastActivityTimeSource == GatewayToolTimeSource.storedResult,
    ),
    2,
  );
  if (code == 0) return context.l10n.tool_time_unavailable;
  final time = _localClockTime(at!);
  return code == 1
      ? context.l10n.tool_result_recorded(time)
      : context.l10n.tool_last_observed(time);
}

class GatewayActivityCard extends StatefulWidget {
  final List<GatewayToolActivity> activities;
  final bool verbose;

  /// The choice this card should open with, owned by the caller so it survives
  /// this widget being rebuilt at another list index or evicted and rebuilt
  /// from scratch. `null` means the user has not overruled the automatic
  /// behaviour.
  final bool? pinnedExpansion;

  /// Reported on every tap, so the caller can remember it for [pinnedExpansion]
  /// the next time this card is created.
  final ValueChanged<bool>? onPinChanged;

  const GatewayActivityCard({
    required this.activities,
    this.verbose = false,
    this.pinnedExpansion,
    this.onPinChanged,
    super.key,
  });

  @override
  State<GatewayActivityCard> createState() => _GatewayActivityCardState();
}

class _GatewayActivityCardState extends State<GatewayActivityCard> {
  final ExpansibleController _tileController = ExpansibleController();

  /// A manual choice lasts for this chat visit; running tools never force the
  /// list open. The caller retains it across lazy-list eviction, not chat exits.
  bool? _userExpanded;

  @override
  void initState() {
    super.initState();
    _userExpanded = widget.pinnedExpansion;
  }

  /// Set while this widget drives the controller, so the resulting
  /// `onExpansionChanged` is not mistaken for a tap by the user.
  bool _syncingExpansion = false;

  bool get _hasRunningActivity => _gacBool(
    () => rust_gac.gacHasRunning(
      nonterminalCount: widget.activities.where((a) => !a.isTerminal).length,
    ),
  );

  // Verbose controls visibility, never automatic expansion. In-flight tools
  // and gateway hints must not open a section the reader has not requested.
  bool get _autoExpanded =>
      _gacBool(() => rust_gac.gacAutoExpanded(verbose: widget.verbose));

  GatewayToolActivity? get _previewActivity {
    final code = _gacCode(
      () => rust_gac.gacPreviewCode(
        hasRunning: _hasRunningActivity,
        hasAny: widget.activities.isNotEmpty,
      ),
      2,
    );
    if (code == 0) return null;
    // Prefer work still in flight, even when a parallel call finished later.
    for (final activity in widget.activities.reversed) {
      if (!activity.isTerminal) return activity;
    }
    return widget.activities.lastOrNull;
  }

  /// What a freshly built tile opens to: a remembered choice beats the
  /// automatic behaviour, which is what carries a pin across a remount.
  bool get _initialExpanded => _gacBool(
    () => rust_gac.gacInitialExpanded(
      userPresent: _userExpanded != null,
      userValue: _userExpanded ?? false,
      auto: _autoExpanded,
    ),
  );

  /// Whether the body rows render at full length. Reads intent rather than the
  /// tile controller so the first frame (before the tile exists) is not wrong.
  bool get _expanded => _gacBool(
    () => rust_gac.gacExpanded(
      userPresent: _userExpanded != null,
      userValue: _userExpanded ?? false,
      auto: _autoExpanded,
    ),
  );

  @override
  void didUpdateWidget(GatewayActivityCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    int pinCode(bool? v) => v == null ? -1 : (v ? 1 : 0);
    if (_gacBool(
      () => rust_gac.gacPinChanged(
        newCode: pinCode(widget.pinnedExpansion),
        oldCode: pinCode(oldWidget.pinnedExpansion),
      ),
    )) {
      _userExpanded = widget.pinnedExpansion;
    }
    // A tap pins the card: new tool calls arriving must not reopen it.
    final syncCode = _gacCode(
      () => rust_gac.gacSyncCode(
        userPresent: _userExpanded != null,
        auto: _autoExpanded,
        tileExpanded: _tileController.isExpanded,
      ),
      3,
    );
    if (syncCode == 0 || syncCode == 1) return;
    _syncingExpansion = true;
    if (syncCode == 2) {
      _tileController.expand();
    } else {
      _tileController.collapse();
    }
    _syncingExpansion = false;
  }

  @override
  void dispose() {
    _tileController.dispose();
    super.dispose();
  }

  void _handleExpansionChanged(bool expanded) {
    final handleCode = _gacCode(
      () => rust_gac.gacHandleCode(
        syncing: _syncingExpansion,
        same: _userExpanded == expanded,
      ),
      2,
    );
    if (handleCode != 2) return;
    widget.onPinChanged?.call(expanded);
    setState(() => _userExpanded = expanded);
  }

  @override
  Widget build(BuildContext context) {
    final activities = widget.activities;
    final tokens = HermesTokens.of(context);
    final preview = _previewActivity;
    final active = _hasRunningActivity;
    final failures = activities.where((activity) => activity.isFailed).length;
    final subtitleCode = _gacCode(
      () => rust_gac.gacSubtitleCode(
        active: active,
        count: activities.length,
        failures: failures,
      ),
      3,
    );
    final subtitle = switch (subtitleCode) {
      0 => context.l10n.hermes_is_using_a_tool,
      1 => context.l10n.hermes_is_using_tools(activities.length),
      2 => context.l10n.activity_failed_summary(failures, activities.length),
      _ => context.l10n.activity_completed_summary(activities.length),
    };
    final statusCode = _gacCode(
      () => rust_gac.gacStatusCode(active: active, failures: failures),
      2,
    );
    final cardStatus = switch (statusCode) {
      0 => HermesStatus.running,
      1 => HermesStatus.failed,
      _ => HermesStatus.completed,
    };
    final leadingCode = _gacCode(
      () => rust_gac.gacLeadingCode(active: active, failures: failures),
      2,
    );
    final latestTime = _lastActivityTimeLabel(
      context,
      latestKnownToolActivity(activities),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: HermesSpacing.lg,
        vertical: HermesSpacing.xs,
      ),
      child: HermesCard(
        status: cardStatus,
        padding: EdgeInsets.zero,
        child: ClipRRect(
          borderRadius: HermesRadius.card,
          child: Material(
            color: Colors.transparent,
            child: ExpansionTile(
              controller: _tileController,
              // No PageStorageKey: the previous key was derived from the
              // activity list, so every new tool call produced a new key and
              // with it a fresh ExpansionTile — which re-expanded the card the
              // user had just collapsed. Expansion state belongs to this State.
              initiallyExpanded: _initialExpanded,
              onExpansionChanged: _handleExpansionChanged,
              leading: leadingCode == 0
                  ? SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: tokens.running,
                        semanticsLabel: context.l10n.loading,
                      ),
                    )
                  : Icon(
                      leadingCode == 1
                          ? Icons.error_outline
                          : Icons.check_circle_outline,
                      color: leadingCode == 1 ? tokens.danger : tokens.success,
                    ),
              title: Text(context.l10n.tool_activity),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(subtitle),
                  if (_gacBool(
                    () => rust_gac.gacPreviewVisible(
                      expanded: _expanded,
                      hasPreview: preview != null,
                    ),
                  ))
                    Text(
                      context.l10n.activity_name_status(
                        preview!.displayName,
                        preview.statusLabel,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  Text(
                    latestTime,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              children: [
                const Divider(height: 1),
                for (final activity in activities)
                  _GatewayActivityRow(activity: activity, expanded: _expanded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GatewayActivityRow extends StatelessWidget {
  final GatewayToolActivity activity;
  final bool expanded;

  const _GatewayActivityRow({required this.activity, this.expanded = false});

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final colorCode = _gacCode(
      () => rust_gac.gacRowColorCode(
        failed: activity.isFailed,
        terminal: activity.isTerminal,
      ),
      2,
    );
    final color = switch (colorCode) {
      0 => tokens.danger,
      1 => tokens.success,
      _ => tokens.running,
    };
    final timeLabel = _lastActivityTimeLabel(context, activity);
    final startLabel =
        !_gacBool(
          () => rust_gac.gacStartLabelPresent(
            hasStarted: activity.startedAt != null,
          ),
        )
        ? null
        : context.l10n.tool_start_observed(
            _localClockTime(activity.startedAt!),
          );

    return Semantics(
      label: [
        context.l10n.activity_name_status(
          activity.displayName,
          activity.statusLabel,
        ),
        if (_gacBool(
          () => rust_gac.gacSemanticsStartPresent(
            hasStartLabel: startLabel != null,
          ),
        ))
          startLabel!,
        timeLabel,
      ].join(', '),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child:
                  _gacCode(
                        () => rust_gac.gacRowIconCode(
                          terminal: activity.isTerminal,
                          failed: activity.isFailed,
                        ),
                        2,
                      ) !=
                      0
                  ? Icon(
                      _gacCode(
                                () => rust_gac.gacRowIconCode(
                                  terminal: activity.isTerminal,
                                  failed: activity.isFailed,
                                ),
                                2,
                              ) ==
                              1
                          ? Icons.error_outline
                          : Icons.check_rounded,
                      size: 19,
                      color: color,
                    )
                  : SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                        semanticsLabel: context.l10n.loading,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${activity.emoji ?? _emojiFor(activity.name)} '
                    '${activity.displayName}',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    activity.statusLabel,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: color),
                  ),
                  if (_gacBool(
                    () => rust_gac.gacSemanticsStartPresent(
                      hasStartLabel: startLabel != null,
                    ),
                  )) ...[
                    const SizedBox(height: 2),
                    Text(
                      startLabel!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  Text(timeLabel, style: Theme.of(context).textTheme.bodySmall),
                  if (_gacBool(
                    () => rust_gac.gacDetailVisible(
                      hasDetail: activity.detail != null,
                    ),
                  )) ...[
                    const SizedBox(height: 4),
                    Text(
                      activity.detail!,
                      maxLines: () {
                        final n = _gacSigned(
                          () => rust_gac.gacDetailMaxLines(expanded: expanded),
                          -1,
                          3,
                        );
                        return n < 0 ? null : n;
                      }(),
                      overflow:
                          _gacBool(
                            () =>
                                rust_gac.gacDetailEllipsis(expanded: expanded),
                          )
                          ? TextOverflow.ellipsis
                          : null,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                  if (_gacBool(
                    () => rust_gac.gacInspectedVisible(
                      isVision: activity.name == 'vision_analyze',
                      isImageGenerate: activity.name == 'image_generate',
                    ),
                  ))
                    InspectedImageTile(source: activity.detail ?? ''),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _emojiFor(String name) {
    final n = name.toLowerCase();
    bool anyOf(List<String> xs) => xs.contains(n);
    final code = _gacCode(
      () => rust_gac.gacEmojiCode(
        browser: anyOf(['browser_navigate', 'browser_console', 'browser']),
        read: anyOf(['read_file', 'read']),
        write: anyOf(['write_file', 'write', 'patch']),
        search: anyOf(['search', 'search_files', 'google_search']),
        execute: anyOf(['execute', 'shell', 'terminal']),
        think: anyOf(['think', 'reasoning']),
      ),
      6,
    );
    return switch (code) {
      0 => '🌐',
      1 => '📄',
      2 => '✏️',
      3 => '🔍',
      4 => '💻',
      5 => '🧠',
      _ => '🔧',
    };
  }
}
