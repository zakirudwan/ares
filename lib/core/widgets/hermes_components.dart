/// The Hermes component kit.
///
/// Small, token-driven widgets shared by every screen so status, empty,
/// loading, and error situations look and behave the same everywhere. See
/// `docs/ANDROID_DAILY_DRIVER_ROADMAP.md` ("Interface overhaul").
library;

import 'package:flutter/material.dart';

import '../theme/hermes_theme.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/hermes_components.dart' as rust_hcmp;

final class _HcmpPlanError extends StateError {
  _HcmpPlanError(super.message);
}

int _hcmpRaw(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _HcmpPlanError('hermes_components.dart plan failed: $e');
  }
  return v is int ? v : (v as dynamic).toInt() as int;
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _hcmpCode(Object Function() call, int max) {
  final code = _hcmpRaw(call);
  if (code < 0 || code > max) {
    throw _HcmpPlanError(
      'hermes_components.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust constant validated exactly; any other value throws.
int _hcmpExact(Object Function() call, int expected) {
  final code = _hcmpRaw(call);
  if (code != expected) {
    throw _HcmpPlanError(
      'hermes_components.dart plan decline/out-of-range: $code (exact $expected)',
    );
  }
  return code;
}

/// Rust count/index validated non-negative; negative throws.
int _hcmpCount(Object Function() call) {
  final code = _hcmpRaw(call);
  if (code < 0) {
    throw _HcmpPlanError(
      'hermes_components.dart plan decline/out-of-range: $code (count)',
    );
  }
  return code;
}

/// A semantic notice must choose its text for the actual background, not the
/// app's default snackbar surface (which can have the opposite brightness).
SnackBar hermesStatusSnackBar(
  BuildContext context, {
  required String message,
  required HermesStatus status,
  Duration? duration,
}) {
  final background = HermesTokens.of(context).colorForStatus(status);
  return SnackBar(
    backgroundColor: background,
    content: Text(message, style: TextStyle(color: foregroundFor(background))),
    duration:
        duration ??
        Duration(
          seconds: _hcmpExact(
            () => rust_hcmp.hcmpSnackbarDefaultDurationSecondsCode(),
            4,
          ),
        ),
  );
}

/// Default wording for each semantic status, phrased for a person, not a state
/// machine: a blocked turn is something that "needs you".
String defaultStatusLabel(BuildContext context, HermesStatus status) {
  switch (_hcmpCode(
    () => rust_hcmp.hcmpStatusLabelCode(statusIndex: status.index),
    4,
  )) {
    case 1:
      return context.l10n.needs_you;
    case 2:
      return context.l10n.status_failed;
    case 3:
      return context.l10n.status_done;
    case 4:
      return context.l10n.status_idle;
    default:
      return context.l10n.status_running;
  }
}

/// A compact, color-coded state badge.
class StatusChip extends StatelessWidget {
  final HermesStatus status;
  final String? label;

  const StatusChip({required this.status, this.label, super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final color = tokens.colorForStatus(status);
    final text =
        _hcmpCode(
              () => rust_hcmp.hcmpChipTextRoute(hasLabel: label != null),
              1,
            ) ==
            1
        ? label!
        : defaultStatusLabel(context, status);

    return Semantics(
      label: text,
      container:
          _hcmpExact(() => rust_hcmp.hcmpChipSemanticsContainerCode(), 1) == 1,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: HermesSpacing.sm,
            vertical: HermesSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: color.withValues(
              alpha:
                  _hcmpExact(() => rust_hcmp.hcmpChipBgAlphaPermille(), 140) /
                  1000,
            ),
            borderRadius: BorderRadius.circular(HermesRadius.sm),
            border: Border.all(
              color: color.withValues(
                alpha:
                    _hcmpExact(
                      () => rust_hcmp.hcmpChipBorderAlphaPermille(),
                      400,
                    ) /
                    1000,
              ),
            ),
          ),
          child: Text(
            text,
            style: tokens.typography.label.copyWith(color: color),
          ),
        ),
      ),
    );
  }
}

/// A list-section title with an optional count and a single trailing action.
class SectionHeader extends StatelessWidget {
  final String title;
  final int? count;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHeader({
    required this.title,
    this.count,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final showAction =
        _hcmpCode(
          () => rust_hcmp.hcmpOptionalActionRoute(
            hasActionLabel: actionLabel != null,
            hasOnAction: onAction != null,
          ),
          1,
        ) ==
        1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HermesSpacing.lg,
        HermesSpacing.lg,
        HermesSpacing.sm,
        HermesSpacing.sm,
      ),
      child: Row(
        children: [
          // Header node carries title + count (WCAG 1.3.1);
          // the count badge is not a loose node.
          Flexible(
            child: Semantics(
              header: true,
              label: count == null ? title : '$title · $count',
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        style: tokens.typography.section.copyWith(
                          color: tokens.onSurface,
                        ),
                      ),
                    ),
                    if (_hcmpCode(
                          () => rust_hcmp.hcmpSectionShowCount(
                            hasCount: count != null,
                          ),
                          1,
                        ) ==
                        1) ...[
                      const SizedBox(width: HermesSpacing.sm),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: HermesSpacing.sm,
                          vertical: _hcmpExact(
                            () =>
                                rust_hcmp.hcmpSectionCountVerticalPaddingCode(),
                            2,
                          ).toDouble(),
                        ),
                        decoration: BoxDecoration(
                          color: tokens.raised,
                          borderRadius: BorderRadius.circular(HermesRadius.sm),
                          border: Border.all(color: tokens.border),
                        ),
                        child: Text(
                          '$count',
                          style: tokens.typography.label.copyWith(
                            color: tokens.muted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (showAction)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: onAction,
              child: Text(
                actionLabel!,
                style: tokens.typography.label.copyWith(color: tokens.accent),
              ),
            ),
        ],
      ),
    );
  }
}

/// The standard Hermes surface: a bordered, flat card.
///
/// Passing [status] tints the border and background so urgent work reads as
/// urgent without a second widget.
class HermesCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final HermesStatus? status;
  final EdgeInsetsGeometry padding;

  const HermesCard({
    required this.child,
    this.onTap,
    this.onLongPress,
    this.status,
    this.padding = const EdgeInsets.all(HermesSpacing.lg),
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final hasAccent =
        _hcmpCode(
          () => rust_hcmp.hcmpCardAccentRoute(hasStatus: status != null),
          1,
        ) ==
        1;
    final accent = hasAccent ? tokens.colorForStatus(status!) : null;

    final surface = Container(
      constraints: BoxConstraints(
        minHeight: _hcmpExact(
          () => rust_hcmp.hcmpCardMinHeightCode(),
          48,
        ).toDouble(),
      ),
      padding: padding,
      decoration: BoxDecoration(
        color: accent == null
            ? tokens.raised
            : accent.withValues(
                alpha:
                    _hcmpCode(
                      () => rust_hcmp.hcmpCardBgAlphaPermille(
                        hasStatus: status != null,
                      ),
                      80,
                    ) /
                    1000,
              ),
        borderRadius: HermesRadius.card,
        border: Border.all(
          color: accent == null
              ? tokens.border
              : accent.withValues(
                  alpha:
                      _hcmpCode(
                        () => rust_hcmp.hcmpCardBorderAlphaPermille(
                          hasStatus: status != null,
                        ),
                        500,
                      ) /
                      1000,
                ),
        ),
      ),
      child: child,
    );

    if (_hcmpCode(
          () => rust_hcmp.hcmpCardTappableRoute(
            hasOnTap: onTap != null,
            hasOnLongPress: onLongPress != null,
          ),
          1,
        ) !=
        1) {
      return surface;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: HermesRadius.card,
        child: surface,
      ),
    );
  }
}

