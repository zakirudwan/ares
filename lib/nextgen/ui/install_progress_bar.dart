// The bar for installs and downloads: the context meter's starfield pill in
// the theme's accent colour, with what is happening and how far along it is
// written inside it.
import 'package:flutter/material.dart';

import '../../core/widgets/composer_context_status.dart';
import '../theme/nextgen_theme.dart';

class NgInstallBar extends StatelessWidget {
  const NgInstallBar({
    super.key,
    required this.label,
    required this.fraction,
    this.moving = true,
  });

  /// What is happening, such as "Installing Hermes…".
  final String label;

  /// 0 to 1, or null when there is nothing to measure yet. A null bar is a
  /// full, moving track with no number, never a made-up one.
  final double? fraction;

  /// False while the work is paused: a paused bar stands still.
  final bool moving;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final value = fraction?.clamp(0.0, 1.0);
    final percent = value == null ? '' : '${(value * 100).floor()}%';
    return Semantics(
      label: label,
      value: percent,
      child: ExcludeSemantics(
        // Fork ContextUsageBar has no label/percent/animate params; the
        // text rides above the bar instead (same information, dormant).
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              percent.isEmpty ? label : '$label $percent',
              style: NgType.caption.copyWith(color: c.text2),
            ),
            const SizedBox(height: 4),
            ContextUsageBar(
              value: value ?? 1,
              color: moving ? c.accent : c.accent.withValues(alpha: 0.5),
              backgroundColor: c.well,
            ),
          ],
        ),
      ),
    );
  }
}
