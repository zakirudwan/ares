import 'package:flutter/material.dart';

import '../controllers/hands_free_conversation_controller.dart';
import '../l10n/l10n.dart';

import '../../src/rust/api/hands_free_voice_controls.dart' as rust_hfvc;
import '../../src/rust/frb_generated.dart' show RustLib;

int _hfvcInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteHfvc();
    return f();
  }
}

bool _hfvcInit = false;
void _noteHfvc() {
  if (!_hfvcInit) {
    _hfvcInit = true;
    RustLib.init().catchError((_) {});
  }
}

class HandsFreeVoiceControls extends StatelessWidget {
  const HandsFreeVoiceControls({
    super.key,
    required this.controller,
    required this.onStart,
    required this.onStop,
    required this.followupTimeout,
    required this.onFollowupChanged,
  });
  final HandsFreeConversationController controller;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final Duration followupTimeout;
  final ValueChanged<int> onFollowupChanged;

  String _status(BuildContext context) {
    final code = _hfvcInt(
      () => rust_hfvc.hfvcStatusCode(
        stateIndex: controller.state.index,
        ready: controller.ready,
        setupComplete: controller.permissionSetupComplete,
      ),
      () => switch (controller.state) {
        HandsFreeState.idle => controller.permissionSetupComplete ? 0 : 1,
        HandsFreeState.listening => controller.ready ? 2 : 3,
        HandsFreeState.recording => controller.ready ? 4 : 3,
        HandsFreeState.waiting => 5,
        HandsFreeState.speaking => 6,
        HandsFreeState.followup => controller.ready ? 7 : 3,
        HandsFreeState.error => 8,
      },
    );
    return switch (code) {
      0 => context.l10n.hands_free_setup_complete,
      1 => context.l10n.hands_free_title,
      2 => context.l10n.hands_free_listening,
      4 => context.l10n.hands_free_recording,
      5 => context.l10n.hands_free_waiting,
      6 => context.l10n.hands_free_speaking,
      7 => context.l10n.hands_free_followup(followupTimeout.inSeconds),
      8 => context.l10n.hands_free_error,
      _ => context.l10n.hands_free_preparing,
    };
  }

