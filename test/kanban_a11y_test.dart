// Accessibility coverage for the Kanban board (spec:
// docs/hermes-kanban-a11y.md). WCAG: reading order/grouping
// (1.3.1), colour not the only signal (1.4.1), touch targets
// >=48dp (2.5.5), single-pointer alternative to drag/long-press
// (2.5.1), name/role/value incl. selected/expanded/header
// (4.1.2), status messages (4.1.3). Board behaviour itself is
// covered by kanban_board_test; this file only proves how it is
// read and operated with assistive tech.
import 'dart:ui' show CheckedState, SemanticsAction, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/screens/kanban_board_screen.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/kanban_review_fixture.dart';

/// The semantics node whose label contains [text], read from the
/// real semantics tree.
SemanticsNode _nodeWithLabel(WidgetTester tester, String text) {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  SemanticsNode? found;
  void walk(SemanticsNode node) {
    if (found != null) return;
    if (node.label.contains(text)) {
      found = node;
      return;
    }
    node.visitChildren((child) {
      walk(child);
      return found == null;
    });
  }

  walk(root);
  expect(found, isNotNull, reason: 'no semantics node labelled $text');
  return found!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('kanban: card one button node, selected announced, '
      'headers, board title, >=48dp targets, collapsed lane, '
      'clear search named', (tester) async {
    final handle = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = KanbanReviewApi();
    final owner = kanbanReviewOwner(api.client);
    addTearDown(owner.close);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: KanbanBoardScreen(
          owner: owner,
          route: owner.route(),
          connection: kanbanReviewConnection,
          enableLivePolling: false,
        ),
      ),
    );
    await kanbanShown(tester, find.byKey(const Key('kanban-card-t_ready_0')));
    await kanbanStep(tester, 3);

    // Card: id + title + column + priority + assignee in ONE
    // button node, with tap and long-press actions.
    final card = _nodeWithLabel(tester, 'Ready card 0');
    expect(card.label, contains('t_ready_0'));
    expect(card.label, contains('Ready'));
    expect(card.label, contains('P1'));
    expect(card.label, contains('@work'));
    expect(card.flagsCollection.isButton, isTrue);
    expect(card.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(
      card.getSemanticsData().hasAction(SemanticsAction.longPress),
      isTrue,
    );
    expect(card.hint, contains('Open details'));

    // Card actions menu is its own >=48dp node.
    final menuRect = tester
        .getSemantics(find.byKey(const Key('kanban-move-t_ready_0')))
        .rect;
    expect(menuRect.width, greaterThanOrEqualTo(48));
    expect(menuRect.height, greaterThanOrEqualTo(48));

    // Column header is a header; add/collapse are >=48dp.
    final header = _nodeWithLabel(tester, 'Ready · 2');
    expect(header.flagsCollection.isHeader, isTrue);
    for (final tip in ['Add to Ready', 'Collapse Ready']) {
      final rect = tester.getSemantics(find.byTooltip(tip)).rect;
      expect(rect.width, greaterThanOrEqualTo(48), reason: tip);
      expect(rect.height, greaterThanOrEqualTo(48), reason: tip);
    }

    // Board title: button with boards hint, >=48dp tall, active
    // count folded into the same label.
    final title = _nodeWithLabel(tester, 'Kanban · default');
    expect(title.flagsCollection.isButton, isTrue);
    expect(title.hint, contains('Kanban boards'));
    expect(title.rect.height, greaterThanOrEqualTo(48));

    // Long-press semantics selects the card (alternative to the
    // touch long-press the drag owns): selection bar appears and
    // the card announces selected, checkbox is >=48dp.
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      card.id,
      SemanticsAction.longPress,
    );
    await kanbanStep(tester, 3);
    expect(find.byKey(const Key('kanban-selection-bar')), findsOneWidget);
    final selectedCard = _nodeWithLabel(tester, 'Ready card 0');
    expect(selectedCard.flagsCollection.isSelected, Tristate.isTrue);
    final otherCard = _nodeWithLabel(tester, 'Ready card 1');
    expect(otherCard.flagsCollection.isSelected, Tristate.isFalse);
    // The visual checkbox must not add its own unnamed checked
    // node: the card button already announces label, selected
    // state and the select hint (WCAG 4.1.2 name/role/value).
    final root = tester
        .binding
        .renderViews
        .single
        .owner!
        .semanticsOwner!
        .rootSemanticsNode!;
    final unnamedChecked = <SemanticsNode>[];
    void walkChecked(SemanticsNode node) {
      if (node.flagsCollection.isChecked != CheckedState.none &&
          node.label.isEmpty) {
        unnamedChecked.add(node);
      }
      node.visitChildren((child) {
        walkChecked(child);
        return true;
      });
    }

    walkChecked(root);
    expect(
      unnamedChecked,
      isEmpty,
      reason: 'unnamed checked semantics node(s) beside card button',
    );
    expect(selectedCard.hint, contains('Select card'));
    final checkSize = tester.getSize(
      find.byKey(const Key('kanban-select-t_ready_0')),
    );
    expect(checkSize.width, greaterThanOrEqualTo(48));
    expect(checkSize.height, greaterThanOrEqualTo(48));

    // Toggling through the card semantics tap deselects and
    // reselects without the checkbox node.
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      selectedCard.id,
      SemanticsAction.tap,
    );
    await kanbanStep(tester, 3);
    expect(
      _nodeWithLabel(tester, 'Ready card 0').flagsCollection.isSelected,
      Tristate.isFalse,
    );
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      _nodeWithLabel(tester, 'Ready card 0').id,
      SemanticsAction.tap,
    );
    await kanbanStep(tester, 3);
    expect(
      _nodeWithLabel(tester, 'Ready card 0').flagsCollection.isSelected,
      Tristate.isTrue,
    );

    // The visual checkbox is out of focus traversal too: no
    // silent keyboard stop beside the card button.
    expect(
      find.ancestor(
        of: find.byKey(const Key('kanban-select-t_ready_0')),
        matching: find.byType(ExcludeFocus),
      ),
      findsOneWidget,
    );

    // Direct visual tap on the checkbox still toggles.
    await tester.tap(find.byKey(const Key('kanban-select-t_ready_0')));
    await kanbanStep(tester, 3);
    expect(
      _nodeWithLabel(tester, 'Ready card 0').flagsCollection.isSelected,
      Tristate.isFalse,
    );
    await tester.tap(find.byKey(const Key('kanban-select-t_ready_0')));
    await kanbanStep(tester, 3);
    expect(
      _nodeWithLabel(tester, 'Ready card 0').flagsCollection.isSelected,
      Tristate.isTrue,
    );

    // Clear selection again through the bar's own control.
    await tester.tap(find.text('Clear'));
    await kanbanStep(tester, 3);
    expect(find.byKey(const Key('kanban-selection-bar')), findsNothing);

    // Collapse the Ready lane: the collapsed strip is a button
    // announcing expanded=false; its tap action reopens it.
    await tester.tap(find.byTooltip('Collapse Ready'));
    await kanbanStep(tester, 3);
    expect(find.byKey(const Key('kanban-collapsed-ready')), findsOneWidget);
    final lane = _nodeWithLabel(tester, 'Ready (2)');
    expect(lane.flagsCollection.isButton, isTrue);
    expect(lane.flagsCollection.isExpanded, Tristate.isFalse);
    tester.binding.renderViews.single.owner!.semanticsOwner!.performAction(
      lane.id,
      SemanticsAction.tap,
    );
    await kanbanStep(tester, 3);
    expect(find.byKey(const Key('kanban-collapsed-ready')), findsNothing);
    expect(find.byKey(const Key('kanban-card-t_ready_0')), findsOneWidget);

    // Clear-search button is named once a query exists.
    await tester.enterText(find.byKey(const Key('kanban-search')), 'ready');
    await kanbanStep(tester, 3);
    expect(find.byTooltip('Clear search'), findsOneWidget);

    handle.dispose();
  });
}
