import 'package:flutter/material.dart';

import '../../src/rust/api/background_report_card.dart' as rust_brc;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart';
import '../models/background_report.dart';

bool _rustBrcInitStarted = false;

void _noteRustBrcFailure() {
  if (!_rustBrcInitStarted) {
    _rustBrcInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Rust decision code, or the identical Dart fallback when the native
/// library is unavailable or Rust declines with a negative code.
int _brcCode(int Function() call, int Function() fallback) {
  try {
    final code = call();
    return code < 0 ? fallback() : code;
  } catch (_) {
    _noteRustBrcFailure();
    return fallback();
  }
}

/// A read-only report, separate from both human bubbles and live task viewers.
class BackgroundReportCard extends StatefulWidget {
  const BackgroundReportCard({
    required this.report,
    this.initiallyExpanded = false,
    required this.onExpansionChanged,
    super.key,
  });

  final BackgroundReport report;
  final bool initiallyExpanded;
  final ValueChanged<bool> onExpansionChanged;

  @override
  State<BackgroundReportCard> createState() => _BackgroundReportCardState();
}

class _BackgroundReportCardState extends State<BackgroundReportCard> {
  final _controller = ExpansibleController();
  late bool _expanded = widget.initiallyExpanded;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final report = widget.report;
    // Only flags cross to Rust; summary presence is null-vs-non-null
    // (an empty summary still renders its row). A mask outside 0-7
    // declines per-bit to the original flags.
    final layoutMask = _brcCode(
      () => rust_brc
          .brcLayoutMask(
            hasIssues: report.hasIssues,
            summaryPresent: report.summary != null,
            expanded: _expanded,
          )
          .toInt(),
      () =>
          (report.hasIssues ? 1 : 0) |
          (report.summary != null ? 2 : 0) |
          (_expanded ? 4 : 0),
    );
    final maskKnown = layoutMask >= 0 && layoutMask <= 7;
    final hasIssues = maskKnown ? layoutMask & 1 != 0 : report.hasIssues;
    final summaryPresent = maskKnown
        ? layoutMask & 2 != 0
        : report.summary != null;
    final expanded = maskKnown ? layoutMask & 4 != 0 : _expanded;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: colors.surfaceContainerHighest,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        controller: _controller,
        initiallyExpanded: expanded,
        textColor: colors.onSurface,
        collapsedTextColor: colors.onSurface,
        iconColor: colors.onSurfaceVariant,
        collapsedIconColor: colors.onSurfaceVariant,
        onExpansionChanged: (expanded) {
          setState(() => _expanded = expanded);
          widget.onExpansionChanged(expanded);
        },
        leading: Icon(
          hasIssues ? Icons.warning_amber_outlined : Icons.article_outlined,
          color: hasIssues ? colors.error : colors.onSurfaceVariant,
        ),
        title: Text(
          // Only the code crosses to Rust, pinned to the kind order
          // task/process = 0/1; l10n stays Dart and only the selected
          // getter is evaluated.
          switch (_brcCode(
            () => rust_brc
                .brcTitleCode(
                  kindCode: switch (report.kind) {
                    BackgroundReportKind.task => 0,
                    BackgroundReportKind.process => 1,
                  },
                )
                .toInt(),
            () => switch (report.kind) {
              BackgroundReportKind.task => 0,
              BackgroundReportKind.process => 1,
            },
          )) {
            0 => context.l10n.background_task_report,
            1 => context.l10n.background_process_report,
            _ =>
              report.kind == BackgroundReportKind.task
                  ? context.l10n.background_task_report
                  : context.l10n.background_process_report,
          },
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (summaryPresent)
              if (report.summary case final summary?)
                Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (hasIssues) Text(context.l10n.background_report_issues),
            Text(
              expanded
                  ? context.l10n.background_report_collapse
                  : context.l10n.background_report_expand,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
        // Do not construct or lay out the potentially huge body while closed.
        children: [
          if (expanded) ...[
            const Divider(height: 1),
            SelectionArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(report.body),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
