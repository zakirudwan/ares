// Small building blocks shared by the NextGen screens: cards, pills, section
// labels, the top glow and a segmented control, all drawn from [NgColors].
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/nextgen_theme.dart';
import '../nextgen_l10n.dart';
import '../../src/rust/api/nextgen_widgets.dart' as rust_ngui;

final class _NguiPlanError extends StateError {
  _NguiPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _nguiBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _NguiPlanError('nextgen_widgets plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _nguiCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _NguiPlanError('nextgen_widgets plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _NguiPlanError(
      'nextgen_widgets plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust count validated non-negative.
int _nguiCount(Object Function() call) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _NguiPlanError('nextgen_widgets plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0) {
    throw _NguiPlanError('nextgen_widgets plan decline/out-of-range: $code');
  }
  return code;
}

/// A page scaffold with Kyllene's soft accent glow behind the top edge.
class NgPage extends StatelessWidget {
  const NgPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.leading,
    this.floating,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final Widget? leading;
  final Widget? floating;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    // The glow sits behind the whole page, app bar included, so it never
    // shows a hard edge where the body starts.
    return ColoredBox(
      color: c.background,
      child: NgGlow(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: floating,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: leading,
            // Page title is a header for screen readers (WCAG 1.3.1);
            // the visual text is excluded so it is not read twice.
            title: Semantics(
              header: true,
              label: title,
              child: ExcludeSemantics(
                child: Text(
                  title,
                  style: NgType.heading.copyWith(color: c.text),
                ),
              ),
            ),
            actions: actions,
          ),
          body: body,
        ),
      ),
    );
  }
}

