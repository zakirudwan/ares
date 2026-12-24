// The NextGen sidebar (Kyllene's session drawer): search, shortcut tiles,
// pinned chats, All / Running / Needs you filters and the gateway switcher.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/hermes_project.dart';
import '../../core/models/session.dart';
import '../../core/models/session_search_hit.dart';
import '../../core/services/session_search_projection.dart';
import '../../core/services/session_search_preferences.dart';
import '../../core/services/session_source_filter_preference.dart';
import '../../core/widgets/session_search_mode_menu.dart';
import '../../core/services/session_search_client.dart';
import '../../core/services/composer_draft_store.dart';
import '../../core/services/dashboard_api_client.dart';
import '../../core/services/local_runtime_platform.dart';
import '../../core/services/server_profile_switcher.dart';
import '../../core/utils/session_sources.dart';
import '../../core/widgets/copy_session_id.dart';
import '../../core/widgets/new_chat_sheet.dart' show ProjectPickerSheet;
import '../../core/widgets/server_profile_sheet.dart';
import '../../core/widgets/session_organisation.dart';
import '../data/nextgen_projects.dart' show NgProjectsPlanError;
import '../data/chat_controller.dart' show NgInputRequest, NgRequestKind;
import '../data/routines_inbox.dart';
import '../data/seen_chats.dart';
import '../data/sidebar_attention_first_setting.dart';
import '../theme/nextgen_theme.dart';
import 'nextgen_scope.dart';
import 'widgets.dart';
import '../nextgen_l10n.dart';
import '../../src/rust/api/sessions_sidebar.dart' as rust_ss;

/// SS1 sidebar decisions are Rust-only (jalur cepat): no Dart fallback
/// duplicate, no latch, no fallback-counter record. A native throw is
/// tagged [_SsPlanError] so catch-all callers (refresh/loadMore) rethrow
/// it fail-loud after their cleanup instead of masking it as a load
/// error; code sites validate 0..max via [_ss2Plan] before side effects.
class _SsPlanError extends StateError {
  _SsPlanError(super.message);
}

bool _ssBool(bool Function() call) {
  try {
    return call();
  } on SessionSearchPlanError {
    rethrow;
  } catch (e) {
    throw _SsPlanError('ss1 native failure: $e');
  }
}

int _ssCode(int Function() call, int max) => _ss2Plan(call, max);

/// SS2 sidebar plans are Rust-only (jalur cepat): no Dart fallback
/// duplicate, no latch. Decline (-1) / out-of-range is a contract breach
/// and throws fail-loud before any side effect; a native throw propagates.
/// Decline is unreachable from legitimate callers (bool-only, literal
/// stage/action, enum index, or loop-bounded pages).
int _ss2Plan(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw _SsPlanError('ss2 plan native failure: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw _SsPlanError('ss2 plan decline/out-of-range: $code (max $max)');
  }
  return code;
}

enum NgSidebarFilter { all, running, needsYou, crons }

/// How a chat row is highlighted, most urgent first: orange while the agent
/// waits on a question or approval, green when it finished with a reply
/// unread, blue while it runs with updates unread.
enum NgChatAttention { waiting, finished, updates, none }

enum NgDestination {
  scheduled,
  inbox,
  insights,
  capabilities,
  archived,
  more,
  settings,
  agents,
  fleet,
  local,
  // integrate11 dormant sidebar shortcuts: discover is wired to the
  // existing _openDiscover; the other five are parked no-ops in
  // _go until their pages are adopted.
  discover,
  kanban,
  projects,
  memory,
  skills,
  models,
}

/// Holds the sidebar's session list so it survives the drawer closing.
class NgSessionsModel extends ChangeNotifier {
  NgSessionsModel(NgScope scope) : _scope = scope {
    _bindSearchAccess();
    _loadExcludedSources();
    sessionSourceFilterChanges.addListener(_onSourceFilterChanged);
    _listen();
  }

  /// Session sources the user excluded in Settings >
  /// Session Sources for this connection+profile (integrate28
  /// wiring); empty = every source shown, the upstream default.
  Set<String> _excludedSources = const <String>{};
  String _loadedSourceScopeKey = '';

  String get _sourceScopeKey =>
      connectionProfileScopeKey(_scope.connection.id, _scope.gateway.profile);

  void _loadExcludedSources() {
    final key = _sourceScopeKey;
    _loadedSourceScopeKey = key;
    _excludedSources = readExcludedSessionSources(_scope.prefs, key);
  }

  void _onSourceFilterChanged() {
    final next = readExcludedSessionSources(_scope.prefs, _sourceScopeKey);
    if (setEquals(next, _excludedSources)) return;
    _excludedSources = next;
    notifyListeners();
    unawaited(refresh());
  }

  bool isSourceExcluded(String source) => _excludedSources.contains(source);

  late SessionSearchAccess searchAccess;
  SessionSearchAccess _newSearchAccess(NgScope value) => SessionSearchAccess(
    SessionSearchPreferences(value.prefs),
    sessionSearchIdentity(value.connection),
  )..addListener(_modeChanged);
  void _bindSearchAccess() {
    searchAccess = _newSearchAccess(scope);
  }

  void _modeChanged() {
    final plan = _ss2Plan(
      () => rust_ss.ss2ModeChangedPlan(queryNonempty: query.isNotEmpty),
      2,
    );
    if (plan == 1) {
      search(query);
    } else {
      notifyListeners();
    }
  }

  NgScope _scope;
  NgScope get scope => _scope;
  set scope(NgScope value) {
    final unchanged = _ssBool(
      () => rust_ss.ssScopeUnchanged(
        sameGateway: identical(value.gateway, _scope.gateway),
        sameIdentity:
            sessionSearchIdentity(value.connection) == searchAccess.identity,
      ),
    );
    final plan = _ss2Plan(
      () => rust_ss.ss2ScopeSwapPlan(
        unchanged: unchanged,
        debouncePresent: _debounce != null,
        changedDebouncePresent: _changedDebounce != null,
      ),
      15,
    );
    if (plan & 1 != 0) {
      final nextSourceScope = connectionProfileScopeKey(
        value.connection.id,
        value.gateway.profile,
      );
      final prefsChanged = !identical(value.prefs, _scope.prefs);
      _scope = value;
      if (prefsChanged || nextSourceScope != _loadedSourceScopeKey) {
        _loadExcludedSources();
        notifyListeners();
      }
      return;
    }
    if (plan & 2 == 0) return;
    // HEAD's full swap does not reset loading, currentId or paused.
    // Bind access baru dulu: PlanError identity/readMode tidak boleh
    // meninggalkan model menunjuk access lama yang sudah disposed.
    final nextAccess = _newSearchAccess(value);
    _generation++;
    final oldAccess = searchAccess;
    _scope = value;
    _loadExcludedSources();
    searchAccess = nextAccess;
    oldAccess.dispose();
    _seen = null;
    _showSubagents = null;
    if (plan & 4 != 0) _debounce?.cancel();
    if (plan & 8 != 0) _changedDebounce?.cancel();
    query = '';
    error = null;
    _browseRows = [];
    excerpts = {};
    sessions = [];
    _serverOffset = 0;
    hasMore = false;
    _listen();
  }

  List<Session> sessions = [];
  List<Session> _browseRows = [];
  Map<String, String> excerpts = {};

  // Only older reads need this overlay. A later physical read can observe a
  // legitimate unarchive, so start a fresh set with each request generation.
  Set<String>? _removedDuringRead;
  bool _removed(Session row) => _ssBool(
    () => rust_ss.ssRemoved(
      containsId: _removedDuringRead?.contains(row.id) == true,
      containsLineage: _removedDuringRead?.contains(row.lineageRootId) == true,
    ),
  );

  void _projectSearch(Iterable<SessionSearchHit> hits) {
    final matches = projectSessionSearch(
      _browseRows,
      hits,
      query,
    ).where((h) => !h.session.isUntitledCronShell && !h.session.archived);
    sessions = [for (final h in matches) h.session];
    excerpts = {for (final h in matches) h.session.id: h.snippet};
  }

  bool _browsingCrons = false;
  bool? _showSubagents;

  /// Search retains its existing source scope. Normal chat presentation and
  /// filling share one policy, including badges and attention summaries.
  bool includesChat(Session session) =>
      (query.isNotEmpty || !_excludedSources.contains(session.source)) &&
      _ssBool(
        () => rust_ss.ssIncludesChat(
          isCron: isCronSession(session),
          queryNonempty: query.isNotEmpty,
          isInternal: isInternalListingSession(
            session,
            showSubagents: _showSubagents,
          ),
        ),
      );

  void browseCrons(bool value) {
    final plan = _ss2Plan(
      () => rust_ss.ss2BrowseCronsPlan(current: _browsingCrons, value: value),
      1,
    );
    if (plan == 0) return;
    _browsingCrons = value;
    _generation++;
    unawaited(refresh());
  }

  /// The chat on screen: never unread while it's shown.
  String? currentId;

