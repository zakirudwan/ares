// Accessibility coverage for phone_use_settings, the mobile
// connector card and chat_view (spec:
// docs/hermes-phone-mobile-chat-a11y.md). WCAG: grouping and
// headers (1.3.1), colour not the only signal (1.4.1), touch
// targets >=48dp (2.5.5), name/role/value incl. toggled and
// expanded (4.1.2), status messages (4.1.3). Behaviour itself
// is covered by phone_use_settings_test and
// nextgen_mobile_connector_card_test; this file only proves
// how the surfaces are read with assistive tech. chat_view's
// full surface needs a gateway scope and its disclosure/tool/
// system/command rows are private, so those follow the same
// Semantics(button, expanded, label) + ExcludeSemantics
// pattern proven here and in earlier a11y batches, plus the
// chat regression suites.
import 'dart:convert';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/connector_push.dart';
import 'package:hermes_android/core/services/phone_use_platform.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/mobile_connector_card.dart';
import 'package:hermes_android/nextgen/ui/phone_use_settings.dart';
import 'package:http/http.dart' as http;

/// The semantics node whose label contains [text], read from
/// the real semantics tree.
SemanticsNode _nodeWithLabel(WidgetTester tester, String text) {
  final root = tester
      .binding
      .renderViews
      .single
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  // Ancestor boundaries concatenate child labels, so the
  // most specific node is the one with the shortest label.
  SemanticsNode? found;
  void walk(SemanticsNode node) {
    if (node.label.contains(text) &&
        (found == null || node.label.length < found!.label.length)) {
      found = node;
    }
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  walk(root);
  expect(found, isNotNull, reason: 'no semantics node labelled $text');
  return found!;
}

class _FakePhone extends PhoneUsePlatform {
  _FakePhone(this.current) : super(channel: const MethodChannel('test/phone'));
  PhoneUseStatus current;

  @override
  Future<PhoneUseStatus> status() async => current;

  @override
  Future<PhoneUseStatus> saveSettings(PhoneUseSettings settings) async =>
      current = PhoneUseStatus(supported: true, settings: settings);

  @override
  Future<List<Map<String, Object?>>> audit({int limit = 100}) async => [
    {
      'tool': 'phone_tap',
      'allowed': false,
      'result': 'password_field_blocked',
      'ts': 0,
    },
  ];
}

class _Dashboard extends DashboardClient {
  _Dashboard() : super(host: 'example.test', useHttps: true, proxied: true);

  @override
  Future<http.Response> apiRequest(
    String method,
    String endpoint, {
    Object? body,
    Map<String, String>? queryParameters,
    Duration timeout = const Duration(seconds: 30),
    bool retried = false,
    bool Function()? maySend,
  }) async {
    if (endpoint == 'plugins/hermes-mobile-app-connector/pair') {
      return http.Response(jsonEncode({'paired': false}), 200);
    }
    if (endpoint == 'plugins/ares-push-relay/status') {
      return http.Response(
        jsonEncode({'relay_running': true, 'relay_url': 'http://x'}),
        200,
      );
    }
    return http.Response('', 404);
  }
}

class _Push extends ConnectorPush {
  _Push() : super.forTest();

  @override
  Future<ConnectorPushState> refresh() async => state.value;
}

void main() {
  testWidgets('phone use: headers, named Open, toggled switches, '
      'blocked audit word, >=48dp targets', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(800, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final phone = _FakePhone(
      const PhoneUseStatus(
        supported: true,
        settings: PhoneUseSettings(masterEnabled: true, enabled: {'alarms'}),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: PhoneUseSettingsPage(platform: phone),
      ),
    );
    await tester.pumpAndSettle();

    // Page title and intro heading are headers.
    final title = _nodeWithLabel(tester, 'Phone use');
    expect(title.label, 'Phone use');
    expect(title.flagsCollection.isHeader, isTrue);
    final intro = _nodeWithLabel(tester, 'Let Hermes use this phone');
    expect(intro.flagsCollection.isHeader, isTrue);

    // Guide link is a named button with a full target.
    final guide = _nodeWithLabel(
      tester,
      'How to set up phone use on a remote Hermes server',
    );
    expect(guide.flagsCollection.isButton, isTrue);
    expect(guide.rect.height, greaterThanOrEqualTo(48));

    // Master switch announces its toggled state with its name.
    final master = _nodeWithLabel(tester, 'On. New chats');
    expect(master.label, contains('Phone use'));
    expect(master.flagsCollection.isToggled, Tristate.isTrue);

    // Access fix button names the access it opens, >=48dp,
    // with its own tap action (not swallowed by the row).
    final open = _nodeWithLabel(tester, 'Open · Accessibility service');
    expect(open.flagsCollection.isButton, isTrue);
    expect(open.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    expect(open.rect.height, greaterThanOrEqualTo(48));

    // Category switch is named and toggled; the dense
    // allow-without-asking checkbox still gets a 48dp target.
    final alarms = _nodeWithLabel(tester, 'Alarms and timers');
    expect(alarms.label, contains('Alarms and timers'));
    expect(alarms.flagsCollection.isToggled, Tristate.isTrue);
    final allow = _nodeWithLabel(tester, 'Allow without asking');
    expect(allow.label, contains('Allow without asking'));
    expect(allow.rect.height, greaterThanOrEqualTo(48));

    // Blocked audit entry says so in words, not icon only.
    final audit = _nodeWithLabel(tester, 'phone_tap');
    expect(audit.label, contains('Blocked'));

    handle.dispose();
  });

  testWidgets('mobile connector: header, live status with hint, '
      '>=48dp pair and link targets', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
        home: Scaffold(
          body: NgMobileConnectorCard(
            dashboard: _Dashboard(),
            connectionId: 'conn-1',
            push: _Push(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final title = _nodeWithLabel(tester, 'Hermes Mobile connector');
    expect(title.label, 'Hermes Mobile connector');
    expect(title.flagsCollection.isHeader, isTrue);

    // Status + hint in one live region: the tone colour is
    // never the only signal and changes are announced.
    final status = _nodeWithLabel(tester, 'Not paired ·');
    expect(status.flagsCollection.isLiveRegion, isTrue);

    final pair = tester.getSemantics(
      find.byKey(const ValueKey('ng-mobile-connector-pair')),
    );
    expect(pair.flagsCollection.isButton, isTrue);
    expect(pair.rect.height, greaterThanOrEqualTo(48));

    final link = tester.getSemantics(
      find.byKey(const ValueKey('ng-mobile-connector-plugin-link')),
    );
    expect(link.flagsCollection.isButton, isTrue);
    expect(link.rect.height, greaterThanOrEqualTo(48));

    final refresh = tester.getSemantics(
      find.byKey(const ValueKey('ng-mobile-connector-refresh')),
    );
    expect(refresh.rect.height, greaterThanOrEqualTo(48));

    handle.dispose();
  });
}