/// Paints the optional accent glow behind [child].
class NgGlow extends StatelessWidget {
  const NgGlow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    if (!_nguiBool(() => rust_ngui.nguiGlowShown(glow: c.glow))) {
      return child;
    }
    return Stack(
      children: [
        Positioned(
          top: -220,
          left: -120,
          right: -120,
          height: 440,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [
                    c.accent.withValues(alpha: 0.18),
                    c.accent.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class NgCard extends StatelessWidget {
  const NgCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final radius = BorderRadius.circular(NgRadii.lg);
    final source = _nguiCode(
      () => rust_ngui.nguiCardSourceCode(
        hasColor: color != null,
        hasBorder: borderColor != null,
      ),
      3,
    );
    return Material(
      color: source & 1 != 0 ? color : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: source & 2 != 0 ? borderColor! : c.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Uppercase label above a group of rows.
class NgSectionLabel extends StatelessWidget {
  const NgSectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Row(
        children: [
          Expanded(
            // Header semantics with the original-case label; the visual
            // uppercase text is decorative for screen readers (WCAG 1.3.1).
            child: Semantics(
              header: true,
              label: text,
              child: ExcludeSemantics(
                child: Text(
                  text.toUpperCase(),
                  style: NgType.eyebrow.copyWith(color: c.text3),
                ),
              ),
            ),
          ),
          if (_nguiBool(
            () => rust_ngui.nguiSectionTrailingShown(present: trailing != null),
          ))
            trailing!,
        ],
      ),
    );
  }
}

/// A row inside a card: icon, title, optional subtitle and trailing widget.
class NgRow extends StatelessWidget {
  const NgRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.danger = false,
    this.selected,
    this.semanticLabelSuffix,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool danger;

  /// Announced selected state (e.g. the gateway in use), when the row
  /// is one of a set. Null = no selected state announced.
  final bool? selected;

  /// Appended to the default `title · subtitle` semantics label
  /// (e.g. "In use" for the active gateway).
  final String? semanticLabelSuffix;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final titleCode = _nguiCode(
      () => rust_ngui.nguiRowTitleCode(danger: danger),
      1,
    );
    final color = titleCode == 1 ? c.danger : c.text;
    final subtitleShown = _nguiBool(
      () => rust_ngui.nguiRowSubtitleShown(
        present: subtitle != null,
        nonEmpty: subtitle?.isNotEmpty ?? false,
      ),
    );
    // One named node for the row itself (WCAG 1.3.1/4.1.2): button
    // when tappable, selected when in a set, label title + subtitle.
    // The trailing widget keeps its own node and action — some rows
    // carry an interactive trailing button (Restore, fix) that must
    // not be swallowed by the row.
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: [
        title,
        if (subtitleShown) subtitle!,
        ?semanticLabelSuffix,
      ].join(' · '),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(NgRadii.md),
        child: ConstrainedBox(
          // >=48dp touch target even for a single-line row (2.5.5).
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(
              children: [
                if (_nguiBool(
                  () => rust_ngui.nguiRowIconShown(iconPresent: icon != null),
                )) ...[
                  ExcludeSemantics(
                    child: Icon(
                      icon,
                      size: 20,
                      color:
                          _nguiCode(
                                () => rust_ngui.nguiRowIconCode(danger: danger),
                                1,
                              ) ==
                              1
                          ? c.danger
                          : c.text2,
                    ),
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: NgType.label.copyWith(color: color)),
                        if (subtitleShown) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            style: NgType.caption.copyWith(color: c.text3),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_nguiBool(
                  () =>
                      rust_ngui.nguiRowTrailingShown(present: trailing != null),
                )) ...[
                  const SizedBox(width: 12),
                  trailing!,
                ],
                if (_nguiBool(
                  () => rust_ngui.nguiRowChevronShown(
                    trailingPresent: trailing != null,
                    onTapPresent: onTap != null,
                  ),
                ))
                  ExcludeSemantics(
                    child: Icon(Icons.chevron_right, size: 18, color: c.text3),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small rounded status pill.
class NgPill extends StatelessWidget {
  const NgPill(
    this.text, {
    super.key,
    this.tone = NgTone.neutral,
    this.icon,
    this.leading,
    this.onTap,
    this.expanded,
    this.hint,
    this.semanticLabelSuffix,
  });

  final String text;
  final NgTone tone;
  final IconData? icon;
  final Widget? leading;
  final VoidCallback? onTap;

  /// Toggle pills announce whether their panel is open (WCAG 4.1.2).
  /// Null = plain action pill, no expanded state.
  final bool? expanded;

  /// What tapping does, when the label alone does not say it.
  final String? hint;

  /// Appended to the semantics label (e.g. "Ready" when the
  /// success tone means something is already configured, so the
  /// state is not colour-only, WCAG 1.4.1/4.1.2).
  final String? semanticLabelSuffix;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final (bg, fg) = switch (tone) {
      NgTone.neutral => (c.surface2, c.text2),
      NgTone.accent => (c.accentSoft, c.accentText),
      NgTone.success => (c.successSoft, c.success),
      NgTone.warning => (c.warningSoft, c.warning),
      NgTone.danger => (c.dangerSoft, c.danger),
    };
    final pill = Material(
      color: bg,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          // Tappable pills are real buttons: >=48dp target (WCAG 2.5.5).
          // Display-only pills keep their compact height.
          constraints: BoxConstraints(
            minWidth: onTap != null ? 48 : 0,
            minHeight: onTap != null ? 48 : 0,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_nguiBool(
                  () => rust_ngui.nguiPillLeadingShown(
                    iconPresent: icon != null,
                    leadingPresent: leading != null,
                  ),
                )) ...[
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child:
                          _nguiBool(
                            () => rust_ngui.nguiPillUseLeading(
                              leadingPresent: leading != null,
                            ),
                          )
                          ? leading
                          : Icon(icon, size: 14, color: fg),
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  // Tappable: the Semantics button label carries the text,
                  // exclude the visual copy so it is not read twice. The
                  // InkWell itself stays in semantics for its tap action.
                  child: ExcludeSemantics(
                    excluding: onTap != null,
                    child: Text(
                      text,
                      overflow: TextOverflow.ellipsis,
                      style: NgType.caption.copyWith(
                        color: fg,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final label = [text, ?semanticLabelSuffix].join(' · ');
    if (onTap == null) {
      if (semanticLabelSuffix == null) return pill;
      return Semantics(
        label: label,
        child: ExcludeSemantics(child: pill),
      );
    }
    return Semantics(
      button: true,
      expanded: expanded,
      label: label,
      hint: hint,
      child: pill,
    );
  }
}

enum NgTone { neutral, accent, success, warning, danger }

/// Primary full-width button.
class NgPrimaryButton extends StatelessWidget {
  const NgPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: double.infinity,
        minHeight: 50,
      ),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          disabledBackgroundColor: c.surface3,
          shape: const StadiumBorder(),
        ),
        onPressed:
            _nguiCode(
                  () => rust_ngui.nguiPrimaryPressCode(
                    busy: busy,
                    onPressedPresent: onPressed != null,
                  ),
                  1,
                ) ==
                1
            ? onPressed
            : null,
        child: _nguiBool(() => rust_ngui.nguiPrimaryBusyShown(busy: busy))
            ? SizedBox(
                width: 20,
                height: 20,
                // Busy replaces the visible label; keep the button named
                // for screen readers (WCAG 4.1.2).
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: c.text2,
                  semanticsLabel: label,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_nguiBool(
                    () => rust_ngui.nguiButtonIconShown(
                      iconPresent: icon != null,
                    ),
                  )) ...[
                    ExcludeSemantics(child: Icon(icon, size: 18)),
                    const SizedBox(width: 8),
                  ],
                  Flexible(child: Text(label, textAlign: TextAlign.center)),
                ],
              ),
      ),
    );
  }
}

/// Secondary full-width button.
class NgSecondaryButton extends StatelessWidget {
  const NgSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: double.infinity,
        minHeight: 50,
      ),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.text,
          side: BorderSide(color: c.strokeStrong),
          shape: const StadiumBorder(),
        ),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_nguiBool(
              () => rust_ngui.nguiButtonIconShown(iconPresent: icon != null),
            )) ...[
              ExcludeSemantics(child: Icon(icon, size: 18)),
              const SizedBox(width: 8),
            ],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ],
        ),
      ),
    );
  }
}

