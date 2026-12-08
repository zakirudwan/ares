import '../models/session.dart';
import '../../src/rust/api/session_sources.dart' as rust_sources;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustSourcesInitStarted = false;

void _noteRustSourcesFailure() {
  if (!_rustSourcesInitStarted) {
    _rustSourcesInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}


const Set<String> kMachineSessionSources = {'cron', 'kanban', 'oneshot'};

/// Desktop's recents shape. The server may re-admit subagents when the
/// selected profile enables sessions.show_subagents; never exclude cron here
/// because the NextGen drawer also offers its independent Crons view.
const String kChatListingExcludedSources = 'oneshot,subagent,kanban,tool';

/// Compatibility for servers that ignore exclude_sources. Unknown preference
/// authority preserves returned subagents rather than overriding a user's
/// server-side Show subagents choice. Search does not use this policy.
bool isInternalListingSession(Session session, {bool? showSubagents}) {
  try {
    return rust_sources.sessionIsInternalListing(
          source: session.source,
          showCode: showSubagents == null ? -1 : (showSubagents ? 1 : 0),
        ) ==
        1;
  } catch (_) {
    _noteRustSourcesFailure();
    return _dartIsInternalListingSession(session, showSubagents: showSubagents);
  }
}

bool _dartIsInternalListingSession(Session session, {bool? showSubagents}) =>
    const {'oneshot', 'kanban', 'tool'}.contains(session.source) ||
    (session.source == 'subagent' && showSubagents == false);

// Mirrors the scheduler's persisted IDs, including non-hex legacy job IDs.
final _cronSessionId = RegExp(r'^cron_[A-Za-z0-9][A-Za-z0-9._-]*_\d{8}_\d{6}$');

/// Persisted run identity from before the gateway switched cron to local-* IDs.
bool isLegacyCronSessionId(String id) {
  try {
    return rust_sources.sessionIsLegacyCronId(id: id);
  } catch (_) {
    _noteRustSourcesFailure();
    return _cronSessionId.hasMatch(id);
  }
}

bool isCronSession(Session session) {
  try {
    return rust_sources.sessionIsCron(
      source: session.source,
      id: session.id,
      lineage: session.lineageRootId ?? '',
    );
  } catch (_) {
    _noteRustSourcesFailure();
    return _dartIsCronSession(session);
  }
}

bool _dartIsCronSession(Session session) =>
    session.source == 'cron' ||
    _cronSessionId.hasMatch(session.id) ||
    (session.lineageRootId != null &&
        _cronSessionId.hasMatch(session.lineageRootId!));

bool isMachineSession(Session session) {
  try {
    return rust_sources.sessionIsMachine(
      source: session.source,
      id: session.id,
      lineage: session.lineageRootId ?? '',
    );
  } catch (_) {
    _noteRustSourcesFailure();
    return kMachineSessionSources.contains(session.source) ||
        _dartIsCronSession(session);
  }
}
