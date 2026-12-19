import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/widgets/hermes_system_ui.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/data/chat_controller.dart';
import 'package:hermes_android/nextgen/data/model_catalog.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/nextgen/nextgen_l10n.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/nextgen/ui/chat_view.dart';
import 'package:hermes_android/nextgen/ui/model_choice_sheet.dart';
import 'package:hermes_android/nextgen/ui/model_sheet.dart';
import 'package:hermes_android/nextgen/ui/nextgen_scope.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/model_options_openapi.dart';

/// Measured from Zach's Galaxy S25 Ultra screenshot (462x1000, ratio 2.1645).
const _s25Size = Size(412, 892);
const _s25Dpr = 3.0;

SavedConnection _connection({bool local = false}) => SavedConnection(
  id: 'c1',
  label: 'Home',
  host: '10.0.0.5',
  port: 9119,
  apiKey: 'test-key',
  desktopGatewayUrl: 'http://10.0.0.5:9119',
  singleLogin: true,
  signInMethod: local ? SavedConnection.localDeviceSignInMethod : 'none',
  dashboardProxied: true,
);

MockClient _client({bool local = false}) => MockClient((request) async {
  if (request.url.path.endsWith('/model/options')) {
    return http.Response(
      jsonEncode({
        'providers': [
          {
            'slug': 'custom',
            'name': 'Custom endpoint',
            'models': ['qwen4-35b-mtp', 'qwen4-72b'],
            'is_current': true,
            'authenticated': true,
          },
          {
            'slug': 'anthropic',
            'name': 'Anthropic',
            'models': ['claude-sonnet-4-5', 'claude-opus-4-5'],
            'is_current': true,
            'authenticated': true,
          },
          {
            'slug': 'openai',
            'name': 'OpenAI',
            'models': ['gpt-5.2', 'gpt-5.2-codex'],
            'is_current': true,
            'authenticated': true,
          },
        ],
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  if (request.url.path.endsWith('/openapi.json')) {
    return http.Response(currentDashboardOpenApi, 200);
  }
  if (local && request.url.path.endsWith('/model/capabilities')) {
    return http.Response(
      jsonEncode({
        'models': {
          'custom/qwen4-35b-mtp': {'on_device': false, 'tools': ['terminal']},
        },
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  return http.Response(
    '{}',
    200,
    headers: {'content-type': 'application/json'},
  );
});

Future<void> _frames(WidgetTester tester, [int count = 20]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  final root = Platform.environment['ARES_WHEEL_PREVIEW'];
  if (root == null || root.isEmpty) return;
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('safe-area-preview-root')),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    final file = File('$root/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes.buffer.asUint8List());
  });
}

void _configureView(
  WidgetTester tester, {
  required Size logicalSize,
  double dpr = _s25Dpr,
  double topPadding = 28,
  double bottomViewPadding = 48,
  double? bottomPadding,
  double keyboard = 0,
  bool gestureNav = false,
  double textScale = 1.0,
}) {
  final effectiveBottomPad =
      bottomPadding ?? (bottomViewPadding - keyboard).clamp(0.0, bottomViewPadding);
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = logicalSize * dpr;
  tester.view.viewPadding = FakeViewPadding(
    top: topPadding * dpr,
    bottom: bottomViewPadding * dpr,
  );
  tester.view.padding = FakeViewPadding(
    top: topPadding * dpr,
    bottom: effectiveBottomPad * dpr,
  );
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard * dpr);
  tester.view.systemGestureInsets = FakeViewPadding(
    left: gestureNav ? 24 * dpr : 0,
    top: topPadding * dpr,
    right: gestureNav ? 24 * dpr : 0,
    bottom: bottomViewPadding * dpr,
  );
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
}

Future<
  ({
    NgChatController chat,
    NextGenGateway gateway,
    MockClient client,
    SharedPreferences prefs,
  })
>
_pumpChat(
  WidgetTester tester, {
  Size logicalSize = _s25Size,
  double dpr = _s25Dpr,
  double topPadding = 28,
  double bottomViewPadding = 48,
  double? bottomPadding,
  double keyboard = 0,
  bool gestureNav = false,
  double textScale = 1.0,
  bool wheel = true,
  bool local = false,
  Widget Function(Widget child)? wrapNavigator,
}) async {
  SharedPreferences.setMockInitialValues({
    NextGenPreferences.wheelModelPickerKey: wheel,
  });
  _configureView(
    tester,
    logicalSize: logicalSize,
    dpr: dpr,
    topPadding: topPadding,
    bottomViewPadding: bottomViewPadding,
    bottomPadding: bottomPadding,
    keyboard: keyboard,
    gestureNav: gestureNav,
    textScale: textScale,
  );
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.platformDispatcher.clearPlatformBrightnessTestValue();
  });

  final client = _client(local: local);
  final dashboard = DashboardClient(
    host: '10.0.0.5',
    proxied: true,
    httpClient: client,
  );
  final gateway = NextGenGateway(
    _connection(local: local),
    dashboard: dashboard,
  );
  final prefs = await SharedPreferences.getInstance();
  final chat = NgChatController(gateway)
    ..provider = 'custom'
    ..model = 'qwen4-35b-mtp'
    ..reasoningEffort = 'high';

  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('safe-area-preview-root'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.dark, NextGenLook.instance),
        builder: (context, child) {
          final wrapped = wrapNavigator?.call(child!) ?? child!;
          return HermesSystemUi(child: NgLocalizationScope(child: wrapped));
        },
        home: NgScope(
          connManager: ConnectionManager(prefs),
          gateway: gateway,
          connections: [gateway.connection],
          switchTo: (_) async {},
          addGateway: () async {},
          signOut: (_) async {},
          reload: () async {},
          signInAgain: () async {},
          child: Scaffold(
            body: NgChatView(
              chat: chat,
              onOpenSidebar: () {},
              onNewChat: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  return (chat: chat, gateway: gateway, client: client, prefs: prefs);
}

Future<void> _disposeChat(
  WidgetTester tester,
  ({
    NgChatController chat,
    NextGenGateway gateway,
    MockClient client,
    SharedPreferences prefs,
  }) opened,
) async {
  await tester.pumpWidget(const SizedBox());
  opened.chat.dispose();
  opened.gateway.dispose();
  opened.client.close();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final fonts = FontLoader('Geist');
    for (final weight in ['Regular', 'Medium', 'SemiBold']) {
      fonts.addFont(
        Future.value(
          File(
            'assets/fonts/geist/Geist-$weight.ttf',
          ).readAsBytesSync().buffer.asByteData(),
        ),
      );
    }
    await fonts.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    NextGenLook.instance
      ..themeMode = ThemeMode.dark
      ..accent = NgAccent.blue
      ..pureBlack = false
      ..glow = true;
  });

  group('Model wheel safe area across nav bars, screens and flows', () {





  });
}
