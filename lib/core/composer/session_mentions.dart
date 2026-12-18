// Dormant leaf ported from Ares v5.5.2; no caller yet. MIT, Sam Russell and
// contributors (see upstream LICENSE). Fork adaptation: the upstream
// roster service types are replaced by the local record typedef
// below so this module stays a leaf; the @session:`<profile>/<id>` wire
// format is unchanged.
import '../models/session.dart';
import 'inline_refs.dart';

/// One already-loaded cross-agent session offered as a mention source.
///
/// Fork-local replacement for the upstream roster profile/session pair:
/// [profileName] is the gateway profile name, [displayName] its friendly
/// label, and [sessionId]/[title]/[preview] describe the session itself.
typedef AgentSessionMentionSource = ({
  String profileName,
  String displayName,
  String sessionId,
  String title,
  String preview,
});

/// A chat session selectable via `@session:` in the NextGen composer.
///
/// Matches Hermes Desktop's `SessionDragPayload` / `sessionInlineRef`
/// (`apps/desktop/src/app/chat/composer/inline-refs.ts:21-38`), serialising as
/// ``@session:`<profile>/<id>` `` so the Hermes 1.0 agent resolves it via
/// `session_search` (`tools/session_search_tool.py:1008-1015,1065-1067,1185-1188`).
class SessionMentionCandidate {
  const SessionMentionCandidate({
    required this.id,
    required this.profile,
    required this.title,
    this.preview = '',
    this.agentLabel,
  });

  final String id;

  /// Gateway profile name owning this session (`'default'` when unnamed).
  final String profile;

  final String title;
  final String preview;

  /// Friendly agent/profile label shown for cross-agent sessions.
  final String? agentLabel;

  /// Wire value `<profile>/<id>` (`inline-refs.ts:37`).
  String get wireValue => sessionRefWireValue(sessionId: id, profile: profile);

  /// Full serialised chip text ``@session:`<profile>/<id>` `` (`rich-editor.ts:140`).
  String get serializedRef =>
      serializeInlineRef(InlineRefKind.session, wireValue);

  /// Human-readable title, falling back to [untitledFallback] or a short id.
  String displayTitle({required String untitledFallback}) {
    final trimmed = title.trim();
    if (trimmed.isNotEmpty && trimmed != 'Untitled') return trimmed;
    final previewTrimmed = preview.trim();
    if (previewTrimmed.isNotEmpty) return previewTrimmed;
    if (untitledFallback.isNotEmpty) return untitledFallback;
    return sessionRefFallbackLabel(wireValue);
  }
}

/// True when the active `@<query>` is inside a `@session:` search.
bool isSessionMentionQuery(String atQuery) =>
    atQuery.toLowerCase().startsWith('session:');

/// The search text typed after `@session:`.
String sessionMentionSearchText(String atQuery) =>
    isSessionMentionQuery(atQuery) ? atQuery.substring('session:'.length) : '';

/// True when the active `@<query>` (without `:`) matches the `@session:` starter.
bool matchesSessionStarter(String atQuery) {
  final lower = atQuery.toLowerCase();
  if (lower.contains(':')) return false;
  return lower.isEmpty || 'session'.startsWith(lower);
}

/// Normalises a gateway profile string the way Desktop does (`payload.profile || 'default'`).
String normalizeSessionMentionProfile(String? profile) {
  final trimmed = (profile ?? '').trim();
  return trimmed.isEmpty ? 'default' : trimmed;
}