  @override
  Widget build(BuildContext context) {
    final activeCode = _hfvcInt(
      () => rust_hfvc.hfvcActiveCode(
        active: controller.active,
        stateIndex: controller.state.index,
      ),
      () => (controller.active || controller.state == HandsFreeState.error)
          ? 1
          : 0,
    );
    final active = activeCode == 1;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _hfvcInt(
          () => rust_hfvc.hfvcLayoutCode(kind: 0),
          () => 4,
        ).toDouble(),
        vertical: _hfvcInt(
          () => rust_hfvc.hfvcLayoutCode(kind: 0),
          () => 4,
        ).toDouble(),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(_status(context), key: const Key('hands-free-state')),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (active)
                TextButton.icon(
                  key: const Key('hands-free-stop'),
                  onPressed: onStop,
                  icon: const Icon(Icons.stop),
                  label: Text(context.l10n.hands_free_stop),
                )
              else
                TextButton(
                  key: const Key('hands-free-start'),
                  onPressed:
                      _hfvcInt(
                            () => rust_hfvc.hfvcStartEnabledCode(
                              starting: controller.starting,
                            ),
                            () => controller.starting ? 0 : 1,
                          ) ==
                          1
                      ? onStart
                      : null,
                  child: Text(context.l10n.hands_free_start),
                ),
              IconButton(
                key: const Key('hands-free-info'),
                tooltip: context.l10n.hands_free_setup,
                onPressed: () => _settings(context),
                icon: const Icon(Icons.info_outline),
              ),
            ],
          ),
          if (_hfvcInt(
                () => rust_hfvc.hfvcPreviewCode(
                  previewIsNotEmpty: controller.preview.isNotEmpty,
                ),
                () => controller.preview.isNotEmpty ? 1 : 0,
              ) ==
              1)
            Semantics(
              liveRegion: true,
              child: Text(
                context.l10n.hands_free_preview(controller.preview),
                key: const Key('hands-free-preview'),
                maxLines: _hfvcInt(
                  () => rust_hfvc.hfvcLayoutCode(kind: 2),
                  () => 2,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (_hfvcInt(
                () => rust_hfvc.hfvcDisclosureCode(activeCode: activeCode),
                () => active ? 0 : 1,
              ) ==
              1)
            Text(
              context.l10n.hands_free_short_disclosure,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (_hfvcInt(
                () => rust_hfvc.hfvcErrorActionCode(
                  stateIndex: controller.state.index,
                ),
                () => controller.state == HandsFreeState.error ? 1 : 0,
              ) ==
              1)
            Text(
              context.l10n.hands_free_error_action,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Future<void> _settings(BuildContext context) async {
    final selected = await showHandsFreeSetup(
      context,
      followupTimeout: followupTimeout,
      confirmStart: false,
    );
    if (_hfvcInt(
          () => rust_hfvc.hfvcSettingsSelectedCode(
            selectedIsNull: selected == null,
          ),
          () => selected == null ? 0 : 1,
        ) ==
        1) {
      onFollowupChanged(selected!);
    }
  }
}

/// A setup modal cannot start capture. It returns only the user's explicit
/// preference/Start intent to the still-current owning chat.
Future<int?> showHandsFreeSetup(
  BuildContext context, {
  required Duration followupTimeout,
  bool confirmStart = true,
}) {
  var seconds = followupTimeout.inSeconds;
  return showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(context.l10n.hands_free_setup),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.hands_free_disclosure),
              SizedBox(
                height: _hfvcInt(
                  () => rust_hfvc.hfvcLayoutCode(kind: 1),
                  () => 12,
                ).toDouble(),
              ),
              Text(context.l10n.hands_free_ready_cue),
              SizedBox(
                height: _hfvcInt(
                  () => rust_hfvc.hfvcLayoutCode(kind: 1),
                  () => 12,
                ).toDouble(),
              ),
              Text(context.l10n.hands_free_timing_limit),
              SizedBox(
                height: _hfvcInt(
                  () => rust_hfvc.hfvcLayoutCode(kind: 1),
                  () => 12,
                ).toDouble(),
              ),
              Text(
                _hfvcInt(
                          () =>
                              rust_hfvc.hfvcFollowupLabelCode(seconds: seconds),
                          () => seconds == 0 ? 0 : 1,
                        ) ==
                        0
                    ? context.l10n.hands_free_followup_off
                    : context.l10n.hands_free_followup(seconds),
              ),
              Slider(
                value: seconds.toDouble(),
                min: _hfvcInt(
                  () => rust_hfvc.hfvcSliderCode(kind: 0),
                  () => 0,
                ).toDouble(),
                max: _hfvcInt(
                  () => rust_hfvc.hfvcSliderCode(kind: 1),
                  () => 30,
                ).toDouble(),
                divisions: _hfvcInt(
                  () => rust_hfvc.hfvcSliderCode(kind: 2),
                  () => 30,
                ),
                label: context.l10n.hands_free_followup(seconds),
                onChanged: (value) => setState(
                  () => seconds = _hfvcInt(
                    () =>
                        rust_hfvc.hfvcSecondsCode(roundedValue: value.round()),
                    () => value.round(),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (_hfvcInt(
                () =>
                    rust_hfvc.hfvcConfirmLabelCode(confirmStart: confirmStart),
                () => confirmStart ? 0 : 1,
              ) ==
              0)
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l10n.cancel),
            ),
          TextButton(
            key: const Key('hands-free-confirm-start'),
            onPressed: () => Navigator.pop(context, seconds),
            child: Text(
              _hfvcInt(
                        () => rust_hfvc.hfvcConfirmLabelCode(
                          confirmStart: confirmStart,
                        ),
                        () => confirmStart ? 0 : 1,
                      ) ==
                      0
                  ? context.l10n.hands_free_start
                  : context.l10n.save,
            ),
          ),
        ],
      ),
    ),
  );
}
