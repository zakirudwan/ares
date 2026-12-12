// Live compatibility harness against a real Hermes Agent v1.0.2
// `hermes serve` (loopback, basic-auth dummy, custom-provider stub).
//
// Opt-in only: without --dart-define=HERMES_LIVE_URL=... every test skips,
// so the normal suite never touches a server. Example:
//
//   flutter test --no-pub test/live_hermes_v102_test.dart \
//     --dart-define=HERMES_LIVE_URL=http://127.0.0.1:PORT \
//     --dart-define=HERMES_LIVE_USER=live \
//     --dart-define=HERMES_LIVE_PASS=dummy \
//     --dart-define=HERMES_LIVE_RUST_LIB=/abs/path/libares_rust.so \
//     --dart-define=HERMES_LIVE_EVIDENCE=/abs/path/evidence.json
//
// The harness drives the real client (GatewayProbe, HermesSignIn,
// DashboardClient, NextGenGateway, WsClient) and records each checklist
// gate plus the Rust fallback counter. Evidence carries gate names,
// statuses, frame types and counter ints only: no credentials, tickets,
// session ids, or message bodies beyond the stub's own marker words.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/services/connection_manager.dart';
import 'package:hermes_android/core/services/hermes_sign_in.dart';
import 'package:hermes_android/core/services/ws_client.dart';
import 'package:hermes_android/core/utils/rust_fallback_counter.dart';
import 'package:hermes_android/nextgen/data/nextgen_gateway.dart';
import 'package:hermes_android/src/rust/api/nextgen_gateway.dart' as rust_ngw;
import 'package:hermes_android/src/rust/frb_generated.dart' show RustLib;
import 'package:http/http.dart' as http;

const _url = String.fromEnvironment('HERMES_LIVE_URL');
const _user = String.fromEnvironment('HERMES_LIVE_USER');
const _pass = String.fromEnvironment('HERMES_LIVE_PASS');
const _rustLib = String.fromEnvironment('HERMES_LIVE_RUST_LIB');
const _evidencePath = String.fromEnvironment('HERMES_LIVE_EVIDENCE');