/// Text field styled like Kyllene's inputs.
class NgField extends StatelessWidget {
  const NgField({
    super.key,
    required this.controller,
    this.label,
    this.hint,
    this.obscure = false,
    this.keyboardType,
    this.onSubmitted,
    this.suffix,
    this.autofocus = false,
    this.autofillHints,
    this.textInputAction,
    this.onChanged,
    this.errorText,
    this.semanticLabel,
    this.minLines,
    this.maxLines,
  });

  final TextEditingController controller;
  final String? label;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final Widget? suffix;
  final bool autofocus;
  final Iterable<String>? autofillHints;
  final TextInputAction? textInputAction;
  final String? errorText;

  /// Programmatic name for hint-only fields (secret/clarify), where the
  /// visible label does not exist. Falls back to [label].
  final String? semanticLabel;

  /// Multi-line entry (e.g. a description); defaults to one line.
  /// Pair with [maxLines] >= [minLines]; obscure fields stay one line.
  final int? minLines;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(NgRadii.md),
      borderSide: BorderSide(color: c.stroke),
    );
    final visualLabel = label?.trim();
    final name = (semanticLabel?.trim().isNotEmpty ?? false)
        ? semanticLabel!.trim()
        : (visualLabel?.isNotEmpty ?? false)
        ? visualLabel
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_nguiBool(
          () => rust_ngui.nguiFieldLabelShown(
            present: visualLabel?.isNotEmpty ?? false,
          ),
        ))
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            // Visual label only: the name lives on the field node below,
            // so TalkBack reads it once, at the field.
            child: ExcludeSemantics(
              child: Text(
                visualLabel!,
                style: NgType.label.copyWith(color: c.text2),
              ),
            ),
          ),
        // Semantics annotation (no container) merges the name onto
        // the field's own node; suffix stays a separate node.
        Semantics(
          label: name,
          explicitChildNodes: suffix != null,
          child: TextField(
            controller: controller,
            obscureText: obscure,
            autocorrect: false,
            enableSuggestions: _nguiBool(
              () => rust_ngui.nguiFieldSuggestionsEnabled(obscure: obscure),
            ),
            keyboardType: keyboardType,
            autofocus: autofocus,
            autofillHints: autofillHints,
            textInputAction: textInputAction,
            onSubmitted: onSubmitted,
            onChanged: onChanged,
            minLines: obscure ? null : minLines,
            maxLines: obscure ? 1 : (maxLines ?? minLines ?? 1),
            style: NgType.body.copyWith(color: c.text),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: NgType.body.copyWith(color: c.textMuted),
              filled: true,
              fillColor: c.input,
              suffixIcon: suffix,
              errorText: errorText,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
                borderSide: BorderSide(color: c.accent, width: 1.5),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Segmented choice control (Kyllene's theme and filter switchers).
class NgSegmented<T> extends StatelessWidget {
  const NgSegmented({
    super.key,
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.well,
        borderRadius: BorderRadius.circular(NgRadii.full),
      ),
      child: Row(
        children: [
          for (final v in values)
            Expanded(
              // Button + selected state, not colour-only
              // (WCAG 1.4.1/4.1.2); >=48dp target (2.5.5).
              child: Semantics(
                button: true,
                selected: v == selected,
                label: labelOf(v),
                onTap: () => onChanged(v),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(v),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: v == selected ? c.thumb : Colors.transparent,
                        borderRadius: BorderRadius.circular(NgRadii.full),
                      ),
                      alignment: Alignment.center,
                      child: ExcludeSemantics(
                        child: Text(
                          labelOf(v),
                          style: NgType.label.copyWith(
                            color: v == selected ? c.text : c.text3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A centred message for empty and error states.
class NgEmpty extends StatelessWidget {
  const NgEmpty({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.action,
    this.titleWidget,
    this.header,
    this.liveRegion = false,
  });

  final Widget? titleWidget;

  /// No icon when null.
  final IconData? icon;
  final String title;
  final String? body;
  final Widget? action;

  /// Optional decorative header above the greeting.
  final Widget? header;

  /// Announce title+body as a status message when this empty
  /// state is really an error (WCAG 4.1.3). The action keeps
  /// its own node either way.
  final bool liveRegion;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_nguiBool(
              () => rust_ngui.nguiEmptyHeaderShown(present: header != null),
            )) ...[
              header!,
              SizedBox(
                height: _nguiCode(
                  () => rust_ngui.nguiEmptyHeaderGap(iconPresent: icon != null),
                  30,
                ).toDouble(),
              ),
            ],
            if (_nguiBool(
              () => rust_ngui.nguiEmptyIconShown(present: icon != null),
            )) ...[
              ExcludeSemantics(child: Icon(icon, size: 36, color: c.text3)),
              const SizedBox(height: 14),
            ],
            if (liveRegion)
              Semantics(
                liveRegion: true,
                label: [title, ?body].join(' · '),
                child: ExcludeSemantics(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: NgType.heading.copyWith(color: c.text),
                      ),
                      if (body != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          body!,
                          textAlign: TextAlign.center,
                          style: NgType.bodySmall.copyWith(color: c.text3),
                        ),
                      ],
                    ],
                  ),
                ),
              )
            else ...[
              (_nguiBool(
                        () => rust_ngui.nguiEmptyTitleWidgetShown(
                          present: titleWidget != null,
                        ),
                      )
                      ? titleWidget
                      : null) ??
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: NgType.heading.copyWith(color: c.text),
                  ),
              if (_nguiBool(
                () => rust_ngui.nguiEmptyBodyShown(present: body != null),
              )) ...[
                const SizedBox(height: 6),
                Text(
                  body!,
                  textAlign: TextAlign.center,
                  style: NgType.bodySmall.copyWith(color: c.text3),
                ),
              ],
            ],
            if (_nguiBool(
              () => rust_ngui.nguiEmptyActionShown(present: action != null),
            )) ...[
              const SizedBox(height: 18),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// A rounded bottom sheet in NextGen colours.
Future<T?> showNgSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool scrollControlled = true,
}) {
  final c = NgColors.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: scrollControlled,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: c.sheet,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(NgRadii.xl)),
    ),
    builder: builder,
  );
}

/// Short snackbar.
void ngToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (!_nguiBool(
    () => rust_ngui.nguiToastShown(hasMessenger: messenger != null),
  )) {
    return;
  }
  messenger!.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
  );
}

