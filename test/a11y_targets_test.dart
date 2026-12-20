import 'dart:io';

import 'package:flutter/material.dart';
import 'dart:ui' show Tristate;

import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/chat_kanban_dock.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/widgets/kanban_dock.dart';
import 'package:hermes_android/core/widgets/markdown_code_block.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/transcript_history_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 48dp tap-target proof (integrate6 a11y batch, integrate7 widget rects).
/// The audit found theme button styles at 40/44dp defaults and explicit
/// 32/36/40dp targets in banner/code-block/kanban controls; all raised to
/// the project 48dp floor. These are rendered-rect assertions, not source
/// counts: moving a `minimumSize` line to another button/theme keeps any
/// count pin green but shrinks a real rect, so it must go red here.
/// TalkBack/device proof remains open.
Widget _app(ThemeData theme, Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: theme,
  themeAnimationDuration: Duration.zero,
  home: Scaffold(
    body: Align(alignment: Alignment.topLeft, child: child),
  ),
);

void main() {
  // 2 themes x 2 brightnesses x 4 button kinds.
  final themes = <String, ThemeData Function(Brightness)>{
    'hermes': hermesTheme,
    'nextgen': (b) => nextGenTheme(b, NextGenLook.instance),
  };
  for (final entry in themes.entries) {
    for (final brightness in Brightness.values) {
      testWidgets(
        '${entry.key} ${brightness.name}: all button kinds render >=48x48dp',
        (tester) async {
          await tester.pumpWidget(
            _app(
              entry.value(brightness),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FilledButton(
                    key: const ValueKey('a11y-filled'),
                    onPressed: () {},
                    child: const Text('F'),
                  ),
                  ElevatedButton(
                    key: const ValueKey('a11y-elevated'),
                    onPressed: () {},
                    child: const Text('E'),
                  ),
                  OutlinedButton(
                    key: const ValueKey('a11y-outlined'),
                    onPressed: () {},
                    child: const Text('O'),
                  ),
                  TextButton(
                    key: const ValueKey('a11y-text'),
                    onPressed: () {},
                    child: const Text('T'),
                  ),
                ],
              ),
            ),
          );
          // The resolved theme style must carry the floor too: a padded
          // tap target renders 48dp even when minimumSize was moved away,
          // so the rect alone cannot catch that mutant.
          final theme = Theme.of(
            tester.element(find.byKey(const ValueKey('a11y-filled'))),
          );
          final styles = <String, ButtonStyle?>{
            'filled': theme.filledButtonTheme.style,
            'elevated': theme.elevatedButtonTheme.style,
            'outlined': theme.outlinedButtonTheme.style,
            'text': theme.textButtonTheme.style,
          };
          for (final style in styles.entries) {
            final min = style.value?.minimumSize?.resolve(<WidgetState>{});
            expect(
              min?.height,
              greaterThanOrEqualTo(48),
              reason:
                  '${entry.key} ${brightness.name} ${style.key} minimumSize $min',
            );
            expect(
              min?.width,
              greaterThanOrEqualTo(48),
              reason:
                  '${entry.key} ${brightness.name} ${style.key} minimumSize $min',
            );
          }
          for (final kind in ['filled', 'elevated', 'outlined', 'text']) {
            final rect = tester.getRect(find.byKey(ValueKey('a11y-$kind')));
            expect(
              rect.height,
              greaterThanOrEqualTo(48),
              reason: '${entry.key} ${brightness.name} $kind rect $rect',
            );
            expect(
              rect.width,
              greaterThanOrEqualTo(48),
              reason: '${entry.key} ${brightness.name} $kind rect $rect',
            );
          }
        },
      );
    }
  }

  testWidgets(
    'banner and show-all controls render >=48x48dp, labelled buttons',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          nextGenTheme(Brightness.dark, NextGenLook.instance),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NgHistoryWindowBanner(onJumpToLatest: () {}),
              NgShowAllButton(onShowAll: () {}, error: 'boom'),
            ],
          ),
        ),
      );
      for (final key in ['ng-history-jump-latest', 'ng-show-all-button']) {
        final rect = tester.getRect(find.byKey(ValueKey(key)));
        expect(
          rect.height,
          greaterThanOrEqualTo(48),
          reason: '$key rect $rect',
        );
        expect(rect.width, greaterThanOrEqualTo(48), reason: '$key rect $rect');
      }
      // Named buttons, not just rects: label + isButton in semantics.
      for (final (key, label) in [
        ('ng-history-jump-latest', 'Jump to latest'),
        ('ng-show-all-button', 'Retry'),
      ]) {
        final node = tester.getSemantics(find.byKey(ValueKey(key)));
        expect(node.label, contains(label), reason: '$key semantics $node');
        expect(node.flagsCollection.isButton, isTrue, reason: '$key $node');
      }
      // The error is announced: a liveRegion semantics node carries it.
      final semantics = tester.getSemantics(find.text('boom'));
      expect(semantics.flagsCollection.isLiveRegion, isTrue);
      handle.dispose();
    },
  );

  testWidgets(
    'code-block icon buttons render exactly 48x48, labelled buttons',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          hermesTheme(Brightness.dark),
          const SizedBox(
            width: 400,
            child: MarkdownCodeBlock(
              code: 'void main() {}\n',
              language: 'dart',
            ),
          ),
        ),
      );
      final buttons = find.byType(IconButton);
      expect(buttons, findsWidgets);
      for (final element in buttons.evaluate()) {
        final rect = tester.getRect(find.byWidget(element.widget));
        expect(rect.width, 48, reason: 'code icon button rect $rect');
        expect(rect.height, 48, reason: 'code icon button rect $rect');
      }
      // Every icon-only control is a named button in semantics (its
      // tooltip is the accessible name), never an unlabelled target.
      final names = <String>{};
      for (final element in buttons.evaluate()) {
        final node = tester.getSemantics(find.byWidget(element.widget));
        expect(
          node.flagsCollection.isButton,
          isTrue,
          reason: 'code icon button semantics $node',
        );
        names.add(node.tooltip);
      }
      expect(names, containsAll(<String>['Wrap lines', 'Copy code']));
      handle.dispose();
    },
  );

  testWidgets('kanban row and dismiss are labelled buttons', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final handle = tester.ensureSemantics();
    final dock = ChatKanbanDockController(
      connectionId: 'conn-a11y',
      profile: null,
      openSource: () => null,
    );
    addTearDown(dock.dispose);
    dock.setChat(primaryId: 'chat-a11y');
    dock.observeSeeds(const [
      ChatKanbanSeed(taskId: 't_a11y', title: 'Ship it', status: 'done'),
    ]);
    await tester.pumpWidget(
      _app(
        hermesTheme(Brightness.dark),
        SizedBox(
          width: 400,
          child: Builder(
            builder: (context) => KanbanDockRows(
              dock: dock,
              style: KanbanDockStyle.classic(context),
              onOpen: (_) {},
              onShowAll: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final row = tester.getSemantics(
      find.byKey(const ValueKey('kanban-dock-card-t_a11y')),
    );
    expect(row.label, 'Open Ship it in Kanban');
    expect(row.flagsCollection.isButton, isTrue, reason: 'kanban row $row');
    final dismiss = tester.getSemantics(
      find.byKey(const ValueKey('kanban-dock-dismiss-t_a11y')),
    );
    expect(dismiss.tooltip, 'Dismiss');
    expect(
      dismiss.flagsCollection.isButton,
      isTrue,
      reason: 'kanban dismiss $dismiss',
    );
    final dismissRect = tester.getRect(
      find.byKey(const ValueKey('kanban-dock-dismiss-t_a11y')),
    );
    expect(dismissRect.width, greaterThanOrEqualTo(48));
    expect(dismissRect.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  // Matrix: classic/nextgen style x unsettled/settled/no-meta. The
  // no-meta one-line row is the short one (~28dp before integrate8);
  // every cell must render and announce a >=48dp tall button.
  for (final layout in ['classic', 'nextgen']) {
    for (final kind in ['unsettled', 'settled', 'no-meta']) {
      testWidgets('kanban row $layout/$kind rect+semantics >=48dp', (
        tester,
      ) async {
        SharedPreferences.setMockInitialValues({});
        final handle = tester.ensureSemantics();
        final dock = ChatKanbanDockController(
          connectionId: 'conn-a11y-$layout-$kind',
          profile: null,
          openSource: () => null,
        );
        addTearDown(dock.dispose);
        dock.setChat(primaryId: 'chat-a11y');
        dock.observeSeeds([
          ChatKanbanSeed(
            taskId: 't_$kind',
            title: 'Ship it',
            status: switch (kind) {
              'unsettled' => 'ready',
              'settled' => 'done',
              _ => null,
            },
            assignee: kind == 'no-meta' ? null : 'builder',
          ),
        ]);
        await tester.pumpWidget(
          _app(
            layout == 'classic'
                ? hermesTheme(Brightness.dark)
                : nextGenTheme(Brightness.dark, NextGenLook.instance),
            SizedBox(
              width: 400,
              child: Builder(
                builder: (context) => KanbanDockRows(
                  dock: dock,
                  style: layout == 'classic'
                      ? KanbanDockStyle.classic(context)
                      : KanbanDockStyle(
                          title: NgType.bodySmall,
                          meta: NgType.caption,
                          text: NgColors.of(context).text,
                          dim: NgColors.of(context).text3,
                          accent: NgColors.of(context).accentText,
                          success: NgColors.of(context).success,
                          warning: NgColors.of(context).warning,
                          danger: NgColors.of(context).danger,
                        ),
                  onOpen: (_) {},
                  onShowAll: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final key = ValueKey('kanban-dock-card-t_$kind');
        final rect = tester.getRect(find.byKey(key));
        expect(
          rect.height,
          greaterThanOrEqualTo(48),
          reason: '$layout/$kind rect $rect',
        );
        final node = tester.getSemantics(find.byKey(key));
        expect(node.label, 'Open Ship it in Kanban');
        expect(node.flagsCollection.isButton, isTrue, reason: '$node');
        expect(
          node.rect.height,
          greaterThanOrEqualTo(48),
          reason: '$layout/$kind semantics rect ${node.rect}',
        );
        if (kind == 'no-meta') {
          expect(
            find.byKey(const ValueKey('kanban-dock-meta-t_no-meta')),
            findsNothing,
          );
        }
        handle.dispose();
      });
    }
  }

  test('negative pins: sub-48 literals stay gone, liveRegion wraps error', () {
    String read(String path) => File(path).readAsStringSync();
    final ng = read('lib/nextgen/theme/nextgen_theme.dart');
    expect(ng, isNot(contains('Size(0, 44)')));
    expect(ng, isNot(contains('Size(0, 48)')));
    expect(
      read('lib/core/theme/hermes_theme.dart'),
      isNot(contains('Size(0, 48)')),
    );
    final banner = read('lib/nextgen/ui/transcript_history_banner.dart');
    expect(banner, isNot(contains('Size(0, 32)')));
    expect(banner, isNot(contains('Size(0, 48)')));
    expect(banner, isNot(contains('shrinkWrap')));
    expect(
      banner,
      contains(
        'Semantics(\n              liveRegion: true,\n              child: Text(error!,',
      ),
    );
    final code = read('lib/core/widgets/markdown_code_block.dart');
    expect(code, isNot(contains('width: 40')));
    expect(code, isNot(contains('height: 40')));
    final dock = read('lib/core/widgets/kanban_dock.dart');
    expect(dock, isNot(contains('width: 36')));
  });

  // Widget-level segmented styles (connect/settings theme mode,
  // bots tabs) must carry tapTargetSize.padded themselves, not
  // minimumSize alone: minimumSize is dropped by SegmentedButton,
  // so a minimumSize-only style silently relies on the theme
  // fallback. Exact style blocks, not file-wide counts.
  test('connect/settings segmented style is not minimumSize-only', () {
    String read(String path) => File(path).readAsStringSync();
    expect(
      read('lib/nextgen/ui/connect_screen.dart'),
      contains(
        'style: const ButtonStyle(\n'
        '                      minimumSize: WidgetStatePropertyAll(Size(48, 48)),\n'
        '                      tapTargetSize: MaterialTapTargetSize.padded,\n'
        '                    ),',
      ),
    );
    expect(
      read('lib/nextgen/ui/settings_page.dart'),
      contains(
        'style: const ButtonStyle(\n'
        '                            minimumSize: WidgetStatePropertyAll(Size(48, 48)),\n'
        '                            tapTargetSize: MaterialTapTargetSize.padded,\n'
        '                          ),',
      ),
    );
  });

  // SegmentedButton: each segment is a >=48x48dp tap target with
  // selected semantics, tappable, at 1x and 2x text, under both
  // themes. Flutter 3.44 drops minimumSize in segmentStyleFor, so
  // the pinned mechanism is tapTargetSize.padded (height); width is
  // content-driven and proven on icon-only and narrow rows.
  void expectSegmentedStyle(WidgetTester tester) {
    final theme = Theme.of(tester.element(find.byType(SegmentedButton<int>)));
    final style = theme.segmentedButtonTheme.style;
    expect(
      style?.tapTargetSize,
      MaterialTapTargetSize.padded,
      reason: 'segmented tapTargetSize is the real 48dp mechanism',
    );
    expect(
      style?.minimumSize,
      isNull,
      reason: 'minimumSize is dropped by SegmentedButton; no no-op pin',
    );
  }

  void expectSegmentNode(SemanticsNode node, String what, bool isSelected) {
    expect(
      node.rect.height,
      greaterThanOrEqualTo(48),
      reason: '$what semantics rect ${node.rect}',
    );
    expect(
      node.rect.width,
      greaterThanOrEqualTo(48),
      reason: '$what semantics rect ${node.rect}',
    );
    expect(
      node.getSemanticsData().hasAction(SemanticsAction.tap),
      isTrue,
      reason: '$what tap action',
    );
    expect(
      node.flagsCollection.isSelected,
      isSelected ? Tristate.isTrue : Tristate.isFalse,
      reason: '$what selected=$isSelected',
    );
    expect(
      node.flagsCollection.isInMutuallyExclusiveGroup,
      isTrue,
      reason: '$what mutually exclusive group',
    );
  }

  for (final entry in themes.entries) {
    for (final brightness in Brightness.values) {
      for (final scaler in [1.0, 2.0]) {
        testWidgets(
          '${entry.key} ${brightness.name} segmented >=48dp scaler=$scaler',
          (tester) async {
            final handle = tester.ensureSemantics();
            var selected = <int>{0};
            await tester.pumpWidget(
              _app(
                entry.value(brightness),
                MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scaler)),
                  child: StatefulBuilder(
                    builder: (context, setState) => SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Day')),
                        ButtonSegment(value: 1, label: Text('Week')),
                      ],
                      selected: selected,
                      onSelectionChanged: (next) =>
                          setState(() => selected = next),
                    ),
                  ),
                ),
              ),
            );
            expectSegmentedStyle(tester);
            final rect = tester.getRect(find.byType(SegmentedButton<int>));
            expect(rect.height, greaterThanOrEqualTo(48), reason: '$rect');
            for (final (label, isSelected) in [
              ('Day', true),
              ('Week', false),
            ]) {
              expectSegmentNode(
                tester.getSemantics(find.text(label)),
                label,
                isSelected,
              );
            }
            await tester.tap(find.text('Week'));
            await tester.pump();
            expect(selected, {1});
            final node = tester.getSemantics(find.text('Week'));
            expect(node.flagsCollection.isSelected, Tristate.isTrue);
            handle.dispose();
          },
        );
      }

      testWidgets(
        '${entry.key} ${brightness.name} segmented icon-only >=48dp',
        (tester) async {
          final handle = tester.ensureSemantics();
          var selected = <int>{0};
          const icons = [Icons.home, Icons.settings, Icons.person];
          await tester.pumpWidget(
            _app(
              entry.value(brightness),
              StatefulBuilder(
                builder: (context, setState) => SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(
                      value: 0,
                      icon: Icon(Icons.home),
                      tooltip: 'Home',
                    ),
                    ButtonSegment(
                      value: 1,
                      icon: Icon(Icons.settings),
                      tooltip: 'Settings',
                    ),
                    ButtonSegment(
                      value: 2,
                      icon: Icon(Icons.person),
                      tooltip: 'Person',
                    ),
                  ],
                  selected: selected,
                  onSelectionChanged: (next) => setState(() => selected = next),
                ),
              ),
            ),
          );
          expectSegmentedStyle(tester);
          final rect = tester.getRect(find.byType(SegmentedButton<int>));
          expect(rect.height, greaterThanOrEqualTo(48), reason: '$rect');
          expect(
            rect.width / icons.length,
            greaterThanOrEqualTo(48),
            reason: 'icon-only segment width in $rect',
          );
          for (var i = 0; i < icons.length; i++) {
            expectSegmentNode(
              tester.getSemantics(find.byIcon(icons[i])),
              'icon $i',
              i == 0,
            );
          }
          await tester.tap(find.byIcon(Icons.person));
          await tester.pump();
          expect(selected, {2});
          handle.dispose();
        },
      );
    }

    testWidgets('${entry.key} segmented narrow 240dp row >=48dp', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var selected = <int>{0};
      await tester.pumpWidget(
        _app(
          entry.value(Brightness.light),
          SizedBox(
            width: 240,
            child: StatefulBuilder(
              builder: (context, setState) => SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Day')),
                  ButtonSegment(value: 1, label: Text('Week')),
                  ButtonSegment(value: 2, label: Text('Month')),
                  ButtonSegment(value: 3, label: Text('Year')),
                ],
                selected: selected,
                onSelectionChanged: (next) => setState(() => selected = next),
              ),
            ),
          ),
        ),
      );
      expectSegmentedStyle(tester);
      final rect = tester.getRect(find.byType(SegmentedButton<int>));
      expect(rect.width, 240, reason: '$rect');
      expect(rect.height, greaterThanOrEqualTo(48), reason: '$rect');
      for (final (label, isSelected) in [
        ('Day', true),
        ('Week', false),
        ('Month', false),
        ('Year', false),
      ]) {
        expectSegmentNode(
          tester.getSemantics(find.text(label)),
          'narrow $label',
          isSelected,
        );
      }
      await tester.tap(find.text('Year'));
      await tester.pump();
      expect(selected, {3});
      handle.dispose();
    });
  }
}
