import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/notification_prefs.dart';
import '../services/turn_notification_service.dart';
import '../services/ws_client.dart';
import 'pane_visibility.dart' show HermesPaneVisibility;

import '../../src/rust/api/chat_presence.dart' as rust_cprs;
import '../../src/rust/frb_generated.dart' show RustLib;

int _cprsInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteCprs();
    return f();
  }
}

bool _cprsInit = false;
void _noteCprs() {
  if (!_cprsInit) {
    _cprsInit = true;
    RustLib.init().catchError((_) {});
  }
}

/// The socket a chat pane would report on, and the runtime session it shows.
/// Null while the pane cannot name both without starting a connection or
/// creating a chat.
typedef ChatPresenceTarget = (WsClient, String)? Function();

/// Page-level input evidence for `client.activity`, on every platform.
///
/// Wrap each chat pane. Never samples other apps and never sends keys, text,
/// pointer coordinates, titles, configured hosts or credentials. Off until the
/// user opts in, and silent unless the socket's gateway acknowledged
/// `client_activity`. Every pane reports through [ChatPresenceCoordinator], so
/// panes that share a socket never overwrite each other.
class ChatPresence extends StatefulWidget {
  const ChatPresence({
    super.key,
    required this.target,
    this.cueKey,
    required this.child,
  });

  final ChatPresenceTarget target;

  /// The chat this pane shows, named as its completion cue names it
  /// (`<connection id>|<stored chat id>`), or null while it has none. Lets
  /// the main window and a pop-out agree which of them plays the cue.
  final String? Function()? cueKey;
  final Widget child;

  /// Records input in the pane around [context]. Pointer and hardware-key
  /// input are seen here; composers also call this for text edits and focus,
  /// because a phone's soft keyboard produces no hardware key events.
  static void noteInput(BuildContext context) =>
      context.findAncestorStateOfType<_ChatPresenceState>()?._noteInput();

  @override
  State<ChatPresence> createState() => _ChatPresenceState();
}

class _ChatPresenceState extends State<ChatPresence> {
  final _focus = FocusNode(skipTraversal: true, canRequestFocus: false);

  /// Coordinator clock time of the newest input in this pane.
  Duration? _input;
  bool _ticking = true;
  bool _routeCurrent = true;
  bool _paneVisible = true;

  ChatPresenceCoordinator get _coordinator => ChatPresenceCoordinator.instance;

  /// On screen: its ticker is live (not an offstage tab or a hidden parallel
  /// pane), its shell destination is selected, and no other route covers it.
  /// The app being in front is checked by the coordinator.
  bool get _onScreen =>
      _cprsInt(
        () => rust_cprs.cprsOnScreenCode(
          mounted: mounted,
          ticking: _ticking,
          routeCurrent: _routeCurrent,
          paneVisible: _paneVisible,
        ),
        () => mounted && _ticking && _routeCurrent && _paneVisible ? 1 : 0,
      ) ==
      1;

  @override
  void initState() {
    super.initState();
    _coordinator._attach(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Each lookup makes this method run again when it changes, so a pushed
    // route or a hidden pane is withdrawn at once, not at the next tick.
    final ticking = TickerMode.valuesOf(context).enabled;
    final routeCurrent =
        _cprsInt(
          () => rust_cprs.cprsRouteCurrentCode(
            isCurrentIsFalse: ModalRoute.isCurrentOf(context) == false,
          ),
          () => ModalRoute.isCurrentOf(context) != false ? 1 : 0,
        ) ==
        1;
    // The Classic shell keeps a visited destination mounted in an
    // IndexedStack with its tickers running, so a chat embedded in the Chats
    // pane is only hidden by this flag when another destination is chosen.
    final paneVisible = HermesPaneVisibility.of(context);
    if (_cprsInt(
          () => rust_cprs.cprsVisibilityChangedCode(
            tickingChanged: ticking != _ticking,
            routeChanged: routeCurrent != _routeCurrent,
            paneChanged: paneVisible != _paneVisible,
          ),
          () =>
              ticking != _ticking ||
                  routeCurrent != _routeCurrent ||
                  paneVisible != _paneVisible
              ? 1
              : 0,
        ) ==
        1) {
      _ticking = ticking;
      _routeCurrent = routeCurrent;
      _paneVisible = paneVisible;
      _coordinator._schedule();
    }
  }

  @override
  void didUpdateWidget(ChatPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The pane may now show another chat or socket.
    _coordinator._schedule();
  }

  void _noteInput() {
    if (_cprsInt(
          () => rust_cprs.cprsNoteInputRoute(
            on_: _coordinator._on,
            onScreen: _onScreen,
            foreground: _coordinator._foreground,
          ),
          () =>
              _coordinator._on && _onScreen && _coordinator._foreground ? 1 : 0,
        ) ==
        0) {
      return;
    }
    _input = _coordinator._now;
    _coordinator.evaluate();
  }

  @override
  void dispose() {
    _coordinator._detach(this);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    includeSemantics: false,
    child: Listener(
      onPointerDown: (_) => _noteInput(),
      onPointerSignal: (_) => _noteInput(),
      child: widget.child,
    ),
  );
}

/// Wraps a pane's composer. A phone's soft keyboard produces no hardware key
/// events, so gaining focus and each user text edit count as input: [builder]
/// passes `input` for the field's `onChanged`, which only user edits call
/// (a restored draft or a cleared field does not).
class ChatPresenceComposer extends StatelessWidget {
  const ChatPresenceComposer({super.key, required this.builder});

