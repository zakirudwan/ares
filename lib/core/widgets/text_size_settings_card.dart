import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/text_size_preference.dart';

import 'package:hermes_android/core/l10n/l10n.dart';
import '../../src/rust/api/text_size_settings_card.dart' as rust_tss;
import '../../src/rust/frb_generated.dart' show RustLib;

int _tssInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteTss();
    return f();
  }
}

bool _tssInit = false;
void _noteTss() {
  if (!_tssInit) {
    _tssInit = true;
    RustLib.init().catchError((_) {});
  }
}

String _sizeLabel(AppLocalizations l10n, TextSizePreference preference) {
  return switch (_tssInt(
    () => rust_tss.tssLabelCode(preferenceIndex: preference.index),
    () => preference.index,
  )) {
    1 => l10n.text_size_small,
    2 => l10n.text_size_default,
    3 => l10n.text_size_large,
    4 => l10n.text_size_extra_large,
    _ => l10n.system,
  };
}

String _sizeDescription(AppLocalizations l10n, TextSizePreference preference) {
  return _tssInt(
            () => rust_tss.tssDescriptionRoute(
              followsSystem: preference.followsSystemExactly,
            ),
            () => preference.followsSystemExactly ? 0 : 1,
          ) ==
          0
      ? l10n.text_size_use_system_description
      : l10n.text_size_percent_description(
          _tssInt(
            () => rust_tss.tssPercentCount(
              multiplierMilli: (preference.multiplier * 1000).round(),
            ),
            () => (preference.multiplier * 100).round(),
          ),
        );
}

/// App-wide text-size control. It stores only the selected display preference;
/// connection, profile, and credential data never enter this namespace.
class TextSizeSettingsCard extends StatefulWidget {
  const TextSizeSettingsCard({
    required this.preferences,
    required this.onChanged,
    super.key,
  });

  final SharedPreferences preferences;
  final ValueChanged<TextSizePreference> onChanged;

  @override
  State<TextSizeSettingsCard> createState() => _TextSizeSettingsCardState();
}

class _TextSizeSettingsCardState extends State<TextSizeSettingsCard> {
  late final TextSizePreferenceStore _store;
  late TextSizePreference _preference;

  @override
  void initState() {
    super.initState();
    _store = TextSizePreferenceStore(widget.preferences);
    _preference = _store.read();
  }

  Future<void> _select(TextSizePreference preference) async {
    if (_tssInt(
          () => rust_tss.tssSelectSameRoute(
            selectedEqCurrent: preference == _preference,
          ),
          () => preference == _preference ? 1 : 0,
        ) ==
        1) {
      Navigator.of(context).pop();
      return;
    }
    await _store.save(preference);
    if (_tssInt(
          () => rust_tss.tssSelectAfterSaveRoute(mounted: mounted),
          () => mounted ? 1 : 0,
        ) !=
        1) {
      return;
    }
    setState(() => _preference = preference);
    widget.onChanged(preference);
    if (mounted &&
        _tssInt(
              () => rust_tss.tssSelectPopRoute(mounted: mounted),
              () => mounted ? 1 : 0,
            ) ==
            1) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _showPicker() {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              0,
              16,
              _tssInt(
                () => rust_tss.tssSheetPaddingBottomCode(),
                () => 16,
              ).toDouble(),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.text_size,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                SizedBox(
                  height: _tssInt(
                    () => rust_tss.tssSheetSpacingCode(),
                    () => 8,
                  ).toDouble(),
                ),
                Text(
                  context
                      .l10n
                      .explicit_choices_adjust_android_accessibility_text_size_system_leaves_it,
                ),
                SizedBox(
                  height: _tssInt(
                    () => rust_tss.tssSheetSpacingCode(),
                    () => 8,
                  ).toDouble(),
                ),
                RadioGroup<TextSizePreference>(
                  groupValue: _preference,
                  onChanged: (value) {
                    if (_tssInt(
                          () => rust_tss.tssRadioRoute(hasValue: value != null),
                          () => value != null ? 1 : 0,
                        ) ==
                        1) {
                      _select(value!);
                    }
                  },
                  child: Column(
                    children: [
                      for (final preference in TextSizePreference.values)
                        RadioListTile<TextSizePreference>(
                          value: preference,
                          title: Text(_sizeLabel(context.l10n, preference)),
                          subtitle: Text(
                            _sizeDescription(context.l10n, preference),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: context.l10n.text_size_2(
              _sizeLabel(context.l10n, _preference),
            ),
            button:
                _tssInt(() => rust_tss.tssSemanticsButtonCode(), () => 1) == 1,
            child: ExcludeSemantics(
              child: ListTile(
                leading: const Icon(Icons.format_size),
                title: Text(context.l10n.text_size),
                subtitle: Text(
                  context.l10n.text_size_label_description(
                    _sizeDescription(context.l10n, _preference),
                    _sizeLabel(context.l10n, _preference),
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: _showPicker,
              ),
            ),
          ),
          Divider(
            height: _tssInt(
              () => rust_tss.tssDividerHeightCode(),
              () => 1,
            ).toDouble(),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              _tssInt(
                () => rust_tss.tssPreviewPaddingTopCode(),
                () => 12,
              ).toDouble(),
              16,
              _tssInt(
                () => rust_tss.tssPreviewPaddingBottomCode(),
                () => 4,
              ).toDouble(),
            ),
            child: Semantics(
              label: context.l10n.text_size_preview,
              child: ExcludeSemantics(
                child: Text(
                  context.l10n.preview_label,
                  style: TextStyle(
                    fontWeight:
                        FontWeight.values[_tssInt(
                                  () => rust_tss.tssPreviewWeightCode(),
                                  () => 600,
                                ) ~/
                                100 -
                            1],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              _tssInt(
                () => rust_tss.tssBodyPaddingTopCode(),
                () => 0,
              ).toDouble(),
              16,
              _tssInt(
                () => rust_tss.tssBodyPaddingBottomCode(),
                () => 16,
              ).toDouble(),
            ),
            child: Text(
              context
                  .l10n
                  .hermes_keeps_android_accessibility_text_scaling_active,
            ),
          ),
        ],
      ),
    );
  }
}