/// Asks for a line of text (rename etc.).
Future<String?> ngPromptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? confirm,
}) async {
  final controller = TextEditingController(text: initial);
  final result = await showDialog<String>(
    context: context,
    useRootNavigator: false,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ngL.ng_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text),
          child: Text(confirm ?? ngL.ng_save),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

/// Asks to confirm a destructive action.
Future<bool> ngConfirm(
  BuildContext context, {
  required String title,
  required String body,
  String? confirm,
}) async {
  final c = NgColors.of(context);
  final ok = await showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(ngL.ng_cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirm ?? ngL.ng_delete),
        ),
      ],
    ),
  );
  return _nguiBool(
    () => rust_ngui.nguiConfirmResult(okPresent: ok != null, ok: ok ?? false),
  );
}

/// "3m ago"-style relative time.
String ngAgo(DateTime? time) {
  if (time == null) return '';
  final d = DateTime.now().difference(time);
  final bucket = _nguiCode(
    () => rust_ngui.nguiAgoBucket(
      seconds: d.inSeconds,
      minutes: d.inMinutes,
      hours: d.inHours,
      days: d.inDays,
    ),
    5,
  );
  final value = _nguiCount(
    () => rust_ngui.nguiAgoValue(
      bucket: bucket,
      minutes: d.inMinutes,
      hours: d.inHours,
      days: d.inDays,
    ),
  );
  return switch (bucket) {
    1 => ngL.ng_release_age_minutes(value),
    2 => ngL.ng_release_age_hours(value),
    3 => ngL.ng_release_age_days(value),
    4 => ngL.ng_release_age_weeks(value),
    5 => ngL.ng_release_age_years(value),
    _ => ngL.now_label,
  };
}

