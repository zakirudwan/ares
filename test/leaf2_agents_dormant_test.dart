// Dormant leaf coverage for agents/bubbles foundation (cluster D).
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bubbles/agent_bubbles_protocol.dart';
import 'package:hermes_android/core/bots/agent_activity.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/ui/reply_bubbles_setting.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bubble frame round-trips and rejects malformed lines', () {
    expect(decodeBubbleFrame(encodeBubbleFrame({'a': 1})), {'a': 1});
    expect(decodeBubbleFrame('not json'), isNull);
    expect(decodeBubbleFrame(''), isNull);
    expect(BubbleMessage.fromJson({'role': 'user', 'text': 'hi'})?.isUser, isTrue);
    expect(BubbleMessage.fromJson({'role': 1}), isNull);
  });

  test('activity enum is reachable', () {
    expect(AgentActivity.values, isNotEmpty);
  });

  test('separate reply bubbles preference defaults off and persists', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(NextGenPreferences.separateReplyBubbles(prefs), isFalse);
    await NextGenPreferences.setSeparateReplyBubbles(prefs, true);
    expect(NextGenPreferences.separateReplyBubbles(prefs), isTrue);
    expect(nextGenSeparateReplyBubbles.value, isTrue);
    expect(ngSeparateReplyBubblesSettingsItem(prefs).id, 'ng.appearance.separateReplyBubbles');
  });
}
