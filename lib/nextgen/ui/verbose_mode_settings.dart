// Integrate20 wiring: verbose mode switch (default OFF).
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/verbose_mode_preference.dart';
import '../../core/settings/settings_browser.dart';
import '../../core/widgets/a11y_controls.dart';
import '../../core/l10n/l10n.dart';

SettingsItem ngVerboseModeSettingsItem(SharedPreferences prefs) => SettingsItem(
  id: 'ng.chat.verboseMode',
  category: SettingsCategory.chat,
  title: (l) => l.verbose_mode,
  builder: (context) => ValueListenableBuilder<bool>(
    valueListenable: verboseModeEnabled,
    builder: (context, enabled, _) => Card(
      child: A11ySwitchTile(
        child: SwitchListTile(
          key: const ValueKey('ng-verbose-mode-setting'),
          title: Text(context.sharedL10n.verbose_mode),
          value: enabled,
          onChanged: (value) =>
              VerboseModePreferenceStore.setEnabled(value, prefs: prefs),
        ),
      ),
    ),
  ),
);
