import 'package:flutter/material.dart';

String? _textOf(Widget? widget) => widget is Text
    ? (widget.semanticsLabel ?? widget.data ?? widget.textSpan?.toPlainText())
    : null;

String _tileLabel(Widget? title, Widget? subtitle, [String? override]) {
  final parts = [
    _textOf(title),
    override ?? _textOf(subtitle),
  ].whereType<String>().where((part) => part.trim().isNotEmpty).toList();
  return parts.join(' · ');
}

/// Binds a [SwitchListTile]'s visible title/subtitle to its toggled
/// semantics node. The tile alone exposes title, subtitle, and an
/// unnamed toggled node as three separate nodes; this wrapper makes
/// one named node while the visual tile (key, value, onChanged, tap)
/// stays exactly as it was.
class A11ySwitchTile extends StatelessWidget {
  const A11ySwitchTile({super.key, required this.child, this.semanticSubtitle});

  final SwitchListTile child;

  /// Subtitle text when [SwitchListTile.subtitle] is not a plain [Text]
  /// (e.g. a ValueListenableBuilder); without it that status would be
  /// excluded from semantics entirely.
  final String? semanticSubtitle;

  @override
  Widget build(BuildContext context) {
    final label = _tileLabel(child.title, child.subtitle, semanticSubtitle);
    final onChanged = child.onChanged;
    final enabled =
        onChanged !=
        null; // SwitchListTile: enabled == onChanged != null (Flutter 3.44)
    return Semantics(
      container: true,
      enabled: enabled,
      toggled: child.value,
      label: label.isEmpty ? null : label,
      onTap: enabled ? () => onChanged(!child.value) : null,
      child: ExcludeSemantics(child: child),
    );
  }
}

/// Same binding for [CheckboxListTile] (checked instead of toggled).
class A11yCheckboxTile extends StatelessWidget {
  const A11yCheckboxTile({
    super.key,
    required this.child,
    this.semanticSubtitle,
  });

  final CheckboxListTile child;
  final String? semanticSubtitle;

  @override
  Widget build(BuildContext context) {
    final label = _tileLabel(child.title, child.subtitle, semanticSubtitle);
    final onChanged = child.onChanged;
    final value = child.value ?? false;
    // Native tristate cycle: false -> true -> null -> false.
    final next = child.tristate
        ? (child.value == false
              ? true
              : child.value == true
              ? null
              : false)
        : !value;
    return Semantics(
      container: true,
      enabled: onChanged != null && (child.enabled ?? true),
      checked: value,
      mixed: child.tristate && child.value == null,
      label: label.isEmpty ? null : label,
      onTap: (onChanged == null || !(child.enabled ?? true))
          ? null
          : () => onChanged(next),
      child: ExcludeSemantics(child: child),
    );
  }
}
