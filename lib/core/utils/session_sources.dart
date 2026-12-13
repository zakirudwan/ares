import '../models/session.dart';
import '../../src/rust/api/session_sources.dart' as rust_sources;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// no Dart recomputation fallback remains in this file.
final class SessionSourcesPlanError extends StateError {
  SessionSourcesPlanError(super.message);
}

T _sourcesPlan<T>(T Function() call) {
  try {
    return call();
  } on SessionSourcesPlanError {
    rethrow;
  } catch (err) {
    throw SessionSourcesPlanError('session sources plan failed: $err');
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
  final code = _sourcesPlan(
    () => rust_sources.sessionIsInternalListing(
      source: session.source,
      showCode: showSubagents == null ? -1 : (showSubagents ? 1 : 0),
    ),
  );
  if (code != 0 && code != 1) {
    throw SessionSourcesPlanError(
      'session internal listing code invalid: $code',
    );
  }
  return code == 1;
}

/// Persisted run identity from before the gateway switched cron to local-* IDs.
bool isLegacyCronSessionId(String id) =>
    _sourcesPlan(() => rust_sources.sessionIsLegacyCronId(id: id));

bool isCronSession(Session session) => _sourcesPlan(
  () => rust_sources.sessionIsCron(
    source: session.source,
    id: session.id,
    lineage: session.lineageRootId ?? '',
  ),
);

bool isMachineSession(Session session) => _sourcesPlan(
  () => rust_sources.sessionIsMachine(
    source: session.source,
    id: session.id,
    lineage: session.lineageRootId ?? '',
  ),
);