/// A designed empty state: what is missing, why it matters, one way forward.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Announce title+message as a status message (WCAG 4.1.3)
  /// when the empty state is the result of an action/filter.
  final bool liveRegion;

  /// Static semantics label overriding title+message. Use when
  /// the message embeds changing input (e.g. a search query):
  /// a live region whose label changes per keystroke re-announces
  /// on every keystroke (WCAG 4.1.3 status, not spam).
  final String? semanticLabel;

  const EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.liveRegion = false,
    this.semanticLabel,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final showAction =
        _hcmpCode(
          () => rust_hcmp.hcmpOptionalActionRoute(
            hasActionLabel: actionLabel != null,
            hasOnAction: onAction != null,
          ),
          1,
        ) ==
        1;

    return Padding(
      padding: const EdgeInsets.all(HermesSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(
              icon,
              size: _hcmpExact(
                () => rust_hcmp.hcmpStateIconSizeCode(),
                40,
              ).toDouble(),
              color: tokens.muted,
            ),
          ),
          const SizedBox(height: HermesSpacing.lg),
          Semantics(
            liveRegion: liveRegion,
            label: semanticLabel ?? '$title · $message',
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: tokens.typography.section.copyWith(
                      color: tokens.onSurface,
                    ),
                  ),
                  const SizedBox(height: HermesSpacing.sm),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: tokens.typography.body.copyWith(color: tokens.muted),
                  ),
                ],
              ),
            ),
          ),
          if (showAction) ...[
            const SizedBox(height: HermesSpacing.xl),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: onAction,
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// A failure state, or — via [ErrorState.unsupported] — a calm compatibility
/// notice for a gateway that simply does not offer a capability yet.
class ErrorState extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback? onRetry;
  final bool _informational;

  const ErrorState({
    required this.title,
    required this.message,
    this.onRetry,
    super.key,
  }) : _informational = false;

  /// An older gateway missing a capability is not an error the user caused,
  /// so it must not be styled or worded like a crash.
  const ErrorState.unsupported({
    required this.title,
    required this.message,
    super.key,
  }) : onRetry = null,
       _informational = true;

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final informational =
        _hcmpCode(
          () => rust_hcmp.hcmpErrorToneRoute(informational: _informational),
          1,
        ) ==
        1;
    final color = informational ? tokens.muted : tokens.danger;

    return Padding(
      padding: const EdgeInsets.all(HermesSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Icon(
              informational ? Icons.info_outline : Icons.error_outline_rounded,
              size: _hcmpExact(
                () => rust_hcmp.hcmpStateIconSizeCode(),
                40,
              ).toDouble(),
              color: color,
            ),
          ),
          const SizedBox(height: HermesSpacing.lg),
          // Status message announced when it appears (4.1.3);
          // retry keeps its own node below.
          Semantics(
            liveRegion: true,
            label: '$title · $message',
            child: ExcludeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: tokens.typography.section.copyWith(
                      color: tokens.onSurface,
                    ),
                  ),
                  const SizedBox(height: HermesSpacing.sm),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: tokens.typography.body.copyWith(color: tokens.muted),
                  ),
                ],
              ),
            ),
          ),
          if (_hcmpCode(
                () => rust_hcmp.hcmpErrorShowRetry(hasOnRetry: onRetry != null),
                1,
              ) ==
              1) ...[
            const SizedBox(height: HermesSpacing.xl),
            FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: onRetry,
              child: Text(context.l10n.retry),
            ),
          ],
        ],
      ),
    );
  }
}

