import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/desktop/desktop_integration.dart';
import 'core/desktop/desktop_os.dart';
import 'core/desktop/quick_entry.dart' show quickEntryMarker;
import 'core/desktop/quick_entry_window.dart';
import 'core/services/android_user_ca_store.dart';
import 'core/services/tailnet_runtime.dart';
import 'core/l10n/l10n.dart';
import 'core/l10n/service_strings.dart';
import 'core/presentation/pet_window.dart';
import 'core/presentation/presentation_scope.dart';
import 'core/screens/fleet_screen.dart';
import 'core/services/android_launch_intent_service.dart';
import 'core/services/android_share_intent_service.dart';
import 'core/services/auto_messaging_service.dart';
import 'core/services/auto_speak_replies.dart';
import 'core/services/background_work_prefs.dart';
import 'core/services/barge_in_preference.dart';
import 'core/services/client_certificate_service.dart';
import 'core/services/completion_cue_player.dart';
import 'core/services/connection_keepalive_service.dart';
import 'core/services/connection_manager.dart';
import 'core/services/connection_mutation_barrier.dart';
import 'core/services/desktop_gateway_client.dart';
import 'core/services/gateway_fleet.dart';
import 'core/services/gateway_turn_application_controller.dart';
import 'core/services/hands_free_preference.dart';
import 'core/services/hands_free_route_observer.dart';
import 'core/services/hermes_deeplink.dart';
import 'core/services/hermes_sign_in.dart';
import 'core/services/keep_awake.dart';
import 'core/services/locale_preference.dart';
import 'core/services/connector_push.dart';
import 'core/services/mobile_push_service.dart';
import 'core/services/notification_approval_authority.dart';
import 'core/services/notification_prefs.dart';
import 'core/services/notification_tap_routing.dart';
import 'core/services/retired_preferences.dart';
import 'core/services/server_profile_switcher.dart';
import 'core/services/shortcuts_store.dart';
import 'core/services/text_size_preference.dart';
import 'core/services/theme_preference.dart';
import 'core/services/turn_notification_service.dart';
import 'core/theme/hermes_theme.dart';
import 'core/whats_new/whats_new_gate.dart';
import 'core/widgets/desktop_shortcuts.dart';
import 'core/widgets/hermes_system_ui.dart';
import 'core/workspace/popout_bootstrap.dart';
import 'core/workspace/popout_protocol.dart';
import 'nextgen/data/nextgen_gateway.dart';
import 'nextgen/nextgen_home.dart';
import 'nextgen/nextgen_l10n.dart';
import 'nextgen/nextgen_preferences.dart';
import 'nextgen/theme/nextgen_theme.dart';
import 'src/rust/api/main_entry.dart' as rust_mn;
import 'src/rust/frb_generated.dart' show RustLib;

bool _mnBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

int _mnCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

Future<void> main([List<String> args = const []]) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Jalur cepat: Rust-only decision modules have no Dart fallback, so the
  // native core must be loaded before first use instead of racing it.
  // A failed init is not swallowed into a silent Dart degrade for those
  // modules; remaining fallback modules still catch their own failures.
  try {
    await RustLib.init();
  } catch (_) {
    // Rust-only modules will throw on use; fallback modules degrade.
  }
  CompletionCuePlayer.instance.useDeviceAudio();
  final entryCode = _mnCode(
    () => rust_mn.mnEntryCode(
      popout: args.contains(workspacePopoutMarker),
      pet: args.contains(petWindowMarker),
      quickEntry: args.contains(quickEntryMarker),
    ),
    () => args.contains(workspacePopoutMarker)
        ? 0
        : args.contains(petWindowMarker)
        ? 1
        : args.contains(quickEntryMarker)
        ? 2
        : 3,
  );
  if (entryCode == 0) {
    runWorkspacePopoutChild(args);
    return;
  }
  if (entryCode == 1) {
    unawaited(runPetCompanionChild());
    return;
  }
  if (entryCode == 2) {
    runQuickEntryChild(args);
    return;
  }
  // Remove any private key left behind by a cancelled connection import.
  unawaited(ClientCertificateService().cleanupStaging());
  runApp(const StartupApp());
}

/// Draws a Flutter frame before reading preferences or Android Keystore.
/// The connection store must still finish migration and credential hydration
/// before Home can access any saved connection.
class StartupApp extends StatefulWidget {
  const StartupApp({
    super.key,
    this.createConnectionManager,
    this.testNextGenGatewayFactory,
  });

  /// The production path uses [ConnectionManager.create]; tests can hold a
  /// real credential read pending without depending on the platform Keystore.
  final Future<ConnectionManager> Function(SharedPreferences)?
  createConnectionManager;

  @visibleForTesting
  final NextGenGateway Function(SavedConnection)? testNextGenGatewayFactory;

  @override
  State<StartupApp> createState() => _StartupAppState();
}

class _StartupAppState extends State<StartupApp> {
  final _shareIntents = AndroidShareIntentService();
  final _launchIntents = AndroidLaunchIntentService();
  SharedPreferences? _prefs;
  ConnectionManager? _connManager;
  Object? _startupError;

  Future<ConnectionManager> _createConnectionManager(SharedPreferences prefs) =>
      widget.createConnectionManager?.call(prefs) ??
      ConnectionManager.create(prefs);