  NgSeenStore? _seen;
  NgSeenStore get seen => _seen ??= NgSeenStore(
    scope.prefs,
    supportsServerProfileSwitching(scope.connection)
        ? connectionProfileScopeKey(scope.connection.id, scope.gateway.profile)
        : scope.connection.id,
  );

  StreamSubscription<dynamic>? _changes;
  Timer? _changedDebounce;

  /// When true (app backgrounded), socket-driven refreshes are suppressed.
  bool paused = false;

  /// Whether the sidebar drawer is open: use a shorter debounce when visible.
  bool drawerOpen = false;

  /// Another client (or a background turn) moved the gateway's chats on:
  /// read the list again so new progress shows as unread. Throttled to avoid
  /// 1 Hz HTTP churn while multiple chats stream.
  void _listen() {
    _changes?.cancel();
    _changes = scope.gateway.events.listen((event) {
      if (!_ssBool(
        () => rust_ss.ssEventAccepted(
          sessionsChanged: event.type == 'sessions.changed',
          sessionTitle: event.type == 'session.title',
          paused: paused,
        ),
      )) {
        return;
      }
      final plan = _ss2Plan(
        () => rust_ss.ss2EventDebouncePlan(
          accepted: true,
          drawerOpen: drawerOpen,
          debouncePresent: _changedDebounce != null,
        ),
        7,
      );
      if (plan & 1 != 0) _changedDebounce?.cancel();
      if (plan & 2 == 0) return;
      final delay = Duration(seconds: plan & 4 != 0 ? 2 : 5);
      _changedDebounce = Timer(delay, refresh);
    });
  }

  /// Whether [s] has progress the user hasn't seen (Kyllene's unread mark).
  bool isUnread(Session s) => _ssBool(
    () => rust_ss.ssIsUnread(
      isCurrent: s.id == currentId,
      seenUnread: seen.chats.isUnread(s),
    ),
  );

  /// The highlight [s] gets in the list.
  NgChatAttention attentionOf(Session s, {Set<String>? needsYou}) {
    final code = _ssCode(
      () => rust_ss.ssAttentionCode(
        needsYou: (needsYou ?? scope.gateway.needsYou).contains(s.id),
        unread: isUnread(s),
        active: s.isActive,
      ),
      3,
    );
    return NgChatAttention.values[code];
  }

  /// Chats besides the one on screen with something to see, for the badge.
  int get unreadCount => sessions
      .where(
        (s) =>
            includesChat(s) &&
            s.id != currentId &&
            attentionOf(s) != NgChatAttention.none,
      )
      .length;

  /// The most urgent highlight among chats besides the one on screen.
  NgChatAttention get topAttention {
    final needsYou = scope.gateway.needsYou;
    var top = NgChatAttention.none;
    for (final s in sessions) {
      if (!includesChat(s) || s.id == currentId) continue;
      final a = attentionOf(s, needsYou: needsYou);
      if (_ssBool(
        () => rust_ss.ssAttentionBetter(candidate: a.index, top: top.index),
      )) {
        top = a;
      }
    }
    return top;
  }

  /// Records the user saw [id] up to now (or its newest activity), clearing
  /// the gateway's shared unread mark too when it keeps one.
  void markRead(String? id, {bool running = false}) {
    final refused = _ssBool(
      () => rust_ss.ssMarkReadRefused(
        idNull: id == null,
        idEmpty: id?.isEmpty ?? false,
      ),
    );
    final i = refused ? -1 : sessions.indexWhere((s) => s.id == id);
    final row = i >= 0 ? sessions[i] : null;
    final now = DateTime.now().millisecondsSinceEpoch / 1000.0;
    final activity = row == null
        ? 0.0
        : _ssBool(
            () => rust_ss.ssActivityFromLastActive(
              lastActivePositive: row.lastActive > 0,
            ),
          )
        ? row.lastActive
        : row.startedAt;
    // Guarded exactly as HEAD: the remote-clear decision is only
    // evaluated for a row whose read state updates.
    final clearRemote = row != null && (row.unread || row.lastReadAt != null)
        ? _ssBool(
            () => rust_ss.ssClearUnreadRemote(
              unread: row.unread,
              lastReadBeforeActivity: (row.lastReadAt ?? 0) < activity,
            ),
          )
        : false;
    final plan = _ss2Plan(
      () => rust_ss.ss2MarkReadPlan(
        refused: refused,
        rowPresent: row != null,
        unread: row?.unread ?? false,
        lastReadPresent: row?.lastReadAt != null,
        clearRemote: clearRemote,
      ),
      15,
    );
    if (plan == 0 || id == null) return;
    if (plan & 1 != 0) {
      seen.markLooked(
        id,
        _ssBool(
              () => rust_ss.ssLookedAtIsActivity(
                activityAfterNow: activity > now,
              ),
            )
            ? activity
            : now,
        running: running,
      );
    }
    if (plan & 2 != 0 && row != null) {
      sessions[i] = row.withReadState(unread: false, lastReadAt: now);
      if (plan & 4 != 0) {
        unawaited(
          scope.gateway.api
              .setSessionUnread(id, unread: false)
              .catchError((_) {}),
        );
      }
    }
    if (plan & 8 != 0) notifyListeners();
  }

  /// Marks [s] unread here and, when the gateway keeps read state, for every
  /// client.
  void markUnread(Session s) {
    final i = sessions.indexWhere((e) => e.id == s.id);
    final plan = _ss2Plan(
      () => rust_ss.ss2MarkUnreadPlan(
        indexFound: i >= 0,
        lastReadPresent: s.lastReadAt != null,
      ),
      7,
    );
    if (plan & 1 != 0) seen.markUnread(s.id);
    if (plan & 2 != 0) {
      // HEAD forwards the passed row s, not sessions[i].
      sessions[i] = s.withReadState(unread: true, lastReadAt: 0);
      unawaited(
        scope.gateway.api
            .setSessionUnread(s.id, unread: true)
            .catchError((_) {}),
      );
    }
    if (plan & 4 != 0) notifyListeners();
  }

  bool loading = false;
  bool hasMore = false;

  /// One server page. Browse reads several when cron or internal runs fill
  /// an older server's first pages with rows the chat list hides.
  static const int _pageSize = 60;

  /// Stop filling once the chat list has this many rows to show.
  static const int _targetChats = 20;

  /// Hard bound on one refresh so a cron-heavy store cannot turn it into an
  /// unbounded scan; Load more continues past it.
  static const int _maxRefreshPages = 10;

  /// Raw rows consumed from the current server scope. Shell suppression and
  /// visible-source filtering must never be used as a server offset.
  int _serverOffset = 0;

  String? error;
  String query = '';
  SessionSort sort = SessionSort.recent;
  SessionGroup group = SessionGroup.standard;
  bool details = false;
  Timer? _debounce;
  int _generation = 0;
  Future<void>? _refreshing;
  bool _refreshPending = false;

  /// Coalesces bursts from lifecycle, drawer and socket events into one active
  /// request and at most one trailing request with the latest query.
  Future<void> refresh() {
    final plan = _ss2Plan(
      () => rust_ss.ss2RefreshCoalescePlan(
        stage: 0,
        pending: _refreshPending,
        refreshingPresent: _refreshing != null,
      ),
      31,
    );
    if (plan & 4 != 0) _refreshPending = true;
    if (plan & 1 != 0) return _refreshing!;
    return _refreshing ??= _drainRefreshes();
  }

  Future<void> _drainRefreshes() async {
    try {
      while (_ss2Plan(
                () => rust_ss.ss2RefreshCoalescePlan(
                  stage: 1,
                  pending: _refreshPending,
                  refreshingPresent: _refreshing != null,
                ),
                31,
              ) &
              8 !=
          0) {
        _refreshPending = false;
        await _refreshOnce();
      }
    } finally {
      // Fence: clear the in-flight future even if the plan throws, or
      // refresh() would join a dead future forever.
      var plan = 16;
      Object? planError;
      try {
        plan = _ss2Plan(
          () => rust_ss.ss2RefreshCoalescePlan(
            stage: 2,
            pending: _refreshPending,
            refreshingPresent: _refreshing != null,
          ),
          31,
        );
      } catch (e) {
        planError = e;
      }
      if (plan & 16 != 0) _refreshing = null;
      if (planError != null) throw planError;
    }
  }

