import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'petdex.dart';
import 'presentation_scope.dart';
import 'radio.dart';
import 'transcript_reading.dart';
import '../../src/rust/api/chrome_preparer.dart' as rust_cp;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud.
final class PresentationChromePlanError extends StateError {
  PresentationChromePlanError(super.message);
}

int _chromePlan(bool host, bool pet, bool radio, bool compact, bool unread) {
  final want =
      ((radio && !compact) ? 1 : 0) | (pet ? 2 : 0) | (pet && unread ? 4 : 0);
  final int plan;
  try {
    plan = rust_cp.chromePlan(
      hasHost: host,
      pet: pet,
      radio: radio,
      compact: compact,
      unread: unread,
    );
  } catch (err) {
    throw PresentationChromePlanError('chrome plan failed: $err');
  }
  if (!host ? plan != 0 : plan != want) {
    throw PresentationChromePlanError('chrome plan mismatch: $plan');
  }
  return plan;
}

/// Status-bar companion and radio. Both stay absent until the reader opts in,
/// so existing chrome is unchanged for a fresh install.
///
/// On a narrow pane ([compact]) the radio's controls are not drawn here: the
/// chat's "More chat tools" menu offers them through [radioToolItem] instead,
/// and the companion stays as a single status icon.
class PresentationChrome extends StatelessWidget {
  const PresentationChrome({
    super.key,
    this.activity = PetActivity.idle,
    this.unread = false,
    this.onCompose,
    this.compact = false,
  });

  final PetActivity activity;
  final bool unread;
  final VoidCallback? onCompose;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final host = PresentationScope.maybeOf(context);
    if (host == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([host.pet, host.radio, host.reading]),
      builder: (context, _) {
        final pet = host.pet.enabled;
        final plan = _chromePlan(
          true,
          pet,
          host.radio.enabled,
          compact,
          unread,
        );
        if (plan == 0) return const SizedBox.shrink();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (plan & 1 != 0) AresRadioBar(radio: host.radio),
            if (plan & 2 != 0)
              PetCompanion.compact(
                controller: host.pet,
                activity: activity,
                anyUnread: unread,
                onCompose: onCompose,
              ),
            if (plan & 2 != 0) CelebrationHearts(play: unread),
          ],
        );
      },
    );
  }
}

/// Notifies when the radio is switched on or off, so a narrow pane can add or
/// drop its tools-menu entry.
Listenable presentationToolsListenable(BuildContext context) =>
    Listenable.merge([PresentationScope.maybeOf(context)?.radioEnabled]);

/// The radio, when a narrow pane's tools menu should offer it.
AresRadio? compactRadioTool(BuildContext context) {
  final radio = PresentationScope.maybeOf(context)?.radio;
  final want = (radio != null && radio.enabled) ? 1 : 0;
  final int code;
  try {
    code = rust_cp.chromeCompactRadioCode(
      hasRadio: radio != null,
      enabled: radio?.enabled ?? false,
    );
  } catch (err) {
    throw PresentationChromePlanError('compact radio plan failed: $err');
  }
  if (code != want) {
    throw PresentationChromePlanError('compact radio mismatch: $code');
  }
  return code == 1 ? radio : null;
}

/// Menu value of [radioToolItem].
const radioToolValue = 'presentation-radio';

/// The "Radio" entry of a narrow pane's "More chat tools" menu. Choosing it
/// opens the radio sheet with the station, play and next controls.
PopupMenuItem<String> radioToolItem(BuildContext context) => PopupMenuItem(
  value: radioToolValue,
  child: ListTile(
    leading: const Icon(Icons.radio_outlined),
    title: Text(context.sharedL10n.appearance_radio),
  ),
);
