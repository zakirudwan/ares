// Reviewer REVISE leaf2 a11y fixes: pane collapse target, chip/popup
// semantics exclusion, loading/error/status live regions, AgentRow and
// AgentOverview face semantics. WCAG 4.1.2 name/role/value, 4.1.3
// status messages, 2.5.5 target size >=48dp.
import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/preview/gateway_html_preview_controller.dart';
import 'package:hermes_android/core/screens/bots_roster_widgets.dart';
import 'package:hermes_android/core/widgets/agent_mention_popup.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/ui/gateway_html_preview_pane.dart';

class _FakePreviewController extends GatewayHtmlPreviewController {
  _FakePreviewController({this.fakeLoading = false, this.fakeError})
    : super(
        createFilesClient: ({required sessionId, required maxDownloadBytes}) =>
            throw UnimplementedError(),
        captureScope: () => throw UnimplementedError(),
        isScopeCurrent: (_) => true,
      );

  final bool fakeLoading;
  final GatewayHtmlPreviewError? fakeError;
  bool expanded = false;

  @override
  bool get isOpen => true;
  @override
  bool get loading => fakeLoading;
  @override
  GatewayHtmlPreviewError? get error => fakeError;
  @override
  String get label => 'Report';
  @override
  void setSheetExpanded(bool value) {
    expanded = value;
    notifyListeners();
  }
}