  Future<void> _refreshOnce() async {
    final generation = ++_generation;
    _removedDuringRead = {};
    final api = scope.gateway.api;
    final access = searchAccess;
    bool maySearch() => _ssBool(
      () => rust_ss.ssMaySearch(
        generationCurrent: generation == _generation,
        sameAccess: identical(access, searchAccess),
        accessActive: access.isActive,
        accessValue: access.value,
      ),
    );
    final browsingCrons = _browsingCrons;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final entryPlan = _ss2Plan(
        () => rust_ss.ss2RefreshOncePlan(
          stage: 0,
          flagA: query.isNotEmpty,
          flagB: searchAccess.value,
          pages: 0,
          visible: 0,
          target: _targetChats,
        ),
        15,
      );
      if (entryPlan != 0) {
        if (entryPlan == 1) {
          _projectSearch(const []);
          hasMore = false;
          return;
        }
        // Search is one server-side read; it does not page.
        final page = await api.getSessionsPage(
          limit: _pageSize,
          title: query,
          maySendSearch: maySearch,
        );
        final may = maySearch();
        final searchGate = _ss2Plan(
          () => rust_ss.ss2RefreshOncePlan(
            stage: 1,
            flagA: may,
            flagB: false,
            pages: 0,
            visible: 0,
            target: _targetChats,
          ),
          15,
        );
        if (searchGate & 1 == 0) return;
        _projectSearch([
          for (final row in page.sessions)
            if (!_removed(row))
              SessionSearchHit(
                session: row,
                snippet: page.searchExcerpts[row.id] ?? '',
              ),
        ]);
        _serverOffset = 0;
        hasMore = false;
      } else {
        // A profile-local read preserves the gateway's Show subagents choice
        // even on servers that ignore exclude_sources. Never write config.
        final subagentsGate = _ss2Plan(
          () => rust_ss.ss2RefreshOncePlan(
            stage: 2,
            flagA: !browsingCrons,
            flagB: false,
            pages: 0,
            visible: 0,
            target: _targetChats,
          ),
          15,
        );
        if (subagentsGate & 1 != 0) {
          final showSubagents = await api.showSubagentSessions();
          final applyGate = _ss2Plan(
            () => rust_ss.ss2RefreshOncePlan(
              stage: 2,
              flagA: generation == _generation,
              flagB: false,
              pages: 0,
              visible: 0,
              target: _targetChats,
            ),
            15,
          );
          if (applyGate & 1 == 0) return;
          _showSubagents = showSubagents;
        }
        // Older gateways may ignore exclusions. Count only visible rows, but
        // advance through raw windows so machine-heavy pages cannot starve
        // real chats (#297, #362). Crons retains its unfiltered transport.
        final collected = <Session>[];
        final seenIds = <String>{};
        var offset = 0;
        var pages = 0;
        var more = false;
        while (pages < _maxRefreshPages) {
          final page = await api.getSessionsPage(
            limit: _pageSize,
            offset: offset,
            excludeSources: browsingCrons ? null : kChatListingExcludedSources,
          );
          final pageGate = _ss2Plan(
            () => rust_ss.ss2RefreshOncePlan(
              stage: 1,
              flagA: generation == _generation,
              flagB: false,
              pages: pages,
              visible: 0,
              target: _targetChats,
            ),
            15,
          );
          if (pageGate & 1 == 0) return;
          pages++;
          offset += page.sessions.length;
          for (final s in page.sessions) {
            if (s.isUntitledCronShell || !seenIds.add(s.id)) continue;
            collected.add(s);
          }
          more = page.hasMore;
          final visible = collected
              .where(browsingCrons ? isCronSession : includesChat)
              .length;
          // pages == 10 is the valid loop termination, not a decline.
          final breakPlan = _ss2Plan(
            () => rust_ss.ss2RefreshOncePlan(
              stage: 3,
              flagA: more,
              flagB: page.sessions.isEmpty,
              pages: pages,
              visible: visible,
              target: _targetChats,
            ),
            15,
          );
          if (breakPlan & 2 != 0) {
            break;
          }
        }
        final applyGate = _ss2Plan(
          () => rust_ss.ss2RefreshOncePlan(
            stage: 1,
            flagA: generation == _generation,
            flagB: false,
            pages: pages,
            visible: 0,
            target: _targetChats,
          ),
          15,
        );
        if (applyGate & 1 == 0) return;
        _browseRows = sessions = collected.where((s) => !_removed(s)).toList();
        _serverOffset = offset;
        hasMore = more;
      }
      // The chat on screen is read through whatever the list now says.
      final current = currentId;
      final row = current == null
          ? null
          : sessions.where((s) => s.id == current).firstOrNull;
      if (_ssBool(
        () => rust_ss.ssCurrentMarkRead(
          currentPresent: current != null,
          rowPresent: row != null,
          rowUnread: row != null && seen.chats.isUnread(row),
        ),
      )) {
        markRead(current);
      }
    } catch (e) {
      // Fence: a plan throw must not mask the original error; handle it
      // first (generation gate read directly on the error path), then
      // rethrow the plan error. No return may swallow planError.
      Object? planError;
      var failPlan = generation == _generation ? 8 : 0;
      try {
        failPlan = _ss2Plan(
          () => rust_ss.ss2RefreshOncePlan(
            stage: 5,
            flagA: generation == _generation,
            flagB: false,
            pages: 0,
            visible: 0,
            target: _targetChats,
          ),
          15,
        );
      } catch (err) {
        planError = err;
      }
      if (failPlan & 8 != 0) {
        if (query.isNotEmpty) _projectSearch(const []);
        error = query.isEmpty
            ? '$e'.replaceFirst('Exception: ', '')
            : e is SessionSearchException
            ? e.message
            : ngL.ng_release_message_search_unavailable;
      }
      if (e is _SsPlanError ||
          e is SessionSourcesPlanError ||
          e is SessionSearchHitPlanError ||
          e is SessionSearchProjectionPlanError ||
          e is SessionSearchClientPlanError ||
          e is ComposerDraftPlanError ||
          e is CopySessionPlanError ||
          e is NgProjectsPlanError) {
        planError ??= e;
      }
      if (planError != null) throw planError;
    } finally {
      // Fence: cleanup only for the current generation, even on throw.
      try {
        final finishPlan = _ss2Plan(
          () => rust_ss.ss2RefreshOncePlan(
            stage: 4,
            flagA: generation == _generation,
            flagB: false,
            pages: 0,
            visible: 0,
            target: _targetChats,
          ),
          15,
        );
        if (finishPlan & 4 != 0) {
          _removedDuringRead = null;
          loading = false;
          notifyListeners();
        }
      } catch (_) {
        if (generation == _generation) {
          _removedDuringRead = null;
          loading = false;
          notifyListeners();
        }
        rethrow;
      }
    }
  }

  Future<void> loadMore() async {
    final entryPlan = _ss2Plan(
      () => rust_ss.ss2LoadMorePlan(
        stage: 0,
        flagA: loading,
        flagB: hasMore,
        flagC: query.isNotEmpty,
        pages: 0,
        addedVisible: 0,
        target: _targetChats,
      ),
      15,
    );
    if (entryPlan & 1 == 0) {
      return;
    }
    final generation = _generation;
    _removedDuringRead = {};
    loading = true;
    notifyListeners();
    try {
      final api = scope.gateway.api;
      final browsingCrons = _browsingCrons;
      final collected = [...sessions];
      final known = collected.map((s) => s.id).toSet();
      var addedVisible = 0;
      for (var pages = 0; pages < _maxRefreshPages; pages++) {
        final page = await api.getSessionsPage(
          limit: _pageSize,
          offset: _serverOffset,
          excludeSources: browsingCrons ? null : kChatListingExcludedSources,
        );
        final pageGate = _ss2Plan(
          () => rust_ss.ss2LoadMorePlan(
            stage: 1,
            flagA: generation == _generation,
            flagB: false,
            flagC: false,
            pages: pages,
            addedVisible: addedVisible,
            target: _targetChats,
          ),
          15,
        );
        if (pageGate & 1 == 0) return;
        _serverOffset += page.sessions.length;
        for (final session in page.sessions) {
          if (session.isUntitledCronShell || !known.add(session.id)) continue;
          collected.add(session);
          if (browsingCrons ? isCronSession(session) : includesChat(session)) {
            addedVisible++;
          }
        }
        _browseRows = sessions = collected.where((s) => !_removed(s)).toList();
        hasMore = _ssBool(
          () => rust_ss.ssLoadMoreHasMore(
            pageNonempty: page.sessions.isNotEmpty,
            pageHasMore: page.hasMore,
          ),
        );
        // pages == 9 here is the last fetched page; 10 would be the
        // valid loop termination, not a decline.
        final breakPlan = _ss2Plan(
          () => rust_ss.ss2LoadMorePlan(
            stage: 2,
            flagA: hasMore,
            flagB: false,
            flagC: false,
            pages: pages + 1,
            addedVisible: addedVisible,
            target: _targetChats,
          ),
          15,
        );
        if (breakPlan & 2 != 0) {
          break;
        }
      }
    } catch (e) {
      Object? planError;
      var failPlan = generation == _generation ? 4 : 0;
      try {
        failPlan = _ss2Plan(
          () => rust_ss.ss2LoadMorePlan(
            stage: 3,
            flagA: generation == _generation,
            flagB: false,
            flagC: false,
            pages: 0,
            addedVisible: 0,
            target: _targetChats,
          ),
          15,
        );
      } catch (err) {
        planError = err;
      }
      if (failPlan & 4 != 0) hasMore = false;
      if (e is _SsPlanError ||
          e is SessionSourcesPlanError ||
          e is SessionSearchHitPlanError ||
          e is SessionSearchClientPlanError ||
          e is ComposerDraftPlanError ||
          e is SessionSearchProjectionPlanError) {
        planError ??= e;
      }
      if (planError != null) throw planError;
    } finally {
      try {
        final finishPlan = _ss2Plan(
          () => rust_ss.ss2LoadMorePlan(
            stage: 4,
            flagA: generation == _generation,
            flagB: false,
            flagC: false,
            pages: 0,
            addedVisible: 0,
            target: _targetChats,
          ),
          15,
        );
        if (finishPlan & 8 != 0) {
          _removedDuringRead = null;
          loading = false;
          notifyListeners();
        }
      } catch (_) {
        if (generation == _generation) {
          _removedDuringRead = null;
          loading = false;
          notifyListeners();
        }
        rethrow;
      }
    }
  }

  void search(String value) {
    final trimmed = value.trim();
    final plan = _ss2Plan(
      () => rust_ss.ss2SearchPlan(
        queryEmpty: trimmed.isEmpty,
        accessValue: searchAccess.value,
        debouncePresent: _debounce != null,
      ),
      63,
    );
    ++_generation; // Invalidate in-flight hits before the debounce fires.
    query = trimmed;
    error = null;
    loading = plan & 1 != 0;
    hasMore = false;
    if (plan & 2 != 0) {
      sessions = _browseRows;
      excerpts = {};
    } else if (plan & 4 != 0) {
      _projectSearch(const []);
    }
    if (plan & 8 != 0) notifyListeners();
    if (plan & 16 != 0) _debounce?.cancel();
    if (plan & 32 != 0) {
      _debounce = Timer(const Duration(milliseconds: 300), refresh);
    }
  }

  void clearSearch() {
    final plan = _ss2Plan(
      () => rust_ss.ss2ClearSearchPlan(debouncePresent: _debounce != null),
      7,
    );
    if (plan & 1 != 0) _debounce?.cancel();
    if (plan & 2 != 0) {
      ++_generation;
      query = '';
      sessions = _browseRows;
      excerpts = {};
    }
    if (plan & 4 != 0) unawaited(refresh());
  }

  void replace(Session updated) {
    final browseIndex = _browseRows.indexWhere((s) => s.id == updated.id);
    final i = sessions.indexWhere((s) => s.id == updated.id);
    final plan = _ss2Plan(
      () => rust_ss.ss2ReplaceRemovePlan(
        action: 0,
        flagA: browseIndex >= 0,
        flagB: i >= 0,
        flagC: false,
      ),
      127,
    );
    if (plan & 1 != 0) _browseRows[browseIndex] = updated;
    if (plan & 2 != 0) {
      sessions[i] = updated;
      if (plan & 4 != 0) notifyListeners();
    }
  }

  void remove(String id) {
    final removed = _removedDuringRead;
    final hasLineage = [
      ...sessions,
      ..._browseRows,
    ].any((row) => row.id == id && row.lineageRootId != null);
    final plan = _ss2Plan(
      () => rust_ss.ss2ReplaceRemovePlan(
        action: 1,
        flagA: removed != null,
        flagB: hasLineage,
        flagC: false,
      ),
      127,
    );
    if (plan & 8 != 0 && removed != null) {
      removed.add(id);
      if (plan & 16 != 0) {
        for (final row in [...sessions, ..._browseRows]) {
          if (row.id == id && row.lineageRootId != null) {
            removed.add(row.lineageRootId!);
          }
        }
      }
    }
    if (plan & 32 != 0) {
      excerpts.remove(id);
      _browseRows.removeWhere((s) => s.id == id);
      sessions.removeWhere((s) => s.id == id);
    }
    if (plan & 64 != 0) notifyListeners();
  }

  @override
  void dispose() {
    sessionSourceFilterChanges.removeListener(_onSourceFilterChanged);
    // Fence: full cleanup mask on throw, then rethrow.
    var plan = 127;
    Object? planError;
    try {
      plan = _ss2Plan(
        () => rust_ss.ss2ModelDisposePlan(
          debouncePresent: _debounce != null,
          changedDebouncePresent: _changedDebounce != null,
          changesPresent: _changes != null,
        ),
        127,
      );
    } catch (e) {
      planError = e;
    }
    if (plan & 1 != 0) searchAccess.dispose();
    if (plan & 2 != 0) _generation++;
    if (plan & 4 != 0) _refreshPending = false;
    if (plan & 8 != 0) _debounce?.cancel();
    if (plan & 16 != 0) _changedDebounce?.cancel();
    if (plan & 32 != 0) _changes?.cancel();
    if (plan & 64 != 0) super.dispose();
    if (planError != null) throw planError;
  }
}