  final Widget Function(BuildContext context, VoidCallback input) builder;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (focused) {
      if (_cprsInt(
            () => rust_cprs.cprsComposerFocusRoute(focused: focused),
            () => focused ? 1 : 0,
          ) ==
          1) {
        ChatPresence.noteInput(context);
      }
    },
    child: builder(context, () => ChatPresence.noteInput(context)),
  );
}

class _Changes extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// What one socket was last told: a claim for [session], or a withdrawal.
class _Statement {
  const _Statement({
    required this.at,
    required this.session,
    required this.input,
    this.canAlert = false,
  });

  final Duration at;
  final String? session;
  final Duration? input;
  final bool canAlert;
}

/// One presence reporter per app window (a pop-out runs its own).
///
/// The gateway keeps one statement per connection: each `client.activity`
/// replaces the connection's whole record set
/// (`gateway/session_presence.py`). Several panes can share one socket
/// (NextGen parallel panes on one gateway, Classic panes on one application
/// session), so each socket is evaluated once, over every pane on it, as the
/// Desktop reporter does for its window (`apps/desktop/src/store/presence.ts`):
///
/// * the socket claims only the on-screen pane with the newest input, while
///   that input is younger than [active], at most once per [refresh] unless
///   the claimed session changes or the input the socket last heard about
///   has aged past [active] (input after an idle spell is claimed at once);
/// * a claim is withdrawn (`sessions: []`) as soon as its session is no longer
///   the one in view on that socket: another pane's newer input, a pushed
///   route, a hidden pane, the app leaving the screen, or the opt-in being
///   turned off;
/// * evidence that merely goes stale is not withdrawn: the gateway ages a
///   record by itself, so silence is safe, and an empty report would also
///   drop the input the gateway saw on that socket.
///
/// `away: true` is reserved for a locked or suspending device. The app has no
/// lock or suspend signal on any platform, so it never sends it.
class ChatPresenceCoordinator with WidgetsBindingObserver {
  ChatPresenceCoordinator._();

  static final instance = ChatPresenceCoordinator._();

  /// Evidence younger than this counts as the user being here.
  static const active = Duration(seconds: 60);

  /// At most one report per socket per this interval while nothing changes.
  static const refresh = Duration(seconds: 45);

  /// How often the evidence is re-read.
  static const tick = Duration(seconds: 10);

  final _clock = Stopwatch()..start();
  final _panes = <_ChatPresenceState>[];
  final Map<WsClient, _Statement> _told = Map.identity();
  final _changes = _Changes();
  Timer? _ticker;
  bool _scheduled = false;

  Duration get _now => _clock.elapsed;
  bool get _on => notificationPrefs.value.shareWindowActivity;
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// Fires after every evaluation, so cue ownership follows [shows] and
  /// [holds].
  Listenable get changes => _changes;

  /// A pane in this window shows the chat named by [cueKey], seen or not.
  bool shows(String cueKey) =>
      _panes.any((pane) => pane.widget.cueKey?.call() == cueKey);

  /// This window holds presence for the chat named by [cueKey]: sharing is
  /// on, the window is in front, and a pane showing that chat is on screen
  /// with input younger than [active]. Evidence only: it does not depend on
  /// the gateway accepting reports.
  bool holds(String cueKey) {
    if (_cprsInt(
          () =>
              rust_cprs.cprsOnForegroundCode(on_: _on, foreground: _foreground),
          () => _on && _foreground ? 1 : 0,
        ) ==
        0) {
      return false;
    }
    final now = _now;
    return _panes.any((pane) {
      final input = pane._input;
      final ageUs = input == null ? 0 : (now - input).inMicroseconds;
      final fresh = input != null && ageUs < active.inMicroseconds;
      final cueMatches = fresh && pane._onScreen
          ? pane.widget.cueKey?.call() == cueKey
          : false;
      return _cprsInt(
            () => rust_cprs.cprsHoldsPaneCode(
              hasInput: input != null,
              ageUs: ageUs,
              activeUs: active.inMicroseconds,
              onScreen: pane._onScreen,
              cueMatches: cueMatches,
            ),
            () =>
                input != null &&
                    now - input < active &&
                    pane._onScreen &&
                    cueMatches
                ? 1
                : 0,
          ) ==
          1;
    });
  }

