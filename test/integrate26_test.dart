// Integrate26: mount NgPushPreviewSettings after
// NgMobileConnectorCard (consumer live, defaults unchanged) +
// NgChatToolbarSettingsCard mount DEFERRED (consumer dormant;
// no existing l10n key honestly says so, and a switch that only
// stores a choice must not promise an effect), parse
// tier12, a11y liveRegion batch, short-identical l10n ceilings,
// intl/fake_async lock guard. Leaf: none added, 58 lib files
// still missing vs Ares v5.5.2 (free_models seam not this
// batch, honest).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/bubbles/agent_bubbles_protocol.dart';
import 'package:hermes_android/core/bubbles/agent_bubbles_window.dart';
import 'package:hermes_android/l10n/app_localizations.dart';
import 'package:hermes_android/nextgen/nextgen_preferences.dart';
import 'package:hermes_android/nextgen/theme/nextgen_theme.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/services/canonical_wire.dart';
import 'package:hermes_android/core/services/hermes_sign_in.dart';
import 'package:hermes_android/core/services/live_change_refresher.dart';
import 'package:hermes_android/core/services/notification_prefs.dart';
import 'package:hermes_android/core/services/ws_client.dart' show StreamEvent;

String _src(String path) => File(path).readAsStringSync();
int _count(String haystack, String needle) =>
    needle.allMatches(haystack).length;

class _Spoof {
  _Spoof(this.value);
  final String value;
  @override
  String toString() => value;
}

