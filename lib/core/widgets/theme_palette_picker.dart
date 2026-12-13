import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../services/theme_preference.dart';
import '../theme/hermes_theme.dart';
import '../../src/rust/api/theme_palette_picker.dart' as rust_tpp;

final class _TppPlanError extends StateError {
  _TppPlanError(super.message);
}

/// Rust-only code/count; decline (negative) or native failure throws [_TppPlanError].
int _tppInt(int Function() call) {
  final int code;
  try {
    code = call();
  } catch (e) {
    throw _TppPlanError('theme_palette plan native failure: $e');
  }
  if (code < 0) {
    throw _TppPlanError('theme_palette plan decline: $code');
  }
  return code;
}

String paletteLabel(BuildContext context, HermesPalette palette) {
  final l10n = context.l10n;
  return switch (_tppInt(
    () => rust_tpp.tppPaletteLabelCode(paletteIndex: palette.index),
  )) {
    1 => l10n.theme_palette_purple,
    2 => l10n.theme_palette_orange,
    3 => l10n.theme_palette_green,
    4 => l10n.theme_palette_blue,
    5 => l10n.theme_palette_red,
    6 => l10n.theme_palette_teal,
    7 => l10n.theme_palette_pink,
    8 => l10n.theme_palette_indigo,
    9 => l10n.theme_palette_cyan,
    _ => l10n.theme_palette_gold,
  };
}

/// Reused by Settings and the connection screen; never needs a gateway.
class ThemeAppearanceSettings extends StatelessWidget {
  const ThemeAppearanceSettings({
    required this.preferences,
    this.onChanged,
    super.key,
  });

  final SharedPreferences preferences;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ThemeModePicker(preferences: preferences, onChanged: onChanged),
        const SizedBox(height: 8),
        ThemePalettePicker(preferences: preferences, onChanged: onChanged),
      ],
    );
  }
}

/// Labeled swatches remain identifiable without color vision or a touch screen.
class ThemePalettePicker extends StatefulWidget {
  const ThemePalettePicker({
    required this.preferences,
    this.onChanged,
    super.key,
  });

  final SharedPreferences preferences;

  /// Called after the saved preference, or a failed save's rollback, settles.
  final VoidCallback? onChanged;

  @override
  State<ThemePalettePicker> createState() => _ThemePalettePickerState();
}

class _ThemePalettePickerState extends State<ThemePalettePicker> {
  Future<void> _select(HermesPalette palette) async {
    final onChanged = widget.onChanged;
    try {
      await ThemePreferenceStore(widget.preferences).savePalette(palette);
    } on _TppPlanError {
      rethrow;
    } catch (error) {
      // Plain fence in catch/finally: no plan call may strand onChanged.
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.failed(error))));
      }
    } finally {
      if (mounted) {
        setState(() {});
      }
      // The app outlives this picker and still needs the settled save/rollback.
      onChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    final selected = ThemePreferenceStore(widget.preferences).readPalette();
    return Card(
      key: const Key('theme_palette_picker'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.theme_palette,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final palette in HermesPalette.values)
                  Semantics(
                    key: Key('theme_palette_${palette.name}'),
                    label: paletteLabel(context, palette),
                    button: true,
                    selected:
                        _tppInt(
                          () => rust_tpp.tppSemanticsSelectedCode(
                            isSelected: palette == selected,
                          ),
                        ) ==
                        1,
                    onTap: () => _select(palette),
                    child: ExcludeSemantics(
                      child: SizedBox(
                        width: 104,
                        child: Material(
                          color:
                              _tppInt(
                                    () => rust_tpp.tppMaterialColorCode(
                                      isSelected: palette == selected,
                                    ),
                                  ) ==
                                  1
                              ? tokens.accentContainer
                              : tokens.raised,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: () => _select(palette),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color:
                                      _tppInt(
                                            () => rust_tpp.tppBorderColorCode(
                                              isSelected: palette == selected,
                                            ),
                                          ) ==
                                          1
                                      ? tokens.accent
                                      : tokens.border,
                                  width: _tppInt(
                                    () => rust_tpp.tppBorderWidthCode(
                                      isSelected: palette == selected,
                                    ),
                                  ).toDouble(),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: palette.seedColor,
                                      border: Border.all(
                                        color: foregroundFor(palette.seedColor),
                                      ),
                                    ),
                                    child:
                                        _tppInt(
                                              () => rust_tpp.tppCheckIconCode(
                                                isSelected: palette == selected,
                                              ),
                                            ) ==
                                            1
                                        ? Icon(
                                            Icons.check,
                                            color: foregroundFor(
                                              palette.seedColor,
                                            ),
                                            size: 22,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    paletteLabel(context, palette),
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(
                                          color:
                                              _tppInt(
                                                    () => rust_tpp
                                                        .tppLabelColorCode(
                                                          isSelected:
                                                              palette ==
                                                              selected,
                                                        ),
                                                  ) ==
                                                  1
                                              ? tokens.onAccentContainer
                                              : tokens.onSurface,
                                          fontWeight:
                                              _tppInt(
                                                    () => rust_tpp
                                                        .tppLabelWeightCode(
                                                          isSelected:
                                                              palette ==
                                                              selected,
                                                        ),
                                                  ) ==
                                                  700
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ThemeModePicker extends StatefulWidget {
  const ThemeModePicker({required this.preferences, this.onChanged, super.key});

  final SharedPreferences preferences;
  final VoidCallback? onChanged;

  @override
  State<ThemeModePicker> createState() => _ThemeModePickerState();
}

class _ThemeModePickerState extends State<ThemeModePicker> {
  Future<void> _select(ThemeMode mode) async {
    final onChanged = widget.onChanged;
    try {
      await ThemePreferenceStore(widget.preferences).saveMode(mode);
    } on _TppPlanError {
      rethrow;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.failed(error))));
      }
    } finally {
      if (mounted) {
        setState(() {});
      }
      onChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = ThemePreferenceStore(widget.preferences).readMode();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final mode in ThemeMode.values)
          ChoiceChip(
            key: Key('theme_mode_${mode.name}'),
            avatar: Icon(switch (_tppInt(
              () => rust_tpp.tppModeIconCode(modeIndex: mode.index),
            )) {
              1 => Icons.light_mode,
              2 => Icons.dark_mode,
              _ => Icons.brightness_auto,
            }, size: 18),
            label: Text(switch (_tppInt(
              () => rust_tpp.tppModeLabelCode(modeIndex: mode.index),
            )) {
              1 => context.l10n.light,
              2 => context.l10n.dark,
              _ => context.l10n.system,
            }),
            selected:
                _tppInt(
                  () => rust_tpp.tppModeSelectedCode(
                    isSelected: selected == mode,
                  ),
                ) ==
                1,
            showCheckmark: _tppInt(() => rust_tpp.tppModeCheckmarkCode()) == 1,
            onSelected: (_) => _select(mode),
          ),
      ],
    );
  }
}
