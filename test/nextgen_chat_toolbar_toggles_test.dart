import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/nextgen/chat_toolbar_selection.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/pump_chat_updates.dart';




void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockChatImageRecovery);

  test(
    'defaults: customisable on and title shown when nothing is stored',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(NextGenPreferences.chatToolbarCustomisable(prefs), isTrue);
      expect(NextGenPreferences.chatToolbarShowTitle(prefs), isTrue);
      final model = NgChatToolbarSelection(prefs);
      expect(model.customisable, isTrue);
      expect(model.showTitle, isTrue);
      expect(model.effective, isEmpty);
      expect(model.reservedTitleWidth, NgChatToolbarSelection.titleReserve);
    },
  );

  test('stored switches are read back by a fresh model (restart)', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final model = NgChatToolbarSelection(prefs);
    expect(await model.setCustomisable(false), isTrue);
    expect(await model.setShowTitle(false), isTrue);
    expect(prefs.getBool(NextGenPreferences.chatToolbarCustomisableKey), false);
    expect(prefs.getBool(NextGenPreferences.chatToolbarShowTitleKey), false);
    final reloaded = NgChatToolbarSelection(prefs);
    expect(reloaded.customisable, isFalse);
    expect(reloaded.showTitle, isFalse);
    expect(reloaded.effective, NgChatToolbarAction.ordered.toSet());
    expect(reloaded.reservedTitleWidth, 0);
  });

  test(
    'turning customisation off keeps the user selection for later',
    () async {
      SharedPreferences.setMockInitialValues({
        NextGenPreferences.chatToolbarActionsKey: ['history'],
      });
      final prefs = await SharedPreferences.getInstance();
      final model = NgChatToolbarSelection(prefs);
      await model.setCustomisable(false);
      expect(model.effective, NgChatToolbarAction.ordered.toSet());
      await model.setCustomisable(true);
      expect(model.effective, {'history'});
      expect(prefs.getStringList(NextGenPreferences.chatToolbarActionsKey), [
        'history',
      ]);
    },
  );
}
