import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/models/discover_catalog.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/discover_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(Widget child) => MaterialApp(
  locale: const Locale('en'),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: nextGenTheme(Brightness.light, NextGenLook.instance),
  home: child,
);

DiscoverCatalog _catalog() => DiscoverCatalog.fromResult({
  'schema': 1,
  'items': [
    {
      'id': 'alpha',
      'kind': 'skill',
      'name': 'Alpha',
      'description': 'First skill',
      'source': 'ann/alpha',
    },
    {'id': 'beta', 'kind': 'plugin', 'name': 'Beta'},
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('list is read-only, labelled, >=48dp, detail opens', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _host(NgDiscoverPage(loader: () async => _catalog())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Discover'), findsWidgets);
    expect(
      find.text('Browsing only. Nothing is installed from this page.'),
      findsOneWidget,
    );
    expect(find.text('Alpha'), findsOneWidget);
    expect(find.text('Install'), findsNothing);
    expect(find.byType(Image), findsNothing);
    final tile = find.byKey(const ValueKey('ng-discover-skill-alpha'));
    expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Source: ann/alpha'), findsOneWidget);
    expect(find.text('First skill'), findsOneWidget);
    expect(find.text('Install'), findsNothing);
    handle.dispose();
  });

  testWidgets('search filters locally, no-results is honest', (tester) async {
    await tester.pumpWidget(
      _host(NgDiscoverPage(loader: () async => _catalog())),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ng-discover-search')),
      'beta',
    );
    await tester.pumpAndSettle();
    expect(find.text('Beta'), findsOneWidget);
    expect(find.text('Alpha'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('ng-discover-search')),
      'zzz',
    );
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches your search.'), findsOneWidget);
  });

  testWidgets('empty catalog says unavailable, not Fleet', (tester) async {
    await tester.pumpWidget(
      _host(
        NgDiscoverPage(
          loader: () async =>
              DiscoverCatalog.fromResult({'schema': 1, 'items': <Object?>[]}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Discover is not available yet.'), findsOneWidget);
    expect(find.text('Gateway fleet'), findsNothing);
  });

  testWidgets('load failure offers retry and recovers', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _host(
        NgDiscoverPage(
          loader: () async {
            calls++;
            if (calls == 1) throw StateError('boom');
            return _catalog();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load Discover.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget);
  });
}
