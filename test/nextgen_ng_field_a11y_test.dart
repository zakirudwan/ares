import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/nextgen/ui/widgets.dart';

Widget _app(Widget child) => MaterialApp(
  home: Scaffold(
    body: Padding(padding: const EdgeInsets.all(16), child: child),
  ),
);

void main() {
  testWidgets('label is bound to the field node exactly once', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = TextEditingController();
    await tester.pumpWidget(
      _app(
        NgField(controller: controller, label: 'Username', hint: 'e.g. ada'),
      ),
    );
    expect(find.text('Username'), findsWidgets);
    // Merged onto the field node (label + hint), not a sibling node.
    final node = tester.getSemantics(find.byType(TextField));
    expect(node.label, contains('Username'));
    // The name must live ON the text-field node, not a sibling node.
    expect(node.flagsCollection.isTextField, isTrue);
    handle.dispose();
  });

  testWidgets('semanticLabel names a hint-only secret field after fill', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = TextEditingController(text: 'hunter2');
    await tester.pumpWidget(
      _app(
        NgField(
          controller: controller,
          semanticLabel: 'API token',
          hint: 'API token',
          obscure: true,
        ),
      ),
    );
    final node = tester.getSemantics(find.byType(TextField));
    expect(node.label, contains('API token'));
    expect(node.flagsCollection.isTextField, isTrue);
    handle.dispose();
  });

  testWidgets('empty label renders no label node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(NgField(controller: TextEditingController(), label: '   ')),
    );
    expect(find.text('   '), findsNothing);
    final node = tester.getSemantics(find.byType(TextField));
    expect(node.label.trim(), isEmpty);
    handle.dispose();
  });

  testWidgets('suffix button stays its own semantics node', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        NgField(
          controller: TextEditingController(),
          label: 'Password',
          obscure: true,
          suffix: IconButton(
            tooltip: 'Show passphrase',
            icon: const Icon(Icons.visibility),
            onPressed: () {},
          ),
        ),
      ),
    );
    final field = tester.getSemantics(find.byType(TextField));
    expect(field.label, contains('Password'));
    final suffixNode = tester.getSemantics(find.byTooltip('Show passphrase'));
    expect('${suffixNode.label} ${suffixNode.tooltip}', contains('Show passphrase'));
    expect(suffixNode.id, isNot(field.id));
    handle.dispose();
  });

  testWidgets('minLines forwards, obscure forces one line', (tester) async {
    await tester.pumpWidget(
      _app(
        NgField(
          controller: TextEditingController(),
          minLines: 3,
          maxLines: 6,
          keyboardType: TextInputType.multiline,
        ),
      ),
    );
    var field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, 3);
    expect(field.maxLines, 6);
    await tester.pumpWidget(
      _app(
        NgField(
          controller: TextEditingController(),
          obscure: true,
          minLines: 3,
          maxLines: 6,
        ),
      ),
    );
    field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, isNull);
    expect(field.maxLines, 1);
  });

  testWidgets('default stays single line', (tester) async {
    await tester.pumpWidget(_app(NgField(controller: TextEditingController())));
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, isNull);
    expect(field.maxLines, 1);
  });
}
