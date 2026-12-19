// "Show chats that need you first" (PR #478): the sidebar order and reason
// line from that PR sit behind a switch that is off by default.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/settings/settings_browser.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/sidebar_attention_first_setting.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/sidebar_attention_first_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _en = lookupAppLocalizations(const Locale('en'));



void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    nextGenSidebarAttentionFirst.value = false;
  });
  tearDown(() => nextGenSidebarAttentionFirst.value = false);


  testWidgets('switch row toggles the preference and search finds it', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final item = ngSidebarAttentionFirstSettingsItem(prefs);
    expect(item.category, SettingsCategory.chat);
    Widget host(Widget child) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
      home: Scaffold(body: child),
    );
    await tester.pumpWidget(host(SettingsBrowser(items: [item])));
    for (final query in ['need you first', 'approval needed']) {
      await tester.enterText(
        find.byKey(const ValueKey('settings-search')),
        query,
      );
      await tester.pump();
      expect(
        find.byKey(
          const ValueKey('settings-result-ng.chat.sidebarAttentionFirst'),
        ),
        findsOneWidget,
        reason: query,
      );
    }
    await tester.pumpWidget(
      host(Builder(builder: (context) => item.builder(context))),
    );
    final tile = find.byKey(
      const ValueKey('ng-sidebar-attention-first-setting'),
    );
    expect(find.text(_en.ng_sidebar_attention_first_title), findsOneWidget);
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    await tester.tap(tile);
    await tester.pump();
    expect(nextGenSidebarAttentionFirst.value, isTrue);
    expect(prefs.getBool(ngSidebarAttentionFirstKey), isTrue);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    await tester.tap(tile);
    await tester.pump();
    expect(nextGenSidebarAttentionFirst.value, isFalse);
    expect(prefs.getBool(ngSidebarAttentionFirstKey), isFalse);
  });

}
