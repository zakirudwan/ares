// Contract coverage for the dormant Ares v5.5.0 leaf modules ported
// without callers (user_question, silent_reply pure predicates,
// phone_models, composer_whole_rows) plus SendOnEnter.canSend.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/composer/user_question.dart';
import 'package:hermes_android/core/services/desktop_local_runtime/phone_models.dart';
import 'package:hermes_android/core/widgets/composer_whole_rows.dart';
import 'package:hermes_android/core/widgets/desktop_shortcuts.dart';
import 'package:hermes_android/nextgen/data/silent_reply.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('messageAsksTheUser', () {
    test('question to reader / decision phrases count', () {
      expect(messageAsksTheUser('Can you check the build?'), isTrue);
      expect(messageAsksTheUser('Should I ship this?'), isTrue);
      expect(messageAsksTheUser('Waiting on you.'), isTrue);
      expect(messageAsksTheUser('Your call.'), isTrue);
      expect(messageAsksTheUser('I need your approval.'), isTrue);
    });
    test('agent-tagged, code, and no-action do not count', () {
      expect(messageAsksTheUser('@ares can you check the build?'), isFalse);
      expect(messageAsksTheUser('See `can you?` in the sample.'), isFalse);
      expect(messageAsksTheUser('I made the decision for you.'), isFalse);
      expect(messageAsksTheUser('No action needed from you.'), isFalse);
      expect(messageAsksTheUser('Your call stack overflowed.'), isFalse);
      expect(messageAsksTheUser('The build is ready.'), isFalse);
    });
  });

  group('[SILENT] pure predicates', () {
    test('exact token only, trimmed, length-capped', () {
      expect(ngIsSilentText('[SILENT]'), isTrue);
      expect(ngIsSilentText('  [SILENT]\n'), isTrue);
      expect(ngIsSilentText('[SILENT] done'), isFalse);
      expect(ngIsSilentText('[silent]'), isFalse);
      expect(ngIsSilentText(''), isFalse);
    });
    test('streaming prefix hidden only while open', () {
      expect(ngIsSilentStreamingText('[SIL', open: true), isTrue);
      expect(ngIsSilentStreamingText('[SIL', open: false), isFalse);
      expect(ngIsSilentStreamingText('[SILENT]', open: false), isTrue);
      expect(ngIsSilentStreamingText('hello', open: true), isFalse);
      expect(ngIsSilentStreamingText('', open: true), isFalse);
    });
  });

  group('phoneLocalModels catalogue', () {
    test('five pinned models, unique ids, sane fields', () {
      expect(phoneLocalModels, hasLength(5));
      expect(phoneLocalModels.map((m) => m.id).toSet(), hasLength(5));
      for (final m in phoneLocalModels) {
        expect(m.bytes, greaterThan(0));
        expect(m.filename, endsWith('.gguf'));
        expect(m.repo, contains('/'));
        expect(m.license, isNotEmpty);
      }
      expect(phoneLocalModels.first.id, 'qwen3-0.6b-q8_0');
      expect(phoneLocalModels.first.bytes, 639446688);
      expect(phoneLocalModels.first.matchesStaged('Qwen3-0.6B-Q8_0'), isTrue);
      expect(phoneLocalModels.first.matchesStaged('other'), isFalse);
    });
  });

  group('ComposerWholeRows', () {
    Future<RenderComposerWholeRows> pumpRows(
      WidgetTester tester,
      double maxHeight,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: ComposerWholeRows(
                key: const ValueKey('rows'),
                maxHeight: maxHeight,
                children: const [
                  SizedBox(height: 40, child: Text('row-a')),
                  SizedBox(height: 40, child: Text('row-b')),
                  SizedBox(height: 40, child: Text('row-c')),
                ],
              ),
            ),
          ),
        ),
      );
      return tester.renderObject<RenderComposerWholeRows>(
        find.byKey(const ValueKey('rows')),
      );
    }

    testWidgets('only whole leading rows shown', (tester) async {
      var rows = await pumpRows(tester, 1000);
      expect(rows.shownRows, 3);
      rows = await pumpRows(tester, 79);
      expect(rows.shownRows, 1);
      expect(find.text('row-b').hitTestable(), findsNothing);
      rows = await pumpRows(tester, 80);
      expect(rows.shownRows, 2);
      rows = await pumpRows(tester, 39);
      expect(rows.shownRows, 0);
      expect(rows.size.height, 0);
    });
  });

  group('SendOnEnter.canSend + enterInsertsNewline', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      enterInsertsNewline.value = false;
    });
    tearDown(() => enterInsertsNewline.value = false);

    testWidgets(
      'canSend false blocks Enter, true allows',
      (tester) async {
        var sends = 0;
        var allowed = false;
        await tester.pumpWidget(
          MaterialApp(
            home: SendOnEnter(
              onSend: () => sends++,
              canSend: () => allowed,
              child: const Focus(autofocus: true, child: SizedBox()),
            ),
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(sends, 0);
        allowed = true;
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(sends, 1);
      },
      variant: TargetPlatformVariant({TargetPlatform.linux}),
    );

    testWidgets(
      'enterInsertsNewline: plain Enter no, Ctrl+Enter yes',
      (tester) async {
        var sends = 0;
        enterInsertsNewline.value = true;
        await tester.pumpWidget(
          MaterialApp(
            home: SendOnEnter(
              onSend: () => sends++,
              child: const Focus(autofocus: true, child: SizedBox()),
            ),
          ),
        );
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(sends, 0);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(sends, 1);
      },
      variant: TargetPlatformVariant({TargetPlatform.linux}),
    );

    test('pref round-trip through SharedPreferences', () async {
      final prefs = await SharedPreferences.getInstance();
      loadEnterKeyPreference(prefs);
      expect(enterInsertsNewline.value, isFalse);
      await setEnterInsertsNewline(prefs, true);
      expect(prefs.getBool(enterInsertsNewlinePrefKey), isTrue);
      await setEnterInsertsNewline(prefs, false);
      expect(prefs.getBool(enterInsertsNewlinePrefKey), isNull);
    });
  });
}