  void _attach(_ChatPresenceState pane) {
    if (_cprsInt(
          () => rust_cprs.cprsAttachCode(paneCountBefore: _panes.length),
          () => _panes.isEmpty ? 1 : 0,
        ) ==
        1) {
      WidgetsBinding.instance.addObserver(this);
      HardwareKeyboard.instance.addHandler(_key);
      notificationPrefs.addListener(_policy);
    }
    _panes.add(pane);
    _policy();
  }

  void _detach(_ChatPresenceState pane) {
    _panes.remove(pane);
    evaluate();
    if (_cprsInt(
          () => rust_cprs.cprsDetachCode(paneCountAfter: _panes.length),
          () => _panes.isEmpty ? 1 : 0,
        ) ==
        1) {
      _ticker?.cancel();
      _ticker = null;
      notificationPrefs.removeListener(_policy);
      HardwareKeyboard.instance.removeHandler(_key);
      WidgetsBinding.instance.removeObserver(this);
    }
  }

  bool _key(KeyEvent event) {
    for (final pane in List.of(_panes)) {
      if (_cprsInt(
            () => rust_cprs.cprsKeyRoute(
              isKeyDown: event is KeyDownEvent,
              hasFocus: pane._focus.hasFocus,
            ),
            () => event is KeyDownEvent && pane._focus.hasFocus ? 1 : 0,
          ) ==
          1) {
        pane._noteInput();
      }
    }
    return false;
  }

  void _policy() {
    final mask = _cprsInt(
      () => rust_cprs.cprsPolicyMask(on_: _on, paneCount: _panes.length),
      () => (_on && _panes.isNotEmpty ? 1 : 0) | (!_on ? 2 : 0),
    );
    if (mask & 1 != 0) {
      _ticker ??= Timer.periodic(tick, (_) => evaluate());
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
    if (mask & 2 != 0) {
      for (final pane in _panes) {
        pane._input = null;
      }
    }
    evaluate();
  }

  /// Coalesces evaluations requested while widgets build.
  void _schedule() {
    if (_cprsInt(
          () => rust_cprs.cprsScheduleRoute(alreadyScheduled: _scheduled),
          () => _scheduled ? 1 : 0,
        ) ==
        1) {
      return;
    }
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      evaluate();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_cprsInt(
          () => rust_cprs.cprsLifecycleClearCode(
            paused: state == AppLifecycleState.paused,
            hidden: state == AppLifecycleState.hidden,
            detached: state == AppLifecycleState.detached,
          ),
          () =>
              state == AppLifecycleState.paused ||
                  state == AppLifecycleState.hidden ||
                  state == AppLifecycleState.detached
              ? 1
              : 0,
        ) ==
        1) {
      // Input from before the app left the screen is no evidence after it.
      for (final pane in _panes) {
        pane._input = null;
      }
    }
    evaluate();
  }