  @override
  void initState() {
    super.initState();
    // A pending secure-store read must not keep the native splash on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_initialize());
    });
  }

  Future<void> _initialize() async {
    late SharedPreferences prefs;
    ConnectionManager? connManager;
    Object? startupError;
    // Preferences/Keystore and the two Android intent channels are
    // independent. Start all three after the first frame, but do not mount
    // Home until both the credential load and initial intents have finished.
    await Future.wait<void>([
      () async {
        prefs = await SharedPreferences.getInstance();
        await NextGenPreferences.migrateFromClassic(
          prefs,
        ).catchError((Object _) {});
        NextGenPreferences.load(prefs);

        if (defaultTargetPlatform == TargetPlatform.windows) {
          await NotificationPrefsStore.load();
        }
        unawaited(clearRetiredPreferences(prefs));
        try {
          await HermesSignInVault.instance.load().catchError((Object _) {});
          final manager = await _createConnectionManager(prefs);
          connManager = manager;
          final connections = manager.getConnections();
          final selectedId =
              GatewayFleet.primaryId(manager, connections) ??
              NextGenPreferences.currentConnectionId(prefs) ??
              connections.firstOrNull?.id;
          try {
            await TailnetRuntime.instance.initialize(
              connections,
              selectedConnectionId: selectedId,
            );
          } catch (_) {
            // Home reports the real activation failure. A control-plane or
            // native failure must never reset otherwise healthy saved accounts.
          }
        } catch (error) {
          // A corrupt connection entry or a Keystore fault must lead to the
          // existing reset/retry screen, never to Home with unhydrated secrets.
          startupError = error;
        }
      }(),
      _shareIntents.initialize(),
      _launchIntents.initialize(),
      AndroidUserCaStore.load(),
    ]);
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _connManager = connManager;
      _startupError = startupError;
    });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = _prefs;
    final connManager = _connManager;
    final startupCode = _mnCode(
      () => rust_mn.mnStartupCode(
        prefsPresent: prefs != null,
        managerPresent: connManager != null,
      ),
      () => prefs == null ? 0 : (connManager != null ? 1 : 2),
    );
    if (startupCode != 0) {
      if (startupCode == 1) {
        return HermesApp(
          connManager: connManager!,
          shareIntents: _shareIntents,
          launchIntents: _launchIntents,
          testNextGenGatewayFactory: widget.testNextGenGatewayFactory,
        );
      }
      return _StartupRecoveryApp(
        prefs: prefs!,
        error: _startupError,
        createConnectionManager: _createConnectionManager,
        onRecovered: (manager) {
          if (mounted) setState(() => _connManager = manager);
        },
      );
    }
    final look = NextGenLook.instance;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: nextGenTheme(Brightness.light, look),
      darkTheme: nextGenTheme(Brightness.dark, look),
      home: const Scaffold(body: Center(child: CircularProgressIndicator())),
    );
  }
}

/// Minimal recovery surface shown when the connection store could not be
/// loaded at launch. Offers to wipe the damaged saved-connections metadata
/// (and only that key) and retry, rather than dying silently.
class _StartupRecoveryApp extends StatelessWidget {
  static final GlobalKey _rootKey = GlobalKey();

  const _StartupRecoveryApp({
    required this.prefs,
    required this.error,
    required this.createConnectionManager,
    required this.onRecovered,
  });

  final SharedPreferences prefs;
  final Object? error;
  final Future<ConnectionManager> Function(SharedPreferences)
  createConnectionManager;
  final ValueChanged<ConnectionManager> onRecovered;