/// Placeholder rows shown while real content loads.
///
/// Preferred over a spinner: it preserves layout, so content does not jump
/// into place when it arrives.
class LoadingSkeleton extends StatefulWidget {
  final int rows;

  const LoadingSkeleton({this.rows = 3, super.key});

  @override
  State<LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<LoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    final durationMs = _hcmpExact(
      () => rust_hcmp.hcmpSkeletonDurationMsCode(),
      1200,
    );
    final reverse =
        _hcmpExact(() => rust_hcmp.hcmpSkeletonRepeatReverseCode(), 1) == 1;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: durationMs),
    )..repeat(reverse: reverse);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);

    return Semantics(
      // B1 (integrate28): loading status announces itself.
      liveRegion: true,
      label: context.l10n.loading,
      container:
          _hcmpExact(() => rust_hcmp.hcmpSkeletonSemanticsContainerCode(), 1) ==
          1,
      child: Column(
        children: List.generate(
          _hcmpCount(
            () => rust_hcmp.hcmpSkeletonRowCountCode(rows: widget.rows),
          ),
          (index) {
            return Padding(
              key: Key('skeleton-row-$index'),
              padding: const EdgeInsets.fromLTRB(
                HermesSpacing.lg,
                HermesSpacing.sm,
                HermesSpacing.lg,
                HermesSpacing.sm,
              ),
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  return Container(
                    height: _hcmpExact(
                      () => rust_hcmp.hcmpSkeletonRowHeightCode(),
                      64,
                    ).toDouble(),
                    decoration: BoxDecoration(
                      color: tokens.raised.withValues(
                        alpha: 0.5 + _controller.value * 0.35,
                      ),
                      borderRadius: HermesRadius.card,
                      border: Border.all(color: tokens.border),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