/// Collects [SessionMentionCandidate]s from the current sidebar sessions and
/// any cross-agent sessions the caller has already loaded.
///
/// Dormant: this module has no caller yet, and the mention path makes no
/// profiles request of its own, so it never asks for `include_sessions`
/// for mentions and no cross-agent sessions are fetched for them. That is
/// scoped to mentions only: the bots roster screen still fetches sessions
/// for itself (`botRoster(includeSessions: true)` in `bots_screen.dart`,
/// pre-existing). Never dials the gateway: reads only data the caller
/// already holds.
List<SessionMentionCandidate> collectSessionMentionCandidates({
  required Iterable<Session> currentSessions,
  String? currentProfile,
  Iterable<AgentSessionMentionSource> agentSessions = const [],
}) {
  final profile = normalizeSessionMentionProfile(currentProfile);
  final seen = <String>{};
  final out = <SessionMentionCandidate>[];

  for (final session in currentSessions) {
    final id = session.id.trim();
    if (id.isEmpty || session.isLocalDraft || session.isUntitledCronShell) {
      continue;
    }
    final candidate = SessionMentionCandidate(
      id: id,
      profile: profile,
      title: session.title,
      preview: session.preview,
    );
    if (seen.add(candidate.wireValue)) {
      out.add(candidate);
    }
  }

  for (final entry in agentSessions) {
    final id = entry.sessionId.trim();
    if (id.isEmpty) continue;
    final botProfile = normalizeSessionMentionProfile(entry.profileName);
    final label = entry.displayName.trim().isNotEmpty
        ? entry.displayName.trim()
        : botProfile;
    final candidate = SessionMentionCandidate(
      id: id,
      profile: botProfile,
      title: entry.title,
      preview: entry.preview,
      agentLabel: botProfile == profile ? null : label,
    );
    if (seen.add(candidate.wireValue)) {
      out.add(candidate);
    }
  }

  return out;
}

/// Filters and ranks [candidates] by title/profile/id against [query],
/// omitting the currently open session and deduplicating by `<profile>/<id>`.
List<SessionMentionCandidate> filterSessionMentions(
  Iterable<SessionMentionCandidate> candidates,
  String query, {
  String? excludeSessionId,
  String? excludeProfile,
  int limit = 8,
}) {
  final needle = query.trim().toLowerCase();
  final exclId = (excludeSessionId ?? '').trim();
  final exclProfile = excludeProfile == null
      ? null
      : normalizeSessionMentionProfile(excludeProfile);

  final seen = <String>{};
  final titlePrefix = <SessionMentionCandidate>[];
  final titleContains = <SessionMentionCandidate>[];
  final otherMatch = <SessionMentionCandidate>[];

  for (final candidate in candidates) {
    if (candidate.id.trim().isEmpty) continue;
    if (exclId.isNotEmpty &&
        candidate.id == exclId &&
        (exclProfile == null ||
            normalizeSessionMentionProfile(candidate.profile) == exclProfile)) {
      continue;
    }
    if (!seen.add(candidate.wireValue)) continue;

    if (needle.isEmpty) {
      titlePrefix.add(candidate);
      continue;
    }
    final title = candidate.title.toLowerCase();
    final agent = (candidate.agentLabel ?? '').toLowerCase();
    final profile = candidate.profile.toLowerCase();
    final preview = candidate.preview.toLowerCase();
    final id = candidate.id.toLowerCase();

    if (title.startsWith(needle)) {
      titlePrefix.add(candidate);
    } else if (title.contains(needle)) {
      titleContains.add(candidate);
    } else if (agent.contains(needle) ||
        profile.contains(needle) ||
        preview.contains(needle) ||
        id.contains(needle)) {
      otherMatch.add(candidate);
    }
  }

  final merged = [...titlePrefix, ...titleContains, ...otherMatch];
  // Fork fix: a negative limit clamps to 0 instead of throwing in sublist.
  final effectiveLimit = limit < 0 ? 0 : limit;
  return merged.length > effectiveLimit
      ? merged.sublist(0, effectiveLimit)
      : merged;
}

/// Resolves a `@session:<profile>/<id>` wire value to its known chat title,
/// returning null when unknown so callers fall back to [sessionRefFallbackLabel].
String? resolveSessionMentionLabel(
  String rawValue,
  Iterable<SessionMentionCandidate> candidates,
) {
  final parsed = parseSessionRefValue(rawValue);
  if (parsed.sessionId.isEmpty) return null;
  for (final candidate in candidates) {
    if (candidate.id != parsed.sessionId) continue;
    final title = candidate.title.trim();
    if (title.isEmpty || title == 'Untitled') continue;
    // Fork fix: upstream fell back to any same-id candidate from another
    // profile, leaking that profile's title into this ref. A title resolves
    // only for a bare id (no profile) or a normalised profile match.
    if (parsed.profile == null ||
        normalizeSessionMentionProfile(candidate.profile) == parsed.profile) {
      return title;
    }
  }
  return null;
}
