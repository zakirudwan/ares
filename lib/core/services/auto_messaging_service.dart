import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../parked_automotive.dart';
import '../../nextgen/data/seen_chats.dart';
import '../../nextgen/nextgen_preferences.dart';
import 'connection_manager.dart';
import 'server_profile_switcher.dart';
import 'connection_mutation_barrier.dart';
import 'gateway_turn_application_controller.dart';
import 'dashboard_api_client.dart';
import 'mobile_push_service.dart';
import 'normal_gateway_application_session.dart';
import 'notification_prefs.dart';
import '../../src/rust/api/auto_delegated.dart' as rust_ad;
import '../../src/rust/frb_generated.dart' show RustLib;

void _ensureRustAd() {
  RustLib.init().catchError((Object _) {});
}

/// Existing-session actions only. Native claims are sealed, expiring and
/// single-use BEFORE network work. Uncertain delivery never triggers a UI resend.
class AutoMessagingService {
  AutoMessagingService({
    required this.manager,
    required this.turns,
    this.onOpen,
    MethodChannel? channel,
    NormalGatewayApplicationSession Function(SavedConnection)? sessionFor,
    Future<Session?> Function(
      SavedConnection,
      String,
      Future<bool> Function(),
      bool Function(),
    )?
    lookup,
    bool? supported,
  }) : channel = channel ?? platform,
       supported = _supportedCode(supported),
       _sessionFor = sessionFor ?? turns.normalSessionFor,
       _lookup = lookup ?? _findSession;
  static const platform = MethodChannel('com.hermesagent.hermes_android/auto');

  static bool _supportedCode(bool? supported) {
    try {
      _ensureRustAd();
      return rust_ad.autoSupportedCode(
            parked: isParkedAutomotive,
            supportedOverride: supported == null ? -1 : (supported ? 1 : 0),
            isAndroid: defaultTargetPlatform == TargetPlatform.android,
          ) ==
          1;
    } catch (_) {
      return !isParkedAutomotive &&
          (supported ?? defaultTargetPlatform == TargetPlatform.android);
    }
  }

  /// Whether this engine's native conversation owner has actually answered.
  /// Car conversations are attempted only after that proof; until then (other
  /// platforms, or an engine without the owner registered) completed turns
  /// keep their existing ordinary alerts instead of waiting on, or being lost
  /// to, an absent native channel.
  static bool get ownerAvailable => _ownerAvailable;
  static bool _ownerAvailable = false;
  @visibleForTesting
  static set debugOwnerAvailable(bool value) => _ownerAvailable = value;

  bool get _ownsPlatform => identical(channel, platform);
  final ConnectionManager manager;
  final GatewayTurnApplicationController turns;
  final Future<void> Function(SavedConnection, String)? onOpen;
  final MethodChannel channel;
  final bool supported;
  final NormalGatewayApplicationSession Function(SavedConnection) _sessionFor;
  final Future<Session?> Function(
    SavedConnection,
    String,
    Future<bool> Function(),
    bool Function(),
  )
  _lookup;
  bool _closed = false;
  Future<void>? _flight;
  bool _dirty = false;
  static Future<Session?> _findSession(
    SavedConnection c,
    String id,
    Future<bool> Function() allowed,
    bool Function() current,
  ) async {
    final api = DashboardApiClient.fromConnection(c);
    try {
      return await api.getSessionById(
        id,
        canContinue: allowed,
        isCurrent: current,
      );
    } finally {
      api.close();
    }
  }