String ngSessionTitle(Session s) {
  final source = _ssCode(
    () => rust_ss.ssTitleSource(
      titleNonempty: s.title.trim().isNotEmpty,
      previewNonempty: s.preview.trim().isNotEmpty,
    ),
    2,
  );
  if (source == 0) return s.title.trim();
  if (source == 1) return s.preview.trim();
  return ngL.ng_new_chat;
}

DateTime? ngSessionTime(Session s) {
  // Tier 8 (integrate22): non-finite / absurd session epochs
  // degrade to null (no time shown) instead of throwing.
  bool usable(double v) => v.isFinite && v > 0 && v <= 8640000000000;
  final t = usable(s.lastActive)
      ? s.lastActive
      : usable(s.startedAt)
      ? s.startedAt
      : 0.0;
  if (t <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch((t * 1000).round());
}

/// One of a chat row's actions: the value [NgSessionsSidebarState] runs,
/// and how both the long-press sheet and the desktop menu show it.
typedef _NgChatAction = ({
  String value,
  IconData icon,
  String label,
  bool danger,
});

/// Desktop platforms, where a mouse is the main pointer: the open chat's row
/// keeps its ⋯ button in view there.
bool get _desktopPointer => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.macOS ||
  TargetPlatform.linux => true,
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => false,
};

class NgSessionsSidebar extends StatefulWidget {
  const NgSessionsSidebar({
    super.key,
    required this.model,
    required this.currentSessionId,
    required this.onOpen,
    required this.onNewChat,
    required this.onDestination,
    this.inboxModel,
    this.docked = false,
  });

  final NgSessionsModel model;
  final NgRoutinesInboxModel? inboxModel;
  final String? currentSessionId;
  final ValueChanged<Session> onOpen;
  final VoidCallback onNewChat;
  final ValueChanged<NgDestination> onDestination;

  /// When true the sidebar renders as a persistent docked pane (wide windows)
  /// rather than a modal [Drawer]. The search/filter/scroll state is identical
  /// in both modes so resizing across the breakpoint preserves it.
  final bool docked;

  @override
  State<NgSessionsSidebar> createState() => NgSessionsSidebarState();
}

class NgSessionsSidebarState extends State<NgSessionsSidebar> {
  void focusSearch() => _searchFocus.requestFocus();
  final _search = TextEditingController();
  late SessionSearchAccess _searchOwner;
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  NgSidebarFilter _filter = NgSidebarFilter.all;

  @override
  void initState() {
    super.initState();
    _searchOwner = widget.model.searchAccess;
    _search.text = widget.model.query;
    // The model and its server cursor outlive the drawer. Reopening it must
    // not show All while still paging the unfiltered Crons authority.
    final initPlan = _ss2Plan(
      () => rust_ss.ss2SidebarLifecyclePlan(
        stage: 0,
        flag: widget.model._browsingCrons,
      ),
      15,
    );
    _filter = initPlan & 1 != 0 ? NgSidebarFilter.crons : NgSidebarFilter.all;
    _scroll.addListener(() {
      if (_ssBool(
        () =>
            rust_ss.ssScrollLoadMore(extentAfter: _scroll.position.extentAfter),
      )) {
        widget.model.loadMore();
      }
    });
  }

  void _syncSearchOwner() {
    final owner = widget.model.searchAccess;
    final plan = _ss2Plan(
      () => rust_ss.ss2SidebarLifecyclePlan(
        stage: 1,
        flag: identical(owner, _searchOwner),
      ),
      15,
    );
    if (plan & 4 == 0) return;
    _searchOwner = owner;
    // The retained field must not keep a departed profile's query while the
    // model has already cleared it. Re-entering the same text must be a real
    // edit for the newly scoped browser, not an ignored identical value.
    _search.text = widget.model.query;
  }

  @override
  void didUpdateWidget(covariant NgSessionsSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSearchOwner();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncSearchOwner();
  }

  @override
  void dispose() {
    var plan = 8;
    Object? planError;
    try {
      plan = _ss2Plan(
        () => rust_ss.ss2SidebarLifecyclePlan(stage: 2, flag: false),
        15,
      );
    } catch (e) {
      planError = e;
    }
    if (plan & 8 != 0) {
      _search.dispose();
      _searchFocus.dispose();
      _scroll.dispose();
      super.dispose();
    }
    if (planError != null) throw planError;
  }

