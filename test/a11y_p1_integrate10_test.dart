// A11y P1 (integrate10): the last three IconButtons without a
// tooltip, the last two bare Switches without a merged name, and
// three TextFields whose name lived only in a hint/dialog title.
// Source pins name the exact sites (removing any tooltip, merge
// or label turns this red); the widget tests prove the semantics
// shape those sites now produce (name on the control node itself,
// WCAG 4.1.2 / 3.3.2, accessibility skill: icon buttons and form
// inputs need programmatic names).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

/// Argument-list text of every `IconButton(` in [source], balanced
/// parens, capped so a parse slip cannot run away.
List<String> _iconButtonArgs(String source) {
  final out = <String>[];
  var from = 0;
  while (true) {
    final start = source.indexOf('IconButton(', from);
    if (start < 0) return out;
    var depth = 0;
    var end = start;
    while (end < source.length && end - start < 4000) {
      final ch = source[end];
      if (ch == '(') depth++;
      if (ch == ')') {
        depth--;
        if (depth == 0) break;
      }
      end++;
    }
    out.add(source.substring(start, end));
    from = end;
  }
}

void main() {
  group('source pins', () {
    test('every IconButton in lib carries a tooltip', () {
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (entity.path.contains('lib/l10n/') ||
            entity.path.contains('lib/src/rust/')) {
          continue;
        }
        for (final args in _iconButtonArgs(entity.readAsStringSync())) {
          // A custom _IconButton(label:) names itself in semantics;
          // Material IconButton needs tooltip:.
          if (!args.contains('required') &&
              !args.contains('tooltip:') &&
              !args.contains('label:')) {
            offenders.add('${entity.path}: ${args.split('\n').first}');
          }
        }
      }
      expect(offenders, <String>[]);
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

    test('both bare switches merge their visible name', () {
      final git = _read('lib/core/widgets/git_review_pane.dart');
      final gitSwitch = git.indexOf("Key('git-follow-pin')");
      expect(gitSwitch, greaterThan(0));
      final gitBefore = git.substring(0, gitSwitch);
      expect(
        gitBefore.lastIndexOf('MergeSemantics('),
        greaterThan(gitBefore.lastIndexOf('Text(')),
        reason: 'git-follow-pin switch is MergeSemantics-wrapped',
      );
      expect(git, contains('release_core_git_review_pane_pin_lane'));
      final settings = _read('lib/nextgen/ui/settings_page.dart');
      final bgSwitch = settings.indexOf(
        "'ng-settings-local-background-switch'",
      );
      expect(bgSwitch, greaterThan(0));
      final before = settings.substring(0, bgSwitch);
      expect(
        before.lastIndexOf('MergeSemantics('),
        greaterThan(before.lastIndexOf('const SizedBox(width: 8)')),
        reason: 'background switch is MergeSemantics-wrapped',
      );
      expect(settings, contains('label: ngL.ng_local_background_title'));
    });

    test('three TextFields carry a Semantics label from existing l10n', () {
      final capability = _read('lib/core/capabilities/capability_pages.dart');
      expect(
        capability,
        contains(
          'label: context.sharedL10n.rel_ops_cap_edit_skill(skill.name)',
        ),
      );
      expect(
        capability,
        contains('label: context.sharedL10n.rel_ops_cap_master_password'),
      );
      final setup = _read('lib/core/render/setup_beat.dart');
      expect(setup, contains('label: l.setup_beat_name_hint'));
      for (final (source, key) in [
        (capability, "Key('skill-editor')"),
        (capability, "Key('vault-master')"),
        (setup, "Key('setup-beat-name')"),
      ]) {
        final at = source.indexOf(key);
        expect(at, greaterThan(0), reason: key);
        expect(
          source.substring(0, at).lastIndexOf('Semantics('),
          greaterThan(source.substring(0, at).lastIndexOf('content:')),
          reason: '$key sits inside a Semantics label',
        );
      }
    });
  });

  group('semantics shape', () {
    testWidgets('merged switch: name + toggled state on one node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var value = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Row(
                children: [
                  const Text('Pin lane'),
                  MergeSemantics(
                    child: Semantics(
                      label: 'Pin lane',
                      child: Switch(
                        key: const Key('git-follow-pin'),
                        value: value,
                        onChanged: (v) => setState(() => value = v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      var node = tester.getSemantics(find.byKey(const Key('git-follow-pin')));
      expect(node.label, contains('Pin lane'));
      expect(node.flagsCollection.isToggled.toBoolOrNull(), isFalse);
      await tester.tap(find.byKey(const Key('git-follow-pin')));
      await tester.pump();
      node = tester.getSemantics(find.byKey(const Key('git-follow-pin')));
      expect(node.label, contains('Pin lane'));
      expect(node.flagsCollection.isToggled.toBoolOrNull(), isTrue);
      handle.dispose();
    });

    testWidgets('labelled field: name stays on the text-field node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = TextEditingController(text: 'filled');
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Semantics(
              label: 'Master password',
              child: TextField(
                key: const Key('vault-master'),
                controller: controller,
                obscureText: true,
                decoration: const InputDecoration(hintText: 'Master password'),
              ),
            ),
          ),
        ),
      );
      final node = tester.getSemantics(find.byKey(const Key('vault-master')));
      expect(node.label, contains('Master password'));
      expect(node.flagsCollection.isTextField, isTrue);
      handle.dispose();
    });
  });
}
