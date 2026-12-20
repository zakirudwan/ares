// A11y P1 (integrate10, REVISE): icon buttons named, switches
// merged with their visible name, text fields named once.
//
// Review findings this pins down:
// - Settings background switch: the outer MergeSemantics already
//   put title + subtitle on the switch node; an added inner
//   MergeSemantics/Semantics(label: title) split the subtitle off
//   and duplicated the title. The old merge is restored.
// - Git pin switch: visible "Pin lane" text merged onto the
//   switch; a separate Semantics label beside the same text read
//   it twice.
// - Vault + setup-beat fields: Semantics(label: X) around a
//   TextField whose hintText is also X puts X on the node label
//   twice (the hint feeds the label), empty and filled alike.
//   labelText names the field once; on setup-beat it also makes
//   the field node 48dp tall without merging Continue into it.
// - The IconButton source pin must cover the .filled/.filledTonal
//   (and .outlined/.tonal) variants, not only IconButton(, and
//   must not exempt a button just for containing `label:` (the
//   _semanticIconButton call sites are not Material IconButtons).
//
// WCAG 4.1.2 name/role/value, 3.3.2 labels, 2.5.8/2.5.5 target
// size (accessibility skill: icon buttons and form inputs need
// programmatic names, read once).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/capabilities/capability_pages.dart';
import 'package:hermes_android/core/render/setup_beat.dart';
import 'package:hermes_android/l10n/app_localizations.dart';

String _read(String path) => File(path).readAsStringSync();

/// Argument-list text of every Material IconButton constructor in
/// [source] — plain and .filled/.filledTonal/.outlined/.tonal —
/// balanced parens, capped so a parse slip cannot run away.
/// Word-boundary anchored so `_semanticIconButton(` call sites and
/// `IconButton.styleFrom(` do not count as buttons.
List<String> _iconButtonArgs(String source) {
  final pattern = RegExp(
    r'(?<![A-Za-z0-9_])IconButton(?:\.(?:filled|filledTonal|outlined|tonal))?\s*\(',
  );
  final out = <String>[];
  for (final match in pattern.allMatches(source)) {
    var depth = 0;
    var end = match.end - 1;
    while (end < source.length && end - match.start < 6000) {
      final ch = source[end];
      if (ch == '(') depth++;
      if (ch == ')') {
        depth--;
        if (depth == 0) break;
      }
      end++;
    }
    out.add(source.substring(match.start, end));
  }
  return out;
}