  @override
  Widget build(BuildContext context) {
    final look = NextGenLook.instance;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: preferredSupportedLocales(),
      locale: LocalePreference.read(prefs),
      localeListResolutionCallback: resolvePreferredLocale,
      themeMode: look.themeMode,
      theme: nextGenTheme(Brightness.light, look),
      darkTheme: nextGenTheme(Brightness.dark, look),
      builder: (context, child) => HermesSystemUi(child: child!),
      home: Builder(
        key: _rootKey,
        builder: (context) => Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.storage_rounded, size: 48),
                  const SizedBox(height: 16),
                  Text(
                    context.l10n.hermes_could_not_load_your_saved_connections,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n
                        .the_local_connection_store_looks_damaged_you_can_reset_the(
                          error.runtimeType,
                        ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        await ConnectionManager(prefs).resetConnections();
                        final retry = await createConnectionManager(prefs);
                        onRecovered(retry);
                      } catch (retryError) {
                        final rootContext = _rootKey.currentContext;
                        if (rootContext != null) {
                          // ignore: use_build_context_synchronously
                          ScaffoldMessenger.of(rootContext).showSnackBar(
                            SnackBar(
                              content: Builder(
                                builder: (snackContext) => Text(
                                  snackContext.l10n
                                      .reset_failed_the_secure_storage_may_need_reinstall(
                                        retryError,
                                      ),
                                ),
                              ),
                            ),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.restart_alt),
                    label: Text(context.l10n.reset_saved_connections),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HermesApp extends StatefulWidget {
  final ConnectionManager connManager;
  final AndroidShareIntentService? shareIntents;
  final AndroidLaunchIntentService? launchIntents;
  // Optional boundaries keep root tests on the real owner and dispatchers.
  final GatewayTurnApplicationController? turnApplicationController;
  final TurnNotificationService? notifications;
  final MobilePushService? mobilePush;
  final Future<void> Function()? loadBackgroundPolicy;
  final ApiClient Function(SavedConnection)? notificationClientFactory;

  @visibleForTesting
  final Future<Session?> Function(SavedConnection, String)?
  testNotificationSessionLookup;
  @visibleForTesting
  final NextGenGateway Function(SavedConnection)? testNextGenGatewayFactory;

  const HermesApp({
    required this.connManager,
    this.shareIntents,
    this.launchIntents,
    this.turnApplicationController,
    this.notifications,
    this.mobilePush,
    this.loadBackgroundPolicy,
    this.notificationClientFactory,
    this.testNotificationSessionLookup,
    this.testNextGenGatewayFactory,
    super.key,
  });

  @override
  State<HermesApp> createState() => HermesAppState();

  static ThemeMode getThemeMode(SharedPreferences prefs) {
    final ng = prefs.getString(NextGenPreferences.themeModeKey);
    final themeCode = _mnCode(
      () => rust_mn.mnThemeModeCode(
        hasNextgen: ng != null,
        isLight: ng == 'light',
        isDark: ng == 'dark',
      ),
      () => ng == null ? 0 : (ng == 'light' ? 1 : (ng == 'dark' ? 2 : 3)),
    );
    if (themeCode != 0) {
      return switch (themeCode) {
        1 => ThemeMode.light,
        2 => ThemeMode.dark,
        _ => ThemeMode.system,
      };
    }
    return ThemePreferenceStore(prefs).readMode();
  }

  static Future<void> setThemeMode(
    SharedPreferences prefs,
    ThemeMode mode,
  ) async {
    await ThemePreferenceStore(prefs).saveMode(mode);
    await NextGenPreferences.setThemeMode(prefs, mode);
  }

  static HermesPalette getThemePalette(SharedPreferences prefs) {
    return ThemePreferenceStore(prefs).readPalette();
  }

  static TextSizePreference getTextSizePreference(SharedPreferences prefs) {
    return TextSizePreferenceStore(prefs).read();
  }
}

class HermesAppState extends State<HermesApp> with WidgetsBindingObserver {
  late final _fleet = GatewayFleet(widget.connManager)..restore().ignore();
  late final GatewayTurnApplicationController _turnApplicationController;
  late final AutoMessagingService _autoMessaging;
  late final TurnNotificationService _notifications;
  late final MobilePushService _mobilePush;
  late final void Function(NotificationResponse) _notificationHandler;
  bool? _confirmedBackgroundPolicy;
  bool get _backgroundPolicyReady => _confirmedBackgroundPolicy != null;
  bool _rootFrameReady = false;
  bool _pushRouting = false;
  bool _pushDirty = false;
  String? _pushHintsSignature;
  int _notificationGeneration = 0;
  void Function()? _pendingNormalResponse;
  final _pendingApprovalResponses =
      <
        ({
          NotificationRoute route,
          SavedConnection connection,
          NotificationApprovalAuthority authority,
        })
      >[];

  /// Android foreground keep-alive: while the app is backgrounded with an
  /// unresolved chat turn, a foreground service holds the process so
  /// heartbeat timers keep firing and the WebSocket survives minimization.
  /// Bounded to active turns — an idle connection never earns a persistent
  /// notification.
  final ConnectionKeepAliveService _keepAlive = ConnectionKeepAliveService();

  /// Opt-in "keep the computer awake" policy (Dart-side, device-local).
  KeepAwakeController? _keepAwake;
  ShortcutsStore? _shortcutsStore;
  DesktopIntegration? _desktop;
  VoidCallback? _keepAwakePreferenceListener;

  Object? _keepAliveTurnActivityToken;
  bool _background = false;
  bool _closingTurnOwner = false;
  String? _ongoingSignature;
  final Set<String> _ongoingChats = {};
  Future<void> _ongoingWrites = Future<void>.value();

  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _turnApplicationController =
        widget.turnApplicationController ?? GatewayTurnApplicationController();
    _notifications = widget.notifications ?? TurnNotificationService.shared;
    _mobilePush = widget.mobilePush ?? MobilePushService.shared;
    _notificationHandler = _handleNotificationResponse;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _background = _mnBool(
      () => rust_mn.mnBackgroundInitial(
        lifecyclePresent: lifecycle != null,
        resumed: lifecycle == AppLifecycleState.resumed,
      ),
      () => lifecycle != null && lifecycle != AppLifecycleState.resumed,
    );
    _keepAlive.onPolicyChanged(false);
    _turnApplicationController.setLifecycle(
      background: _background,
      backgroundWorkEnabled: false,
    );
    _keepAlive.onAppLifecycleState(
      lifecycle ?? AppLifecycleState.resumed,
      hasActiveTurn: _hasActiveTurn,
    );
    _keepAliveTurnActivityToken = _turnApplicationController
        .addTurnActivityListener(_onTurnActivityChanged);
    nextGenTurnActive.addListener(_onTurnActivityChanged);
    backgroundWorkEnabled.addListener(_onBackgroundWorkPolicyChanged);
    BackgroundWorkPrefsStore.pendingChoice.addListener(
      _onBackgroundWorkPolicyChanged,
    );
    BackgroundWorkPrefsStore.confirmedChanges.addListener(
      _onBackgroundWorkPolicyConfirmed,
    );
    notificationPrefs.addListener(_syncOngoingChats);
    _mobilePush.addListener(_onMobilePushChanged);
    unawaited(HermesDeepLinkService.shared.initialize());
    _keepAwake = KeepAwakeController(
      adapter: const MethodChannelKeepAwakeAdapter(),
      store: KeepAwakePolicyStore(widget.connManager.prefs),
      background: _mnBool(
        () => rust_mn.mnKeepAwakeBackground(
          paused: lifecycle == AppLifecycleState.paused,
          detached: lifecycle == AppLifecycleState.detached,
        ),
        () =>
            lifecycle == AppLifecycleState.paused ||
            lifecycle == AppLifecycleState.detached,
      ),
    )..setWorking(_hasActiveTurn);
    _shortcutsStore = ShortcutsStore(widget.connManager.prefs);
    if (isDesktopOs) {
      _desktop = DesktopIntegration(
        preferences: widget.connManager.prefs,
        connections: widget.connManager.getConnections,
        openOwner: _openQuickEntryOwner,
      )..start();
    }
    _keepAwakePreferenceListener = () {
      _keepAwake?.refreshFromStore();
    };
    keepAwakePolicyChanges.addListener(_keepAwakePreferenceListener!);
    _turnApplicationController.conversationTarget = (c, id) =>
        TurnNotificationService.conversationTarget(widget.connManager, c, id);
    _autoMessaging = AutoMessagingService(
      manager: widget.connManager,
      turns: _turnApplicationController,
      onOpen: (c, id) => _openNotificationSession(c, id),
    );
    _autoMessaging.initialize();
    notificationResponseHandler = _notificationHandler;
    ConnectionMutationBarrier.addListener(_pruneApprovalActions);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final initialGeneration = _notificationGeneration;
      _rootFrameReady = true;
      unawaited(_loadBackgroundPolicy());
      unawaited(NotificationPrefsStore.load());
      unawaited(HandsFreePreferenceStore.load());
      unawaited(AutoSpeakRepliesStore.load());
      unawaited(BargeInPreferenceStore.load());
      _restoreNormalSessions();
      unawaited(
        _mobilePush.initialize(widget.connManager).catchError((Object _) {}),
      );
      _onMobilePushChanged();
      _resumeNormalNotificationResponses();
      unawaited(_initializeForegroundNotifications());
      // After the handler is set: a connector tap that cold-started Ares.
      unawaited(ConnectorPush.instance.initialize().catchError((Object _) {}));
      final initial = await _notifications.takeInitialNotificationResponse();
      if (_mnBool(
        () => rust_mn.mnInitialDispatch(
          present: initial != null,
          mounted: mounted,
          generationSame: initialGeneration == _notificationGeneration,
        ),
        () =>
            initial != null &&
            mounted &&
            initialGeneration == _notificationGeneration,
      )) {
        _notificationHandler(initial!);
      }
    });
  }

  Future<void> _loadBackgroundPolicy() async {
    try {
      await (widget.loadBackgroundPolicy?.call() ??
          BackgroundWorkPrefsStore.load());
      if (_mnBool(
        () =>
            rust_mn.mnPolicyAbort(mounted: mounted, closing: _closingTurnOwner),
        () => !mounted || _closingTurnOwner,
      )) {
        return;
      }
      _confirmedBackgroundPolicy = BackgroundWorkPrefsStore.confirmedEnabled;
      _onBackgroundWorkPolicyChanged();
    } catch (_) {
      // Unknown policy stays disabled until an explicit read or save succeeds.
    }
  }

  bool get _hasActiveTurn {
    final ownerActive = _turnApplicationController.hasActiveTurn;
    final nextgenActive = ownerActive ? false : nextGenTurnActive.value;
    return _mnBool(
      () => rust_mn.mnHasActiveTurn(
        ownerActive: ownerActive,
        nextgenActive: nextgenActive,
      ),
      () => ownerActive || nextgenActive,
    );
  }

  bool get _protectBackgroundWork {
    final confirmed = _confirmedBackgroundPolicy == true;
    final pending = confirmed
        ? BackgroundWorkPrefsStore.pendingChoice.value
        : false;
    final enabled = confirmed && !pending ? backgroundWorkEnabled.value : false;
    return _mnBool(
      () => rust_mn.mnProtectBackground(
        confirmed: confirmed,
        pendingChoice: pending,
        enabled: enabled,
      ),
      () => confirmed && !pending && enabled,
    );
  }

  Future<void> _initializeForegroundNotifications() async {
    await _notifications.ensureInitialized(refreshPermission: false);
    if (_mnBool(
      () => rust_mn.mnForegroundAbort(
        mounted: mounted,
        closing: _closingTurnOwner,
        background: _background,
      ),
      () => !mounted || _closingTurnOwner || _background,
    )) {
      return;
    }
    await _notifications.ensureInitialized(
      requestPermission: true,
      refreshPermission: false,
    );
    if (_mnBool(
      () => rust_mn.mnForegroundAbort(
        mounted: mounted,
        closing: _closingTurnOwner,
        background: _background,
      ),
      () => !mounted || _closingTurnOwner || _background,
    )) {
      return;
    }
    await _notifications.refreshAuthorization();
    if (_mnBool(
      () => rust_mn.mnPolicyAbort(mounted: mounted, closing: _closingTurnOwner),
      () => !mounted || _closingTurnOwner,
    )) {
      return;
    }
    _ongoingSignature = null;
    _syncOngoingChats();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lifecycleCode = _mnCode(
      () => rust_mn.mnLifecycleCode(
        resumed: state == AppLifecycleState.resumed,
        inactive: state == AppLifecycleState.inactive,
        paused: state == AppLifecycleState.paused,
        hidden: state == AppLifecycleState.hidden,
        detached: state == AppLifecycleState.detached,
      ),
      () => state == AppLifecycleState.resumed
          ? 0
          : (state == AppLifecycleState.inactive ||
                state == AppLifecycleState.paused ||
                state == AppLifecycleState.hidden ||
                state == AppLifecycleState.detached)
          ? 1
          : 2,
    );
    if (lifecycleCode == 0) {
      _background = false;
      unawaited(AndroidUserCaStore.load());
      _restoreNormalSessions();
      if (_rootFrameReady) {
        if (!_backgroundPolicyReady) unawaited(_loadBackgroundPolicy());
        unawaited(_initializeForegroundNotifications());
        _onMobilePushChanged();
        _resumeNormalNotificationResponses();
      }
    } else if (lifecycleCode == 1) {
      _background = true;
    }
    _turnApplicationController.setLifecycle(
      background: _background,
      backgroundWorkEnabled: _protectBackgroundWork,
    );
    _syncOngoingChats();
    _keepAlive.onAppLifecycleState(state, hasActiveTurn: _hasActiveTurn);
    if (lifecycleCode == 0) {
      _keepAwake?.setBackground(false);
      // A server-push notification tap resumes the activity: route it.
      unawaited(ConnectorPush.instance.initialize().catchError((Object _) {}));
    } else if (_mnBool(
      () => rust_mn.mnKeepAwakeBackground(
        paused: state == AppLifecycleState.paused,
        detached: state == AppLifecycleState.detached,
      ),
      () =>
          state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached,
    )) {
      _keepAwake?.setBackground(true);
    }
  }

  /// A notice about a notification tap that could not open its chat. Kept
  /// until a foreground frame with a messenger can show it, so a cold start
  /// or a tap handled while still paused does not lose the explanation.
  String Function(AppLocalizations l10n)? _pendingNotificationNotice;

  void _showNotificationNotice(String Function(AppLocalizations l10n) text) {
    _pendingNotificationNotice = text;
    _flushNotificationNotice();
  }

  void _flushNotificationNotice() {
    final text = _pendingNotificationNotice;
    if (_mnBool(
      () => rust_mn.mnNoticeAbort(
        textPresent: text != null,
        mounted: mounted,
        closing: _closingTurnOwner,
      ),
      () => text == null || !mounted || _closingTurnOwner,
    )) {
      return;
    }
    if (_mnBool(
      () => rust_mn.mnDeferForeground(
        background: _background,
        rootReady: _rootFrameReady,
      ),
      () => _background || !_rootFrameReady,
    )) {
      return;
    }
    final context = _navigatorKey.currentContext;
    final messenger = context == null
        ? null
        : ScaffoldMessenger.maybeOf(context);
    if (_mnBool(
      () => rust_mn.mnNoticeNeedsFrame(
        contextPresent: context != null,
        messengerPresent: messenger != null,
      ),
      () => context == null || messenger == null,
    )) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(_pendingNotificationNotice, text)) {
          _flushNotificationNotice();
        }
      });
      return;
    }
    _pendingNotificationNotice = null;
    messenger!.showSnackBar(SnackBar(content: Text(text!(context!.l10n))));
  }

  void _pruneApprovalActions() {
    _pendingApprovalResponses.removeWhere(
      (entry) => !entry.authority.isCurrent,
    );
    prunePendingNotificationApprovals();
  }

  void _resumeNormalNotificationResponses() {
    _flushNotificationNotice();
    final pending = _pendingNormalResponse;
    _pendingNormalResponse = null;
    final approvals = List.of(_pendingApprovalResponses);
    _pendingApprovalResponses.clear();
    pending?.call();
    for (final entry in approvals) {
      _dispatchApprovalToNextGen(
        entry.route,
        entry.connection,
        entry.authority,
      );
    }
  }

  void _restoreNormalSessions() {
    _pruneApprovalActions();
    final connections = widget.connManager.getConnections();
    for (final connection in connections) {
      final digestPresent =
          DesktopGatewayClient.endpointDigestFor(connection) != null;
      if (_mnBool(
        () => rust_mn.mnRestoreSkip(digestPresent: digestPresent),
        () => !digestPresent,
      )) {
        continue;
      }
      try {
        final session = _turnApplicationController.normalSessionFor(connection);
        unawaited(session.ready.catchError((Object _) {}));
      } on StateError {
        // A Tailscale-enabled connection may still be awaiting its recoverable
        // activation screen. Its transport must stay fail-closed without
        // aborting startup, notifications, or every other saved connection.
      }
    }
    _turnApplicationController.retainConnections(
      connections.map((connection) => connection.id).toSet(),
    );
  }

  void _onTurnActivityChanged() {
    if (_closingTurnOwner) return;
    _keepAlive.onTurnActivityChanged(_hasActiveTurn);
    _syncOngoingChats();
    _keepAwake?.setWorking(_hasActiveTurn);
  }

  void _onBackgroundWorkPolicyConfirmed() {
    if (!mounted || _closingTurnOwner) return;
    _confirmedBackgroundPolicy = BackgroundWorkPrefsStore.confirmedEnabled;
    _onBackgroundWorkPolicyChanged();
  }

  void _onBackgroundWorkPolicyChanged() {
    if (_closingTurnOwner) return;
    final enabled = _protectBackgroundWork;
    _keepAlive.onPolicyChanged(enabled);
    _turnApplicationController.setLifecycle(
      background: _background,
      backgroundWorkEnabled: enabled,
    );
    _syncOngoingChats();
  }

  void _syncOngoingChats() {
    if (_closingTurnOwner) return;
    final activities = _turnApplicationController.activeChatActivities.toList()
      ..sort(
        (a, b) => '${a.connectionId}:${a.localSessionId}'.compareTo(
          '${b.connectionId}:${b.localSessionId}',
        ),
      );
    final signature = jsonEncode([
      _background,
      _protectBackgroundWork,
      notificationPrefs.value.toJson(),
      for (final activity in activities)
        [
          activity.connectionId,
          activity.localSessionId,
          activity.storedSessionId,
          activity.title,
          activity.turnId,
          activity.status,
        ],
    ]);
    if (_mnBool(
      () => rust_mn.mnSignatureUnchanged(same: signature == _ongoingSignature),
      () => signature == _ongoingSignature,
    )) {
      return;
    }
    _ongoingSignature = signature;
    _ongoingWrites = _ongoingWrites
        .then((_) async {
          if (_closingTurnOwner) return;
          final service = _notifications;
          final current = _turnApplicationController.activeChatActivities
              .toList();
          final desired = <String>{};
          var failed = false;
          for (final activity in current.where((_) {
            final background = _background;
            final protect = background ? _protectBackgroundWork : false;
            final enabled = background && protect
                ? notificationPrefs.value.enabled
                : false;
            return _mnBool(
              () => rust_mn.mnOngoingGate(
                background: background,
                protect: protect,
                enabled: enabled,
              ),
              () => background && protect && enabled,
            );
          })) {
            if (_closingTurnOwner) break;
            final key = jsonEncode([
              activity.connectionId,
              activity.localSessionId,
            ]);
            desired.add(key);
            _ongoingChats.add(key);
            try {
              await service.showOngoingChat(
                origin: _connectionById(activity.connectionId),
                connectionId: activity.connectionId,
                localSessionId: activity.localSessionId,
                storedSessionId: activity.storedSessionId,
                title: activity.title,
                turnId: activity.turnId,
                status: activity.status,
              );
            } catch (_) {
              failed = true;
            }
          }
          for (final stale in _ongoingChats.difference(desired)) {
            if (!await _cancelTrackedOngoingChat(stale)) failed = true;
          }
          if (_mnBool(
            () => rust_mn.mnOngoingReset(
              failed: failed,
              signatureSame: _ongoingSignature == signature,
            ),
            () => failed && _ongoingSignature == signature,
          )) {
            _ongoingSignature = null;
          }
        })
        .catchError((Object _) {
          if (_ongoingSignature == signature) _ongoingSignature = null;
        });
  }

  Future<bool> _cancelTrackedOngoingChat(String key) async {
    try {
      final identity = jsonDecode(key) as List;
      await _notifications.cancelOngoingChat(
        connectionId: identity[0] as String,
        localSessionId: identity[1] as String,
      );
      _ongoingChats.remove(key);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _onMobilePushChanged() {
    if (_mnBool(
      () => rust_mn.mnPushAbort(
        rootReady: _rootFrameReady,
        mounted: mounted,
        closing: _closingTurnOwner,
      ),
      () => !_rootFrameReady || !mounted || _closingTurnOwner,
    )) {
      return;
    }
    final signature = jsonEncode([
      _mobilePush.connectionId,
      _mobilePush.events,
    ]);
    if (_mnBool(
      () => rust_mn.mnSignatureChanged(same: _pushHintsSignature == signature),
      () => _pushHintsSignature != signature,
    )) {
      _pushHintsSignature = signature;
      final connection = _connectionById(_mobilePush.connectionId);
      if (_mnBool(
        () => rust_mn.mnPushBump(
          routing: connection != null,
          hasPendingTap: _mobilePush.active,
        ),
        () => connection != null && _mobilePush.active,
      )) {
        final normal = _turnApplicationController.normalSessionFor(connection!);
        unawaited(
          normal.ready
              .then<void>((_) {
                final readyMounted = mounted;
                final readyClosing = _closingTurnOwner;
                final readySame = _pushHintsSignature == signature;
                final readyActive = _mobilePush.active;
                final readyCurrent =
                    readyMounted && !readyClosing && readySame && readyActive
                    ? _connectionIsCurrent(connection)
                    : false;
                if (_mnBool(
                  () => rust_mn.mnPushReadyAbort(
                    mounted: readyMounted,
                    closing: readyClosing,
                    signatureSame: readySame,
                    active: readyActive,
                    current: readyCurrent,
                  ),
                  () =>
                      !readyMounted ||
                      readyClosing ||
                      !readySame ||
                      !readyActive ||
                      !readyCurrent,
                )) {
                  return;
                }
                for (final event in _mobilePush.events) {
                  final id = event['session_id'];
                  if (id is String) normal.findChat(id)?.requestRecovery();
                }
              })
              .catchError((Object _) {}),
        );
      }
    }
    if (_background) return;
    if (_mnBool(
      () => rust_mn.mnPushBump(
        routing: _pushRouting,
        hasPendingTap: _mobilePush.hasPendingTap,
      ),
      () => _pushRouting && _mobilePush.hasPendingTap,
    )) {
      ++_notificationGeneration;
    }
    _pushDirty = true;
    if (_pushRouting) return;
    unawaited(_drainPushRoutes());
  }

  Future<void> _drainPushRoutes() async {
    _pushRouting = true;
    try {
      while (_mnBool(
        () => rust_mn.mnDrainLoop(
          dirty: _pushDirty,
          mounted: mounted,
          closing: _closingTurnOwner,
          background: _background,
        ),
        () => _pushDirty && mounted && !_closingTurnOwner && !_background,
      )) {
        _pushDirty = false;
        final generation = _notificationGeneration;
        final route = await _mobilePush.takePendingNotificationRoute();
        if (_mnBool(
          () => rust_mn.mnPolicyAbort(
            mounted: mounted,
            closing: _closingTurnOwner,
          ),
          () => !mounted || _closingTurnOwner,
        )) {
          return;
        }
        if (_mnBool(
          () => rust_mn.mnGenerationStale(
            same: generation == _notificationGeneration,
          ),
          () => generation != _notificationGeneration,
        )) {
          continue;
        }
        if (route == null) continue;
        await _openNotificationSession(
          route.connection,
          route.sessionId,
          pushRoute: route,
        );
      }
    } catch (_) {
      // Optional native push failure must not break normal notification taps.
    } finally {
      _pushRouting = false;
      if (_mnBool(
        () => rust_mn.mnDrainLoop(
          dirty: _pushDirty,
          mounted: mounted,
          closing: _closingTurnOwner,
          background: _background,
        ),
        () => _pushDirty && mounted && !_closingTurnOwner && !_background,
      )) {
        _onMobilePushChanged();
      }
    }
  }

  bool _connectionIsCurrent(SavedConnection connection) {
    final current = _connectionById(connection.id);
    final bindingSame = current == null
        ? false
        : MobilePushService.binding(current) ==
              MobilePushService.binding(connection);
    final supportsCurrent = current == null || bindingSame
        ? false
        : supportsServerProfileSwitching(current);
    final supportsOrigin = current == null || bindingSame || !supportsCurrent
        ? false
        : supportsServerProfileSwitching(connection);
    final connectionCode = _mnCode(
      () => rust_mn.mnConnectionCode(
        currentPresent: current != null,
        bindingSame: bindingSame,
        supportsCurrent: supportsCurrent,
        supportsOrigin: supportsOrigin,
      ),
      () => current == null
          ? 0
          : bindingSame
          ? 1
          : (!supportsCurrent || !supportsOrigin)
          ? 0
          : 2,
    );
    if (connectionCode != 2) return connectionCode == 1;
    final originProfile = normalizeServerProfile(connection.gatewayProfile);
    final projected = current!.copyWith(
      gatewayProfile: originProfile,
      clearGatewayProfile: originProfile == null,
    );
    return MobilePushService.binding(projected) ==
        MobilePushService.binding(connection);
  }

  SavedConnection? _resolveNotificationOrigin(
    SavedConnection saved,
    NotificationRoute route,
  ) {
    final targetProfile = route.hasOriginProfile
        ? normalizeServerProfile(route.originProfile)
        : null;
    final savedProfile = route.hasOriginProfile
        ? normalizeServerProfile(saved.gatewayProfile)
        : null;
    final profileSame = targetProfile == savedProfile;
    final supports = route.hasOriginProfile && !profileSame
        ? supportsServerProfileSwitching(saved)
        : false;
    final originCode = _mnCode(
      () => rust_mn.mnOriginCode(
        hasOrigin: route.hasOriginProfile,
        profileSame: profileSame,
        supports: supports,
      ),
      () => !route.hasOriginProfile || profileSame
          ? 0
          : supports
          ? 1
          : 2,
    );
    if (originCode == 2) return null;
    final candidate = originCode == 1
        ? saved.copyWith(
            gatewayProfile: targetProfile,
            clearGatewayProfile: targetProfile == null,
          )
        : saved;
    final matches = route.hasProvenance
        ? NotificationApprovalAuthority.matchesOrigin(
            candidate,
            route.approvalAccount,
            route.approvalMutation,
          )
        : true;
    if (_mnBool(
      () => rust_mn.mnProvenanceRefused(
        hasProvenance: route.hasProvenance,
        matches: matches,
      ),
      () => route.hasProvenance && !matches,
    )) {
      return null;
    }
    return candidate;
  }

  void _dispatchApprovalToNextGen(
    NotificationRoute route,
    SavedConnection connection,
    NotificationApprovalAuthority authority,
  ) {
    if (_mnBool(
      () => rust_mn.mnDispatchAbort(
        mounted: mounted,
        closing: _closingTurnOwner,
        authorityCurrent: authority.isCurrent,
      ),
      () => !mounted || _closingTurnOwner || !authority.isCurrent,
    )) {
      return;
    }
    if (routeNotificationAnswerToNextGen(
      connectionId: connection.id,
      profile: connection.gatewayProfile,
      hasProfile: true,
      sessionId: route.sessionId,
      requestId: route.requestId,
      choice: route.approvalChoice,
      authority: authority,
    )) {
      routeNotificationToNextGen(
        connection.id,
        route.sessionId,
        profile: connection.gatewayProfile,
        hasProfile: true,
        accountBinding: route.approvalAccount,
        originMutation: route.approvalMutation,
      );
    }
  }

  void _handleNotificationResponse(NotificationResponse response) {
    if (!mounted || _closingTurnOwner) return;
    if (response is WindowsToastResponse) {
      final target = response.target;
      final connection = target.resolve(_connectionById(target.connectionId));
      if (connection == null) return;
      void open() {
        final resolved = target.resolve(_connectionById(connection.id));
        if (resolved == null) return;
        unawaited(
          _openNotificationSession(
            resolved,
            target.sessionId,
            windowsTarget: target,
          ).catchError((Object _) {}),
        );
      }

      if (_mnBool(
        () => rust_mn.mnDeferForeground(
          background: _background,
          rootReady: _rootFrameReady,
        ),
        () => _background || !_rootFrameReady,
      )) {
        _pendingNormalResponse = open;
      } else {
        open();
      }
      return;
    }
    _pruneApprovalActions();
    final route = NotificationRoute.fromResponse(response);
    final prefs = widget.connManager.prefs;
    final resolution = NotificationTapResolution.resolve(
      connectionId: route.connectionId,
      connections: widget.connManager.getConnections(),
      lastConnectionId:
          NextGenPreferences.currentConnectionId(prefs) ??
          prefs.getString(NextGenPreferences.classicLastConnectionKey),
    );
    if (resolution.outcome == NotificationTapOutcome.connectionMissing) {
      _showNotificationNotice((l10n) => l10n.notification_connection_missing);
      return;
    }
    final saved = resolution.connection;
    if (saved == null) return;
    final connection = _resolveNotificationOrigin(saved, route);
    if (connection == null) return;
    final manager = widget.connManager;

    if (route.approvalChoice != null) {
      final authority = NotificationApprovalAuthority.capture(
        connection: connection,
        accountBinding: route.approvalAccount,
        originMutation: route.approvalMutation,
        owner: Object(),
        ownerIsCurrent: () {
          final ownerMounted = mounted;
          final ownerClosing = _closingTurnOwner;
          final managerSame = identical(widget.connManager, manager);
          final ownerCurrent = ownerMounted && !ownerClosing && managerSame
              ? _connectionIsCurrent(connection)
              : false;
          return _mnBool(
            () => rust_mn.mnOwnerCurrent(
              mounted: ownerMounted,
              closing: ownerClosing,
              managerSame: managerSame,
              current: ownerCurrent,
            ),
            () => ownerMounted && !ownerClosing && managerSame && ownerCurrent,
          );
        },
        refresh: () async {
          await manager.prefs.reload();
          await manager.refreshConnectionCredentials(connection.id);
          return _connectionIsCurrent(connection);
        },
      );
      if (authority == null) {
        // Reject untrusted/legacy approval actions without proof.
        return;
      }
      if (_mnBool(
        () => rust_mn.mnDeferForeground(
          background: _background,
          rootReady: _rootFrameReady,
        ),
        () => _background || !_rootFrameReady,
      )) {
        final duplicate = _pendingApprovalResponses.any((entry) {
          final sessionSame = entry.route.sessionId == route.sessionId;
          final requestSame = sessionSame
              ? entry.route.requestId == route.requestId
              : false;
          final captureSame = sessionSame && requestSame
              ? entry.authority.sameCapture(authority)
              : false;
          return _mnBool(
            () => rust_mn.mnDuplicateApproval(
              sessionSame: sessionSame,
              requestSame: requestSame,
              captureSame: captureSame,
            ),
            () => sessionSame && requestSame && captureSame,
          );
        });
        if (!duplicate) {
          _pendingApprovalResponses.add((
            route: route,
            connection: connection,
            authority: authority,
          ));
        }
      } else {
        _dispatchApprovalToNextGen(route, connection, authority);
      }
      return;
    }

    void openTap() {
      final openMounted = mounted;
      final openClosing = _closingTurnOwner;
      final openPending = openMounted && !openClosing
          ? ConnectionMutationBarrier.isPending(connection.id)
          : false;
      final openCurrent = openMounted && !openClosing && !openPending
          ? _connectionIsCurrent(connection)
          : false;
      if (_mnBool(
        () => rust_mn.mnOpenAbort(
          mounted: openMounted,
          closing: openClosing,
          pending: openPending,
          current: openCurrent,
        ),
        () => !openMounted || openClosing || openPending || !openCurrent,
      )) {
        return;
      }
      final routed = routeNotificationToNextGen(
        connection.id,
        route.sessionId,
        profile: connection.gatewayProfile,
        hasProfile: route.hasOriginProfile || route.hasProvenance,
        accountBinding: route.approvalAccount,
        originMutation: route.approvalMutation,
      );
      final sessionPresent = route.sessionId != null;
      final sessionEmpty = sessionPresent ? route.sessionId!.isEmpty : false;
      if (_mnBool(
        () => rust_mn.mnOpenFallback(
          routed: routed,
          sessionPresent: sessionPresent,
          sessionEmpty: sessionEmpty,
        ),
        () => !routed && (!sessionPresent || sessionEmpty),
      )) {
        nextGenConnectionRequest.value = connection.id;
      }
    }

    if (_mnBool(
      () => rust_mn.mnDeferForeground(
        background: _background,
        rootReady: _rootFrameReady,
      ),
      () => _background || !_rootFrameReady,
    )) {
      _pendingNormalResponse = openTap;
    } else {
      openTap();
    }
  }

  SavedConnection? _connectionById(String? id) {
    if (_mnBool(
      () => rust_mn.mnIdMissing(
        idPresent: id != null,
        idEmpty: id?.isEmpty ?? false,
      ),
      () => id == null || id.isEmpty,
    )) {
      return null;
    }
    return widget.connManager
        .getConnections()
        .where((connection) => connection.id == id)
        .firstOrNull;
  }

  /// A quick-entry hand-back waits in the deep-link service for [connection]:
  /// switch NextGen to that connection so its main page consumes the owned link.
  void _openQuickEntryOwner(SavedConnection connection) {
    if (!mounted || _closingTurnOwner) return;
    nextGenConnectionRequest.value = connection.id;
  }

  /// Opens the chat a notification or push route was about inside NextGen.
  Future<void> _openNotificationSession(
    SavedConnection connection,
    String? sessionId, {
    MobilePushRoute? pushRoute,
    WindowsToastTarget? windowsTarget,
  }) async {
    final openMounted = mounted;
    final openClosing = _closingTurnOwner;
    final openPending = openMounted && !openClosing
        ? ConnectionMutationBarrier.isPending(connection.id)
        : false;
    final openCurrent = openMounted && !openClosing && !openPending
        ? _connectionIsCurrent(connection)
        : false;
    if (_mnBool(
      () => rust_mn.mnOpenAbort(
        mounted: openMounted,
        closing: openClosing,
        pending: openPending,
        current: openCurrent,
      ),
      () => !openMounted || openClosing || openPending || !openCurrent,
    )) {
      return;
    }
    if (routeNotificationToNextGen(
      connection.id,
      sessionId,
      profile: connection.gatewayProfile,
      hasProfile: true,
      target: windowsTarget,
    )) {
      return;
    }
    if (_mnBool(
      () => rust_mn.mnSessionFallback(
        pushPresent: pushRoute != null,
        windowsPresent: windowsTarget != null,
      ),
      () => pushRoute == null && windowsTarget == null,
    )) {
      nextGenConnectionRequest.value = connection.id;
    }
  }

  Future<void> setTextSizePreference(TextSizePreference preference) async {
    await TextSizePreferenceStore(widget.connManager.prefs).save(preference);
    if (mounted) setState(() {});
  }

  Future<void> setThemePalette(HermesPalette palette) async {
    try {
      await ThemePreferenceStore(widget.connManager.prefs).savePalette(palette);
      await NextGenPreferences.setAccent(
        widget.connManager.prefs,
        NextGenPreferences.mapClassicPalette(palette),
      );
    } finally {
      refreshAppearancePreferences();
    }
  }

  Future<void> setLocale(Locale? locale) async {
    await LocalePreference.save(widget.connManager.prefs, locale);
    refreshAppearancePreferences();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    try {
      await ThemePreferenceStore(widget.connManager.prefs).saveMode(mode);
      await NextGenPreferences.setThemeMode(widget.connManager.prefs, mode);
    } finally {
      refreshAppearancePreferences();
    }
  }

  /// Re-read preferences after a backup import without replacing the Navigator.
  void refreshAppearancePreferences() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: NextGenLook.instance,
      builder: (context, _) => _buildApp(context),
    );
  }

  Widget _buildApp(BuildContext context) {
    final look = NextGenLook.instance;
    return MaterialApp(
      navigatorKey: _navigatorKey,
      navigatorObservers: [handsFreeRouteObserver],
      onGenerateTitle: (context) => context.l10n.hermes_agent,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: preferredSupportedLocales(),
      locale: LocalePreference.read(widget.connManager.prefs),
      localeListResolutionCallback: resolvePreferredLocale,
      themeMode: look.themeMode,
      theme: nextGenTheme(Brightness.light, look),
      darkTheme: nextGenTheme(Brightness.dark, look),
      builder: (context, child) {
        final systemMediaQuery = MediaQuery.of(context);
        final preference = HermesApp.getTextSizePreference(
          widget.connManager.prefs,
        );
        return PresentationRoot(
          preferences: widget.connManager.prefs,
          child: HermesSystemUi(
            child: MediaQuery(
              data: systemMediaQuery.copyWith(
                textScaler: preference.applyTo(systemMediaQuery.textScaler),
              ),
              child: FleetScope(
                fleet: _fleet,
                child: DesktopShortcuts(
                  store: _shortcutsStore,
                  child: ServiceStringsScope(
                    child: NgLocalizationScope(child: child!),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      home: WhatsNewGate(
        prefs: widget.connManager.prefs,
        child: NextGenHome(
          connManager: widget.connManager,
          testGatewayFactory: widget.testNextGenGatewayFactory,
          shareIntents: widget.shareIntents,
          launchIntents: widget.launchIntents,
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final token = _keepAliveTurnActivityToken;
    _closingTurnOwner = true;
    _fleet.dispose();
    _autoMessaging.dispose();
    _pendingNormalResponse = null;
    _pendingApprovalResponses.clear();
    ConnectionMutationBarrier.removeListener(_pruneApprovalActions);
    prunePendingNotificationApprovals();
    ++_notificationGeneration;
    _mobilePush.removeListener(_onMobilePushChanged);
    notificationPrefs.removeListener(_syncOngoingChats);
    if (identical(notificationResponseHandler, _notificationHandler)) {
      notificationResponseHandler = null;
    }
    nextGenTurnActive.removeListener(_onTurnActivityChanged);
    backgroundWorkEnabled.removeListener(_onBackgroundWorkPolicyChanged);
    BackgroundWorkPrefsStore.pendingChoice.removeListener(
      _onBackgroundWorkPolicyChanged,
    );
    BackgroundWorkPrefsStore.confirmedChanges.removeListener(
      _onBackgroundWorkPolicyConfirmed,
    );
    if (token != null) {
      _turnApplicationController.removeTurnActivityListener(token);
      _keepAliveTurnActivityToken = null;
    }
    final keepAwakeListener = _keepAwakePreferenceListener;
    if (keepAwakeListener != null) {
      keepAwakePolicyChanges.removeListener(keepAwakeListener);
    }
    _keepAwake?.dispose();
    _keepAwake = null;
    unawaited(_desktop?.dispose());
    _desktop = null;
    unawaited(_keepAlive.stop());
    unawaited(_turnApplicationController.close());
    unawaited(
      _ongoingWrites
          .then<void>((_) async {
            for (final key in _ongoingChats.toList()) {
              await _cancelTrackedOngoingChat(key);
            }
          })
          .catchError((Object _) {}),
    );
    super.dispose();
  }
}

/// Brand header used across screens.
class HermesHeader extends StatelessWidget {
  final String? subtitle;
  const HermesHeader({super.key, this.subtitle});

  @override
  Widget build(BuildContext context) {
    final tokens = HermesTokens.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 48, 20, 20),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(bottom: BorderSide(color: tokens.accent, width: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'ARES',
            style: TextStyle(
              fontFamily: 'Cinzel',
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: tokens.accent,
              letterSpacing: 6,
            ),
          ),
          if (_mnBool(
            () => rust_mn.mnSubtitleShown(present: subtitle != null),
            () => subtitle != null,
          )) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 13,
                color: tokens.muted,
                letterSpacing: 1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
