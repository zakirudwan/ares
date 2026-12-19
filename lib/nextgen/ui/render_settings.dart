// Dormant leaf ported from Ares v5.5.2; no caller yet. MIT, Sam Russell and
// contributors (see upstream LICENSE).
// Split from upstream render_settings.dart: only the typeset-maths
// switch is ported; the session-links sibling is not (no session_links
// data module in this fork yet).
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/render/latex_math_preference.dart';
import '../../core/widgets/a11y_controls.dart';
import '../nextgen_l10n.dart';

/// "Typeset maths (LaTeX)": default on; off shows `$…$` as plain Markdown.
class NgTypesetMathsSetting extends StatelessWidget {
  const NgTypesetMathsSetting({super.key, required this.prefs});

  final SharedPreferences prefs;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: latexMathTypesetting,
    builder: (context, enabled, _) => Card(
      child: A11ySwitchTile(
        child: SwitchListTile(
          key: const ValueKey('ng-typeset-maths-setting'),
          title: Text(ngL.ng_render_typeset_maths),
          subtitle: Text(ngL.ng_render_typeset_maths_hint),
          value: enabled,
          onChanged: (value) => LatexMathPreference.set(prefs, value),
        ),
      ),
    ),
  );
}