/// The (single) text-field node in the real semantics tree.
/// `tester.getSemantics(field)` returns an ancestor container for
/// a labelText field, so walk the tree for the field node itself.
SemanticsNode _textFieldNode(WidgetTester tester) {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  final found = <SemanticsNode>[];
  void walk(SemanticsNode node) {
    if (node.flagsCollection.isTextField) found.add(node);
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(root);
  expect(found, hasLength(1), reason: 'exactly one text-field node');
  return found.single;
}

void main() {
  group('source pins', () {
    test('every IconButton variant in lib carries a tooltip', () {
      final offenders = <String>[];
      var plain = 0;
      var variants = 0;
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.contains('lib/l10n/') ||
            entity.path.contains('lib/src/rust/')) {
          continue;
        }
        for (final args in _iconButtonArgs(entity.readAsStringSync())) {
          if (args.startsWith('IconButton(')) {
            plain++;
          } else {
            variants++;
          }
          if (!args.contains('tooltip:')) {
            offenders.add('${entity.path}: ${args.split('\n').first}');
          }
        }
      }
      expect(offenders, <String>[]);
      // The pin really reaches both shapes; a parser regression
      // that stopped matching variants would show up here.
      expect(plain, greaterThan(100));
      expect(variants, greaterThan(5));
    });

    test('the three P1 tooltips use existing l10n', () {
      expect(
        _read('lib/core/screens/cron_screen.dart'),
        contains('tooltip: context.l10n.refresh'),
      );
      expect(
        _read('lib/core/screens/skills_screen.dart'),
        contains('tooltip: context.l10n.refresh'),
      );
      expect(
        _read('lib/core/screens/files_screen.dart'),
        contains(
          'tooltip: MaterialLocalizations.of(context).backButtonTooltip',
        ),
      );
    });

    test('git pin switch merges its visible label, read once', () {
      final git = _read('lib/core/widgets/git_review_pane.dart');
      // The pin-lane string is named exactly once in the file: the
      // visible Text that MergeSemantics puts on the switch node.
      // A second occurrence would be a duplicating Semantics label.
      expect(
        'release_core_git_review_pane_pin_lane'.allMatches(git),
        hasLength(1),
      );
      final merge = git.indexOf('MergeSemantics(');
      final text = git.indexOf('release_core_git_review_pane_pin_lane');
      final switchAt = git.indexOf("Key('git-follow-pin')");
      expect(merge, greaterThan(0));
      expect(text, greaterThan(merge));
      expect(switchAt, greaterThan(text));
    });

    test('settings background switch keeps the old outer merge', () {
      final settings = _read('lib/nextgen/ui/settings_page.dart');
      final start = settings.indexOf("'ng-settings-local-background'");
      final switchAt = settings.indexOf(
        "'ng-settings-local-background-switch'",
      );
      expect(start, greaterThan(0));
      expect(switchAt, greaterThan(start));
      final segment = settings.substring(start, switchAt);
      // One merge for the whole row, title and subtitle inside it,
      // and no inner label duplicating the title.
      expect('MergeSemantics('.allMatches(segment), hasLength(1));
      expect(segment, contains('ngL.ng_local_background_title'));
      expect(segment, contains('ngL.ng_local_background_subtitle'));
      expect(segment, isNot(contains('label: ngL.ng_local_background')));
      expect(
        segment.indexOf('MergeSemantics('),
        lessThan(segment.indexOf('ngL.ng_local_background_title')),
      );
    });

    test('TextFields are named once: labelText, no hint duplicate', () {
      final capability = _read('lib/core/capabilities/capability_pages.dart');
      expect(
        capability,
        contains('labelText: context.sharedL10n.rel_ops_cap_master_password'),
      );
      expect(
        capability,
        isNot(
          contains('hintText: context.sharedL10n.rel_ops_cap_master_password'),
        ),
      );
      expect(
        capability,
        isNot(
          contains('label: context.sharedL10n.rel_ops_cap_master_password'),
        ),
      );
      // Skill editor: no hint/labelText to duplicate, so the
      // Semantics label is the single name on the field node.
      expect(
        capability,
        contains(
          'label: context.sharedL10n.rel_ops_cap_edit_skill(skill.name)',
        ),
      );
      final setup = _read('lib/core/render/setup_beat.dart');
      expect(setup, contains('labelText: l.setup_beat_name_hint'));
      expect(setup, isNot(contains('hintText: l.setup_beat_name_hint')));
      expect(setup, isNot(contains('label: l.setup_beat_name_hint')));
    });
  });

  group('real sites: semantics rect + label, empty and filled', () {
    testWidgets('setup-beat name field: 48dp node, label once, '
        'Continue its own node', (tester) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SetupBeatCard(
              request: const SetupBeatRequest(
                requestId: 'name-1',
                beat: SetupBeatKind.name,
                question: 'What should I call you?',
              ),
              onAnswer: (_) async => SetupBeatSend.sent,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final field = find.byKey(const Key('setup-beat-name'));
      final continueButton = find.byKey(const Key('setup-beat-name-continue'));
      expect(field, findsOneWidget);
      expect(continueButton, findsOneWidget);

      void checkField(String value) {
        final node = _textFieldNode(tester);
        // Exact label: the hint string once, not twice, and the
        // Continue button is not swallowed into the field node.
        expect(node.label, 'What should Hermes call you?');
        expect(node.value, value);
        expect(node.flagsCollection.isTextField, isTrue);
        expect(node.rect.height, greaterThanOrEqualTo(48));
        final continueNode = tester.getSemantics(continueButton);
        expect(continueNode.label, 'Continue');
        expect(continueNode.id, isNot(node.id));
        expect(continueNode.rect.height, greaterThanOrEqualTo(48));
        expect(
          tester.getRect(field).right,
          lessThanOrEqualTo(tester.getRect(continueButton).left),
        );
      }

      checkField('');
      await tester.enterText(field, 'Sam');
      await tester.pump();
      checkField('Sam');
      handle.dispose();
    });

    testWidgets('vault unlock field: label once, empty and filled', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      tester.view.physicalSize = const Size(900, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final admin = CapabilityAdmin(
        rest: (method, path, {query, body, timeout}) async =>
            throw StateError('no REST in this test'),
        rpc: (method, params) async => switch (method) {
          'vault.list' => {'items': <Object>[]},
          'vault.sources' => {
            'sources': [
              {
                'name': 'pm',
                'display_name': 'Fixture manager',
                'enabled': true,
                'installed': true,
                'needs_unlock': true,
                'unlocked': false,
              },
            ],
          },
          _ => {'ok': true},
        },
      );
      await tester.pumpWidget(
        MaterialApp(home: BrowserVaultScreen(admin: admin)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('vault-unlock-pm')));
      await tester.pumpAndSettle();

      final field = find.byKey(const Key('vault-master'));
      expect(field, findsOneWidget);
      var node = _textFieldNode(tester);
      expect(node.label, 'Master password');
      expect(node.value, isEmpty);
      expect(node.flagsCollection.isTextField, isTrue);
      expect(node.rect.height, greaterThanOrEqualTo(48));

      await tester.enterText(field, 'fixture-master');
      await tester.pump();
      node = _textFieldNode(tester);
      expect(node.label, 'Master password');
      expect(node.value, isNotEmpty);
      expect(node.value, isNot(contains('fixture')));
      expect(node.rect.height, greaterThanOrEqualTo(48));
      handle.dispose();
    });
  });
}
