// RoomMedallion geometry only, ported verbatim from Ares v5.5.2
// test/room_medallion_and_store_test.dart (store/l10n groups not
// ported in integrate11).
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/pantheon.dart';
import 'package:hermes_android/core/bots/room_medallion.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';

List<RoomMember> _members(int count) => [
  for (var i = 0; i < count; i++)
    RoomMember(
      memberId: 'agent-$i',
      profile: 'agent-$i',
      handle: 'agent_$i',
      displayName: 'Agent $i',
    ),
];

List<BotRosterProfile> _roster(int count) => [
  for (var i = 0; i < count; i++)
    BotRosterProfile(
      name: 'agent-$i',
      path: '/home/bots/agent-$i',
      isDefault: false,
      displayName: 'Agent $i',
    ),
];

Widget _medallionHost(Widget child, {double textScale = 1.0}) => MaterialApp(
  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
  builder: (context, widget) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: widget!,
  ),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  group('RoomMedallion geometry and rendering', () {
    for (final size in [26.0, 44.0, 96.0]) {
      for (final count in [1, 2, 3, 6, 9]) {
        testWidgets(
          'lays out $count member(s) cleanly inside the rim at ${size.toInt()} px',
          (tester) async {
            final overflowErrors = <FlutterErrorDetails>[];
            final prevOnError = FlutterError.onError;
            FlutterError.onError = (details) {
              overflowErrors.add(details);
            };
            addTearDown(() => FlutterError.onError = prevOnError);

            await tester.pumpWidget(
              _medallionHost(
                RoomMedallion(
                  key: const Key('test-medallion'),
                  members: _members(count),
                  // Omit the last member from roster to verify fallback god.
                  roster: _roster(math.max(0, count - 1)),
                  size: size,
                ),
                textScale: 2.0,
              ),
            );
            await tester.pump();

            expect(overflowErrors, isEmpty);

            final medallionRect = tester.getRect(
              find.byKey(const Key('test-medallion')),
            );
            expect(medallionRect.width, closeTo(size, 0.01));
            expect(medallionRect.height, closeTo(size, 0.01));

            final medallionCentre = medallionRect.center;
            final innerRimRadius = size * (PantheonPainter.rimInner / 64.0);
            final expectedVisible = count > 6 ? 5 : count;

            final slotRects = <Rect>[];
            for (var i = 0; i < expectedVisible; i++) {
              final slotFinder = find.byKey(Key('room-medallion-slot-$i'));
              expect(slotFinder, findsOneWidget);
              slotRects.add(tester.getRect(slotFinder));
            }
            expect(
              find.byKey(Key('room-medallion-slot-$expectedVisible')),
              findsNothing,
            );

            if (count > 6) {
              final overflowFinder = find.byKey(
                const Key('room-medallion-overflow'),
              );
              expect(overflowFinder, findsOneWidget);
              expect(find.text('+${count - 5}'), findsOneWidget);
              slotRects.add(tester.getRect(overflowFinder));
            } else {
              expect(
                find.byKey(const Key('room-medallion-overflow')),
                findsNothing,
              );
            }

            if (count == 1) {
              // Single member is centred inside the coin.
              expect(
                (slotRects.single.center - medallionCentre).distance,
                lessThan(0.1),
              );
            }

            // Every face / overflow disc stays strictly inside the coin's inner rim.
            for (final rect in slotRects) {
              final radius = rect.width / 2;
              final distFromCentre = (rect.center - medallionCentre).distance;
              expect(
                distFromCentre + radius,
                lessThanOrEqualTo(innerRimRadius + 0.05),
              );
            }

            // No two slots overlap.
            for (var i = 0; i < slotRects.length; i++) {
              for (var j = i + 1; j < slotRects.length; j++) {
                final dist =
                    (slotRects[i].center - slotRects[j].center).distance;
                final minDist = slotRects[i].width / 2 + slotRects[j].width / 2;
                expect(dist, greaterThanOrEqualTo(minDist - 0.05));
              }
            }
          },
        );
      }
    }
  });
}
