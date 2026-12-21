// The NextGen main screen: the sidebar drawer beside one open chat.
import '../../core/services/connector_push.dart';
import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/services/android_share_intent_service.dart';
import '../../core/services/android_launch_intent_service.dart';
import '../../core/models/hermes_project.dart';
import '../../core/models/session.dart';
import '../../core/services/notification_approval_authority.dart';
import '../../core/services/notification_prefs.dart';
import '../../core/services/connection_mutation_barrier.dart';
import '../../core/services/turn_notification_service.dart';
import '../../core/utils/adaptive_layout.dart';
import '../../core/utils/platform_capabilities.dart';
import '../../core/widgets/desktop_shortcuts.dart';
import '../../core/widgets/command_palette.dart';
import '../../core/services/hermes_deeplink.dart';
import '../../core/services/server_profile_switcher.dart';
import '../../core/widgets/server_profile_sheet.dart';
import '../data/nextgen_gateway.dart';
import '../data/chat_controller.dart';
import '../data/routines_inbox.dart';
import '../data/silent_reply.dart';
import '../nextgen_preferences.dart';
import '../theme/nextgen_theme.dart';
import '../../core/screens/bots_screen.dart';
import '../../core/screens/fleet_screen.dart';
import '../../core/services/local_runtime_platform.dart';
import 'capabilities_page.dart';
import 'discover_page.dart';
import 'local_runtime_screen.dart';
import 'brand.dart';
import 'chat_view.dart';
import 'inbox_page.dart';
import 'insights_page.dart';
import 'more_page.dart';
import 'nextgen_scope.dart';
import 'scheduled_page.dart';
import 'sessions_sidebar.dart';
import 'widgets.dart';
import 'settings_page.dart';
import '../../core/settings/settings_browser.dart';
import 'slash_suggestions.dart';
import '../nextgen_l10n.dart';
import '../../core/desktop/desktop_integration.dart';
import '../../core/desktop/quick_entry.dart';
import '../../src/rust/api/main_page.dart' as rust_mp;

final class _MpPlanError extends StateError {
  _MpPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _mpBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _MpPlanError('main_page plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _mpCode(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _MpPlanError('main_page plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _MpPlanError('main_page plan decline/out-of-range: $code (max $max)');
  }
  return code;
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _nh2Plan(Object Function() call, int max) => _mpCode(call, max);

class NgMainPage extends StatefulWidget {
  const NgMainPage({
    super.key,
    this.shareIntents,
    this.launchIntents,
    this.coldStart = true,
  });

  final AndroidShareIntentService? shareIntents;
  final AndroidLaunchIntentService? launchIntents;
  final bool coldStart;

  @override
  State<NgMainPage> createState() => _NgMainPageVisitState();
}

class _NgMainPageVisitState extends State<NgMainPage> {
  bool _coldStart = true;

  bool _takeColdStart() {
    final result = _mpBool(
      () => rust_mp.mpColdStart(cold: _coldStart, widgetCold: widget.coldStart),
    );
    _coldStart = false;
    return result;
  }

  @override
  Widget build(BuildContext context) => _NgMainContent(
    key: ObjectKey(NgScope.of(context).gateway),
    takeColdStart: _takeColdStart,
    shareIntents: widget.shareIntents,
    launchIntents: widget.launchIntents,
  );
}

class _NgMainContent extends StatefulWidget {
  const _NgMainContent({
    super.key,
    required this.takeColdStart,
    this.shareIntents,
    this.launchIntents,
  });

  final AndroidShareIntentService? shareIntents;
  final AndroidLaunchIntentService? launchIntents;
  final bool Function() takeColdStart;

