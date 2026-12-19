// Tests for Item 3: edge timeline scrubber in NextGen chat transcripts.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/sticky_prompt_header.dart';
import 'package:hermes_android/nextgen/ui/timeline_scrubber.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/more_search_capture.dart';

List<NgTimelinePrompt> _prompts(int count) => [
  for (var i = 0; i < count; i++)
    NgTimelinePrompt(
      itemKey: 'u$i',
      rowId: (i + 1) * 10,
      preview: 'Prompt number ${i + 1}',
    ),
];

void main() {
  setUpAll(loadMoreCaptureFonts);
  setUp(() => nextGenHistoryLinePosition.value = NgHistoryLinePosition.right);
  tearDown(
    () => nextGenHistoryLinePosition.value = NgHistoryLinePosition.right,
  );

  test(
    'history preference has safe migration and restores all choices',
    () async {
      for (final raw in [null, false, 42, 'future-value']) {
        SharedPreferences.setMockInitialValues({
          NextGenPreferences.historyLinePositionKey: ?raw,
        });
        final prefs = await SharedPreferences.getInstance();
        NextGenPreferences.load(prefs);
        expect(nextGenHistoryLinePosition.value, NgHistoryLinePosition.right);
      }
      final prefs = await SharedPreferences.getInstance();
      for (final position in NgHistoryLinePosition.values) {
        await NextGenPreferences.setHistoryLinePosition(prefs, position);
        expect(
          prefs.getString(NextGenPreferences.historyLinePositionKey),
          position.name,
        );
        nextGenHistoryLinePosition.value = NgHistoryLinePosition.right;
        NextGenPreferences.load(prefs);
        expect(nextGenHistoryLinePosition.value, position);
      }
    },
  );

  testWidgets(
    'physical sides move hit targets and preview in RTL with safe gesture clearance',
    (t) async {
      final viewport = ValueNotifier(
        const NgTranscriptViewportState(activePromptKey: 'u1'),
      );
      addTearDown(viewport.dispose);
      final jumps = <NgTimelinePrompt>[];
      for (final platform in [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        try {
          for (final rtl in [false, true]) {
            for (final left in [false, true]) {
              await t.pumpWidget(
                MaterialApp(
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
                  home: MediaQuery(
                    data: const MediaQueryData(
                      size: Size(320, 640),
                      padding: EdgeInsets.only(left: 24),
                      systemGestureInsets: EdgeInsets.only(left: 32, right: 22),
                      textScaler: TextScaler.linear(2),
                    ),
                    child: Directionality(
                      textDirection: rtl
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: Scaffold(
                        body: SizedBox(
                          width: 320,
                          height: 640,
                          child: NgTimelineScrubber(
                            entries: _prompts(4),
                            viewportState: viewport,
                            onJump: jumps.add,
                            onLeft: left,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await t.pumpAndSettle();
              final rail = t.getRect(
                find.byKey(const ValueKey('ng-timeline-scrubber')),
              );
              if (left) {
                expect(rail.left, greaterThanOrEqualTo(40));
                expect(rail.right, lessThan(160));
              } else {
                expect(rail.right, lessThanOrEqualTo(290));
                expect(rail.left, greaterThan(160));
              }
              final count = jumps.length;
              await t.tapAt(Offset(rail.center.dx, rail.top + 12));
              await t.pump();
              expect(jumps.length, count + 1);
              final drag = await t.startGesture(
                Offset(rail.center.dx, rail.top + 12),
              );
              await drag.moveTo(Offset(rail.center.dx, rail.bottom - 12));
              await t.pump();
              final preview = t.getRect(
                find.byKey(const ValueKey('ng-timeline-scrubber-preview')),
              );
              expect(preview.left, greaterThanOrEqualTo(0));
              expect(preview.right, lessThanOrEqualTo(320));
              if (left) {
                expect(preview.left, greaterThan(rail.right));
              } else {
                expect(preview.right, lessThan(rail.left));
              }
              await drag.up();
              await t.pump();
              expect(t.takeException(), isNull);
            }
          }
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      }
    },
  );
  group('Pure timeline scrubber helpers', () {
    test('ngTimelineBarWidth peaks at active and focused markers', () {
      final atActive = ngTimelineBarWidth(3, 3, null);
      final neighbor = ngTimelineBarWidth(4, 3, null);
      final far = ngTimelineBarWidth(10, 3, null);
      expect(atActive, closeTo(18.0, 0.01));
      expect(neighbor, greaterThan(far));
      expect(far, closeTo(8.0, 0.01));
      expect(ngTimelineBarWidth(8, 3, 8.0), closeTo(18.0, 0.01));
    });

    test('ngResolveActiveTimelineIndex matches itemKey then rowId', () {
      final entries = _prompts(4);
      expect(
        ngResolveActiveTimelineIndex(
          entries,
          const NgTranscriptViewportState(activePromptKey: 'u1'),
        ),
        1,
      );
      expect(
        ngResolveActiveTimelineIndex(
          entries,
          const NgTranscriptViewportState(activePromptRowId: 30),
        ),
        2,
      );
      expect(
        ngResolveActiveTimelineIndex(
          entries,
          const NgTranscriptViewportState(),
        ),
        3,
      );
    });
  });

  group('NgTimelineScrubber widget', () {
    testWidgets('is hidden when chat has fewer than three prompts', (t) async {
      final viewport = ValueNotifier(const NgTranscriptViewportState());
      addTearDown(viewport.dispose);

      for (final count in [0, 1, 2]) {
        await t.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
            home: Scaffold(
              body: Stack(
                children: [
                  Positioned.fill(
                    child: NgTimelineScrubber(
                      entries: _prompts(count),
                      viewportState: viewport,
                      onJump: (_) {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await t.pump();
        expect(
          find.byKey(const ValueKey('ng-timeline-scrubber')),
          findsNothing,
        );
      }
    });

    testWidgets(
      'supports tap, vertical drag with preview pill, semantics labels and edge clearance on touch and desktop',
      (t) async {
        final viewport = ValueNotifier(
          const NgTranscriptViewportState(activePromptKey: 'u3'),
        );
        addTearDown(viewport.dispose);
        final entries = _prompts(4);
        final jumped = <NgTimelinePrompt>[];

        // Verify touch clearance (Android) first.
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        try {
          await t.binding.setSurfaceSize(const Size(320, 640));
          addTearDown(() => t.binding.setSurfaceSize(null));

          await t.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 640),
                  textScaler: TextScaler.linear(2.0),
                ),
                child: Scaffold(
                  body: Stack(
                    children: [
                      Positioned.fill(
                        child: NgTimelineScrubber(
                          entries: entries,
                          viewportState: viewport,
                          onJump: jumped.add,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();

          final rail = find.byKey(const ValueKey('ng-timeline-scrubber'));
          expect(rail, findsOneWidget);
          final railRect = t.getRect(rail);
          // Comfortable touch hit target width and clear of the back-gesture edge.
          expect(
            railRect.width,
            greaterThanOrEqualTo(ngTimelineScrubberHitWidth),
          );
          expect(
            320.0 - railRect.right,
            greaterThanOrEqualTo(ngTimelineScrubberTouchTrailingInset),
          );

          // Semantics labels for rail and individual prompt markers.
          final semHandle = t.ensureSemantics();
          try {
            expect(
              find.bySemanticsLabel(RegExp('Conversation timeline')),
              findsOneWidget,
            );
            expect(
              find.semantics.byLabel('Prompt 1 of 4: Prompt number 1'),
              findsOne,
            );
            expect(
              find.semantics.byLabel('Prompt 4 of 4: Prompt number 4'),
              findsOne,
            );
          } finally {
            semHandle.dispose();
          }

          // Tap near the top of the rail -> jumps to first prompt.
          await t.tapAt(Offset(railRect.center.dx, railRect.top + 12));
          await t.pump();
          expect(jumped.last.itemKey, 'u0');

          // Vertical drag along the rail shows the preview pill and commits on release.
          final gesture = await t.startGesture(
            Offset(railRect.center.dx, railRect.top + 12),
          );
          await gesture.moveTo(
            Offset(railRect.center.dx, railRect.bottom - 12),
          );
          await t.pump();
          expect(
            find.byKey(const ValueKey('ng-timeline-scrubber-preview')),
            findsOneWidget,
          );
          expect(t.takeException(), isNull);
          await gesture.up();
          await t.pump();
          expect(
            find.byKey(const ValueKey('ng-timeline-scrubber-preview')),
            findsNothing,
          );
          expect(jumped.last.itemKey, 'u3');

          // Desktop clearance leaves room for the scrollbar.
          debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
          await t.binding.setSurfaceSize(const Size(1280, 800));
          await t.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: nextGenTheme(Brightness.light, NextGenLook.instance),
              home: Scaffold(
                body: Stack(
                  children: [
                    Positioned.fill(
                      child: NgTimelineScrubber(
                        entries: entries,
                        viewportState: viewport,
                        onJump: jumped.add,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          final desktopRect = t.getRect(rail);
          expect(
            1280.0 - desktopRect.right,
            greaterThanOrEqualTo(ngTimelineScrubberDesktopTrailingInset),
          );
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

  });
}