void main() {
  test('wiring: push previews after connector card, defaults kept', () {
    final settings = _src('lib/nextgen/ui/settings_page.dart');
    expect(_count(settings, "import 'push_previews_settings.dart';"), 1);
    expect(
      _count(
        settings,
        'NgPushPreviewSettings(connectionId: scope.connection.id)',
      ),
      1,
    );
    expect(_count(settings, 'terms: ngPushPreviewTerms,'), 1);
    // Upstream order: connector card, gap, previews, gap.
    final card = settings.indexOf('NgMobileConnectorCard(');
    final previews = settings.indexOf('NgPushPreviewSettings(');
    expect(card, greaterThanOrEqualTo(0));
    expect(previews, greaterThan(card));
    expect(
      settings.substring(card, previews),
      contains('const SizedBox(height: 10),'),
    );
    expect(
      settings.substring(previews, previews + 160),
      contains('const SizedBox(height: 10),'),
    );
    // One mount across lib (definition + this mount).
    var mounts = 0;
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) {
        mounts += _count(e.readAsStringSync(), 'NgPushPreviewSettings(');
      }
    }
    expect(mounts, 2);
    // Allowance exact in leaf_misc.
    final leafMisc = _src('test/ares_v552_leaf_misc_test.dart');
    expect(_count(leafMisc, "'push_previews_settings.dart',"), 1);
    expect(
      _count(leafMisc, "'lib/nextgen/ui/push_previews_settings.dart',"),
      1,
    );
    // Defaults unchanged: previews on, lock screen off.
    expect(NotificationPrefs.defaults.pushPreviews, isTrue);
    expect(NotificationPrefs.defaults.pushPreviewsLockScreen, isFalse);
    expect(NotificationPrefs.defaults.pushLockScreen, isFalse);
  });

  test('wiring: chat toolbar mount deferred, leaf dormant', () {
    final settings = _src('lib/nextgen/ui/settings_page.dart');
    // No mount, no import, no search item: the consumer is
    // dormant and no existing l10n key honestly labels that,
    // so the card is not mounted at all (reviewer blocker).
    // Mounting it also pushed ng-reopen-chat off-screen in
    // settings_redesign_test (tap center y=1108 > 600).
    expect(_count(settings, "import 'chat_toolbar_settings.dart';"), 0);
    expect(_count(settings, "id: 'ng.chat.toolbar'"), 0);
    expect(_count(settings, 'NgChatToolbarSettingsCard('), 0);
    expect(_count(settings, 'NgChatToolbarSettingsCard mount deferred'), 1);
    var mounts = 0;
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) {
        mounts += _count(e.readAsStringSync(), 'NgChatToolbarSettingsCard(');
      }
    }
    expect(mounts, 1, reason: 'definition only, no mount');
    // Consumer dormant honestly: the selection store is read
    // only by the settings card itself, nowhere else in lib.
    final readers = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is File &&
          e.path.endsWith('.dart') &&
          e.readAsStringSync().contains('NgChatToolbarSelection')) {
        readers.add(e.path);
      }
    }
    expect(readers..sort(), [
      'lib/nextgen/chat_toolbar_selection.dart',
      'lib/nextgen/ui/chat_toolbar_settings.dart',
    ]);
    // The 2 toolbar ARB keys went with the deferred mount:
    // absent from en, every locale ARB, and generated getters.
    for (final locale in const [
      'en',
      'ar',
      'de',
      'es',
      'fr',
      'ja',
      'ko',
      'pl',
      'pt',
      'pt_BR',
      'ru',
      'uk',
      'zh',
      'zh_Hans',
      'zh_Hant',
    ]) {
      final arb =
          jsonDecode(_src('lib/l10n/app_$locale.arb')) as Map<String, dynamic>;
      expect(
        arb.containsKey('ng_chat_toolbar_actions'),
        isFalse,
        reason: locale,
      );
      expect(
        arb.containsKey('ng_chat_toolbar_actions_hint'),
        isFalse,
        reason: locale,
      );
    }
    for (final e in Directory('lib/l10n').listSync()) {
      if (e is File && e.path.endsWith('.dart')) {
        expect(
          _count(e.readAsStringSync(), 'ng_chat_toolbar_actions'),
          0,
          reason: e.path,
        );
      }
    }
  });

  test('parse tier12: live change request_ids + finite counts', () {
    StreamEvent cancelled(Map<String, dynamic> data) =>
        StreamEvent(type: 'approval.cancelled', data: data);
    // Exact control parses, blank entries skipped as before.
    final ok = ApprovalCancelledEvent.fromEvent(
      cancelled({
        'session_id': 's1',
        'cancelled_count': 2,
        'request_ids': [' r1 ', '', 'r2'],
      }),
    );
    expect(ok?.requestIds, ['r1', 'r2']);
    expect(ok?.cancelledCount, 2);
    // Non-string entries decline (spoof, number, null, map).
    for (final bad in <Object?>[
      _Spoof('r1'),
      7,
      null,
      {'id': 'r1'},
      true,
    ]) {
      expect(
        ApprovalCancelledEvent.fromEvent(
          cancelled({
            'session_id': 's1',
            'request_ids': ['r0', bad],
          }),
        ),
        isNull,
        reason: '$bad',
      );
    }
    // Present non-List declines; absent/null keep parsing.
    expect(
      ApprovalCancelledEvent.fromEvent(
        cancelled({'session_id': 's1', 'request_ids': 'r1'}),
      ),
      isNull,
    );
    expect(
      ApprovalCancelledEvent.fromEvent(
        cancelled({'session_id': 's1', 'request_ids': null}),
      )?.requestIds,
      isEmpty,
    );
    // Non-finite / unsafe cancelled_count falls back to 0.
    for (final bad in [double.infinity, double.nan, 1e30]) {
      expect(
        ApprovalCancelledEvent.fromEvent(
          cancelled({'session_id': 's1', 'cancelled_count': bad}),
        )?.cancelledCount,
        0,
        reason: '$bad',
      );
    }
    StreamEvent progress(Map<String, dynamic> data) =>
        StreamEvent(type: 'session.resume_progress', data: data);
    expect(
      SessionResumeProgressEvent.fromEvent(
        progress({'status': 'complete', 'message_count': 5}),
      )?.messageCount,
      5,
    );
    for (final bad in [double.infinity, double.nan, 1e30, '5']) {
      expect(
        SessionResumeProgressEvent.fromEvent(
          progress({'status': 'complete', 'message_count': bad}),
        )?.messageCount,
        isNull,
        reason: '$bad',
      );
    }
  });

  test('parse tier12: canonical bot sender fields non-string', () {
    final wire = CanonicalWire(generationFor: (_) => null);
    Map<String, dynamic> deliver(Map<String, dynamic> extra) =>
        wire.prepare('bot_relay.deliver', {
          'id': 'delivery-1',
          'profile': 'work',
          'message': 'Message from 🤖 Sam (@sam): hello',
          ...extra,
        }).params;
    // Exact control keeps the upstream stamp/author shape.
    final ok = deliver({
      'from_profile': 'default',
      'from_handle': 'sam',
      'from_connection': 'conn-1',
    });
    expect(ok['author'], {
      'id': 'bot:conn-1/default',
      'name': 'sam',
      'is_bot': true,
    });
    expect(ok['message'], 'Message from 🤖 Sam (@sam@conn-1): hello');
    // Absent and null sender fields keep the old routes.
    expect(deliver({})['author'], isNull);
    expect(deliver({'from_profile': null})['author'], isNull);
    // Present non-string declines per field, subject exact.
    for (final field in const [
      'from_profile',
      'from_connection',
      'from_handle',
    ]) {
      for (final bad in <Object?>[_Spoof('sam'), 7, true]) {
        expect(
          () => deliver({
            'from_profile': 'default',
            'from_handle': 'sam',
            'from_connection': 'conn-1',
            field: bad,
          }),
          throwsA(
            isA<CanonicalWireRefusal>()
                .having(
                  (e) => e.kind,
                  'kind',
                  CanonicalRefusalKind.sessionOptions,
                )
                .having((e) => e.method, 'method', 'bot_relay.deliver')
                .having((e) => e.subject, 'subject', field),
          ),
          reason: '$field $bad',
        );
      }
    }
  });

  test('parse tier12: capability enabled present non-bool', () async {
    CapabilityAdmin admin(String skillsBody, String mcpBody) => CapabilityAdmin(
      profile: 'work',
      rest: (method, path, {query, body, timeout}) async =>
          CapabilityResponse(200, path == 'skills' ? skillsBody : mcpBody),
    );
    // Absent keeps the upstream default (enabled), exact bool
    // values pass through for both skill and MCP rows.
    final ok = admin(
      '{"skills":[{"name":"a"},{"name":"b","enabled":false},'
          '{"name":"c","enabled":true}]}',
      '{"servers":[{"name":"m1"},{"name":"m2","enabled":false}]}',
    );
    expect((await ok.skills()).map((s) => s.enabled), [true, false, true]);
    expect((await ok.mcpServers()).map((s) => s.enabled), [true, false]);
    // Present non-bool (null included) declines both row kinds.
    for (final bad in ['"false"', '0', 'null', '"yes"']) {
      final skillBad = admin(
        '{"skills":[{"name":"a","enabled":$bad}]}',
        '{"servers":[]}',
      );
      await expectLater(
        skillBad.skills(),
        throwsA(isA<CapabilityException>()),
        reason: 'skill $bad',
      );
      final mcpBad = admin(
        '{"skills":[]}',
        '{"servers":[{"name":"m","enabled":$bad}]}',
      );
      await expectLater(
        mcpBad.mcpServers(),
        throwsA(isA<CapabilityException>()),
        reason: 'mcp $bad',
      );
    }
  });

  test('parse tier12: hermes sign-in expires + identity', () {
    Map<String, dynamic> session(Map<String, dynamic> extra) => {
      'access_token': 'at',
      'refresh_token': 'rt',
      'expires_at': 9999999999,
      'provider': 'oidc',
      'user_id': 'u1',
      ...extra,
    };
    final ok = NativeSession.fromJson(session({}));
    expect(ok?.expiresAt, 9999999999);
    expect(ok?.provider, 'oidc');
    expect(ok?.userId, 'u1');
    // Absent/null identity keeps parsing.
    expect(
      NativeSession.fromJson(
        session({'provider': null, 'user_id': null}),
      )?.provider,
      isNull,
    );
    // Non-finite expires_at declines the session.
    for (final bad in [double.infinity, double.negativeInfinity, double.nan]) {
      expect(
        NativeSession.fromJson(session({'expires_at': bad})),
        isNull,
        reason: '$bad',
      );
    }
    // Present non-string identity declines the session.
    for (final field in const ['provider', 'user_id']) {
      for (final bad in <Object?>[_Spoof('oidc'), 7, true]) {
        expect(
          NativeSession.fromJson(session({field: bad})),
          isNull,
          reason: '$field $bad',
        );
      }
    }
    // AuthUser: non-string identity declines to null field,
    // exact strings pass, label falls back without spoofing.
    final user = AuthUser.fromJson({
      'user_id': 7,
      'provider': _Spoof('oidc'),
      'email': 'a@example.com',
    });
    expect(user.userId, isNull);
    expect(user.provider, isNull);
    expect(user.label, 'a@example.com');
    final exact = AuthUser.fromJson({'user_id': 'u1', 'provider': 'oidc'});
    expect(exact.userId, 'u1');
    expect(exact.provider, 'oidc');
  });

  test('a11y liveRegion batch exact counts', () {
    final bots = _src('lib/core/screens/bots_screen.dart');
    expect(_count(bots, "key: const Key('bots-install-error')"), 1);
    expect(_count(bots, 'liveRegion: true'), 5);
    final space = _src('lib/core/widgets/space_migration_preview.dart');
    expect(_count(space, 'liveRegion: true'), 1);
    expect(
      space,
      contains('migration_failed_local_spaces_were_kept_unchanged'),
    );
    final project = _src('lib/core/widgets/project_detail_screen.dart');
    // Search no-matches EmptyState announces (filter result);
    // the offline notice keeps its own live region.
    expect(_count(project, 'liveRegion: true'), 2);
    expect(
      _count(
        project,
        'icon: Icons.search_off,\n                liveRegion: true,',
      ),
      1,
    );
    // Announcement label is static (no query): a label embedding
    // the query re-announces per keystroke. Visual message may
    // still embed the query.
    expect(_count(project, 'semanticLabel: context.l10n.no_matches,'), 1);
    expect(_count(project, 'semanticLabel:'), 1);
    final components = _src('lib/core/widgets/hermes_components.dart');
    expect(_count(components, 'final String? semanticLabel;'), 1);
    expect(
      _count(components, "label: semanticLabel ?? '\$title \u00b7 \$message',"),
      1,
    );
    final gateway = _src('lib/nextgen/ui/gateway_html_preview_pane.dart');
    expect(_count(gateway, 'ExcludeSemantics('), 1);
    expect(_count(gateway, 'LinearProgressIndicator('), 1);
    expect(_count(gateway, 'liveRegion: true'), 2);
    final desktop = _src('lib/nextgen/ui/desktop_local_runtime_view.dart');
    // Six error displays: install, visible/action, models,
    // per-job, HF search, HF files.
    expect(_count(desktop, 'liveRegion: true'), 6);
    final booster = _src('lib/nextgen/ui/model_booster_install_page.dart');
    expect(_count(booster, 'liveRegion: true'), 2);
    expect(_count(booster, 'ExcludeSemantics('), 1);
    final host = _src('lib/nextgen/ui/host_browser_page.dart');
    expect(_count(host, 'liveRegion: true'), 2);
    expect(_count(host, 'liveRegion: _installError != null,'), 1);
    final plugins = _src('lib/nextgen/ui/server_plugins_page.dart');
    expect(_count(plugins, 'liveRegion: true'), 2);
    expect(_count(plugins, "key: ValueKey('server-plugin-error-"), 1);
    final bubbles = _src('lib/core/bubbles/agent_bubbles_window.dart');
    expect(_count(bubbles, 'visualDensity'), 0);
    expect(_count(bubbles, 'liveRegion: true'), 1);
  });

  test('l10n short-identical ceilings exact + deps lock guard', () {
    // Per-locale short (<=20 chars) identical-to-English
    // ceilings, exact measured values; debt may only shrink.
    const ceilings = <String, int>{
      'ar': 50,
      'de': 181,
      'es': 121,
      'fr': 154,
      'ja': 83,
      'ko': 85,
      'pl': 90,
      'pt': 124,
      'pt_BR': 133,
      'ru': 87,
      'uk': 59,
      'zh': 81,
      'zh_Hans': 81,
      'zh_Hant': 47,
    };
    Map<String, dynamic> arb(String locale) =>
        jsonDecode(_src('lib/l10n/app_$locale.arb')) as Map<String, dynamic>;
    final en = arb('en');
    var total = 0;
    for (final entry in ceilings.entries) {
      var count = 0;
      for (final e in arb(entry.key).entries) {
        if (e.key.startsWith('@')) continue;
        final english = en[e.key];
        if (english is String && e.value == english && english.length <= 20) {
          count++;
        }
      }
      expect(count, lessThanOrEqualTo(entry.value), reason: entry.key);
      total += count;
    }
    expect(total, lessThanOrEqualTo(1376));
    // SDK-paired deps stay lock-pinned exact (version + sha).
    final lock = _src('pubspec.lock');
    expect(
      lock,
      contains(
        '  intl:\n'
        '    dependency: "direct main"\n'
        '    description:\n'
        '      name: intl\n'
        '      sha256: "3df61194eb431efc39c4ceba583b95633a403f46c9fd341e550ce0bfa50e9aa5"\n'
        '      url: "https://pub.dev"\n'
        '    source: hosted\n'
        '    version: "0.20.2"',
      ),
    );
    expect(
      lock,
      contains(
        '  fake_async:\n'
        '    dependency: "direct dev"\n'
        '    description:\n'
        '      name: fake_async\n'
        '      sha256: "5368f224a74523e8d2e7399ea1638b37aecfca824a3cc4dfdf77bf1fa905ac44"\n'
        '      url: "https://pub.dev"\n'
        '    source: hosted\n'
        '    version: "1.3.3"',
      ),
    );
    // Leaf honest: no free_models seam adopted this batch.
    expect(Directory('lib/core/free_models').existsSync(), isFalse);
  });

  test('revise: native preview gate + cancelVisible exact', () {
    final kt = _src(
      'android/app/src/main/kotlin/com/hermesagent/hermes_android/'
      'ConnectorPush.kt',
    );
    // Prefs read once from the Dart store, defaults matching Dart
    // (previews true, lock screen false).
    expect(_count(kt, 'previewPolicy(notificationPrefs(context))'), 1);
    expect(
      _count(kt, 'getString("flutter.hermes_notification_prefs", null)'),
      1,
    );
    expect(_count(kt, '"FlutterSharedPreferences"'), 1);
    expect(_count(kt, 'optBoolean("pushPreviews", true)'), 1);
    expect(_count(kt, 'optBoolean("pushPreviewsLockScreen", false)'), 1);
    expect(
      _count(kt, 'return PreviewPolicy(show, show && prefs.optBoolean('),
      1,
    );
    // Previews off never opens the sealed preview: the single call
    // site is gated, the only other occurrence is the definition.
    expect(
      _count(
        kt,
        'val opened = if (policy.show) '
        'openPreview(context, envelope, installId) else null',
      ),
      1,
    );
    expect(_count(kt, 'openPreview('), 2);
    // Lock screen public only with an opened preview + opt-in;
    // otherwise private with the redacted public version.
    expect(_count(kt, 'lockScreen = opened != null && policy.lockScreen'), 1);
    expect(
      _count(
        kt,
        '.setVisibility(if (lockScreen) Notification.VISIBILITY_PUBLIC '
        'else Notification.VISIBILITY_PRIVATE)',
      ),
      1,
    );
    expect(
      _count(kt, '.apply { if (!lockScreen) setPublicVersion(public) }'),
      1,
    );
    // cancelVisible: Dart invoke and the MainActivity handler that
    // takes visible connector notifications down, exactly once each.
    final dart = _src('lib/core/services/connector_push.dart');
    expect(_count(dart, "invokeMethod('cancelVisible')"), 1);
    final main = _src(
      'android/app/src/main/kotlin/com/hermesagent/hermes_android/'
      'MainActivity.kt',
    );
    expect(
      _count(
        main,
        '"cancelVisible" -> { ConnectorPush.cancelAll(this); '
        'result.success(null) }',
      ),
      1,
    );
    // Docs tell the truth about the defaults, no stale dormant claim.
    final settings = _src('lib/nextgen/ui/push_previews_settings.dart');
    expect(_count(settings, 'default on; the lock-screen switch is opt-in'), 1);
    expect(settings, isNot(contains('Both\n/// switches default off')));
    final prefs = _src('lib/core/services/notification_prefs.dart');
    expect(prefs, isNot(contains('Dormant in this fork')));
    expect(_count(prefs, 'does not open the'), 1);
    // Native gate behaviour is pinned by its own Robolectric test.
    final native = _src(
      'android/app/src/test/kotlin/com/hermesagent/hermes_android/'
      'ConnectorPushPreviewTest.kt',
    );
    expect(_count(native, 'fun previewPolicyDefaultsMatchDart()'), 1);
    expect(
      _count(native, 'fun cancelAllTakesDownOnlyConnectorNotifications()'),
      1,
    );
  });

  testWidgets('bubbles header buttons keep 48dp targets', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: nextGenTheme(Brightness.light, NextGenLook.instance),
        home: AgentBubblesSurface(
          agents: const [
            BubbleAgent(name: 'a', title: 'A', god: 'g', tone: 't'),
          ],
          selectedAgent: 'a',
          onToggleAgent: (_) {},
          onCollapse: () {},
          onSend: (_, _) {},
          onOpenInMain: (_) {},
          onDismiss: () {},
        ),
      ),
    );
    await tester.pump();
    for (final key in const [
      'agent-bubble-open-main',
      'agent-bubble-collapse',
    ]) {
      final size = tester.getSize(find.byKey(Key(key)));
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
    }
    expect(tester.takeException(), isNull);
  });
}
