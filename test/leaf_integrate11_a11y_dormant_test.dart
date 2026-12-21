// Integrate11 dormant-leaf semantics, pinned as they are today
// (pre-wiring). These tests prove the current state only: they do
// NOT claim the leaves are fit to wire. The wiring gates live in
// the leaf headers (markdown_prose mention/link semantics+focus and
// link underline; room_medallion caller-supplied label;
// pantheon_picker 34dp tone chip and screen-reader-silent
// "suggested" tag). Sidebar shortcut label semantics are already
// pinned in sidebar_shortcuts_ui_test.dart.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bots/pantheon.dart';
import 'package:hermes_android/core/bots/pantheon_picker.dart';
import 'package:hermes_android/core/bots/room_medallion.dart';
import 'package:hermes_android/core/services/remote_workspace.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';

Widget _host(Widget child) => MaterialApp(
  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  testWidgets('room medallion: filled semanticLabel reaches semantics', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(
        RoomMedallion(
          members: const [
            RoomMember(
              memberId: 'a',
              profile: 'agent-a',
              displayName: 'Agent A',
            ),
            RoomMember(
              memberId: 'b',
              profile: 'agent-b',
              displayName: 'Agent B',
            ),
          ],
          size: 64,
          semanticLabel: 'Room Ops, 2 members',
        ),
      ),
    );
    await tester.pump();

    final node = tester.getSemantics(find.byType(RoomMedallion));
    expect(node.label, 'Room Ops, 2 members');
    expect(node.flagsCollection.isImage, isTrue);
    handle.dispose();
  });

  testWidgets('pantheon picker tiles: button + selected semantics today', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final selected = pantheonGods.first;
    final unselected = pantheonGods[1];
    await tester.pumpWidget(
      _host(
        PantheonField(
          look: PantheonLook(god: selected.id),
          title: '',
          onChanged: (_) {},
        ),
      ),
    );
    await tester.pump();

    final selectedNode = tester.getSemantics(
      find.byKey(ValueKey('pantheon-god-${selected.id}')),
    );
    expect(selectedNode.label, selected.name);
    expect(selectedNode.flagsCollection.isButton, isTrue);
    expect(selectedNode.flagsCollection.isSelected, Tristate.isTrue);

    final unselectedNode = tester.getSemantics(
      find.byKey(ValueKey('pantheon-god-${unselected.id}')),
    );
    expect(unselectedNode.label, unselected.name);
    expect(unselectedNode.flagsCollection.isButton, isTrue);
    expect(unselectedNode.flagsCollection.isSelected, Tristate.isFalse);
    handle.dispose();
  });
}