void main() {
  test(
    'live Hermes Agent v1.0.2 checklist',
    () async {
      final gates = <String, Map<String, Object?>>{};
      final frameTypes = <String>[];

      Future<bool> gate(String name, Future<String> Function() body) async {
        try {
          final detail = await body().timeout(const Duration(seconds: 90));
          gates[name] = {'ok': true, 'detail': detail};
          return true;
        } catch (e) {
          gates[name] = {'ok': false, 'detail': _sanitize('$e')};
          return false;
        }
      }

      // Gate 0: the Rust core must actually load. main.dart swallows init
      // failure, so a live run that never loaded Rust would silently prove
      // only the Dart fallbacks.
      await gate('rust_lib_loaded', () async {
        HermesSignInVault.resetForTesting();
        try {
          if (_rustLib.isNotEmpty) {
            await RustLib.init(externalLibrary: ExternalLibrary.open(_rustLib));
          } else {
            await RustLib.init();
          }
        } catch (e) {
          // flutter_test_config may have loaded the core already.
          if (!'$e'.contains('twice')) rethrow;
        }
        final probe = rust_ngw.ngwLoopContinue(running: true, disposed: false);
        if (!probe) throw StateError('rust probe returned false');
        RustFallbackCounter.reset();
        return 'init+probe ok';
      });

      final url = GatewayUrl.parse(_url);
      final uri = Uri.parse(_url);
      final connection = SavedConnection(
        id: 'live-v102',
        label: 'live-v102',
        host: uri.host,
        port: uri.port,
        apiKey: '',
        useHttps: uri.scheme == 'https',
        desktopGatewayUrl: _url,
        dashboardPortOverride: uri.port,
        dashboardUsername: _user,
        dashboardPassword: _pass,
        singleLogin: true,
        signInMethod: 'password',
      );
      final dashboard = DashboardClient.fromConnection(connection);
      final gateway = NextGenGateway(connection, dashboard: dashboard);
      final events = <StreamEvent>[];
      final eventSub = gateway.events.listen((e) {
        events.add(e);
        if (!frameTypes.contains(e.type)) frameTypes.add(e.type);
      });

      try {
        await gate('status', () async {
          final result = await GatewayProbe().probe(url);
          if (result is! ProbeReachable) {
            throw StateError('probe ${result.runtimeType}');
          }
          return 'version=${result.status.version} '
              'authRequired=${result.status.authRequired}';
        });

        await gate('providers', () async {
          final res = await http.get(Uri.parse('$_url/api/auth/providers'));
          if (res.statusCode != 200) {
            throw StateError('HTTP ${res.statusCode}');
          }
          final decoded = jsonDecode(res.body);
          final text = jsonEncode(decoded);
          if (!text.contains('basic')) {
            throw StateError('basic provider not listed');
          }
          return 'basic listed';
        });

        await gate('login', () async {
          final result = await HermesSignIn().passwordSignIn(
            url,
            username: _user,
            password: _pass,
          );
          if (result is! SignInOk) {
            throw StateError('sign-in ${result.runtimeType}');
          }
          return 'password sign-in ok';
        });

        await gate('me', () async {
          final headers = await dashboard.authHeaders();
          final me = await HermesSignIn().me(url, authHeaders: headers);
          if (me == null) throw StateError('me returned null');
          return 'me ok';
        });

        await gate('ws_ticket', () async {
          final ticket = await dashboard.mintWebSocketTicket();
          if (ticket.isEmpty) throw StateError('empty ticket');
          return 'ticket minted (not recorded)';
        });

        await gate('ws_gateway_ready', () async {
          await gateway.connected(timeout: const Duration(seconds: 30));
          final ready = gateway.readyFrame;
          if (ready == null) throw StateError('no ready frame');
          return 'ready keys=${(ready.keys.toList()..sort()).join(',')} '
              'sessionAuthority=${gateway.sessionAuthority}';
        });

        String? sessionId;
        String? storedId;
        String? subscriptionId;
        await gate('session_create', () async {
          final result = await gateway.call('session.create', {
            'source': gateway.sessionAuthority ? 'gui' : 'desktop',
          });
          sessionId =
              (result['session_id'] ?? result['id'] ?? result['stored_id'])
                  ?.toString();
          storedId = result['stored_session_id']?.toString() ?? sessionId;
          subscriptionId = result['subscription_id']?.toString();
          if (sessionId == null || sessionId!.isEmpty) {
            throw StateError('no session id in keys=${result.keys.join(',')}');
          }
          return 'created keys=${(result.keys.toList()..sort()).join(',')}';
        });

        Future<String> prompt(String text, String marker) async {
          final before = events.length;
          final result = await gateway.call('prompt.submit', {
            'session_id': sessionId,
            'text': text,
          }, timeout: const Duration(seconds: 60));
          // prompt.submit is an admission on the authority route; the turn
          // itself streams back as events ending in message.complete.
          final deadline = DateTime.now().add(const Duration(seconds: 60));
          var seen = events.skip(before).toList();
          var blob = jsonEncode([result, seen.map((e) => e.data).toList()]);
          while (!blob.contains(marker) && DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            seen = events.skip(before).toList();
            blob = jsonEncode([result, seen.map((e) => e.data).toList()]);
          }
          if (!blob.contains(marker)) {
            throw StateError(
              'marker $marker absent; events='
              '${seen.map((e) => e.type).join(',')} '
              'resultKeys=${result.keys.join(',')}',
            );
          }
          return 'events=${seen.map((e) => e.type).join(',')}';
        }

        if (sessionId != null) {
          await gate(
            'prompt_submit_streaming',
            () => prompt('LIVE_PING hello', 'LIVE_OK'),
          );
          await gate(
            'tool_turn',
            () => prompt('LIVE_TOOL please', 'LIVE_TOOL_DONE'),
          );

          await gate('session_history_list', () async {
            final notes = <String>[];
            try {
              final history = await gateway.call('session.history', {
                'session_id': sessionId,
              });
              notes.add('ws-history keys=${history.keys.join(',')}');
            } catch (e) {
              notes.add('ws-history refused: ${_sanitize('$e')}');
            }
            final page = await gateway.api.getSessionsPage(limit: 20);
            notes.add('rest-list count=${page.sessions.length}');
            final messages = await gateway.api.getMessages(storedId!);
            notes.add('rest-messages count=${messages.length}');
            if (messages.isEmpty) {
              throw StateError('no REST messages: ${notes.join('; ')}');
            }
            return notes.join('; ');
          });

          await gate('interrupt_close', () async {
            final slow = gateway
                .call('prompt.submit', {
                  'session_id': sessionId,
                  'text': 'LIVE_SLOW please',
                }, timeout: const Duration(seconds: 45))
                .then((_) => 'completed')
                .catchError((Object e) => 'error:${_sanitize('$e')}');
            await Future<void>.delayed(const Duration(seconds: 3));
            final interrupt = await gateway.call('session.interrupt', {
              'session_id': sessionId,
            });
            final outcome = await slow.timeout(
              const Duration(seconds: 30),
              onTimeout: () => 'still-running',
            );
            String closeNote;
            try {
              final close = await gateway.call('session.detach', {
                'session_id': sessionId,
                'subscription_id': subscriptionId,
              });
              closeNote = 'detach keys=${close.keys.join(',')}';
            } catch (e) {
              closeNote = 'detach refused: ${_sanitize('$e')}';
            }
            if (outcome == 'still-running') {
              throw StateError(
                'turn still running after interrupt; $closeNote',
              );
            }
            return 'interrupt keys=${interrupt.keys.join(',')} '
                'turn=$outcome $closeNote';
          });
        }

        await gate('group_capabilities_create_send', () async {
          final caps = await gateway.call('groups.capabilities', {});
          // A room seats 2-6 distinct profiles; clone the stub-configured
          // default so the second member can actually run. Send exactly
          // what the real client sends (remote_bots botProfileCreate):
          // WS profiles.create with clone_from set and no_skills false —
          // the server refuses --no-skills together with any clone.
          final botName =
              'livebot${DateTime.now().millisecondsSinceEpoch % 100000000}';
          final profile = await gateway.call('profiles.create', {
            'name': botName,
            'description': '',
            'clone_from': 'default',
            'no_skills': false,
            'share_auth': true,
          });
          final roomId = 'live-room-${DateTime.now().millisecondsSinceEpoch}';
          final created = await gateway.call('groups.create', {
            'room_id': roomId,
            'name': 'live-room',
            'members': [
              {
                'member_id': 'live-member-1',
                'profile': 'default',
                'handle': 'hermes',
              },
              {
                'member_id': 'live-member-2',
                'profile': botName,
                'handle': 'livebot',
              },
            ],
          });
          // v1.0.2 requires a client event_id (retry key); without one
          // groups.send refuses invalid_params.
          final sent = await gateway.call('groups.send', {
            'room_id': roomId,
            'event_id': 'live-evt-${DateTime.now().millisecondsSinceEpoch}',
            'payload': {'text': 'LIVE_GROUP hello', 'thread_id': 'main'},
          });
          return 'caps keys=${caps.keys.join(',')} '
              'profile keys=${profile.keys.join(',')} '
              'create keys=${created.keys.join(',')} '
              'send keys=${sent.keys.join(',')}';
        });

        await gate('webhook_crud', () async {
          final enabled = await dashboard.apiRequest(
            'POST',
            'webhooks/enable',
            body: const {},
          );
          if (enabled.statusCode < 200 || enabled.statusCode >= 300) {
            throw StateError(
              'enable HTTP ${enabled.statusCode} '
              '${_sanitize(enabled.body)}',
            );
          }
          final name = 'live-hook-${DateTime.now().millisecondsSinceEpoch}';
          final created = await dashboard.apiRequest(
            'POST',
            'webhooks',
            body: {
              'name': name,
              'events': ['live.event'],
              'prompt': 'LIVE_WEBHOOK',
              'deliver': 'log',
            },
          );
          if (created.statusCode < 200 || created.statusCode >= 300) {
            throw StateError(
              'create HTTP ${created.statusCode} ${_sanitize(created.body)}',
            );
          }
          final listed = await dashboard.apiGet('webhooks');
          if (!jsonEncode(listed).contains(name)) {
            throw StateError('created webhook not listed');
          }
          final toggled = await dashboard.apiRequest(
            'PUT',
            'webhooks/$name/enabled',
            body: {'enabled': false},
          );
          final deleted = await dashboard.apiRequest(
            'DELETE',
            'webhooks/$name',
          );
          return 'create=${created.statusCode} '
              'toggle=${toggled.statusCode} delete=${deleted.statusCode}';
        });

        await gate('cron_crud_trigger', () async {
          final created = await dashboard.apiRequest(
            'POST',
            'cron/jobs',
            body: {
              'name': 'live-cron',
              'schedule': '0 0 1 1 *',
              'prompt': 'LIVE_CRON reply LIVE_OK',
              'deliver': 'local',
            },
          );
          if (created.statusCode < 200 || created.statusCode >= 300) {
            throw StateError(
              'create HTTP ${created.statusCode} '
              '${_sanitize(created.body)}',
            );
          }
          final decoded = jsonDecode(created.body);
          final job = decoded is Map ? (decoded['job'] ?? decoded) : const {};
          final jobId = job is Map ? job['id']?.toString() : null;
          if (jobId == null || jobId.isEmpty) {
            throw StateError('no job id in create response');
          }
          final listed = await dashboard.apiGet('cron/jobs');
          final triggered = await dashboard.apiRequest(
            'POST',
            'cron/jobs/$jobId/trigger',
            body: const {},
          );
          final deleted = await dashboard.apiRequest(
            'DELETE',
            'cron/jobs/$jobId',
          );
          return 'create=${created.statusCode} '
              'listed=${jsonEncode(listed).contains(jobId)} '
              'trigger=${triggered.statusCode} '
              'delete=${deleted.statusCode}';
        });

        await gate('negative_ticket_reuse', () async {
          final ticket = await dashboard.mintWebSocketTicket();
          final first = WsClient(
            dashboard.baseUrl,
            ticket: ticket,
            ticketInSubprotocol: true,
          );
          await first.connect();
          await first.waitForGatewayReady(timeout: const Duration(seconds: 15));
          first.close();
          final second = WsClient(
            dashboard.baseUrl,
            ticket: ticket,
            ticketInSubprotocol: true,
          );
          var rejected = false;
          try {
            await second.connect();
            await second.waitForGatewayReady(
              timeout: const Duration(seconds: 8),
            );
          } catch (_) {
            rejected = true;
          } finally {
            second.close();
          }
          if (!rejected) {
            throw StateError('reused ticket was accepted');
          }
          return 'first ok, reuse rejected';
        });

        await gate('negative_unknown_method', () async {
          try {
            await gateway.call('live.no_such_method', {});
          } catch (e) {
            return 'refused: ${_sanitize('$e')}';
          }
          throw StateError('unknown method was accepted');
        });
      } finally {
        final counter = <String, int>{
          for (final entry in RustFallbackCounter.snapshot.entries)
            '${RustFallbackModule.values[entry.key ~/ 16].name}.'
                    '${RustFallbackReason.values[entry.key % 16].name}':
                entry.value,
        };
        final evidence = {
          'gates': gates,
          'frameTypes': frameTypes,
          'fallbackCounter': counter,
        };
        // ignore: avoid_print
        print('LIVE_EVIDENCE ${jsonEncode(evidence)}');
        if (_evidencePath.isNotEmpty) {
          final file = File(_evidencePath);
          await file.parent.create(recursive: true);
          await file.writeAsString(
            const JsonEncoder.withIndent('  ').convert(evidence),
          );
        }
        await eventSub.cancel();
        gateway.dispose();
        // Let socket/timer teardown settle before the test shell closes
        // its sink; disposing and returning in the same turn raced it
        // ("Bad state: Cannot close sink while adding stream").
        await Future<void>.delayed(const Duration(seconds: 2));
      }

      final failed = gates.entries
          .where((e) => e.value['ok'] != true)
          .map((e) => e.key)
          .toList();
      expect(failed, isEmpty, reason: 'failed gates: ${failed.join(', ')}');
      // The counter must be empty and every gate present: a green run where
      // Dart fallbacks answered, or conditional gates silently vanished,
      // proves nothing about the Rust core.
      expect(gates.length, 17, reason: 'gates present: ${gates.keys}');
      expect(
        RustFallbackCounter.snapshot,
        isEmpty,
        reason: 'fallback counter: ${RustFallbackCounter.snapshot}',
      );
    },
    skip: _url.isEmpty
        ? 'opt-in: pass --dart-define=HERMES_LIVE_URL=...'
        : false,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}

String _sanitize(String text) {
  var out = text;
  if (_pass.isNotEmpty) out = out.replaceAll(_pass, '<redacted>');
  out = out.replaceAll(
    RegExp(
      r'(ticket|token|secret|password)[=: ]+[A-Za-z0-9._\-]+',
      caseSensitive: false,
    ),
    r'$1=<redacted>',
  );
  return out.length > 400 ? out.substring(0, 400) : out;
}
