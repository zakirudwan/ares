// Client presentation fixtures only; no live Room send or gateway is involved.
// Adapted for Hermes Prime: widget cases needing the upstream room fixture
// (rooms/roomOverride) and artifacts/ request file are trimmed; the pure
// localized-explanation cases are kept verbatim.
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/l10n/room_send_l10n.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _unsafe =
    'private https://secret.invalid/token=abc\u001b[31m traceback';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final locale in AppLocalizations.supportedLocales) {
    test(
      'safe Room explanations and typed RPC placeholders in $locale',
      () async {
        final l = await AppLocalizations.delegate.load(locale);
        for (final (code, reason, expected) in <(int, String?, String)>[
          (-32601, null, l.ng_room_send_unsupported),
          (401, null, l.ng_room_send_denied),
          (403, null, l.ng_room_send_denied),
          (5124, null, l.ng_room_send_owner_unreachable),
          (4123, 'permission_denied', l.ng_room_send_worker_unavailable),
          (
            999,
            'runtime_coordination_required',
            l.ng_room_send_runtime_required,
          ),
          (999, 'permission_denied', l.ng_room_send_account_denied),
          (999, 'profile_mismatch', l.ng_room_send_account_denied),
          (999, 'pending_approval', l.ng_room_send_approval_pending),
          (999, 'room_approval_pending', l.ng_room_send_approval_pending),
          (999, 'room_not_found', l.ng_room_send_room_missing),
          (999, _unsafe, l.ng_room_send_unconfirmed),
        ]) {
          expect(localizedRoomSendExplanation(l, code, reason), expected);
        }
        for (final admitted in <bool?>[false, null, true]) {
          final failure = RoomSendFailurePresentation(
            code: 4123,
            reason: _unsafe,
            admitted: admitted,
          );
          final text = failure.localize(l);
          expect(text, contains('4123'));
          expect(
            text,
            contains(
              admitted == false
                  ? l.ng_room_send_not_admitted
                  : l.ng_room_send_unknown_kept,
            ),
          );
          expect(text, isNot(contains('secret.invalid')));
          expect(text, isNot(contains('token=')));
          expect(text, isNot(contains('\u001b')));
          expect(text, isNot(contains('traceback')));
        }
      },
    );
  }

}