  /// The actions offered for [s], in order. The long-press sheet and the
  /// mouse/keyboard menu both show exactly these.
  List<_NgChatAction> _actionItems(Session s) {
    final unread = widget.model.isUnread(s);
    final mask = _ss2Plan(
      () => rust_ss.ss2ActionItemsMask(
        pinKnown: s.pinKnown,
        isCurrent: s.id == widget.currentSessionId,
        canCopy: canCopySessionId(s),
      ),
      127,
    );
    return [
      if (mask & 1 != 0)
        (
          value: 'pin',
          icon: s.pinned ? Icons.push_pin_outlined : Icons.push_pin,
          label: s.pinned ? ngL.ng_unpin : ngL.ng_pin,
          danger: false,
        ),
      if (mask & 2 != 0)
        (
          value: 'read',
          icon: unread
              ? Icons.mark_chat_read_outlined
              : Icons.mark_chat_unread_outlined,
          label: unread ? ngL.ng_mark_as_read : ngL.ng_mark_as_unread,
          danger: false,
        ),
      if (mask & 4 != 0)
        (
          value: 'copyId',
          icon: Icons.copy_outlined,
          label: ngL.copy_session_id,
          danger: false,
        ),
      if (mask & 8 != 0)
        (
          value: 'moveToProject',
          icon: Icons.folder_outlined,
          label: context.l10n.move_to_project,
          danger: false,
        ),
      if (mask & 16 != 0)
        (
          value: 'rename',
          icon: Icons.edit_outlined,
          label: ngL.ng_rename,
          danger: false,
        ),
      if (mask & 32 != 0)
        (
          value: 'archive',
          icon: Icons.archive_outlined,
          label: ngL.ng_archive,
          danger: false,
        ),
      if (mask & 64 != 0)
        (
          value: 'delete',
          icon: Icons.delete_outline,
          label: ngL.ng_delete,
          danger: true,
        ),
    ];
  }

  /// Opens [s]'s actions: a menu at the global point [at] for a mouse or
  /// keyboard, otherwise (long-press) the bottom sheet.
  Future<void> _actions(Session s, {Offset? at}) async {
    final api = NgScope.of(context).gateway.api;
    final choice = at == null
        ? await _actionSheet(s)
        : await _actionMenu(s, at);
    final sameApi = identical(widget.model.scope.gateway.api, api);
    // Guarded as HEAD: the row/offered lookup only runs once mounted, a
    // choice and the same owner are established.
    final current = mounted && choice != null && sameApi
        ? widget.model.sessions.where((row) => row.id == s.id).firstOrNull
        : null;
    final offered =
        current != null && _actionItems(current).any((a) => a.value == choice);
    final gate = _ss2Plan(
      () => rust_ss.ss2ActionsGatePlan(
        mounted: mounted,
        choicePresent: choice != null,
        sameApi: sameApi,
        currentPresent: current != null,
        choiceOffered: offered,
      ),
      1,
    );
    if (gate & 1 == 0 || current == null || choice == null) return;
    await _runAction(current, choice, api);
  }