Widget _app(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('pane collapse target is 48dp, loading is a live region', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = _FakePreviewController(fakeLoading: true);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(GatewayHtmlPreviewPane(controller: controller, isSheet: true)),
    );
    await tester.pump();

    final collapse = find.byKey(
      const ValueKey('gateway-html-preview-collapse'),
    );
    expect(collapse, findsOneWidget);
    expect(tester.getSize(collapse).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(collapse).height, greaterThanOrEqualTo(48));

    final loading = find.bySemanticsLabel('Loading preview…');
    expect(loading, findsOneWidget);
    expect(
      tester.getSemantics(loading),
      matchesSemantics(label: 'Loading preview…', isLiveRegion: true),
    );
    handle.dispose();
  });

  testWidgets('pane error is a live region and retry stays reachable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = _FakePreviewController(
      fakeError: GatewayHtmlPreviewError.notFound,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(GatewayHtmlPreviewPane(controller: controller, isSheet: false)),
    );
    await tester.pump();

    final error = find.bySemanticsLabel('File not found on the gateway.');
    expect(error, findsOneWidget);
    expect(
      tester.getSemantics(error),
      matchesSemantics(
        label: 'File not found on the gateway.',
        isLiveRegion: true,
      ),
    );
    expect(
      find.byKey(const ValueKey('gateway-html-preview-retry')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('preview chip is one excluded-children button node >=48dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = _FakePreviewController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(GatewayHtmlPreviewChip(controller: controller)),
    );
    await tester.pump();

    final chip = find.bySemanticsLabel('Preview: Report');
    expect(chip, findsOneWidget);
    // Children are excluded: no duplicate title/preview nodes.
    expect(find.bySemanticsLabel('Report'), findsNothing);
    expect(find.bySemanticsLabel('Preview'), findsNothing);
    expect(
      tester.getSemantics(chip),
      matchesSemantics(
        label: 'Preview: Report',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('gateway-html-preview-chip')))
          .height,
      greaterThanOrEqualTo(48),
    );
    await tester.tap(chip);
    await tester.pump();
    expect(controller.expanded, isTrue);
    handle.dispose();
  });

  testWidgets('AgentRow is a selected button with tap/long-press actions '
      'and minHeight 48', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    var longPresses = 0;
    await tester.pumpWidget(
      _app(
        AgentRow(
          face: const SizedBox(width: 20, height: 20),
          name: 'Alpha',
          subtitle: 'Agent',
          preview: 'last line',
          when: '09:00',
          selected: true,
          onTap: () => taps++,
          onLongPress: () => longPresses++,
        ),
      ),
    );
    await tester.pump();

    expect(
      tester.getSize(find.byType(AgentRow)).height,
      greaterThanOrEqualTo(48),
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Alpha, Agent, last line, 09:00'),
    );
    expect(
      node,
      matchesSemantics(
        label: 'Alpha, Agent, last line, 09:00',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );
    // No duplicate child text nodes.
    expect(find.bySemanticsLabel('Alpha'), findsNothing);

    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
    owner.performAction(node.id, SemanticsAction.tap);
    owner.performAction(node.id, SemanticsAction.longPress);
    await tester.pump();
    expect(taps, 1);
    expect(longPresses, 1);
    handle.dispose();
  });

  testWidgets('AgentRow trailing IconButton is its own semantics node, '
      'row label intact', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    var trailingTaps = 0;
    await tester.pumpWidget(
      _app(
        AgentRow(
          face: const SizedBox(width: 20, height: 20),
          name: 'Alpha',
          subtitle: 'Agent',
          preview: 'last line',
          when: '09:00',
          selected: true,
          onTap: () => taps++,
          onLongPress: () {},
          trailing: IconButton(
            tooltip: 'More actions for Alpha',
            icon: const Icon(Icons.more_vert),
            onPressed: () => trailingTaps++,
          ),
        ),
      ),
    );
    await tester.pump();

    // Row node: composed label untouched by the trailing control.
    final rowFinder = find.bySemanticsLabel('Alpha, Agent, last line, 09:00');
    expect(rowFinder, findsOneWidget);
    final rowNode = tester.getSemantics(rowFinder);
    expect(
      rowNode,
      matchesSemantics(
        label: 'Alpha, Agent, last line, 09:00',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
        hasLongPressAction: true,
      ),
    );

    // Trailing control: a separate button node, not merged into the row.
    // (IconButton tooltip lands in the node's tooltip, not its label.)
    final trailingFinder = find.byTooltip('More actions for Alpha');
    expect(trailingFinder, findsOneWidget);
    final trailingNode = tester.getSemantics(trailingFinder);
    expect(trailingNode.id, isNot(rowNode.id));
    expect(
      trailingNode,
      matchesSemantics(
        tooltip: 'More actions for Alpha',
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
      ),
    );
    // Not nested inside the row button: no ancestor is the row node, and
    // the row node has no child nodes (no phantom InkWell focus node).
    var ancestor = trailingNode.parent;
    while (ancestor != null) {
      expect(ancestor.id, isNot(rowNode.id));
      ancestor = ancestor.parent;
    }
    expect(rowNode.hasChildren, isFalse);
    expect(
      tester.getSize(find.byType(IconButton)).width,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byType(IconButton)).height,
      greaterThanOrEqualTo(48),
    );

    // Semantics tap on trailing fires only the trailing action.
    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
    owner.performAction(trailingNode.id, SemanticsAction.tap);
    await tester.pump();
    expect(trailingTaps, 1);
    expect(taps, 0);

    // Semantics tap on the row fires only the row action.
    owner.performAction(rowNode.id, SemanticsAction.tap);
    await tester.pump();
    expect(taps, 1);
    expect(trailingTaps, 1);

    // Physical tap on the trailing button does not trigger the row.
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(trailingTaps, 2);
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('AgentOverview face is a change-avatar button >=48dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var changes = 0;
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: AgentOverview(
            face: const SizedBox(width: 24, height: 24),
            name: 'Alpha',
            changeAvatarLabel: 'Change avatar',
            onChangeAvatar: () => changes++,
          ),
        ),
      ),
    );
    await tester.pump();

    final face = find.byKey(const Key('bots-detail-face'));
    expect(face, findsOneWidget);
    expect(tester.getSize(face).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(face).height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(face),
      matchesSemantics(
        label: 'Change avatar',
        isButton: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(face);
    await tester.pump();
    expect(changes, 1);
    handle.dispose();
  });

  testWidgets('mention popup: subtitle in card label, children excluded, '
      'status live region', (tester) async {
    final handle = tester.ensureSemantics();
    final live = ValueNotifier<int>(0);
    addTearDown(live.dispose);
    var status = 'Working';
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showAgentMentionCard(
              context,
              title: 'Alpha',
              handle: 'alpha',
              subtitle: 'Research agent',
              face: const SizedBox(width: 40, height: 40),
              statusText: (_) => status,
              statusColor: (_) => Colors.green,
              live: live,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final card = find.bySemanticsLabel('Alpha, @alpha, Research agent');
    expect(card, findsOneWidget);
    // Visible title/handle/subtitle copies are excluded.
    expect(find.bySemanticsLabel('Alpha'), findsNothing);
    expect(find.bySemanticsLabel('Research agent'), findsNothing);

    final statusNode = find.bySemanticsLabel('Working');
    expect(statusNode, findsOneWidget);
    expect(
      tester.getSemantics(statusNode),
      matchesSemantics(label: 'Working', isLiveRegion: true),
    );

    status = 'Waiting';
    live.value++;
    await tester.pump();
    final waiting = find.bySemanticsLabel('Waiting');
    expect(waiting, findsOneWidget);
    expect(tester.getSemantics(waiting).flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });
}
