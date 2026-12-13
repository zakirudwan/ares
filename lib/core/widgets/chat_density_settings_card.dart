import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/chat_density_preference.dart';

import 'package:hermes_android/core/l10n/l10n.dart';
import '../../src/rust/api/chat_density_settings_card.dart' as rust_cds;

final class _CdsPlanError extends StateError {
  _CdsPlanError(super.message);
}

/// Rust-only plan code validated to min..max; native failure throws
/// fail-loud, no Dart fallback.
int _cdsPlan(int Function() c, int max, {int min = 0}) {
  final int code;
  try {
    code = c();
  } on _CdsPlanError {
    rethrow;
  } catch (e) {
    throw _CdsPlanError('chat_density_settings_card.dart plan failed: $e');
  }
  if (code < min || code > max) {
    throw _CdsPlanError(
      'chat_density_settings_card.dart plan decline: $code (min $min max $max)',
    );
  }
  return code;
}

String _densityLabel(AppLocalizations l10n, ChatDensity density) {
  return switch (_cdsPlan(
    () => rust_cds.cdsLabelCode(densityIndex: density.index),
    1,
  )) {
    1 => l10n.chat_density_compact,
    _ => l10n.chat_density_comfortable,
  };
}

String _densityDescription(AppLocalizations l10n, ChatDensity density) {
  return switch (_cdsPlan(
    () => rust_cds.cdsDescriptionCode(densityIndex: density.index),
    1,
  )) {
    1 => l10n.chat_density_compact_description,
    _ => l10n.chat_density_comfortable_description,
  };
}

/// App-wide chat-density control. It stores only the selected layout
/// preference; connection, profile, and credential data never enter this
/// namespace.
class ChatDensitySettingsCard extends StatefulWidget {
  const ChatDensitySettingsCard({
    required this.preferences,
    this.testSaveDensity,
    super.key,
  });

  final SharedPreferences preferences;

  /// Lets tests hold the write open, to cover a picker dismissed mid-write.
  final Future<void> Function(ChatDensity density)? testSaveDensity;

  @override
  State<ChatDensitySettingsCard> createState() =>
      _ChatDensitySettingsCardState();
}

class _ChatDensitySettingsCardState extends State<ChatDensitySettingsCard> {
  late final ChatDensityStore _store;
  late ChatDensity _density;

  @override
  void initState() {
    super.initState();
    _store = ChatDensityStore(widget.preferences);
    _density = ChatDensity.fromStorage(
      widget.preferences.getString(ChatDensity.preferenceKey),
    );
    // A restore can rewrite the preference while this card is mounted, and a
    // rebuild does not rerun initState, so follow the broadcast as well.
    chatDensitySelection.addListener(_handleSelectionChanged);
  }

  @override
  void dispose() {
    chatDensitySelection.removeListener(_handleSelectionChanged);
    super.dispose();
  }

  void _handleSelectionChanged() {
    final density = chatDensitySelection.value;
    if (_cdsPlan(
          () => rust_cds.cdsHandleSelectionRoute(
            mounted: mounted,
            eqCurrent: density == _density,
          ),
          2,
        ) !=
        2) {
      return;
    }
    setState(() => _density = density);
  }

  Future<void> _save(ChatDensity density) {
    final override = widget.testSaveDensity;
    return _cdsPlan(
              () => rust_cds.cdsSaveRoute(hasOverride: override != null),
              1,
            ) ==
            1
        ? override!(density)
        : _store.save(density);
  }

  /// [sheetContext] belongs to the picker, not to this card: the write is
  /// asynchronous and the user can dismiss the picker while it is in flight, in
  /// which case popping through the Settings route would close Settings itself.
  Future<void> _select(BuildContext sheetContext, ChatDensity density) async {
    final navigator = Navigator.of(sheetContext);
    final route = ModalRoute.of(sheetContext);
    if (_cdsPlan(
          () => rust_cds.cdsSelectSaveRoute(eqCurrent: density == _density),
          1,
        ) ==
        1) {
      await _save(density);
      if (_cdsPlan(
            () => rust_cds.cdsSelectAfterSaveRoute(mounted: mounted),
            1,
          ) !=
          1) {
        return;
      }
      setState(() => _density = density);
    }
    if (_cdsPlan(
          () => rust_cds.cdsSelectPopRoute(
            routeNull: route == null,
            isActive: route?.isActive ?? false,
            isCurrent: route?.isCurrent ?? false,
          ),
          1,
        ) !=
        1) {
      return;
    }
    navigator.pop();
  }

  Future<void> _showPicker() {
    bool saving = false;
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle:
          _cdsPlan(() => rust_cds.cdsShowDragHandleCode(), 1, min: 1) == 1,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                _cdsPlan(
                  () => rust_cds.cdsSheetPaddingBottomCode(),
                  16,
                  min: 16,
                ).toDouble(),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.l10n.chat_density,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  SizedBox(
                    height: _cdsPlan(
                      () => rust_cds.cdsSheetSpacingCode(),
                      8,
                      min: 8,
                    ).toDouble(),
                  ),
                  Text(
                    context
                        .l10n
                        .compact_removes_the_you_and_hermes_labels_and_trims_bubble_padding_spacing_and_side_margins,
                  ),
                  SizedBox(
                    height: _cdsPlan(
                      () => rust_cds.cdsSheetSpacingCode(),
                      8,
                      min: 8,
                    ).toDouble(),
                  ),
                  RadioGroup<ChatDensity>(
                    groupValue: _density,
                    onChanged: (value) {
                      if (_cdsPlan(
                            () => rust_cds.cdsRadioRoute(
                              hasValue: value != null,
                              saving: saving,
                            ),
                            1,
                          ) !=
                          1) {
                        return;
                      }
                      if (_cdsPlan(
                            () => rust_cds.cdsRadioSavingRoute(
                              eqCurrent: value == _density,
                            ),
                            1,
                          ) ==
                          1) {
                        setSheetState(() => saving = true);
                      }
                      _select(sheetContext, value!).whenComplete(() {
                        if (sheetContext.mounted &&
                            ModalRoute.of(sheetContext)?.isCurrent == true) {
                          // fence plain: whenComplete cleanup tidak plan-gated
                          setSheetState(() => saving = false);
                        }
                      });
                    },
                    child: Column(
                      children: [
                        for (final density in ChatDensity.values)
                          RadioListTile<ChatDensity>(
                            value: density,
                            enabled:
                                _cdsPlan(
                                  () => rust_cds.cdsRadioEnabledRoute(
                                    saving: saving,
                                  ),
                                  1,
                                ) ==
                                1,
                            title: Text(_densityLabel(context.l10n, density)),
                            subtitle: Text(
                              _densityDescription(context.l10n, density),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Semantics(
        label: context.l10n.chat_density_2(
          _densityLabel(context.l10n, _density),
        ),
        button:
            _cdsPlan(() => rust_cds.cdsSemanticsButtonCode(), 1, min: 1) == 1,
        onTap: _showPicker,
        child: ExcludeSemantics(
          child: ListTile(
            leading: const Icon(Icons.view_agenda_outlined),
            title: Text(context.l10n.chat_density),
            subtitle: Text(
              context.l10n.chat_density_label_description(
                _densityDescription(context.l10n, _density),
                _densityLabel(context.l10n, _density),
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _showPicker,
          ),
        ),
      ),
    );
  }
}
