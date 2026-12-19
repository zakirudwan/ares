// Dormant-adopt adaptation: upstream v5.5.2 nextgen_transcript_follow_test
// drives the wired NgChatView (reply-start hold, scrubber, setting switch).
// That chat_view wiring is absent in this fork, so those cases are skipped
// here; the leaf state machine itself is covered directly below.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/nextgen/ui/transcript_follow.dart';

void main() {
  test('follow state: read/resume/reset/startReply transitions', () {
    final follow = NgTranscriptFollow();
    addTearDown(follow.dispose);
    expect(follow.following, isTrue);
    follow.read();
    expect(follow.following, isFalse);
    follow.resume();
    expect(follow.following, isTrue);
    follow.read();
    follow.reset();
    expect(follow.following, isTrue);
    follow.read();
    follow.startReply(ScrollController());
    expect(follow.following, isTrue);
    expect(follow.awayFromLatest.value, isFalse);
  });

  testWidgets('jump-to-latest button is a 48dp labelled target', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NgJumpToLatestButton(away: ValueNotifier(true), label: 'Jump to latest', onPressed: () => taps++),
        ),
      ),
    );
    final button = find.byType(NgJumpToLatestButton);
    expect(button, findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('ng-jump-to-latest'))).height, greaterThanOrEqualTo(48));
    expect(find.byTooltip('Jump to latest'), findsOneWidget);
    await tester.tap(button);
    expect(taps, 1);
  });
}