  /// Re-reads every pane and corrects what each socket was told.
  @visibleForTesting
  void evaluate() {
    final now = _now;
    // A dropped socket holds nothing; a reconnected one starts empty.
    _told.removeWhere(
      (socket, _) =>
          _cprsInt(
            () => rust_cprs.cprsToldPruneCode(
              acceptsWindowActivity: socket.acceptsWindowActivity,
            ),
            () => !socket.acceptsWindowActivity ? 1 : 0,
          ) ==
          1,
    );
    final views = <WsClient, (String, Duration)>{};
    if (_cprsInt(
          () =>
              rust_cprs.cprsOnForegroundCode(on_: _on, foreground: _foreground),
          () => _on && _foreground ? 1 : 0,
        ) ==
        1) {
      for (final pane in _panes) {
        final input = pane._input;
        if (input == null || !pane._onScreen) continue;
        final target = pane.widget.target();
        if (_cprsInt(
              () => rust_cprs.cprsViewPaneRoute(
                hasInput: true,
                onScreen: true,
                hasTarget: target != null,
                accepts: target?.$1.acceptsWindowActivity ?? false,
              ),
              () => target != null && target.$1.acceptsWindowActivity ? 1 : 0,
            ) ==
            0) {
          continue;
        }
        final best = views[target!.$1];
        if (_cprsInt(
              () => rust_cprs.cprsBestViewCode(
                hasBest: best != null,
                inputUs: input.inMicroseconds,
                bestUs: best?.$2.inMicroseconds ?? 0,
              ),
              () => best == null || input > best.$2 ? 1 : 0,
            ) ==
            1) {
          views[target.$1] = (target.$2, input);
        }
      }
    }
    for (final socket in List.of(_told.keys)) {
      if (_cprsInt(
            () => rust_cprs.cprsWithdrawMissingCode(
              inViews: views.containsKey(socket),
              hasToldSession: _told[socket]!.session != null,
            ),
            () => !views.containsKey(socket) && _told[socket]!.session != null
                ? 1
                : 0,
          ) ==
          1) {
        _withdraw(socket, now);
      }
    }
    for (final MapEntry(key: socket, value: (session, input))
        in views.entries) {
      final last = _told[socket];
      final canAlert =
          _cprsInt(
            () => rust_cprs.cprsCanAlertCode(
              kindEnabled: notificationKindEnabled(
                HermesNotificationKind.turnDone,
              ),
              permissionGranted:
                  TurnNotificationService.shared.permissionGranted,
            ),
            () =>
                notificationKindEnabled(HermesNotificationKind.turnDone) &&
                    TurnNotificationService.shared.permissionGranted
                ? 1
                : 0,
          ) ==
          1;
      // The input the socket last heard about. Once it is [active] old the
      // gateway counts the user as gone, so fresh input is news at once
      // (Desktop's `!wasActive`), not at the next refresh.
      final heard = last?.input;
      final viewCode = _cprsInt(
        () => rust_cprs.cprsEvaluateViewCode(
          ageUs: (now - input).inMicroseconds,
          activeUs: active.inMicroseconds,
          noLast: last == null,
          sessionChanged: last != null && last.session != session,
          canAlertChanged: last != null && last.canAlert != canAlert,
          heardNull: heard == null,
          heardAgeUs: heard == null ? 0 : (now - heard).inMicroseconds,
          lastAgeUs: last == null ? 0 : (now - last.at).inMicroseconds,
          refreshUs: refresh.inMicroseconds,
          hasLastSession: last?.session != null,
          lastCanAlert: last?.canAlert ?? false,
          canAlert: canAlert,
        ),
        () {
          if (now - input < active) {
            return last == null ||
                    last.session != session ||
                    last.canAlert != canAlert ||
                    heard == null ||
                    now - heard >= active ||
                    now - last.at >= refresh
                ? 1
                : 0;
          }
          return last?.session != null &&
                  (last!.session != session || (last.canAlert && !canAlert))
              ? 2
              : 0;
        },
      );
      if (viewCode == 1) {
        _claim(socket, session, input, canAlert, now);
      } else if (viewCode == 2) {
        // Stale evidence claims nothing new, but a claim that stopped being
        // true is corrected.
        _withdraw(socket, now);
      }
    }
    _changes.fire();
  }

  void _claim(
    WsClient socket,
    String session,
    Duration input,
    bool canAlert,
    Duration now,
  ) {
    final statement = _Statement(
      at: now,
      session: session,
      input: input,
      canAlert: canAlert,
    );
    _send(socket, statement, {
      'sessions': [session],
      'basis': 'page',
      'idle_seconds': _cprsInt(
        () => rust_cprs.cprsIdleSeconds(ageUs: (now - input).inMicroseconds),
        () => (now - input).inSeconds,
      ),
      'can_alert': canAlert,
    });
  }

  void _withdraw(WsClient socket, Duration now) {
    final input = _told[socket]?.input;
    _send(socket, _Statement(at: now, session: null, input: input), {
      'sessions': <String>[],
      'basis': 'page',
      'idle_seconds': _cprsInt(
        () => rust_cprs.cprsWithdrawIdleSeconds(
          hasInput: input != null,
          ageUs: input == null ? 0 : (now - input).inMicroseconds,
          activeSeconds: active.inSeconds,
        ),
        () => input == null ? active.inSeconds : (now - input).inSeconds,
      ),
    });
  }

  void _send(
    WsClient socket,
    _Statement statement,
    Map<String, dynamic> params,
  ) {
    _told[socket] = statement;
    // A refused or failed report leaves the socket's state unknown: forget
    // it, so the next evaluation states it again.
    socket
        .send('client.activity', params, includeProfile: false)
        .then(
          (_) {},
          onError: (Object _) {
            if (_cprsInt(
                  () => rust_cprs.cprsSendErrorForgetCode(
                    isIdenticalStatement: identical(_told[socket], statement),
                  ),
                  () => identical(_told[socket], statement) ? 1 : 0,
                ) ==
                1) {
              _told.remove(socket);
            }
          },
        );
  }
}