  Future<String?> _actionSheet(Session s) {
    final c = NgColors.of(context);
    return showNgSheet<String>(
      context,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Semantics(
                  header: true,
                  label: ngSessionTitle(s),
                  child: ExcludeSemantics(
                    child: Text(
                      ngSessionTitle(s),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: NgType.heading.copyWith(color: c.text),
                    ),
                  ),
                ),
              ),
              for (final a in _actionItems(s))
                ListTile(
                  minTileHeight: 48,
                  leading: ExcludeSemantics(
                    child: Icon(a.icon, color: a.danger ? c.danger : null),
                  ),
                  title: Text(
                    a.label,
                    style: a.danger ? TextStyle(color: c.danger) : null,
                  ),
                  onTap: () => Navigator.pop(context, a.value),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The desktop presentation: a compact menu anchored at [at].
  Future<String?> _actionMenu(Session s, Offset at) {
    final c = NgColors.of(context);
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    return showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(at) & Size.zero,
        Offset.zero & overlay.size,
      ),
      color: c.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NgRadii.md),
        side: BorderSide(color: c.stroke),
      ),
      items: [
        for (final a in _actionItems(s))
          PopupMenuItem<String>(
            value: a.value,
            // >=48dp target (WCAG 2.5.5) like the sheet tiles.
            height: 48,
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Icon(
                    a.icon,
                    size: 18,
                    color: a.danger ? c.danger : c.text3,
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    a.label,
                    style: NgType.bodySmall.copyWith(
                      color: a.danger ? c.danger : c.text,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _runAction(
    Session s,
    String choice,
    DashboardApiClient api,
  ) async {
    bool currentOwner() =>
        mounted && identical(widget.model.scope.gateway.api, api);
    // Choice text stays in Dart; only its code crosses. 7 = unknown,
    // a valid no-op in HEAD, not a decline.
    final choiceCode = switch (choice) {
      'pin' => 0,
      'read' => 1,
      'copyId' => 2,
      'moveToProject' => 3,
      'rename' => 4,
      'archive' => 5,
      'delete' => 6,
      _ => 7,
    };
    int runPlan(int stage, bool flagA) => _ss2Plan(
      () => rust_ss.ss2RunActionPlan(
        choice: choiceCode,
        stage: stage,
        mounted: mounted,
        ownerCurrent: currentOwner(),
        flagA: flagA,
      ),
      31,
    );
    if (runPlan(0, false) & 1 == 0) return;
    try {
      switch (choice) {
        case 'copyId':
          await copySessionId(context, s);
        case 'read':
          if (widget.model.isUnread(s)) {
            widget.model.markRead(s.id);
          } else {
            widget.model.markUnread(s);
          }
        case 'pin':
          final pinned = await api.setSessionPinned(
            sessionId: s.id,
            pinned: !s.pinned,
          );
          final pinPlan = runPlan(1, false);
          if (pinPlan & 1 == 0) return;
          widget.model.replace(s.withPinned(pinned));
          if (pinPlan & 2 != 0) await widget.model.refresh();
        case 'moveToProject':
          final scope = widget.model.scope;
          final repo = scope.gateway.projects(scope.prefs).repository;
          if (repo.current.projects.isEmpty) {
            await repo.refresh();
          }
          if (runPlan(1, false) & 1 == 0) {
            return;
          }
          final activeProjects = repo.current.projects
              .where((p) => !p.archived)
              .toList();
          if (activeProjects.isEmpty) {
            final toastPlan = runPlan(2, true);
            if (toastPlan & 4 != 0 && mounted) {
              ngToast(context, context.l10n.no_projects_yet);
            }
            return;
          }
          if (runPlan(1, false) & 1 == 0 || !mounted) {
            return;
          }
          final picked = await showModalBottomSheet<HermesProject>(
            context: context,
            isScrollControlled: true,
            builder: (_) => ProjectPickerSheet(projects: activeProjects),
          );
          final pickedPlan = runPlan(3, picked != null);
          if (pickedPlan & 1 == 0 || picked == null) return;
          final reason = await repo.moveSessionToProject(
            s.id,
            picked.id,
            storedSessionKey: scope.gateway.storedIdFor(s.id),
          );
          final toastPlan = runPlan(2, false);
          if (toastPlan & 4 == 0 || !mounted) return;
          ngToast(context, reason ?? picked.name);
        case 'rename':
          final title = await ngPromptText(
            context,
            title: ngL.ng_rename_chat,
            initial: ngSessionTitle(s),
          );
          final titleOk = title != null && title.trim().isNotEmpty;
          final renameGate = runPlan(1, titleOk);
          if (renameGate & 1 == 0 || title == null) return;
          final saved = await api.renameSession(sessionId: s.id, title: title);
          final renamePlan = runPlan(3, false);
          if (renamePlan & 1 == 0) return;
          widget.model.replace(s.withTitle(saved));
          if (renamePlan & 2 != 0) await widget.model.refresh();
        case 'archive':
          await api.setSessionArchived(
            sessionId: s.id,
            archived: true,
            clearPin: true,
          );
          final archivePlan = runPlan(1, false);
          if (archivePlan & 8 == 0) return;
          widget.model.remove(s.id);
          if (archivePlan & 4 != 0 && mounted) {
            ngToast(context, ngL.ng_archived);
          }
        case 'delete':
          final ok = await ngConfirm(
            context,
            title: ngL.ng_delete_this_chat,
            body: ngL.ng_it_is_removed_from_the_gateway,
          );
          final deleteGate = runPlan(1, ok);
          if (deleteGate & 1 == 0) return;
          final ownerGateway = widget.model.scope.gateway;
          await api.deleteSession(s.id);
          // HEAD removes the draft even if the owner changed during the
          // delete; the owner is only re-read afterwards for the row.
          final draftPlan = runPlan(3, false);
          if (draftPlan & 16 != 0) {
            await ComposerDraftStore.remove(
              connectionId: ownerGateway.connection.id,
              profile: ownerGateway.profile,
              sessionId: s.id,
            );
          }
          final removePlan = runPlan(3, false);
          if (removePlan & 8 == 0) return;
          widget.model.remove(s.id);
      }
    } catch (e) {
      Object? planError;
      var failPlan = mounted ? 4 : 0;
      try {
        failPlan = runPlan(4, false);
      } catch (err) {
        planError = err;
      }
      if (failPlan & 4 != 0 &&
          mounted &&
          e is! _SsPlanError &&
          e is! CopySessionPlanError &&
          e is! NgProjectsPlanError) {
        ngToast(context, '$e'.replaceFirst('Exception: ', ''));
      }
      if (e is _SsPlanError ||
          e is SessionSourcesPlanError ||
          e is SessionSearchHitPlanError ||
          e is SessionSearchProjectionPlanError ||
          e is SessionSearchClientPlanError ||
          e is ComposerDraftPlanError ||
          e is CopySessionPlanError ||
          e is NgProjectsPlanError) {
        planError ??= e;
      }
      if (planError != null) throw planError;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final scope = NgScope.of(context);
    final content = SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          widget.model,
          scope.gateway,
          nextGenSidebarAttentionFirst,
        ]),
        builder: (context, _) {
          final needsYou = scope.gateway.needsYou;
          final all = widget.model.sessions;
          final chats = all.where(widget.model.includesChat).toList();
          final filtered = widget.model.sort.apply(switch (_filter) {
            NgSidebarFilter.all => chats,
            NgSidebarFilter.running => chats.where((s) => s.isActive).toList(),
            NgSidebarFilter.needsYou =>
              chats
                  .where(
                    (s) => needsYou.contains(s.id) || widget.model.isUnread(s),
                  )
                  .toList(),
            NgSidebarFilter.crons =>
              all
                  .where(
                    (s) =>
                        isCronSession(s) &&
                        !widget.model.isSourceExcluded(s.source),
                  )
                  .toList(),
          });
          final pinned = _filter == NgSidebarFilter.all
              ? filtered.where((s) => s.pinned).toList()
              : <Session>[];
          final rest = ngAttentionFirstPartition(
            filtered.where((s) => !pinned.contains(s)).toList(),
            (s) => needsYou.contains(s.id),
            // Upstream v5.5.2 gate exactly: flag + recent sort.
            // An explicit sort stays literal; pinned stay above.
            enabled:
                nextGenSidebarAttentionFirst.value &&
                widget.model.sort == SessionSort.recent,
          );
          final listPlan = _ss2Plan(
            () => rust_ss.ss2ListPlan(
              filter: _filter.index,
              queryNonempty: widget.model.query.isNotEmpty,
              loading: widget.model.loading,
              hasMore: widget.model.hasMore,
              errorPresent: widget.model.error != null,
              allEmpty: all.isEmpty,
              filteredEmpty: filtered.isEmpty,
              pinnedNonempty: pinned.isNotEmpty,
              restNonempty: rest.isNotEmpty,
              groupStatus: widget.model.group == SessionGroup.status,
            ),
            255,
          );
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                child: TextField(
                  key: const Key('ng-session-search'),
                  controller: _search,
                  focusNode: _searchFocus,
                  onChanged: (value) {
                    widget.model.search(value);
                    setState(() {});
                  },
                  style: NgType.body.copyWith(color: c.text),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: c.input,
                    prefixIcon: SessionSearchModeMenu(
                      widget.model.searchAccess,
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            key: const Key('ng-clear-search'),
                            tooltip: ngL.clear_search,
                            icon: const Icon(Icons.clear, size: 18),
                            color: c.text3,
                            constraints: const BoxConstraints.tightFor(
                              width: 48,
                              height: 48,
                            ),
                            onPressed: () {
                              _search.clear();
                              widget.model.clearSearch();
                              _searchFocus.requestFocus();
                              setState(() {});
                            },
                          ),
                    hintText: ngL.ng_search_chats,
                    hintStyle: NgType.body.copyWith(color: c.textMuted),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(NgRadii.full),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: widget.model.refresh,
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
                    children: [
                      // Hidden while searching (Rust bit7): three tile
                      // rows must not push search results below the fold.
                      if (listPlan & 128 != 0) ...[
                        _tiles(c),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: _filters(
                              c,
                              chats
                                  .where(
                                    (s) =>
                                        needsYou.contains(s.id) ||
                                        widget.model.isUnread(s),
                                  )
                                  .length,
                            ),
                          ),
                          SessionOrganisationMenu(
                            sort: widget.model.sort,
                            group: widget.model.group,
                            rows: filtered,
                            details: widget.model.details,
                            onSort: (s) =>
                                setState(() => widget.model.sort = s),
                            onGroup: (g) =>
                                setState(() => widget.model.group = g),
                            onDetails: () => setState(
                              () =>
                                  widget.model.details = !widget.model.details,
                            ),
                          ),
                        ],
                      ),
                      if (listPlan & 1 != 0 && pinned.isNotEmpty) ...[
                        NgSectionLabel(ngL.ng_pinned),
                        for (final s in pinned) _tile(c, s, needsYou),
                      ],
                      if (listPlan & 64 != 0) NgSectionLabel(ngL.ng_recent),
                      if (listPlan & 2 != 0 && widget.model.error != null)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Semantics(
                            liveRegion: true,
                            label: widget.model.error!,
                            child: ExcludeSemantics(
                              child: Text(
                                widget.model.error!,
                                style: NgType.bodySmall.copyWith(
                                  color: c.danger,
                                ),
                              ),
                            ),
                          ),
                        )
                      else if (listPlan & 4 != 0)
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Builder(
                            builder: (context) {
                              final emptyText = switch (_filter) {
                                _ when widget.model.query.isNotEmpty =>
                                  ngL.ng_no_chats_match,
                                NgSidebarFilter.all => ngL.ng_no_chats_yet,
                                NgSidebarFilter.running =>
                                  ngL.ng_nothing_is_running,
                                NgSidebarFilter.needsYou =>
                                  ngL.ng_nothing_is_waiting_on_you,
                                NgSidebarFilter.crons =>
                                  ngL.cron_conversations_empty,
                              };
                              return Semantics(
                                // A3: announce only when a query or
                                // a non-default filter produced the
                                // empty state; the initial empty
                                // list stays quiet.
                                liveRegion:
                                    widget.model.query.isNotEmpty ||
                                    _filter != NgSidebarFilter.all,
                                label: emptyText,
                                child: ExcludeSemantics(
                                  child: Text(
                                    emptyText,
                                    textAlign: TextAlign.center,
                                    style: NgType.bodySmall.copyWith(
                                      color: c.text3,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      if (listPlan & 32 != 0)
                        for (final g in labelledGroups(
                          rest,
                          (s) => needsYou.contains(s.id)
                              ? ngL.ng_needs_you_2
                              : s.isActive
                              ? ngL.ng_running
                              : ngL.status_idle,
                        ).entries) ...[
                          NgSectionLabel(g.key),
                          for (final s in g.value) _tile(c, s, needsYou),
                        ]
                      else
                        for (final s in rest) _tile(c, s, needsYou),
                      // A short list has no scroll extent, so scroll-only
                      // paging cannot grow it; offer an explicit read on.
                      if (listPlan & 8 != 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Center(
                            child: TextButton.icon(
                              key: const Key('ng-sessions-load-more'),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              onPressed: widget.model.loadMore,
                              icon: const Icon(Icons.expand_more, size: 18),
                              label: Text(ngL.load_more),
                            ),
                          ),
                        ),
                      if (listPlan & 16 != 0)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                semanticsLabel: ngL.loading,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              _footer(c, scope),
            ],
          );
        },
      ),
    );
    if (widget.docked) {
      return Material(
        color: c.sidebar,
        child: SizedBox(width: 330, child: content),
      );
    }
    return Drawer(
      backgroundColor: c.sidebar,
      width: 330,
      shape: const RoundedRectangleBorder(),
      child: content,
    );
  }

  Widget _tiles(NgColors c) {
    Widget tile(IconData icon, String label, NgDestination d) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Semantics(
          button: true,
          label: label,
          child: Material(
            color: c.surface,
            borderRadius: BorderRadius.circular(NgRadii.md),
            child: InkWell(
              key: ValueKey('ng-sidebar-${d.name}'),
              borderRadius: BorderRadius.circular(NgRadii.md),
              onTap: () => widget.onDestination(d),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: ExcludeSemantics(
                    child: Column(
                      children: [
                        Icon(icon, size: 20, color: c.text2),
                        const SizedBox(height: 6),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NgType.caption.copyWith(color: c.text2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final localCtrl =
        NgScope.maybeOf(context)?.localRuntime ??
        LocalRuntimeController.instance;
    return Column(
      children: [
        Row(
          children: [
            tile(Icons.schedule, ngL.ng_scheduled, NgDestination.scheduled),
            tile(
              Icons.insights_outlined,
              ngL.ng_insights,
              NgDestination.insights,
            ),
            tile(
              Icons.extension_outlined,
              ngL.ng_capabilities,
              NgDestination.capabilities,
            ),
          ],
        ),
        Row(
          children: [
            tile(
              Icons.archive_outlined,
              ngL.ng_archived,
              NgDestination.archived,
            ),
            tile(Icons.apps, ngL.ng_more, NgDestination.more),
            tile(
              Icons.settings_outlined,
              ngL.ng_settings,
              NgDestination.settings,
            ),
          ],
        ),
        // Agents / Fleet/Discover / Local Hermes: same screens as
        // More/Settings, reached from the primary navigation too.
        // Local only where the on-device runtime is supported (and once
        // the controller has finished initialising, hence the listener);
        // an empty slot keeps tile widths consistent otherwise.
        ListenableBuilder(
          listenable: localCtrl,
          builder: (context, _) => Row(
            children: [
              tile(Icons.pets_outlined, ngL.ng_more_bots, NgDestination.agents),
              tile(
                Icons.people_outline,
                ngL.ng_release_more_gateway_fleet,
                NgDestination.fleet,
              ),
              if (localCtrl.isSupported)
                tile(
                  Icons.phone_android_rounded,
                  ngL.ng_local_title,
                  NgDestination.local,
                )
              else
                const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ),
        if (widget.inboxModel != null)
          ListenableBuilder(
            listenable: widget.inboxModel!,
            builder: (context, _) {
              final inbox = widget.inboxModel!;
              if (!inbox.available) return const SizedBox.shrink();
              final unread = inbox.unreadCount;
              return Padding(
                padding: const EdgeInsets.all(3),
                child: Material(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(NgRadii.md),
                  child: InkWell(
                    key: const ValueKey('ng-sidebar-inbox-tile'),
                    borderRadius: BorderRadius.circular(NgRadii.md),
                    onTap: () => widget.onDestination(NgDestination.inbox),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.inbox_outlined,
                              size: 20,
                              color: unread > 0 ? c.accentText : c.text2,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                ngL.ng_h1se_inbox_title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: NgType.label.copyWith(
                                  color: unread > 0 ? c.text : c.text2,
                                ),
                              ),
                            ),
                            if (unread > 0)
                              NgPill(
                                '$unread',
                                key: const ValueKey('ng-sidebar-inbox-unread'),
                                tone: NgTone.accent,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _filters(NgColors c, int waiting) {
    Widget chip(NgSidebarFilter f, String label) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: _filter == f,
        showCheckmark: false,
        labelStyle: NgType.label.copyWith(
          color: _filter == f ? c.text : c.text3,
        ),
        selectedColor: c.thumb,
        backgroundColor: Colors.transparent,
        side: BorderSide(color: _filter == f ? c.strokeStrong : c.stroke),
        shape: const StadiumBorder(),
        onSelected: (_) {
          final plan = _ss2Plan(
            () => rust_ss.ss2FilterTapPlan(
              filter: f.index,
              currentFilter: _filter.index,
            ),
            3,
          );
          if (plan & 1 != 0) setState(() => _filter = f);
          widget.model.browseCrons(plan & 2 != 0);
        },
      ),
    );
    // Scrolls sideways when translated labels don't fit the drawer.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          chip(NgSidebarFilter.all, ngL.ng_all),
          chip(NgSidebarFilter.running, ngL.ng_running),
          chip(
            NgSidebarFilter.needsYou,
            waiting > 0 ? ngL.ng_needs_you(waiting) : ngL.ng_needs_you_2,
          ),
          chip(NgSidebarFilter.crons, ngL.crons),
        ],
      ),
    );
  }

  /// Why a waiting row waits, mirroring the notification kinds: an
  /// approval (or phone-action approval) outranks every other prompt;
  /// anything else is generic input. Ported from Ares v5.5.2.
  String _attentionReason(NgScope scope, Session s) {
    for (final r in scope.gateway.openRequests.values) {
      final runtime = r.sessionId;
      if (runtime == null) continue;
      if ((scope.gateway.storedIdFor(runtime) ?? runtime) != s.id) continue;
      if (NgInputRequest.parse(r)?.kind == NgRequestKind.approval) {
        return context.sharedL10n.approval_needed;
      }
    }
    return context.sharedL10n.input_needed;
  }

  Widget _tile(NgColors c, Session s, Set<String> needsYou) {
    final selected = s.id == widget.currentSessionId;
    final waiting = needsYou.contains(s.id);
    final attention = selected
        ? NgChatAttention.none
        : widget.model.attentionOf(s, needsYou: needsYou);
    final marked = attention != NgChatAttention.none;
    final (Color tone, Color tint, String label) = switch (attention) {
      NgChatAttention.waiting => (
        c.warning,
        c.warningSoft,
        ngL.ng_hermes_is_waiting_for_you,
      ),
      NgChatAttention.finished => (
        c.success,
        c.successSoft,
        ngL.ng_unread_finished,
      ),
      NgChatAttention.updates => (
        c.accent,
        c.accentSoft,
        ngL.ng_unread_updates,
      ),
      NgChatAttention.none => (c.accent, Colors.transparent, ''),
    };
    final timeText = ngAgo(ngSessionTime(s));
    // One semantics label per chat (see the Semantics below):
    // title, detail, snippet, time, then the seen-store state.
    // Waiting/active on the open chat have no attention label
    // (attention is forced none there), so name them explicitly.
    final snippet = widget.model.excerpts[s.id];
    final tileLabel = [
      ngSessionTitle(s),
      if (widget.model.details) sessionDetails(s),
      if (snippet != null && snippet.isNotEmpty) snippet,
      timeText,
      if (nextGenSidebarAttentionFirst.value &&
          attention == NgChatAttention.waiting)
        _attentionReason(NgScope.of(context), s),
      if (marked)
        label
      else if (waiting)
        ngL.ng_hermes_is_waiting_for_you
      else if (s.isActive)
        ngL.ng_running,
    ].join('\n');
    final time = Text(
      timeText,
      style: NgType.caption.copyWith(
        color: marked ? c.text2 : c.textMuted,
        fontWeight: marked ? FontWeight.w600 : null,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: _NgRowActions(
        alwaysShow: selected && _desktopPointer,
        onMenu: (at) => _actions(s, at: at),
        builder: (context, showMore, openMenu) => Material(
          key: ValueKey(
            'ng-session-${s.id}${marked ? '-${attention.name}' : ''}',
          ),
          color: selected ? c.surface2 : tint,
          borderRadius: BorderRadius.circular(NgRadii.sm),
          child: Stack(
            children: [
              // One node per chat (WCAG 1.3.1/4.1.2): an explicit
              // label carries title/detail/snippet/time/seen-store
              // state instead of loose nodes (MergeSemantics drops
              // button/selected flags here, proven by test);
              // selected is announced, not colour/weight only
              // (1.4.1); the actions menu is a semantics long-press
              // too, not touch-only (2.5.1). Visuals are excluded
              // so nothing reads twice; the ... button stays a
              // separate node outside this Semantics.
              Semantics(
                button: true,
                selected: selected,
                label: tileLabel,
                onTap: () => widget.onOpen(s),
                onLongPress: () => _actions(s),
                child: ExcludeSemantics(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(NgRadii.sm),
                    onTap: () => widget.onOpen(s),
                    onLongPress: () => _actions(s),
                    onSecondaryTapUp: (d) => openMenu(d.globalPosition),
                    child: ConstrainedBox(
                      // >=48dp even for a one-line tile (2.5.5);
                      // may grow with the text scaler.
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                        child: Row(
                          children: [
                            // Waiting icon / active spinner are
                            // decorative visuals; tileLabel above
                            // carries the state in words.
                            if (waiting)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Icon(
                                  Icons.pan_tool_alt,
                                  size: 15,
                                  color: c.warning,
                                ),
                              )
                            else if (s.isActive)
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: SizedBox(
                                  width: 10,
                                  height: 10,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.6,
                                    color: c.accent,
                                  ),
                                ),
                              ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    ngSessionTitle(s),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NgType.label.copyWith(
                                      color: selected || marked
                                          ? c.text
                                          : c.text2,
                                      fontWeight: marked
                                          ? FontWeight.w700
                                          : selected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                  if (nextGenSidebarAttentionFirst.value &&
                                      attention == NgChatAttention.waiting)
                                    Text(
                                      _attentionReason(NgScope.of(context), s),
                                      key: ValueKey(
                                        'ng-session-${s.id}-reason',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NgType.caption.copyWith(
                                        color: c.warning,
                                      ),
                                    ),
                                  if (widget.model.details)
                                    Text(
                                      sessionDetails(s),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NgType.caption.copyWith(
                                        color: c.text3,
                                      ),
                                    ),
                                  if (widget.model.excerpts[s.id]
                                      case final snippet?
                                      when snippet.isNotEmpty)
                                    Text(
                                      snippet,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: NgType.caption.copyWith(
                                        color: c.text3,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            // The ⋯ button takes the time's place rather than
                            // adding width, so the title never moves.
                            Visibility(
                              visible: !showMore,
                              maintainSize: true,
                              maintainAnimation: true,
                              maintainState: true,
                              child: time,
                            ),
                            if (marked)
                              Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Semantics(
                                  label: label,
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: tone,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (showMore)
                Positioned(
                  top: 0,
                  bottom: 0,
                  // Over the time, clear of the unread dot.
                  right: marked ? 20 : 4,
                  child: Center(
                    child: Builder(
                      builder: (context) => IconButton(
                        key: ValueKey('ng-session-more-${s.id}'),
                        tooltip: ngL.chat_actions,
                        icon: const Icon(Icons.more_horiz),
                        iconSize: 18,
                        color: c.text2,
                        padding: EdgeInsets.zero,
                        // Visual stays 28dp over the hidden time so
                        // the title never moves; the default padded
                        // tap target reaches >=48dp (2.5.5), proven
                        // by the semantics rect in tests. shrinkWrap
                        // (the old style) removed that padding.
                        constraints: const BoxConstraints.tightFor(
                          width: 28,
                          height: 28,
                        ),
                        onPressed: () {
                          final box = context.findRenderObject()! as RenderBox;
                          openMenu(
                            box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                          );
                        },
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _footer(NgColors c, NgScope scope) {
    final state = scope.gateway.state;
    final tone = switch (state.phase) {
      _ when state.isConnected => c.success,
      _ => c.warning,
    };
    final canSwitchProfile = supportsServerProfileSwitching(scope.connection);
    final activeProfile = scope.gateway.profile ?? ngL.ng_server_default;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.stroke)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canSwitchProfile) ...[
            // One named button node (WCAG 1.3.1/4.1.2), >=48dp.
            Semantics(
              button: true,
              label: '${ngL.server_profile_label} · $activeProfile',
              onTap: () => _pickServerProfile(scope),
              child: ExcludeSemantics(
                child: InkWell(
                  key: const ValueKey('ng-server-profile-button'),
                  borderRadius: BorderRadius.circular(NgRadii.md),
                  onTap: () => _pickServerProfile(scope),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.layers_outlined,
                            size: 16,
                            color: c.accentText,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  ngL.server_profile_label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NgType.caption.copyWith(
                                    color: c.text3,
                                  ),
                                ),
                                Text(
                                  activeProfile,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NgType.label.copyWith(color: c.text),
                                ),
                              ],
                            ),
                          ),
                          Icon(Icons.unfold_more, size: 18, color: c.text3),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
          ],
          Row(
            children: [
              Expanded(
                // Status dot is colour-only; the label carries
                // name + state in words (WCAG 1.4.1/4.1.2).
                child: Semantics(
                  button: true,
                  label: '${scope.connection.label} · ${state.label}',
                  onTap: () => _switcher(scope),
                  child: ExcludeSemantics(
                    child: InkWell(
                      key: const ValueKey('ng-gateway-switcher-button'),
                      borderRadius: BorderRadius.circular(NgRadii.md),
                      onTap: () => _switcher(scope),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: tone,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      scope.connection.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NgType.label.copyWith(
                                        color: c.text,
                                      ),
                                    ),
                                    Text(
                                      state.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NgType.caption.copyWith(
                                        color: c.text3,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.unfold_more, size: 18, color: c.text3),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 0,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.accent,
                    foregroundColor: c.onAccent,
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: widget.onNewChat,
                  icon: const Icon(Icons.edit_square, size: 18),
                  label: Text(ngL.ng_new_chat),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickServerProfile(NgScope scope) async {
    final gateway = scope.gateway;
    final selection = await showServerProfileSheet(
      context,
      connection: scope.connection,
      dashboard: gateway.dashboard,
      loadProfiles: scope.testProfileLoader,
      useNextGenTheme: true,
    );
    // Guarded as HEAD: the scope lookup only runs once a selection and
    // mounted are established.
    final sameGateway =
        selection != null &&
        mounted &&
        identical(NgScope.of(context).gateway, gateway);
    final plan = _ss2Plan(
      () => rust_ss.ss2SwitcherPlan(
        action: 1,
        stage: 0,
        flagA: selection != null,
        flagB: mounted,
        flagC: sameGateway,
      ),
      15,
    );
    if (plan & 4 == 0 || selection == null) return;
    try {
      await scope.switchServerProfile?.call(selection.profile);
    } catch (_) {
      Object? planError;
      var failPlan = mounted ? 8 : 0;
      try {
        failPlan = _ss2Plan(
          () => rust_ss.ss2SwitcherPlan(
            action: 1,
            stage: 1,
            flagA: mounted,
            flagB: false,
            flagC: false,
          ),
          15,
        );
      } catch (err) {
        planError = err;
      }
      if (failPlan & 8 != 0 && mounted) {
        ngToast(context, ngL.server_profile_save_failed);
      }
      if (planError != null) throw planError;
    }
  }

  Future<void> _switcher(NgScope scope) async {
    final c = NgColors.of(context);
    final picked = await showNgSheet<String>(
      context,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Semantics(
                    header: true,
                    label: ngL.ng_gateways,
                    child: ExcludeSemantics(
                      child: Text(
                        ngL.ng_gateways,
                        style: NgType.title.copyWith(color: c.text),
                      ),
                    ),
                  ),
                ),
              ),
              for (final conn in scope.connections)
                ListTile(
                  minTileHeight: 48,
                  // Selected in semantics, not radio+colour only.
                  selected: conn.id == scope.connection.id,
                  leading: ExcludeSemantics(
                    child: Icon(
                      conn.id == scope.connection.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: conn.id == scope.connection.id
                          ? c.accent
                          : c.text3,
                    ),
                  ),
                  title: Text(conn.label),
                  subtitle: Text(
                    conn.singleLogin
                        ? (conn.gatewayProfile != null
                              ? '${conn.singleLoginUrl ?? conn.baseUrl} · ${conn.gatewayProfile}'
                              : (conn.singleLoginUrl ?? conn.baseUrl))
                        : ngL.ng_classic_connection(conn.baseUrl),
                  ),
                  onTap: () => Navigator.pop(context, conn.id),
                ),
              ListTile(
                minTileHeight: 48,
                leading: const ExcludeSemantics(child: Icon(Icons.add)),
                title: Text(ngL.ng_add_a_gateway),
                onTap: () => Navigator.pop(context, '+'),
              ),
            ],
          ),
        ),
      ),
    );
    final plan = _ss2Plan(
      () => rust_ss.ss2SwitcherPlan(
        action: 0,
        stage: 0,
        flagA: picked != null,
        flagB: picked == '+',
        flagC: picked == scope.connection.id,
      ),
      15,
    );
    if (plan & 1 != 0) {
      await scope.addGateway();
    } else if (plan & 2 != 0 && picked != null) {
      await scope.switchTo(picked);
    }
  }
}

/// Tracks whether a chat row is under a mouse, holds keyboard focus or has
/// its menu open, which is when its ⋯ button shows, and opens the row's menu
/// from the keyboard (Shift+F10 or the context-menu key). Touch never hovers,
/// so a phone's rows look exactly as they did.
class _NgRowActions extends StatefulWidget {
  const _NgRowActions({
    required this.alwaysShow,
    required this.onMenu,
    required this.builder,
  });

  /// Show the ⋯ button even without hover or focus.
  final bool alwaysShow;

  /// Opens the row's menu at a global point and runs the chosen action.
  final Future<void> Function(Offset at) onMenu;

  /// Builds the row; `openMenu` opens its menu at a global point.
  final Widget Function(
    BuildContext context,
    bool showMore,
    ValueChanged<Offset> openMenu,
  )
  builder;

  @override
  State<_NgRowActions> createState() => _NgRowActionsState();
}

class _NgRowActionsState extends State<_NgRowActions> {
  bool _hovered = false;
  bool _focused = false;
  bool _menuOpen = false;

  void _update({bool? hovered, bool? focused, bool? menuOpen}) {
    if (!mounted) return;
    setState(() {
      _hovered = hovered ?? _hovered;
      _focused = focused ?? _focused;
      _menuOpen = menuOpen ?? _menuOpen;
    });
  }

  /// Keeps the ⋯ button up while its menu (and the chosen action) is open.
  Future<void> _openMenu(Offset at) async {
    _update(menuOpen: true);
    try {
      await widget.onMenu(at);
    } finally {
      _update(menuOpen: false);
    }
  }

  void _keyboardMenu() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    _openMenu(box.localToGlobal(box.size.bottomLeft(const Offset(12, 0))));
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _update(hovered: true),
    onExit: (_) => _update(hovered: false),
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => _update(focused: focused),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f10, shift: true):
              _keyboardMenu,
          const SingleActivator(LogicalKeyboardKey.contextMenu): _keyboardMenu,
        },
        child: widget.builder(
          context,
          widget.alwaysShow || _hovered || _focused || _menuOpen,
          _openMenu,
        ),
      ),
    ),
  );
}
