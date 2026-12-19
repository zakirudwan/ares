import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/widgets/a11y_controls.dart';

void main() {
  testWidgets('switch tile: one named toggled node, tap toggles', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => A11ySwitchTile(
              child: SwitchListTile(
                key: const Key('sw'),
                title: const Text('Notifications'),
                subtitle: const Text('Push alerts'),
                value: value,
                onChanged: (v) => setState(() => value = v),
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      find.bySemanticsLabel('Notifications · Push alerts'),
      findsOneWidget,
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Notifications · Push alerts'),
    );
    expect(node.flagsCollection.isToggled.name, 'isFalse');
    await tester.tap(find.byKey(const Key('sw')));
    await tester.pump();
    expect(value, isTrue);
    handle.dispose();
  });

  testWidgets('checkbox tile: one named checked node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A11yCheckboxTile(
            child: CheckboxListTile(
              title: const Text('Share keys'),
              value: true,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Share keys'), findsOneWidget);
    final node = tester.getSemantics(find.bySemanticsLabel('Share keys'));
    expect(node.flagsCollection.isChecked.name, 'isTrue');
    expect(node.rect.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('disabled switch announces disabled, semantics tap works', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const A11ySwitchTile(
                child: SwitchListTile(
                  title: Text('Locked'),
                  value: true,
                  onChanged: null,
                ),
              ),
              StatefulBuilder(
                builder: (context, setState) => A11ySwitchTile(
                  child: SwitchListTile(
                    title: const Text('Live'),
                    value: value,
                    onChanged: (v) => setState(() => value = v),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final locked = tester.getSemantics(find.bySemanticsLabel('Locked'));
    expect(locked.flagsCollection.isEnabled.name, 'isFalse');
    final live = tester.getSemantics(find.bySemanticsLabel('Live'));
    expect(live.flagsCollection.isEnabled.name, 'isTrue');
    live.owner!.performAction(live.id, SemanticsAction.tap);
    await tester.pump();
    expect(value, isTrue);
    handle.dispose();
  });

  testWidgets('tristate mixed + cycle, disabled checkbox no tap', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    bool? value;
    var disabledTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              StatefulBuilder(
                builder: (context, setState) => A11yCheckboxTile(
                  child: CheckboxListTile(
                    title: const Text('Tri'),
                    tristate: true,
                    value: value,
                    onChanged: (v) => setState(() => value = v),
                  ),
                ),
              ),
              A11yCheckboxTile(
                child: CheckboxListTile(
                  title: const Text('Off'),
                  value: false,
                  enabled: false,
                  onChanged: (_) => disabledTaps++,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    var node = tester.getSemantics(find.bySemanticsLabel('Tri'));
    expect(node.flagsCollection.isChecked.name, 'mixed');
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(value, isFalse);
    node = tester.getSemantics(find.bySemanticsLabel('Tri'));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(value, isTrue);
    final off = tester.getSemantics(find.bySemanticsLabel('Off'));
    expect(off.flagsCollection.isEnabled.name, 'isFalse');
    off.owner!.performAction(off.id, SemanticsAction.tap);
    await tester.pump();
    expect(disabledTaps, 0);
    handle.dispose();
  });

  testWidgets('switch tile: exactly one onChanged per activation channel', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final calls = <bool>[];
    var value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => A11ySwitchTile(
              child: SwitchListTile(
                key: const Key('count-sw'),
                title: const Text('Counted'),
                value: value,
                onChanged: (v) => setState(() {
                  value = v;
                  calls.add(v);
                }),
              ),
            ),
          ),
        ),
      ),
    );
    // Physical tap on tile body: exactly one call.
    await tester.tap(find.byKey(const Key('count-sw')));
    await tester.pump();
    expect(calls, [true]);
    // Physical tap on the Switch thumb: exactly one more.
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(calls, [true, false]);
    // Semantics tap: exactly one more, no synthesized physical tap.
    final node = tester.getSemantics(find.bySemanticsLabel('Counted'));
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(calls, [true, false, true]);
    handle.dispose();
  });

  testWidgets('disabled switch: zero calls from either channel', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: A11ySwitchTile(
            child: SwitchListTile(
              key: const Key('locked-sw'),
              title: const Text('Locked counted'),
              value: true,
              onChanged: null, // Flutter 3.44: disabled == onChanged null
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('locked-sw')));
    await tester.pump();
    await tester.tap(find.byType(Switch));
    await tester.pump();
    final node = tester.getSemantics(find.bySemanticsLabel('Locked counted'));
    expect(node.flagsCollection.isEnabled.name, 'isFalse');
    expect(node.flagsCollection.isToggled.name, 'isTrue');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    node.owner!.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    expect(calls, 0);
    handle.dispose();
  });
}