  void initialize() {
    if (!supported) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') {
        if (_ownsPlatform) _ownerAvailable = true;
        unawaited(drain());
      }
    });
    unawaited(drain());
  }

  Future<void> drain() {
    if (_closed || !supported) return Future.value();
    _dirty = true;
    return _flight ??= _drain().whenComplete(() => _flight = null);
  }

  Future<void> _drain() async {
    try {
      while (_dirty && !_closed) {
        _dirty = false;
        while (!_closed) {
          final raw = await channel.invokeMapMethod<String, dynamic>('claim');
          if (_ownsPlatform && !_closed) _ownerAvailable = true;
          if (raw == null || _closed) break;
          await _consume(Map<String, dynamic>.from(raw));
        }
      }
    } on MissingPluginException {
      // No native owner in this engine: it cannot have minted a conversation.
      if (_ownsPlatform) _ownerAvailable = false;
    } catch (_) {
      // A lost claim acknowledgement is uncertain, not permission to retry.
    }
  }

  Future<void> _consume(Map<String, dynamic> action) async {
    final token = action['token'] as String?;
    final id = action['connectionId'] as String?;
    final sessionId = action['sessionId'] as String?;
    bool claim;
    try {
      _ensureRustAd();
      claim =
          rust_ad.autoClaimCode(
            hasToken: token != null,
            hasId: id != null,
            hasSession: sessionId != null,
            sessionIsNew: sessionId == '__new__',
          ) ==
          1;
    } catch (_) {
      claim =
          token != null &&
          id != null &&
          sessionId != null &&
          sessionId != '__new__';
    }
    if (!claim) return;
    final mutation = ConnectionMutationBarrier.capture(id!);
    int kindCode;
    try {
      _ensureRustAd();
      kindCode = rust_ad.autoKindCode(kind: action['kind'] as String? ?? '');
    } catch (_) {
      kindCode = switch (action['kind']) {
        'open' => 1,
        'read' => 2,
        'reply' => 3,
        _ => 0,
      };
    }
    final opening = kindCode == 1;
    SavedConnection? connection() =>
        manager.getConnections().where((c) => c.id == id).firstOrNull;
    // Account authority applies to every action. The reply-only gates (a
    // running NextGen turn, the replies preference) never block a tap that
    // merely opens the chat the notification was about.
    bool sameAccount() =>
        !_closed &&
        ConnectionMutationBarrier.isCurrent(id, mutation) &&
        connection() != null &&
        MobilePushService.binding(connection()!) == action['binding'];
    bool current() {
      try {
        _ensureRustAd();
        return rust_ad.autoCurrentCode(
              sameAccount: sameAccount(),
              opening: opening,
              turnActive: nextGenTurnActive.value,
              notificationEnabled: notificationKindEnabled(
                HermesNotificationKind.turnDone,
              ),
            ) ==
            1;
      } catch (_) {
        return sameAccount() &&
            (opening ||
                (!nextGenTurnActive.value &&
                    notificationKindEnabled(HermesNotificationKind.turnDone)));
      }
    }

    Future<bool> allowed() async {
      if (!current()) return false;
      final native = await channel.invokeMethod<bool>('current', {
        'token': token,
      });
      return native == true && current();
    }

    if (opening) {
      try {
        // A cold start can claim before any shell has read the secure store;
        // the account binding needs the current credentials, not an empty
        // cache.
        await manager.refreshConnectionCredentials(id);
        if (!await allowed()) return;
        // The root opens the chat through its own authenticated, fenced
        // gateway lookup (and its fallbacks), in Classic and NextGen alike.
        // A second lookup here used the dashboard API: an unreachable
        // dashboard, a compressed session's newer tip or a slow first page
        // silently dropped the tap, leaving the last-open chat on screen.
        final open = onOpen;
        if (open != null) await open(connection()!, sessionId!);
      } catch (_) {
        // Opening is best effort; never resend or create anything.
      } finally {
        try {
          await channel.invokeMethod<void>('finish', {'token': token});
        } catch (_) {
          /* single-use either way */
        }
      }
      return;
    }

    try {
      await NotificationPrefsStore.load();
      if (!await allowed()) return;
      await manager.refreshConnectionCredentials(id);
      if (!await allowed()) return;
      final c = connection()!;
      final session = await _lookup(c, sessionId!, allowed, current);
      bool sessionOk;
      try {
        _ensureRustAd();
        sessionOk =
            rust_ad.autoSessionGateCode(
              hasSession: session != null,
              idMatches: session?.id == sessionId,
              isLocalDraft: session?.isLocalDraft ?? false,
            ) ==
            1;
      } catch (_) {
        sessionOk =
            session != null && session.id == sessionId && !session.isLocalDraft;
      }
      if (!await allowed() || !sessionOk) return;
      if (kindCode == 2) {
        NgSeenStore(
          manager.prefs,
          supportsServerProfileSwitching(c)
              ? connectionProfileScopeKey(c.id, c.gatewayProfile)
              : id,
        ).markLooked(sessionId, DateTime.now().millisecondsSinceEpoch / 1000.0);
        return;
      }
      if (kindCode != 3) return;
      final text = action['text'] as String?;
      int textCode;
      try {
        _ensureRustAd();
        textCode = rust_ad.autoReplyTextCode(
          hasText: text != null,
          text: text ?? '',
          utf16Len: text?.length ?? 0,
        );
      } catch (_) {
        textCode = -1;
      }
      if (textCode == -1) {
        if (text == null || text.trim().isEmpty || text.length > 16000) {
          return;
        }
      } else if (textCode != 1) {
        return;
      }
      final owner = _sessionFor(c);
      await owner.ready;
      if (!await allowed()) return;
      final transport = owner.client;
      if (transport != null) {
        final resumed = await transport.resumeSubmittedSession(
          localSessionId: sessionId,
          storedSessionId: sessionId,
          beforeRequest: allowed,
          acceptsResult: current,
        );
        bool resumeOk;
        try {
          _ensureRustAd();
          resumeOk =
              rust_ad.autoResumeGateCode(
                running: resumed.running == null
                    ? -1
                    : (resumed.running! ? 1 : 0),
                openRequestsEmpty: resumed.openRequests.isEmpty,
              ) ==
              1;
        } catch (_) {
          resumeOk = resumed.running == false && resumed.openRequests.isEmpty;
        }
        if (!await allowed() || !resumeOk) return;
      }
      final chat = owner.chatFor(
        sessionId,
        storedSessionId: sessionId,
        title: session!.title,
      );
      final reservation = chat.reserve();
      if (reservation == null) return;
      try {
        if (!await allowed()) return;
        await chat.submitPrepared(
          reservation: reservation,
          text: text!,
          localContent: text,
          knownStoredSessionId: sessionId,
          maySubmit: current,
          beforeSend: allowed,
        );
      } finally {
        chat.cancelPreparation(reservation);
      }
    } catch (_) {
      // Never log content/credentials/provider errors, create a session or resend.
    } finally {
      try {
        await channel.invokeMethod<void>('finish', {'token': token});
      } catch (_) {
        /* no resend */
      }
    }
  }

  void dispose() {
    _closed = true;
    int code;
    try {
      _ensureRustAd();
      code = rust_ad.autoDisposeCode(
        supported: supported,
        ownsPlatform: _ownsPlatform,
      );
    } catch (_) {
      code = (supported ? 1 : 0) + (supported && _ownsPlatform ? 2 : 0);
    }
    if (code & 1 != 0) channel.setMethodCallHandler(null);
    // A later owner must prove the native channel again.
    if (code & 2 != 0) _ownerAvailable = false;
  }
}
