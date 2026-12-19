import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/theme/hermes_theme.dart';
import 'package:hermes_android/core/widgets/markdown_code_block.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/transcript_history_banner.dart';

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
        '${entry.key} ${brightness.name}: all button kinds render >=48dp tall',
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
          }
          for (final kind in ['filled', 'elevated', 'outlined', 'text']) {
            final rect = tester.getRect(find.byKey(ValueKey('a11y-$kind')));
            expect(
              rect.height,
              greaterThanOrEqualTo(48),
              reason: '${entry.key} ${brightness.name} $kind rect $rect',
            );
          }
        },
      );
    }
  }

  testWidgets('banner and show-all controls render >=48dp tall', (
    tester,
  ) async {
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
      expect(rect.height, greaterThanOrEqualTo(48), reason: '$key rect $rect');
    }
    // The error is announced: a liveRegion semantics node carries it.
    final semantics = tester.getSemantics(find.text('boom'));
    expect(semantics.flagsCollection.isLiveRegion, isTrue);
  });

  testWidgets('code-block icon buttons render exactly 48x48', (tester) async {
    await tester.pumpWidget(
      _app(
        hermesTheme(Brightness.dark),
        const SizedBox(
          width: 400,
          child: MarkdownCodeBlock(code: 'void main() {}\n', language: 'dart'),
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
  });

  test('negative pins: sub-48 literals stay gone, liveRegion wraps error', () {
    String read(String path) => File(path).readAsStringSync();
    final ng = read('lib/nextgen/theme/nextgen_theme.dart');
    expect(ng, isNot(contains('Size(0, 44)')));
    final banner = read('lib/nextgen/ui/transcript_history_banner.dart');
    expect(banner, isNot(contains('Size(0, 32)')));
    expect(banner, isNot(contains('shrinkWrap')));
    expect(
      banner,
      contains(
        'Semantics(\n              liveRegion: true,\n              child: Text(\n                error!,',
      ),
    );
    final code = read('lib/core/widgets/markdown_code_block.dart');
    expect(code, isNot(contains('width: 40')));
    expect(code, isNot(contains('height: 40')));
    final dock = read('lib/core/widgets/kanban_dock.dart');
    expect(dock, isNot(contains('width: 36')));
  });
}