String ngCompactNumber(num n) {
  final bucket = _nguiCode(
    () => rust_ngui.nguiCompactBucket(
      geBillion: n >= 1e9,
      geMillion: n >= 1e6,
      geThousand: n >= 1e3,
    ),
    3,
  );
  return switch (bucket) {
    3 => ngL.ng_release_compact_billions((n / 1e9).toStringAsFixed(1)),
    2 => ngL.ng_release_compact_millions((n / 1e6).toStringAsFixed(1)),
    1 => ngL.ng_release_compact_thousands((n / 1e3).toStringAsFixed(1)),
    _ => n.toStringAsFixed(n is int ? 0 : 0),
  };
}

/// A message or tool call's time: "3:45 PM" today, "12 Nov, 3:45 PM" this
/// year, else with the year. [seconds] adds seconds, for tool calls that
/// can run several to a minute. Follows the phone's 24-hour setting.
String ngStamp(BuildContext context, DateTime time, {bool seconds = false}) {
  final local = time.toLocal();
  final now = DateTime.now();
  final h24 = MediaQuery.maybeAlwaysUse24HourFormatOf(context) ?? false;
  final fullLocale = Localizations.maybeLocaleOf(context)?.toString() ?? 'en';
  final languageLocale =
      Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
  // Fence plain: localeExists throws LocaleDataException before
  // initializeDateFormatting; that is a Dart fact, not a plan failure.
  bool localeExists(String locale) {
    try {
      return DateFormat.localeExists(locale);
    } catch (_) {
      return false;
    }
  }

  final fullExists = localeExists(fullLocale);
  final languageExists = localeExists(languageLocale);
  final localeCode = _nguiCode(
    () => rust_ngui.nguiStampLocaleCode(
      fullExists: fullExists,
      languageExists: languageExists,
    ),
    2,
  );
  final locale = switch (localeCode) {
    0 => fullLocale,
    1 => languageLocale,
    _ => 'en',
  };
  final clockCode = _nguiCode(
    () => rust_ngui.nguiStampClockCode(seconds: seconds, h24: h24),
    3,
  );
  DateFormat clock() => switch (clockCode) {
    1 => DateFormat.jms(locale),
    2 => DateFormat.Hm(locale),
    3 => DateFormat.Hms(locale),
    _ => DateFormat.jm(locale),
  };
  // Plan decisions before the format try: _NguiPlanError must fail loud,
  // never be swallowed as a DateFormat fallback.
  final sameDay = _nguiBool(
    () => rust_ngui.nguiStampSameDay(
      yearEq: local.year == now.year,
      monthEq: local.month == now.month,
      dayEq: local.day == now.day,
    ),
  );
  final dateCode = _nguiCode(
    () => rust_ngui.nguiStampDateCode(
      sameDay: sameDay,
      yearEq: local.year == now.year,
    ),
    2,
  );
  try {
    if (dateCode == 0) return clock().format(local);
    final date = dateCode == 1
        ? DateFormat.MMMd(locale)
        : DateFormat.yMMMd(locale);
    return '${date.format(local)}, ${clock().format(local)}';
  } catch (_) {
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