  @override
  State<_NgMainContent> createState() => _NgMainPageState();
}

class _NgMainPageState extends State<_NgMainContent>
    with WidgetsBindingObserver {
  final _scaffold = GlobalKey<ScaffoldState>();

  /// Keeps the sidebar's search/filter/scroll state alive when it moves
  /// between the modal drawer (compact) and the docked pane (wide) as the
  /// window crosses the expanded breakpoint.
  final _sidebarKey = GlobalKey<NgSessionsSidebarState>();
  bool _focusDrawerSearch = false;

  /// Whether the user collapsed the docked sidebar on a wide window. Reset
  /// implicitly when the window leaves the expanded class.
  bool _dockedSidebarCollapsed = false;

  /// Desktop keyboard shortcut subscription (no-op on touch platforms).
  StreamSubscription<DesktopShortcut>? _desktopShortcutSub;
  VoidCallback? _deepLinkListener;
  VoidCallback? _quickEntryTargets;

  NgSessionsModel? _sessions;
  NgRoutinesInboxModel? _inbox;
  NgChatController? _chat;

  /// The launch landing is dismissed permanently for this main-page visit
  /// when a chat is opened, started, or an external action is handled.
  AndroidSharePayload? _sharedPayload;
  bool _landing = false;
  bool _foreground = true;
  NextGenGateway? _notificationGateway;
  Object? _notificationMutation;
  VoidCallback? _onTurnActivityChanged;
  bool _answeringPending = false;

  /// LRU cache of recently-viewed chat controllers. Keeps parsed transcripts
  /// in memory so switching back doesn't re-fetch multi-MB history pages.
  /// Max 3 parked + 1 active = 4 total.
  final LinkedHashMap<String, NgChatController> _cache = LinkedHashMap();
  static const _maxCached = 3;

  @override
  void initState() {
    super.initState();
    widget.shareIntents?.pendingShare.addListener(_onExternalAction);
    widget.launchIntents?.pendingQuickChat.addListener(_onExternalAction);
    WidgetsBinding.instance.addObserver(this);
    _desktopShortcutSub = desktopShortcutBus.stream.listen(_onDesktopShortcut);
    _quickEntryTargets = QuickEntryTargets.register(
      _quickEntryChats,
      owner: _quickEntryOwner,
    );
    _deepLinkListener = _onPendingDeepLink;
    HermesDeepLinkService.shared.pendingLink.addListener(_deepLinkListener!);
    if (HermesDeepLinkService.shared.pendingLink.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onPendingDeepLink();
      });
    }
    nextGenOpenRequest.addListener(_onOpenRequest);
    nextGenNotificationAnswer.addListener(_onNotificationAnswer);
  }

  @override
  void dispose() {
    widget.shareIntents?.pendingShare.removeListener(_onExternalAction);
    widget.launchIntents?.pendingQuickChat.removeListener(_onExternalAction);
    _desktopShortcutSub?.cancel();
    _quickEntryTargets?.call();
    final deepLinkListener = _deepLinkListener;
    if (deepLinkListener != null) {
      HermesDeepLinkService.shared.pendingLink.removeListener(deepLinkListener);
    }
    nextGenOpenRequest.removeListener(_onOpenRequest);
    nextGenNotificationAnswer.removeListener(_onNotificationAnswer);
    _requestSub?.cancel();
    _withdrawnSub?.cancel();
    _watchedGateway?.removeListener(_onGatewayChanged);
    _pendingAnswerTimeout?.cancel();
    _chat?.removeListener(_onChatChanged);
    WidgetsBinding.instance.removeObserver(this);
    final gateway = _watchedGateway ?? _notificationGateway;
    if (gateway != null && gateway.retainedInBackground) {
      // Hand live chat controllers back to the retained gateway so running
      // turns and pending approvals survive switching to another profile.
      gateway.parkChats(active: _chat, cached: _cache);
      _cache.clear();
      _chat = null;
    } else {
      if (_onTurnActivityChanged != null) {
        _chat?.dispose();
        for (final c in _cache.values) {
          if (!identical(c, _chat)) c.dispose();
        }
        _cache.clear();
        _onTurnActivityChanged!.call();
      } else {
        nextGenTurnActive.value = false;
        _chat?.dispose();
        for (final c in _cache.values) {
          // A just-created Project chat may already be indexed by its stored id.
          if (!identical(c, _chat)) c.dispose();
        }
        _cache.clear();
      }
    }
    _sessions?.removeListener(_onSessionsChanged);
    _sessions?.dispose();
    _inbox?.dispose();
    super.dispose();
  }

  void _onExternalAction() {
    if (_nh2Plan(
          () => rust_mp.mp2ExternalActionPlan(
            hasAction: true,
            chatReady: _sessions != null,
            disposed: !mounted,
          ),
          2,
        ) !=
        0) {
      return;
    }
    final share = widget.shareIntents?.takePendingShare();
    final quick = widget.launchIntents?.takePendingQuickChat() ?? false;
    if (!(share != null || quick)) {
      return;
    }
    _scaffold.currentState?.closeDrawer();
    _openId(null, '', initialText: share?.text);
    _sharedPayload = share;
  }

  /// The chat a notification tap asked for, when it belongs to this exact
  /// connection and profile. Consumed so it opens once; requests for another
  /// profile are left intact for [NextGenHome] to switch first.
  String? _takeOpenRequest(NgScope scope) {
    final request = nextGenOpenRequest.value;
    if (_nh2Plan(
          () => rust_mp.mp2OpenRequestPlan(
            hasRequest: request != null,
            scopeSame:
                request != null &&
                request.connectionId == scope.connection.id &&
                !(request.hasProfile &&
                    normalizeServerProfile(request.profile) !=
                        scope.gateway.profile),
            chatBound: _chat != null,
            parkedActive: false,
          ),
          3,
        ) ==
        0) {
      return null;
    }
    final target = pendingWindowsToastTarget;
    if (target != null) {
      final saved = scope.connManager
          .getConnections()
          .where((c) => c.id == scope.connection.id)
          .firstOrNull;
      final toastCode = _mpCode(
        () => rust_mp.mpToastTargetCode(
          targetPresent: true,
          matchesExact: target.matchesExact(scope.connection),
          resolvePresent: target.resolve(saved) != null,
        ),
        3,
      );
      if (toastCode == 1) {
        // Valid toast for a different profile: let NextGenHome switch first.
        return null;
      }
      pendingWindowsToastTarget = null;
      nextGenOpenRequest.value = null;
      if (toastCode == 2) return null;
      return request!.sessionId;
    }
    final originRefused = _mpBool(
      () => rust_mp.mpOriginRefused(
        bindingPresent: request!.accountBinding != null,
        mutationPresent: request.originMutation != null,
        matchesOrigin: NotificationApprovalAuthority.matchesOrigin(
          scope.connection,
          request.accountBinding,
          request.originMutation,
        ),
      ),
    );
    pendingWindowsToastTarget = null;
    nextGenOpenRequest.value = null;
    if (originRefused) {
      return null;
    }
    return request!.sessionId;
  }

  void _onOpenRequest() {
    // Consuming a request notifies every listener, including a page whose
    // gateway was just replaced (deactivated, not yet disposed) when a tap
    // switched connections; it must not look up its scope then.
    if (!mounted || nextGenOpenRequest.value == null) return;
    final scope = NgScope.of(context);
    final id = _takeOpenRequest(scope);
    if (id == null) return;
    _scaffold.currentState?.closeDrawer();
    if (id == _chat?.storedId) return;
    _openId(id, '');
  }

  void _bindChatCallbacks(NgScope scope, NgChatController chat) {
    chat.onCreated = (stored) {
      final createdMask = _mpCode(
        () => rust_mp.mpBindCreatedMask(
          mounted: mounted,
          sameChat: identical(_chat, chat),
          storedNonempty: stored.isNotEmpty,
        ),
        7,
      );
      unawaited(
        NextGenPreferences.setLastSession(
          scope.prefs,
          scope.connection.id,
          stored,
          profile: scope.gateway.profile,
        ),
      );
      if (createdMask & 1 != 0) _sessions?.currentId = stored;
      if (createdMask & 2 != 0) _cache[stored] = chat;
      if (createdMask & 4 != 0) unawaited(_sessions?.refresh());
    };
    chat.onTurnFinished = () => _turnFinished(chat);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = NgScope.of(context);
    _onTurnActivityChanged = scope.onTurnActivityChanged;
    if (!identical(_notificationGateway, scope.gateway)) {
      _notificationGateway = scope.gateway;
      _notificationMutation = ConnectionMutationBarrier.capture(
        scope.connection.id,
      );
    }
    final sessions = _sessions;
    if (sessions == null) {
      _sessions = NgSessionsModel(scope)..addListener(_onSessionsChanged);
      _inbox = NgRoutinesInboxModel(scope.gateway);
      final parked = scope.gateway.takeParkedChats();
      for (final entry in parked.cached.entries) {
        final chat = entry.value;
        if (chat is NgChatController) {
          _bindChatCallbacks(scope, chat);
          _cache[entry.key] = chat;
        }
      }
      final parkedActive = parked.active is NgChatController
          ? parked.active as NgChatController
          : null;
      if (parkedActive != null) {
        _bindChatCallbacks(scope, parkedActive);
        final parkedId = parkedActive.storedId;
        if (parkedId != null && parkedId.isNotEmpty) {
          _cache[parkedId] = parkedActive;
        }
      }
      final requested = _takeOpenRequest(scope);
      final link = HermesDeepLinkService.shared.pendingLink.value;
      final action =
          link != null &&
          !link.isIgnored &&
          link.isFor(scope.connection.id, scope.connection.gatewayProfile);
      final external =
          widget.shareIntents?.pendingShare.value != null ||
          (widget.launchIntents?.pendingQuickChat.value ?? false);
      final answer = nextGenNotificationAnswer.value;
      final answering =
          answer != null && answer.authority.isCurrentFor(scope.connection);
      final coldStart = widget.takeColdStart();
      final landingCode =
          coldStart &&
              requested == null &&
              !action &&
              !external &&
              !answering &&
              parkedActive == null
          ? 0
          : requested == null &&
                !action &&
                !external &&
                !answering &&
                parkedActive != null
          ? 1
          : 2;
      if (landingCode == 0) {
        _landing = true;
      } else if (landingCode == 1) {
        _adoptParkedActive(scope, parkedActive!);
      } else {
        // Explicit activations never restore an unrelated last chat while
        // waiting for the link's session list or action destination.
        final launchIdCode = !coldStart && !action && !external && !answering
            ? 0
            : requested != null
            ? 1
            : answering
            ? 2
            : 3;
        final id = launchIdCode == 0
            ? NextGenPreferences.launchSession(
                scope.prefs,
                scope.connection.id,
                profile: scope.gateway.profile,
                requested: requested,
              )
            : launchIdCode == 1
            ? requested
            : launchIdCode == 2
            ? answer!.sessionId
            : null;
        _openId(id, '', initial: true);
      }
      _listenForRequests(scope);
      if (answering) _onNotificationAnswer();
      unawaited(_sessions!.refresh());
      if (external) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _onExternalAction(),
        );
      }
    } else {
      sessions.scope = scope;
    }
  }

  void _adoptParkedActive(NgScope scope, NgChatController chat) {
    final id = chat.storedId;
    if (id != null && id.isNotEmpty) {
      _cache.remove(id);
      _sessions?.currentId = id;
      _sessions?.markRead(id);
    }
    chat.addListener(_onChatChanged);
    _chatWasRunning = chat.running;
    _chat = chat;
    _syncTurnActivity(scope);
  }

  void _syncTurnActivity(NgScope scope) {
    final activityMask =
        (1 |
        (!_foreground && scope.gateway.openRequests.isNotEmpty ? 2 : 0) |
        (_foreground ? 4 : 0));
    if (activityMask & 1 == 0) return;
    final cb = scope.onTurnActivityChanged ?? _onTurnActivityChanged;
    if (cb != null) {
      cb();
    } else {
      nextGenTurnActive.value = scope.gateway.hasRunningChat;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasForeground = _foreground;
    // In sight while resumed or only covered (the notification shade).
    final foreground = _mpBool(
      () => rust_mp.mpForeground(
        resumed: state == AppLifecycleState.resumed,
        inactive: state == AppLifecycleState.inactive,
        windows: isWindowsPlatform,
      ),
    );
    final chat = _chat;
    final lifecycleMask = _mpCode(
      () => rust_mp.mpLifecycleMask(
        foreground: foreground,
        wasForeground: wasForeground,
        chatPresent: chat != null,
      ),
      12,
    );
    _foreground = foreground;
    if (lifecycleMask & 1 != 0) {
      // Out of sight: what arrives from now on is news when the user is back.
      _sessions?.markRead(chat!.storedId, running: chat.running);
      _sessions?.currentId = null;
    }
    // Pause socket-driven session list refreshes while backgrounded.
    _sessions?.paused = !_foreground;
    if (lifecycleMask & 2 != 0) {
      // A question that came in while in sight still needs its notification
      // now that the app isn't — if the server still waits on it.
      unawaited(_notifyOpenOnBackground(NgScope.of(context)));
    }
    if (lifecycleMask & 4 != 0) {
      _lifecycleTurn++;
      _cancelAttention();
      // Catch the open chat up on what the socket may have missed, and drop
      // questions another device answered meanwhile (the needs-you mark).
      chat?.resync();
      unawaited(NgScope.of(context).gateway.revalidateOpenRequests());
    }
    if (lifecycleMask & 8 != 0) {
      _sessions?.currentId = chat?.storedId;
      final scope = NgScope.of(context);
      if (!scope.gateway.state.isConnected) scope.gateway.retry();
      unawaited(_sessions?.refresh());
    }
  }

  void _openId(
    String? id,
    String title, {
    bool initial = false,
    String? workingDirectory,
    String? initialText,
  }) {
    final scope = NgScope.of(context);
    final old = _chat;
    if (initialText == null) _sharedPayload = null;

    // Try the LRU cache first: reuse the parsed transcript, just resync.
    NgChatController? cached;
    if (id != null && _cache.containsKey(id)) {
      cached = _cache.remove(id);
    }

    late final NgChatController chat;
    if (cached != null) {
      chat = cached;
      // Update the title in case it changed while parked.
      if (title.isNotEmpty) chat.title = title;
      // A parked chat keeps its draft; a link's prefill is appended to it
      // when the view mounts.
      if (initialText != null) chat.offerInitialText(initialText);
    } else {
      chat = NgChatController(
        scope.gateway,
        sessionId: id,
        title: title,
        workingDirectory: workingDirectory,
        initialText: initialText,
        onCreated: (stored) {
          unawaited(
            NextGenPreferences.setLastSession(
              scope.prefs,
              scope.connection.id,
              stored,
              profile: scope.gateway.profile,
            ),
          );
          if (identical(_chat, chat)) _sessions?.currentId = stored;
          // Move into the cache under the new stored id.
          if (stored.isNotEmpty) _cache[stored] = chat;
          unawaited(_sessions?.refresh());
        },
        onTurnFinished: () => _turnFinished(chat),
      );
    }

    final parkOldCode = _mpCode(
      () => rust_mp.mpParkOldCode(
        oldPresent: old != null,
        sameChat: identical(old, chat),
        oldIdNonempty: old?.storedId?.isNotEmpty ?? false,
      ),
      2,
    );
    // Leaving a chat counts as having seen it so far; one left mid-turn shows
    // unread when its reply lands.
    _sessions?.markRead(old?.storedId, running: old?.running ?? false);
    _sessions?.currentId = id;
    if (id != null) _sessions?.markRead(id);
    old?.removeListener(_onChatChanged);
    chat.addListener(_onChatChanged);
    _chatWasRunning = chat.running;
    _syncTurnActivity(scope);
    if (initial) {
      _chat = chat;
    } else {
      setState(() {
        _chat = chat;
        _landing = false;
      });
    }

    // Park the old controller in the LRU cache instead of disposing it.
    if (parkOldCode != 0) {
      final oldId = old!.storedId;
      if (parkOldCode == 1) {
        _cache[oldId!] = old;
        // Evict oldest parked controllers beyond the limit.
        while (_cache.length > _maxCached) {
          final evictKey = _cache.keys.first;
          final evicted = _cache.remove(evictKey);
          evicted?.dispose();
        }
      } else {
        old.dispose();
      }
    }

    if (cached != null) {
      // Cached transcript is already parsed; just catch up on missed events.
      chat.resync();
    } else {
      unawaited(chat.open());
    }
    unawaited(
      NextGenPreferences.setLastSession(
        scope.prefs,
        scope.connection.id,
        id,
        profile: scope.gateway.profile,
      ),
    );
  }

  // ── Notifications (Kyllene's ChatNotifier) ──────────────────────────
  //
  // Out of sight: a heads-up for every approval, question or secret the agent
  // waits on (approvals with Allow once / Deny buttons), and the open chat's
  // reply when its turn ends. Each comes down once answered, when a new turn
  // starts in that chat, or when the app is back in sight. While the open
  // chat's turn runs, the app root keeps the process up (foreground service)
  // so the socket survives the background.

  StreamSubscription<NgServerRequest>? _requestSub;
  StreamSubscription<String>? _withdrawnSub;
  NextGenGateway? _watchedGateway;

  /// Bumped on every trip out of and back into sight, so a background
  /// re-check that finishes after the app came back posts nothing.
  int _lifecycleTurn = 0;

  Future<void> _notifyOpenOnBackground(NgScope scope) async {
    final turn = ++_lifecycleTurn;
    // The socket only hears that a request was answered when the gateway says
    // so; ask it which are still open before posting any of them.
    await scope.gateway.revalidateOpenRequests();
    if (_mpBool(
      () => rust_mp.mpNotifyBgAbort(
        mounted: mounted,
        foreground: _foreground,
        turnSame: turn == _lifecycleTurn,
        retained: scope.gateway.retainedInBackground,
      ),
    )) {
      return;
    }
    for (final raw in scope.gateway.openRequests.values.toList()) {
      await _notifyRequest(scope, raw);
    }
  }

  static const _replyTurnId = 'nextgen-reply';

  void _listenForRequests(NgScope scope) {
    _requestSub?.cancel();
    _requestSub = scope.gateway.serverRequests.listen(
      (raw) => unawaited(_notifyRequest(scope, raw)),
    );
    // Answered here or elsewhere, withdrawn, or found settled by the server:
    // its notification comes down. A dropped socket alone settles nothing.
    _withdrawnSub?.cancel();
    _withdrawnSub = scope.gateway.withdrawnRequests.listen(_cancelRequest);
    _watchedGateway?.removeListener(_onGatewayChanged);
    _watchedGateway = scope.gateway..addListener(_onGatewayChanged);
  }

  String? _storedFor(NgScope scope, String? runtime) => runtime == null
      ? _chat?.storedId
      : scope.gateway.storedIdFor(runtime) ?? runtime;

  Future<void> _notifyRequest(NgScope scope, NgServerRequest raw) async {
    if (_mpBool(
      () => rust_mp.mpNotifyGate(
        foreground: _foreground,
        mounted: mounted,
        retained: scope.gateway.retainedInBackground,
        posted: scope.gateway.postedNotificationRequests.containsKey(raw.id),
        notified: scope.gateway.notifiedRequestIds.contains(raw.id),
        openPresent: scope.gateway.openRequests.containsKey(raw.id),
      ),
    )) {
      return;
    }
    final input = NgInputRequest.parse(raw);
    if (input == null) return;
    if (!scope.gateway.rememberNotifiedRequest(raw.id)) return;
    // A missing session or unmapped runtime is not proof of the visible chat.
    // Keep the native alert, but make its activation focus-only in that case.
    final runtime = raw.sessionId;
    final stored = isWindowsPlatform
        ? (runtime == null ? null : scope.gateway.storedIdFor(runtime))
        : _storedFor(scope, runtime);
    final turn = _lifecycleTurn;
    bool stillNeeded() =>
        (mounted &&
        !_foreground &&
        turn == _lifecycleTurn &&
        !scope.gateway.retainedInBackground &&
        identical(_watchedGateway, scope.gateway) &&
        (!isWindowsPlatform ||
            ConnectionMutationBarrier.isCurrent(
              scope.connection.id,
              _notificationMutation,
            )) &&
        scope.gateway.awaitsAnswer(raw.id));
    final approval = input.kind == NgRequestKind.approval;
    final kind = approval
        ? HermesNotificationKind.approval
        : HermesNotificationKind.input;
    final posted = await TurnNotificationService.shared.showKind(
      origin: scope.connection,
      kind: kind,
      title: input.title,
      body: input.body.isNotEmpty
          ? input.body
          : (input.command ?? ngL.ng_hermes_is_waiting_for_you),
      eventId: raw.id,
      windowsStillNeeded: isWindowsPlatform ? stillNeeded : null,
      sessionId: stored,
      connectionId: scope.connection.id,
      profile: scope.gateway.profile,
      actions: approval
          ? [
              TurnNotificationAction(id: 'approve', label: ngL.ng_allow_once),
              TurnNotificationAction(id: 'reject', label: ngL.ng_deny),
            ]
          : const [],
      payload: jsonEncode({
        ...TurnNotificationService.originPayload(scope.connection),
        'sessionId': stored,
        'requestId': raw.id,
      }),
    );
    if (!posted) return;
    // Re-check after the last await, exactly once. Cancel on the issuing
    // connection, not a replacement scope, even if the route has already
    // been disposed.
    final needed = stillNeeded();
    if ((needed && identical(_watchedGateway, scope.gateway)
            ? 0
            : !needed
            ? 1
            : 2) ==
        1) {
      await TurnNotificationService.shared.cancelKind(
        kind: kind,
        eventId: raw.id,
        sessionId: stored,
        connectionId: scope.connection.id,
        profile: scope.gateway.profile,
      );
      return;
    }
    scope.gateway.postedNotificationRequests[raw.id] = (
      kind: kind,
      sessionId: stored,
      connectionId: scope.connection.id,
      profile: scope.gateway.profile,
    );
  }

  /// A request redelivered after a reconnect may be the one an approval
  /// button is waiting for.
  void _onGatewayChanged() => _answerPending();

  void _cancelRequest(String id) {
    final gw = _watchedGateway;
    if (gw == null || !mounted) return;
    final posted = gw.postedNotificationRequests.remove(id);
    if (posted == null) return;
    unawaited(
      TurnNotificationService.shared.cancelKind(
        kind: posted.kind,
        eventId: id,
        sessionId: posted.sessionId,
        connectionId: posted.connectionId,
        profile: posted.profile,
      ),
    );
  }

  void _cancelReply(String storedId) {
    final gw = _watchedGateway;
    if (gw == null || !mounted) return;
    if (!gw.postedReplySessionIds.remove(storedId)) return;
    unawaited(
      TurnNotificationService.shared.cancelTurnCompleted(
        _replyTurnId,
        sessionId: storedId,
        connectionId: gw.connection.id,
        profile: gw.profile,
      ),
    );
  }

  /// Back in sight: what was posted is on screen now.
  void _cancelAttention() {
    final gw = _watchedGateway;
    if (gw == null) return;
    for (final id in gw.postedNotificationRequests.keys.toList()) {
      _cancelRequest(id);
    }
    for (final id in gw.postedReplySessionIds.toList()) {
      _cancelReply(id);
    }
  }

  // An approval button pressed, answered on this socket once the request is
  // there (it is redelivered when the socket comes back) and authority is
  // re-validated.
  NgNotificationAnswer? _pendingAnswer;
  Timer? _pendingAnswerTimeout;

  void _onNotificationAnswer() {
    final answer = nextGenNotificationAnswer.value;
    if (answer == null || !mounted) return;
    final scope = NgScope.of(context);
    final answerGate = (!answer.authority.isCurrent
        ? 1
        : !answer.authority.isCurrentFor(scope.connection)
        ? 2
        : 3);
    if (answerGate == 1) {
      nextGenNotificationAnswer.value = null;
      return;
    }
    if (answerGate == 2) return;
    nextGenNotificationAnswer.value = null;
    _pendingAnswer = answer;
    _pendingAnswerTimeout?.cancel();
    _pendingAnswerTimeout = Timer(
      const Duration(seconds: 30),
      () => _pendingAnswer = null,
    );
    _answerPending();
  }

  void _answerPending() {
    if (_answeringPending) return;
    final answer = _pendingAnswer;
    final gateway = _watchedGateway;
    if (answer == null || gateway == null) return;
    final answerPendingCode =
        (!answer.authority.isCurrentFor(gateway.connection)
        ? 1
        : !gateway.openRequests.containsKey(answer.requestId)
        ? 0
        : 2);
    if (answerPendingCode == 1) {
      _pendingAnswer = null;
      _pendingAnswerTimeout?.cancel();
      return;
    }
    if (answerPendingCode == 0) return;
    _answeringPending = true;
    unawaited(
      (() async {
        try {
          if (!await answer.authority.validate()) {
            if (identical(_pendingAnswer, answer)) {
              _pendingAnswer = null;
              _pendingAnswerTimeout?.cancel();
            }
            return;
          }
          if (!mounted ||
              !identical(_watchedGateway, gateway) ||
              !answer.authority.isCurrentFor(gateway.connection)) {
            return;
          }
          final request = gateway.openRequests[answer.requestId];
          if (request == null) return;
          if (identical(_pendingAnswer, answer)) {
            _pendingAnswer = null;
            _pendingAnswerTimeout?.cancel();
          }
          request.raw.respond({'choice': answer.choice});
          gateway.forgetRequest(answer.requestId);
          _chat?.forgetRequest(answer.requestId);
          _cancelRequest(answer.requestId);
        } finally {
          _answeringPending = false;
        }
      })(),
    );
  }

  bool _chatWasRunning = false;

  void _onChatChanged() {
    final chat = _chat;
    if (chat == null) return;
    final chatChangedMask =
        ((chat.running && !_chatWasRunning && chat.storedId != null ? 1 : 0) |
        (mounted ? 2 : 0));
    if (chatChangedMask & 1 != 0) _cancelReply(chat.storedId!);
    _chatWasRunning = chat.running;
    if (chatChangedMask & 2 != 0) _syncTurnActivity(NgScope.of(context));
  }

  void _turnFinished(NgChatController chat) {
    final turnSkipCode = _mpCode(
      () => rust_mp.mpTurnSkipCode(
        mounted: mounted,
        foreground: _foreground,
        interrupted: chat.lastTurnInterrupted,
      ),
      3,
    );
    if (turnSkipCode == 0) {
      chat.gateway.onParkedTurnFinished?.call(chat);
      return;
    }
    unawaited(_sessions?.refresh());
    final label = chat.title.isEmpty ? ngL.ng_hermes_replied : chat.title;
    if (turnSkipCode == 1) {
      TurnNotificationService.recordAttempt(
        'reply',
        label,
        'skipped',
        detail: 'Ares was on screen',
      );
      return;
    }
    if (turnSkipCode == 2) {
      TurnNotificationService.recordAttempt(
        'reply',
        label,
        'skipped',
        detail: 'the turn was stopped',
      );
      return;
    }
    if (ngTurnEndedSilently(chat)) {
      // `[SILENT]` means nothing to report: no alert, no unread mark
      // (upstream 91891a41). Guarded before the server-push check so the
      // keep-seen still runs when the server would have pushed.
      TurnNotificationService.recordAttempt(
        'reply',
        label,
        'skipped',
        detail: 'silent reply',
      );
      final sessions = _sessions;
      final id = chat.storedId;
      if (sessions != null && id != null && id.isNotEmpty) {
        final row = sessions.sessions.where((s) => s.id == id).firstOrNull;
        ngKeepSilentTurnSeen(
          sessions.seen,
          id,
          row: row,
          wasUnread: row != null && sessions.isUnread(row),
        );
      }
      return;
    }
    if (ConnectorPush.instance.state.value.deliversRepliesFor(
      chat.gateway.connection.id,
    )) {
      // hermes-mobile-app-connector pushes this reply from the server, even
      // when this socket is asleep; one notification, not two.
      TurnNotificationService.recordAttempt(
        'reply',
        label,
        'skipped',
        detail: 'server push delivers replies',
      );
      return;
    }
    final stored = chat.storedId;
    final reply = chat.items.whereType<NgAssistantItem>().lastOrNull;
    var text = reply?.text.trim() ?? '';
    final failed = chat.lastTurnFailed;
    if (failed && (chat.error?.isNotEmpty ?? false)) text = chat.error!;
    final title = chat.title.isEmpty ? ngL.ng_hermes_replied : chat.title;
    final turnBodyCode = _mpCode(
      () => rust_mp.mpTurnBodyCode(
        textNonempty: text.isNotEmpty,
        failed: failed,
        textLen: text.length,
      ),
      3,
    );
    final body = turnBodyCode == 0
        ? ngL.ng_the_turn_failed
        : turnBodyCode == 1
        ? ngL.ng_the_turn_finished
        : turnBodyCode == 2
        ? '${text.substring(0, 180)}…'
        : text;
    final scope = NgScope.of(context);
    final connectionId = chat.gateway.connection.id;
    final conversation =
        _mpBool(
          () => rust_mp.mpConversationGate(
            sameGateway: identical(chat.gateway, scope.gateway),
            mutationCurrent: ConnectionMutationBarrier.isCurrent(
              connectionId,
              _notificationMutation,
            ),
            textNonempty: text.isNotEmpty,
          ),
        )
        ? TurnNotificationService.conversationTarget(
            scope.connManager,
            chat.gateway.connection,
            stored,
          )
        : null;
    final notifications = TurnNotificationService.shared;
    unawaited(
      failed
          ? notifications.showTurnFailed(
              origin: chat.gateway.connection,
              title: title,
              turnSummary: body,
              turnId: _replyTurnId,
              sessionId: stored,
              connectionId: connectionId,
            )
          : notifications.showTurnCompleted(
              origin: chat.gateway.connection,
              title: title,
              turnSummary: body,
              turnId: _replyTurnId,
              sessionId: stored,
              connectionId: connectionId,
              conversation: conversation,
            ),
    );
    if (stored != null) chat.gateway.postedReplySessionIds.add(stored);
  }

  /// Handles desktop keyboard shortcuts routed from the app root.
  void _onDesktopShortcut(DesktopShortcut shortcut) {
    if (!mounted) return;
    switch (shortcut) {
      case DesktopShortcut.commandPalette:
        _openCommandPalette();
      case DesktopShortcut.newChat:
        _newChat();
      case DesktopShortcut.search:
        final searchCode = _mpCode(
          () => rust_mp.mpShortcutSearchCode(
            expanded: isExpandedWindow(context),
            drawerOpen: _scaffold.currentState?.isDrawerOpen ?? false,
          ),
          2,
        );
        if (searchCode == 0) {
          setState(() => _dockedSidebarCollapsed = false);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _sidebarKey.currentState?.focusSearch();
          });
        } else if (searchCode == 1) {
          _sidebarKey.currentState?.focusSearch();
        } else {
          _focusDrawerSearch = true;
          _scaffold.currentState?.openDrawer();
        }
      case DesktopShortcut.settings:
        _go(NgDestination.settings);
      case DesktopShortcut.tab1:
        if (!isExpandedWindow(context)) _scaffold.currentState?.openDrawer();
      case DesktopShortcut.tab2:
        _go(NgDestination.scheduled);
      case DesktopShortcut.tab3:
        _go(NgDestination.insights);
      case DesktopShortcut.tab4:
        _go(NgDestination.capabilities);
    }
  }

  void _onSessionsChanged() {
    if (!mounted) return;
    if (HermesDeepLinkService.shared.pendingLink.value != null) {
      _onPendingDeepLink();
    }
  }

  /// The connection and profile whose chats quick entry offers.
  HermesLinkOwner? _quickEntryOwner() {
    final connection = _notificationGateway?.connection;
    if (!mounted || connection == null) return null;
    return HermesLinkOwner(
      connectionId: connection.id,
      profile: connection.gatewayProfile,
    );
  }

  /// Recent chats offered to the desktop quick-entry window.
  List<QuickEntryChat> _quickEntryChats() => [
    for (final session in _sessions?.sessions ?? const <Session>[])
      QuickEntryChat(id: session.id, title: ngSessionTitle(session)),
  ];

  Future<void> _openQuickEntry() async {
    final desktop = DesktopIntegration.current;
    if (desktop == null) return;
    final opened = await desktop.openQuickEntry();
    if (opened || !mounted) return;
    ngToast(context, ngL.quick_entry_unavailable);
  }

  Future<void> _pickServerProfile() async {
    final scope = NgScope.of(context);
    final gateway = scope.gateway;
    if (!supportsServerProfileSwitching(scope.connection)) return;
    final selection = await showServerProfileSheet(
      context,
      connection: scope.connection,
      dashboard: gateway.dashboard,
      loadProfiles: scope.testProfileLoader,
      useNextGenTheme: true,
    );
    if (selection == null || !mounted) return;
    if (!identical(NgScope.of(context).gateway, gateway)) return;
    try {
      await scope.switchServerProfile?.call(selection.profile);
    } catch (_) {
      if (mounted) ngToast(context, ngL.server_profile_save_failed);
    }
  }

  /// Agents/Bots, same construction as More (more_page BotsScreen row).
  /// Navigation-only: opening the screen sends and executes nothing.
  void _openAgents() {
    final scope = NgScope.of(context);
    _scaffold.currentState?.closeDrawer();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BotsScreen(
          owner: scope.gateway.workspace,
          route: scope.gateway.workspace.route(),
          connection: scope.connection,
          events: scope.gateway.events,
          reconnected: scope.gateway.reconnected,
        ),
      ),
    );
  }

  /// Gateway fleet, same construction as More (FleetScreen row).
  void _openFleet() {
    final scope = NgScope.of(context);
    _scaffold.currentState?.closeDrawer();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FleetScreen(
          serving: scope.gateway.workspace,
          label: scope.connection.label,
        ),
      ),
    );
  }

  /// Discover read-only catalog. Navigation-only: browsing installs,
  /// sends and executes nothing.
  void _openDiscover() {
    _scaffold.currentState?.closeDrawer();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/discover'),
        builder: (_) => const NgDiscoverPage(),
      ),
    );
  }

  /// Local Hermes, same construction as Settings (NgLocalRuntimeScreen
  /// row). No-op where the on-device runtime is unsupported.
  void _openLocal() {
    final scope = NgScope.of(context);
    final localCtrl = scope.localRuntime ?? LocalRuntimeController.instance;
    if (!localCtrl.isSupported) return;
    _scaffold.currentState?.closeDrawer();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NgLocalRuntimeScreen(
          connManager: scope.connManager,
          controller: localCtrl,
          onConnected: (saved) async {
            Navigator.of(context).popUntil((r) => r.isFirst);
            await scope.useLocalConnection?.call(saved);
          },
        ),
      ),
    );
  }

  /// Opens the shared app-wide command palette (same widget as Classic).
  void _openCommandPalette() {
    final scope = NgScope.of(context);
    final sessions = _sessions?.sessions ?? const <Session>[];
    showAppCommandPalette(
      context,
      actions: [
        PaletteAction(
          id: 'new-chat',
          label: ngL.ng_new_chat,
          icon: Icons.add_comment_outlined,
          keywords: const ['compose', 'start', 'new', 'chat'],
        ),
        if (supportsServerProfileSwitching(scope.connection))
          PaletteAction(
            id: 'switch-server-profile',
            label: ngL.server_profile_switch,
            hint: scope.gateway.profile ?? ngL.ng_server_default,
            icon: Icons.layers_outlined,
            keywords: const ['profile', 'server', 'switch', 'agent'],
          ),
        PaletteAction(
          id: 'search',
          label: ngL.palette_search_sessions,
          icon: Icons.search,
          keywords: const ['find', 'sessions', 'chats', 'search'],
        ),
        if (DesktopIntegration.current != null)
          PaletteAction(
            id: 'quick-entry',
            label: ngL.quick_entry_title,
            icon: Icons.edit_note_outlined,
            keywords: const ['hud', 'quick', 'prompt', 'entry', 'hotkey'],
          ),
        PaletteAction(
          id: 'nav-scheduled',
          label: ngL.ng_scheduled,
          icon: Icons.schedule,
          keywords: const ['cron', 'scheduled', 'jobs'],
        ),
        if (_inbox?.available == true)
          PaletteAction(
            id: 'nav-inbox',
            label: ngL.ng_h1se_inbox_title,
            hint: (_inbox?.unreadCount ?? 0) > 0
                ? ngL.ng_h1se_inbox_unread_count(_inbox!.unreadCount)
                : null,
            icon: Icons.inbox_outlined,
            keywords: const ['inbox', 'routines', 'cron', 'scheduled', 'runs'],
          ),
        PaletteAction(
          id: 'nav-insights',
          label: ngL.palette_insights_usage,
          icon: Icons.insights_outlined,
          keywords: const ['usage', 'analytics', 'stats'],
        ),
        PaletteAction(
          id: 'nav-capabilities',
          label: ngL.ng_capabilities,
          icon: Icons.extension_outlined,
          keywords: const ['skills', 'plugins', 'mcp', 'tools'],
        ),
        PaletteAction(
          id: 'nav-archived',
          label: ngL.ng_archived_chats,
          icon: Icons.archive_outlined,
          keywords: const ['archive', 'archived'],
        ),
        PaletteAction(
          id: 'nav-more',
          label: ngL.palette_more_projects,
          icon: Icons.more_horiz,
          keywords: const ['projects', 'files', 'memory', 'models'],
        ),
        PaletteAction(
          id: 'nav-agents',
          label: ngL.ng_more_bots,
          icon: Icons.pets_outlined,
          keywords: const ['agents', 'bots', 'agent'],
        ),
        PaletteAction(
          id: 'nav-fleet',
          label: ngL.ng_release_more_gateway_fleet,
          icon: Icons.people_outline,
          keywords: const ['fleet', 'gateway', 'gateways'],
        ),
        PaletteAction(
          id: 'nav-discover',
          label: ngL.ng_discover_title,
          icon: Icons.explore_outlined,
          keywords: const ['discover', 'catalog', 'skills', 'plugins'],
        ),
        if ((scope.localRuntime ?? LocalRuntimeController.instance).isSupported)
          PaletteAction(
            id: 'nav-local',
            label: ngL.ng_local_title,
            icon: Icons.phone_android_rounded,
            keywords: const ['local', 'on-device', 'device', 'offline'],
          ),
        PaletteAction(
          id: 'settings',
          label: ngL.ng_settings,
          icon: Icons.settings,
          keywords: const [
            'preferences',
            'options',
            'shortcuts',
            'keep awake',
            'appearance',
            'notifications',
          ],
        ),
        for (final session in sessions)
          PaletteAction(
            id: 'session:${session.id}',
            label: ngSessionTitle(session),
            hint: session.id,
            icon: Icons.forum_outlined,
            keywords: [session.id, if (session.model.isNotEmpty) session.model],
          ),
      ],
      onSelected: (action) {
        if (!mounted) return;
        if (action.id.startsWith('session:')) {
          final id = action.id.substring('session:'.length);
          final match = _sessions?.sessions
              .where((s) => s.id == id)
              .firstOrNull;
          if (match != null) {
            _open(match);
          }
          return;
        }
        switch (action.id) {
          case 'new-chat':
            _newChat();
          case 'switch-server-profile':
            unawaited(_pickServerProfile());
          case 'search':
            if (isExpandedWindow(context)) {
              setState(() => _dockedSidebarCollapsed = false);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _sidebarKey.currentState?.focusSearch();
              });
            } else {
              _focusDrawerSearch = true;
              _scaffold.currentState?.openDrawer();
            }
          case 'quick-entry':
            unawaited(_openQuickEntry());
          case 'nav-scheduled':
            _go(NgDestination.scheduled);
          case 'nav-inbox':
            _go(NgDestination.inbox);
          case 'nav-insights':
            _go(NgDestination.insights);
          case 'nav-capabilities':
            _go(NgDestination.capabilities);
          case 'nav-archived':
            _go(NgDestination.archived);
          case 'nav-more':
            _go(NgDestination.more);
          case 'nav-agents':
            _openAgents();
          case 'nav-fleet':
            _openFleet();
          case 'nav-discover':
            _openDiscover();
          case 'nav-local':
            _openLocal();
          case 'settings':
            _go(NgDestination.settings);
        }
      },
    );
  }

  /// Consumes a validated `hermes://` link. Never sends, never executes.
  void _onPendingDeepLink() {
    final peek = HermesDeepLinkService.shared.pendingLink.value;
    if (peek == null || !mounted) return;
    // A link that belongs to another connection or profile (a quick-entry
    // hand-back) waits until NextGen shows that connection.
    final shown = NgScope.of(context).connection;
    if (!peek.isFor(shown.id, shown.gatewayProfile)) return;
    if (peek.kind == HermesDeepLinkKind.session) {
      final id = peek.sessionId;
      final sessions = _sessions;
      if (_mpBool(
        () => rust_mp.mpDeeplinkWait(
          kindSession: true,
          idPresent: id != null,
          sessionsPresent: sessions != null,
          loading: sessions?.loading ?? false,
          contains:
              id != null &&
              (sessions?.sessions.any((s) => s.id == id) ?? false),
        ),
      )) {
        // Wait for the initial session list load before deciding whether this
        // session exists on the connected gateway.
        return;
      }
    }
    final link = HermesDeepLinkService.shared.takePendingLink();
    if (link == null || !mounted || link.isIgnored) return;
    if (_landing) _openId(null, '');
    switch (link.kind) {
      case HermesDeepLinkKind.launch:
        return; // focus-only; no route, no prefill
      case HermesDeepLinkKind.settings:
        _go(
          NgDestination.settings,
          settingsCategory: SettingsCategory.fromPath(link.path),
        );
        return;
      case HermesDeepLinkKind.install:
        // Navigation-only: open Capabilities for explicit user review, never
        // auto-installing a skill, plugin or MCP server on link open.
        _go(NgDestination.capabilities);
        return;
      case HermesDeepLinkKind.open:
        final path = link.path ?? '';
        if (path.startsWith('/settings')) {
          _go(
            NgDestination.settings,
            settingsCategory: SettingsCategory.fromPath(path),
          );
        } else if (path == '/scheduled' ||
            path == '/crons' ||
            path == '/cron') {
          _go(NgDestination.scheduled);
        } else if (path == '/inbox' && _inbox?.available == true) {
          _go(NgDestination.inbox);
        } else if (path == '/insights' || path == '/activity') {
          _go(NgDestination.insights);
        } else if (path == '/capabilities' ||
            path == '/skills' ||
            path == '/plugins' ||
            path == '/mcp') {
          _go(NgDestination.capabilities);
        } else if (path == '/archived') {
          _go(NgDestination.archived);
        } else if (path == '/more' || path == '/projects') {
          _go(NgDestination.more);
        } else if (path == '/agents' || path == '/bots') {
          _openAgents();
        } else if (path == '/fleet') {
          _openFleet();
        } else if (path == '/discover' || path == '/catalog') {
          _openDiscover();
        } else if (path == '/local') {
          // No-op on unsupported platforms (gate inside _openLocal).
          _openLocal();
        } else if (path == '/chat' || path == '/chats') {
          if (link.prefill != null) {
            _scaffold.currentState?.closeDrawer();
            _openId(null, '', initialText: link.prefill);
          }
        }
        return;
      case HermesDeepLinkKind.session:
        final id = link.sessionId;
        if (id == null) return;
        final sessions = _sessions;
        final match = sessions?.sessions.where((s) => s.id == id).firstOrNull;
        if (match == null) {
          // A validated but unknown id must not create a chat — it would
          // either silently open an empty chat or pretend the session
          // exists. Surface honesty instead.
          ngToast(context, ngL.deeplink_chat_not_found);
          unawaited(sessions?.refresh());
          return;
        }
        _scaffold.currentState?.closeDrawer();
        final open = _chat;
        final prefill = link.prefill;
        if (open != null && open.storedId == id) {
          // Already open: the view appends the prefill to its draft.
          if (prefill != null) open.offerInitialText(prefill);
          return;
        }
        _openId(id, ngSessionTitle(match), initialText: prefill);
        return;
      case HermesDeepLinkKind.ignore:
        return;
    }
  }

  void _onBack(bool didPop) {
    final scaffold = _scaffold.currentState;
    final backCode = (didPop
        ? 0
        : (scaffold?.isDrawerOpen ?? false)
        ? 1
        : 2);
    if (backCode == 0 || scaffold == null) return;
    if (backCode == 1) {
      // Back dismisses the open sidebar; it must not leave the app. The
      // drawer's local-history entry is cleared by the close animation.
      scaffold.closeDrawer();
    } else if (!NgSlashSuggestions.dismissForBack()) {
      // (An open `/` suggestions box takes Back first.)
      scaffold.openDrawer();
    }
  }

  void _open(Session s) {
    _scaffold.currentState?.closeDrawer();
    if (s.id == _chat?.storedId) {
      if (_landing) setState(() => _landing = false);
      return;
    }
    _openId(s.id, ngSessionTitle(s));
  }

  void _newChat() {
    _scaffold.currentState?.closeDrawer();
    if (_landing) setState(() => _landing = false);
    if (_chat?.isNew == true &&
        _chat!.items.isEmpty &&
        _chat!.workingDirectory == null) {
      return;
    }
    _openId(null, '');
  }

  void _newProjectChat(HermesProject project) {
    // Never let a stale/folderless Project silently become an unassigned chat.
    final cwd = project.workingDirectory;
    if (cwd == null || cwd.trim().isEmpty) return;
    _scaffold.currentState?.closeDrawer();
    _openId(null, '', workingDirectory: cwd);
  }

  void _go(NgDestination d, {SettingsCategory? settingsCategory}) {
    // No current-destination tracking in HEAD: sameDestination is never
    // proven here, so the no-op code cannot fire and navigation proceeds.
    final destinationPlan = (settingsCategory != null ? 2 : 0);
    if (destinationPlan == 1) return;
    // Sidebar Agents/Fleet/Discover/Local reuse the palette/deeplink
    // helpers: same screen construction as More/Settings, local gated
    // on isSupported inside _openLocal, navigation-only.
    switch (d) {
      case NgDestination.agents:
        _openAgents();
        return;
      case NgDestination.fleet:
        _openFleet();
        return;
      case NgDestination.local:
        _openLocal();
        return;
      case NgDestination.discover:
        _openDiscover();
        return;
      case NgDestination.kanban ||
          NgDestination.projects ||
          NgDestination.memory ||
          NgDestination.skills ||
          NgDestination.models:
        // Dormant destinations (integrate11 sidebar shortcuts):
        // no page adopted yet, so this is a deliberate no-op.
        // Never fall through to the push below with an empty page.
        return;
      case NgDestination.scheduled ||
          NgDestination.inbox ||
          NgDestination.insights ||
          NgDestination.capabilities ||
          NgDestination.archived ||
          NgDestination.more ||
          NgDestination.settings:
        break;
    }
    // Inbox sink guard: every entry point gates on available, but a
    // stale destination must never dereference a missing model.
    if (d == NgDestination.inbox && _inbox == null) return;
    _scaffold.currentState?.closeDrawer();
    final Widget page = switch (d) {
      NgDestination.scheduled => NgScheduledPage(
        onOpenSession: _open,
        inboxModel: _inbox,
        onOpenInbox: _inbox == null ? null : () => _go(NgDestination.inbox),
      ),
      NgDestination.inbox => NgInboxPage(
        model: _inbox!,
        onOpenSession: _open,
        onOpenScheduled: () => _go(NgDestination.scheduled),
      ),
      NgDestination.insights => const NgInsightsPage(),
      NgDestination.capabilities => const NgCapabilitiesPage(),
      NgDestination.archived => NgArchivedPage(onOpenSession: _open),
      NgDestination.more => NgMorePage(
        onOpenSession: _open,
        onNewProjectChat: _newProjectChat,
        onSessionsMutated: () => unawaited(_sessions?.refresh()),
      ),
      NgDestination.settings => NgSettingsPage(
        initialCategory: settingsCategory,
      ),
      // Handled above via _openAgents/_openFleet/_openLocal.
      NgDestination.agents ||
      NgDestination.fleet ||
      NgDestination.local ||
      NgDestination.discover ||
      NgDestination.kanban ||
      NgDestination.projects ||
      NgDestination.memory ||
      NgDestination.skills ||
      NgDestination.models => const SizedBox.shrink(),
    };
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    final c = NgColors.of(context);
    final expanded = isExpandedWindow(context);
    // Wide windows dock the sessions sidebar beside the chat; compact and
    // medium windows keep the modal drawer. The same sidebar State (search,
    // filter, scroll) is reused across the breakpoint via [_sidebarKey].
    final docked = expanded && !_dockedSidebarCollapsed;
    _sessions?.drawerOpen = docked;

    final sidebar = NgSessionsSidebar(
      key: _sidebarKey,
      model: _sessions!,
      inboxModel: _inbox,
      currentSessionId: chat?.storedId,
      onOpen: _open,
      onNewChat: _newChat,
      onDestination: _go,
      docked: docked,
    );

    void toggleSidebar() {
      if (expanded) {
        setState(() => _dockedSidebarCollapsed = !_dockedSidebarCollapsed);
      } else {
        _scaffold.currentState?.openDrawer();
      }
    }

    final view = _landing
        ? NgBrandLanding(
            sessions: _sessions!,
            docked: docked,
            onNewChat: _newChat,
            onOpen: _open,
            onOpenChats: toggleSidebar,
          )
        : chat == null
        ? const SizedBox.shrink()
        : NgChatView(
            key: ObjectKey(chat),
            chat: chat,
            initialSharedPayload: _sharedPayload,
            onOpenSidebar: toggleSidebar,
            sessions: _sessions,
            onNewChat: _newChat,
            onOpenSessionId: (id, {title}) {
              unawaited(_sessions?.refresh());
              _openId(id, title ?? '');
            },
            onResume: (id, title) => _openId(id, title),
            onOpenCommandPalette: _openCommandPalette,
          );

    final chatView = view;

    final systemLeftBackGesture =
        Theme.of(context).platform == TargetPlatform.android &&
        MediaQuery.systemGestureInsetsOf(context).left > 0;

    // Back opens the sidebar; back again with the sidebar open closes it.
    // Pushed pages (settings, scheduled...) still pop normally first.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) => _onBack(didPop),
      child: Scaffold(
        key: _scaffold,
        drawerEdgeDragWidth: 48,
        // Android gesture navigation uses the left edge for system Back. Leaving
        // the drawer's open-drag recognizer active there lets a left-edge back
        // swipe drag-open the drawer just before _onBack runs, which then sees
        // isDrawerOpen == true and closes it immediately.
        drawerEnableOpenDragGesture: !systemLeftBackGesture,
        onDrawerChanged: (open) {
          _sessions?.drawerOpen = open || docked;
          if (open) {
            if (_focusDrawerSearch) _sidebarKey.currentState?.focusSearch();
            _focusDrawerSearch = false;
            unawaited(_sessions?.refresh());
          }
        },
        drawer: docked ? null : sidebar,
        body: docked
            ? Row(
                children: [
                  sidebar,
                  VerticalDivider(width: 1, thickness: 1, color: c.stroke),
                  Expanded(child: chatView),
                ],
              )
            : chatView,
      ),
    );
  }
}
