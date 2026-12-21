// Integrate13 picker tap + non-ASCII rune tests for the dormant
// pantheon_picker leaf: a name/title with emoji, CJK and RTL text
// must render without overflow/split-surrogate errors, god/tone
// taps must select, and Save must return the chosen look.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/pantheon.dart';
import 'package:hermes_android/core/bots/pantheon_picker.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';

void main() {
  testWidgets('picker sheet: non-ASCII name/title, tap god+tone, save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    PantheonChoice? result;
    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () async {
                result = await showPantheonPicker(
                  context,
                  name: '小助手 🤖 مرحبا',
                  title: 'Penolong éè — 日本語テスト 🎉',
                  initial: PantheonLook(god: pantheonGods.first.id),
                );
                completed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('小助手 🤖 مرحبا'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final second = pantheonGods[1];
    await tester.ensureVisible(
      find.byKey(ValueKey('pantheon-god-${second.id}')),
    );
    await tester.tap(find.byKey(ValueKey('pantheon-god-${second.id}')));
    await tester.pump();
    await tester.ensureVisible(
      find.byKey(const ValueKey('pantheon-tone-mono')),
    );
    await tester.tap(find.byKey(const ValueKey('pantheon-tone-mono')));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('pantheon-save')));
    await tester.pumpAndSettle();
    expect(completed, isTrue);
    expect(result?.look.god, second.id);
    expect(result?.look.tone, 'mono');
    expect(result?.publish, isTrue);
  });

  testWidgets('PantheonField tap reports look, emoji title no overflow', (
    tester,
  ) async {
    PantheonLook? changed;
    await tester.pumpWidget(
      MaterialApp(
        theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PantheonField(
              look: PantheonLook(god: pantheonGods.first.id),
              title: '🎉🎉🎉 judul panjang dengan émoji dan 日本語',
              onChanged: (look) => changed = look,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final third = pantheonGods[2];
    await tester.ensureVisible(
      find.byKey(ValueKey('pantheon-god-${third.id}')),
    );
    await tester.tap(find.byKey(ValueKey('pantheon-god-${third.id}')));
    await tester.pump();
    expect(changed?.god, third.id);
    expect(tester.takeException(), isNull);
  });
}
