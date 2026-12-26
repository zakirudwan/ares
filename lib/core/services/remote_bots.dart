part of 'remote_workspace.dart';

/// Bot Mode / rooms / Bot Desktop / routines (`F11`): typed gateway calls,
/// scoped to the bound [WorkspaceTarget] so a late reply never lands on a
/// different account or profile. Every RPC is sent with the target profile
/// explicit in params (the Desktop rewrites `profile` per `requestForBot`);
/// launch-home methods are sent with no profile param at all.
final class WorkspaceBotsUnsupported extends WorkspaceException {
  const WorkspaceBotsUnsupported(super.reason);
}

String botHandleFor(String name) => name == 'default' ? 'hermes' : name;

/// How a lease names its holder: the first 12 hex of sha256(viewer id)
/// (`tools/bot_desktop/lease.py` public view). The id itself never leaves the
/// connection that minted it.
String botDisplayViewerHash(String viewerId) =>
    sha256.convert(utf8.encode(viewerId)).toString().substring(0, 12);

/// One session attached to a [BotRosterProfile] returned by `profiles.list`
/// (`include_sessions: true`).
/// Bounded rune count: counts at most [cap] + 1 runes, so checking
/// a giant gateway string against a cap never scans the whole
/// string. A code-unit length at or under [cap] cannot exceed it
/// (runes never outnumber code units), which short-circuits first.
int _runeCountUpTo(String value, int cap) {
  if (value.length <= cap) return value.runes.length;
  var count = 0;
  for (final _ in value.runes) {
    if (++count > cap) return count;
  }
  return count;
}

bool _runesExceed(String value, int max) => _runeCountUpTo(value, max) > max;

bool _isTrimSpace(int unit) =>
    (unit >= 0x09 && unit <= 0x0d) ||
    unit == 0x20 ||
    unit == 0x85 ||
    unit == 0xa0 ||
    unit == 0x1680 ||
    (unit >= 0x2000 && unit <= 0x200a) ||
    unit == 0x2028 ||
    unit == 0x2029 ||
    unit == 0x202f ||
    unit == 0x205f ||
    unit == 0x3000 ||
    unit == 0xfeff;

/// Trim then cap per-rune (never substring: an astral character must
/// not be split into an unpaired surrogate). Never trims/copies a
/// giant string: leading/trailing space is skipped by index and
/// only a bounded slice (at most 2 code units per kept rune) is
/// materialised.
String _cappedRosterText(Object? raw, int maxLength) {
  if (raw is! String) return '';
  var start = 0;
  while (start < raw.length && _isTrimSpace(raw.codeUnitAt(start))) {
    start++;
  }
  var end = raw.length;
  while (end > start && _isTrimSpace(raw.codeUnitAt(end - 1))) {
    end--;
  }
  if (end - start <= maxLength) return raw.substring(start, end);
  final sliceEnd = start + maxLength * 2 < end ? start + maxLength * 2 : end;
  return String.fromCharCodes(
    raw.substring(start, sliceEnd).runes.take(maxLength),
  );
}

final class BotRosterSession {
  const BotRosterSession({
    required this.id,
    this.title = '',
    this.preview = '',
    this.lastActive = 0,
    this.isCanonical = false,
    this.isWorker = false,
  });

  final String id;
  final String title;
  final String preview;
  final double lastActive;
  final bool isCanonical;
  final bool isWorker;

  String get displayTitle {
    final t = title.trim();
    if (t.isNotEmpty) return t;
    final p = preview.trim();
    if (p.isNotEmpty) return p;
    if (isCanonical) return botCanonicalChatTitle;
    return id;
  }

  /// Caps for gateway-supplied session text/list (see [tryFromJson]).
  static const maxTitleLength = 200;
  static const maxPreviewLength = 500;
  static const maxSessionsPerProfile = 200;

  static String _cappedText(Object? raw, int maxLength) =>
      _cappedRosterText(raw, maxLength);

  static BotRosterSession? tryFromJson(
    Object? raw, {
    bool isCanonical = false,
    bool isWorker = false,
  }) {
    if (raw is! Map) return null;
    // First string id wins: a wrong-typed id falls through to the
    // aliases instead of discarding an otherwise usable session.
    final id = [raw['id'], raw['session_id'], raw['resolved_id']]
        .whereType<String>()
        // Identity length precheck: a giant candidate is never
        // trimmed/copied; it simply is not a usable id.
        .where((value) => value.length <= 512)
        .map((value) => value.trim())
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    // Identity is never truncated: an oversize id drops this session.
    if (id.isEmpty || _runesExceed(id, 200)) return null;
    // Security deviation from the verbatim Ares v5.5.2 port (which cast
    // `as String?`/`as num?`): a malformed session degrades or drops
    // alone; roster-level shape errors (profiles not a list, a non-map
    // row, an invalid profile name) still fail the whole roster.
    // Title/preview caps bound this session's text; profile count and
    // retained ui_meta maps are capped separately below.
    final title = _cappedText(raw['title'], maxTitleLength);
    final preview = _cappedText(raw['preview'], maxPreviewLength);
    final rawLastActive = raw['last_active'];
    final lastActive = rawLastActive is num && rawLastActive.isFinite
        ? rawLastActive.toDouble()
        : 0.0;
    return BotRosterSession(
      id: id,
      title: title,
      preview: preview,
      lastActive: lastActive,
      isCanonical: isCanonical || raw['is_canonical'] == true,
      isWorker: isWorker || raw['is_worker'] == true,
    );
  }
}

final class BotRosterProfile {
  const BotRosterProfile({
    required this.name,
    required this.path,
    required this.isDefault,
    this.model = '',
    this.provider = '',
    this.description = '',
    this.displayName = '',
    this.skillCount = 0,
    this.hasAvatar = false,
    this.canonicalSessionId,
    this.workerSessionId,
    this.lastSessionPreview,
    this.activityPreview,
    this.sessions = const [],
    this.look = const {},
    this.lookRevision,
    this.aresMeta = const {},
    this.aresRevision,
    this.lastActive = 0,
  });

  final String name;
  final String path;
  final bool isDefault;
  final String model;
  final String provider;
  final String description;
  final String displayName;
  final int skillCount;
  final bool hasAvatar;
  final String? canonicalSessionId;
  final String? workerSessionId;
  final String? lastSessionPreview;

  /// The preview of the bot's latest activity: the fresher of its Bot Chat
  /// and its last session (Desktop's `botActivitySession`).
  final String? activityPreview;

  /// Sessions returned for this agent by `profiles.list` (`include_sessions: true`),
  /// deduplicated by session id.
  final List<BotRosterSession> sessions;

  /// Hermes Desktop's per-bot record, `ui_meta['hermes-bots']` in the
  /// profile's profile.yaml: title, avatar shape/colour, pin, section.
  final Map<String, dynamic> look;

  /// The gateway's CAS revision of [look]; null on a gateway that has no
  /// `ui_meta_revisions` (no compare-and-set: a plain write).
  final int? lookRevision;

  /// Ares's own per-agent record, `ui_meta['ares']`: the Pantheon avatar
  /// (`avatar: pantheon:<god>`, `tone`) and the hash of the picture Ares
  /// published for other apps (`asset_sha`). Desktop's record is untouched.
  final Map<String, dynamic> aresMeta;

  /// The gateway's CAS revision of [aresMeta]; null without revisions.
  final int? aresRevision;

  /// Newest `last_active` (seconds) of the bot's Bot Chat and last session.
  final double lastActive;

  /// Caps for gateway-supplied profile scalars (security deviation from
  /// the verbatim Ares v5.5.2 port, same rationale as the session caps):
  /// labels cap at the session-title length, prose at preview length.
  /// Applied at the parse boundary and in display getters; the public
  /// const constructor can still bypass them (tests/withLook), so these
  /// are not a class invariant.
  static const maxModelLength = 200;
  static const maxProviderLength = 200;
  static const maxDisplayNameLength = 200;
  static const maxDescriptionLength = 500;
  static const maxProfileTitleLength = 200;

  /// Caps for the retained ui_meta records ([look]/[aresMeta]). These
  /// maps round-trip back to the gateway on save, so an oversize entry
  /// is DROPPED, never truncated (a truncated title saved back is worse
  /// than falling back to displayName/name), and small unknown keys are
  /// retained for forward compatibility (allowlist-only would be data
  /// loss). Conscious consequence: a save writes the sanitized record
  /// back, so oversize entries from another client are removed then --
  /// that cleanup is intended, never a silent truncation. Known keys
  /// are taken first so a junk flood cannot evict
  /// `title`. Deep-copied and deep-unmodifiable: a shallow unmodifiable
  /// wrapper still aliases nested payload maps.
  static const maxMetaEntries = 64;
  static const maxMetaKeyLength = 64;
  static const maxMetaStringLength = 500;
  static const maxMetaDepth = 2;
  static const maxMetaNestedEntries = 16;
  static const maxMetaTotalRunes = 8192;

  static const _lookKnownKeys = [
    'title',
    'shape',
    'color',
    'pinned',
    'sectionId',
    'sectionName',
    'created',
    'description',
    'custom',
    'imageKind',
  ];
  static const _aresKnownKeys = ['avatar', 'tone', 'asset_sha'];

  static Map<String, dynamic> _sanitizeMeta(
    Object? raw,
    List<String> knownKeys,
  ) {
    if (raw is! Map) return const {};
    var budget = maxMetaTotalRunes;
    // Explicit null is a clearing write (e.g. sectionId/sectionName
    // null files a bot Unassigned) and must survive sanitizing;
    // only invalid/oversize values are dropped. A sentinel keeps
    // the two apart -- conflating them silently un-clears fields
    // on the merged save.
    final invalid = Object();
    Object? cleanValue(Object? value, int depth) {
      switch (value) {
        case null:
          return null;
        case final String text:
          final count = _runeCountUpTo(text, maxMetaStringLength);
          if (count > maxMetaStringLength || count > budget) {
            return invalid;
          }
          budget -= count;
          return text;
        case bool():
          return value;
        case final num number:
          return number.isFinite ? number : invalid;
        case final Map nested when depth < maxMetaDepth:
          final out = <String, dynamic>{};
          var scanned = 0;
          for (final entry in nested.entries) {
            // Cap entries examined, not only retained: an all-invalid
            // junk map must not make parsing scan unboundedly.
            if (out.length >= maxMetaNestedEntries || ++scanned > 256) {
              break;
            }
            final key = entry.key;
            if (key is! String || key.isEmpty) continue;
            final keyCount = _runeCountUpTo(key, maxMetaKeyLength);
            if (keyCount > maxMetaKeyLength || keyCount > budget) {
              continue;
            }
            budget -= keyCount;
            final cleaned = cleanValue(entry.value, depth + 1);
            if (!identical(cleaned, invalid)) {
              out[key] = cleaned;
            } else {
              budget += keyCount;
            }
          }
          return Map<String, dynamic>.unmodifiable(out);
        case final List nested when depth < maxMetaDepth:
          final out = <dynamic>[];
          var scanned = 0;
          for (final item in nested) {
            if (out.length >= maxMetaNestedEntries || ++scanned > 256) {
              break;
            }
            final cleaned = cleanValue(item, depth + 1);
            if (!identical(cleaned, invalid)) out.add(cleaned);
          }
          return List<dynamic>.unmodifiable(out);
        default:
          return invalid;
      }
    }

    final out = <String, dynamic>{};
    void take(String key) {
      if (out.length >= maxMetaEntries || out.containsKey(key)) return;
      if (!raw.containsKey(key)) return;
      final keyCount = _runeCountUpTo(key, maxMetaKeyLength);
      if (keyCount > budget) return;
      budget -= keyCount;
      final cleaned = cleanValue(raw[key], 1);
      if (!identical(cleaned, invalid)) {
        out[key] = cleaned;
      } else {
        budget += keyCount;
      }
    }

    for (final key in knownKeys) {
      take(key);
    }
    var scanned = 0;
    for (final key in raw.keys) {
      if (out.length >= maxMetaEntries || ++scanned > 512) break;
      if (key is! String ||
          key.isEmpty ||
          _runesExceed(key, maxMetaKeyLength)) {
        continue;
      }
      take(key);
    }
    return Map<String, dynamic>.unmodifiable(out);
  }

  static Map<String, dynamic> sanitizeLook(Object? raw) =>
      _sanitizeMeta(raw, _lookKnownKeys);
  static Map<String, dynamic> sanitizeAresMeta(Object? raw) =>
      _sanitizeMeta(raw, _aresKnownKeys);

  String get handle => botHandleFor(name);

  /// The Bot Mode title Desktop shows: the record's title, else the
  /// profile's display name, else its id.
  String get title {
    final own = look['title'];
    final ownTrimmed = own is String ? own.trim() : null;
    final ownNonempty = ownTrimmed != null && ownTrimmed.isNotEmpty;
    final code = _kbCode(
      () => rust_kb.rbTitleCode(
        hasOwn: own is String,
        ownTrimmedNonempty: ownNonempty,
        displayNonempty: !ownNonempty && displayName.isNotEmpty,
        displayNeName:
            !ownNonempty && displayName.isNotEmpty && displayName != name,
      ),
      2,
    );
    return code == 0
        ? _cappedRosterText(ownTrimmed, maxProfileTitleLength)
        : code == 1
        ? _cappedRosterText(displayName, maxDisplayNameLength)
        : name;
  }

  String? get lookShape => _lookString('shape');
  String? get lookColor => _lookString('color');
  bool get pinned => look['pinned'] == true;
  String? get sectionId => _lookString('sectionId');
  String? get sectionName => _lookString('sectionName');

  /// Desktop's roster order key (`sortRosterBots`): the newer of the bot's
  /// creation time and its last message, in milliseconds.
  double get activity {
    final created = look['created'];
    return _kbDouble(
      () => rust_kb.rbActivityValue(
        created: created is num ? created.toDouble() : null,
        lastActive: lastActive,
      ),
    );
  }

  /// This row with [next] as its record (an edit shown before the next
  /// roster read confirms it).
  BotRosterProfile withLook(Map<String, dynamic> next) => BotRosterProfile(
    name: name,
    path: path,
    isDefault: isDefault,
    model: model,
    provider: provider,
    description: description,
    displayName: displayName,
    skillCount: skillCount,
    hasAvatar: hasAvatar,
    canonicalSessionId: canonicalSessionId,
    workerSessionId: workerSessionId,
    lastSessionPreview: lastSessionPreview,
    activityPreview: activityPreview,
    sessions: sessions,
    look: sanitizeLook(next),
    lookRevision: lookRevision,
    aresMeta: aresMeta,
    aresRevision: aresRevision,
    lastActive: lastActive,
  );

  /// This row with [next] as its Ares record (shown before the next roster
  /// read confirms it).
  BotRosterProfile withAresMeta(Map<String, dynamic> next) => BotRosterProfile(
    name: name,
    path: path,
    isDefault: isDefault,
    model: model,
    provider: provider,
    description: description,
    displayName: displayName,
    skillCount: skillCount,
    hasAvatar: hasAvatar,
    canonicalSessionId: canonicalSessionId,
    workerSessionId: workerSessionId,
    lastSessionPreview: lastSessionPreview,
    activityPreview: activityPreview,
    sessions: sessions,
    look: look,
    lookRevision: lookRevision,
    aresMeta: sanitizeAresMeta(next),
    aresRevision: aresRevision,
    lastActive: lastActive,
  );

  String? _lookString(String key) {
    final value = look[key];
    final trimmed = value is String ? value.trim() : null;
    final code = _kbCode(
      () => rust_kb.rkCleanCode(
        hasValue: value is String,
        trimmedEmpty: trimmed?.isEmpty ?? false,
      ),
      1,
    );
    return code == 1 ? _cappedRosterText(trimmed, maxProfileTitleLength) : null;
  }

  factory BotRosterProfile.fromJson(Map raw) {
    final name = raw['name'];
    if (_rwPlan(
          () => rust_kb.rb2RosterNameInvalid(
            isString: name is String,
            nonempty: name is String && name.isNotEmpty,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    // Identity cap: an oversize/control-char name fails like an empty
    // one; identities are never truncated.
    if (name is String &&
        (name.length > 400 ||
            _runesExceed(name, 200) ||
            name.runes.any((r) => r < 0x20 || r == 0x7f))) {
      _fail(WorkspaceFailure.invalid);
    }
    final path = raw['path'];
    final canonical = raw['canonical_session'];
    final lastSession = raw['last_session'];
    final worker = raw['worker_session'];
    final uiMeta = raw['ui_meta'];
    final bots = uiMeta is Map ? uiMeta['hermes-bots'] : null;
    final ares = uiMeta is Map ? uiMeta['ares'] : null;
    final revisions = raw['ui_meta_revisions'];
    // Same is-check deviation as BotRosterSession.tryFromJson: a
    // non-numeric last_active must not throw the whole roster away.
    double active(Object? session) {
      final value = session is Map ? session['last_active'] : null;
      return value is num && value.isFinite ? value.toDouble() : 0;
    }

    final lastActive = _kbDouble(
      () => rust_kb.rbLastActive(
        canonical: active(canonical),
        last: active(lastSession),
      ),
    );
    // Desktop's botActivitySession: the Bot Chat unless the last session is
    // newer.
    final pick = _kbCode(
      () => rust_kb.rbActivityPickCode(
        hasCanonical: canonical is Map,
        hasLast: lastSession is Map,
        canonicalActive: active(canonical),
        lastActive: active(lastSession),
      ),
      1,
    );
    final activity = pick == 0 ? canonical : lastSession;
    // A `[SILENT]` control reply is machinery, not a preview: normalize
    // it away at parse so Fleet rows and roster search never show or
    // match the token. '[SILENT] done' is ordinary text and stays.
    String? previewOf(Object? session) {
      final preview = session is Map ? session['preview'] : null;
      if (preview is! String || ngIsSilentText(preview)) return null;
      // Same trim+500-rune cap as BotRosterSession.preview: the
      // roster-level preview must not bloat memory/layout either. The
      // [SILENT] check above runs on the original text, before capping.
      final capped = _cappedRosterText(
        preview,
        BotRosterSession.maxPreviewLength,
      );
      return capped.isEmpty ? null : capped;
    }

    // Same is-check deviation as tryFromJson for the profile's own
    // scalar fields: these fields alone never throw; name/shape
    // validation above still fails the roster. Labels/prose are
    // trim+capped per-rune (see the max*Length constants).
    String text(Object? value, int maxLength) =>
        _cappedRosterText(value, maxLength);
    String? sessionIdOf(Object? session, List<String> keys) {
      if (session is! Map) return null;
      for (final key in keys) {
        final value = session[key];
        // Identity length precheck before any trim/copy.
        if (value is String && value.length <= 512) {
          final trimmed = value.trim();
          if (trimmed.isNotEmpty && !_runesExceed(trimmed, 200)) {
            return trimmed;
          }
        }
      }
      return null;
    }

    final rawSkillCount = raw['skill_count'];

    final sessionsById = <String, BotRosterSession>{};
    void addSession(BotRosterSession? candidate) {
      if (candidate == null) return;
      final existing = sessionsById[candidate.id];
      if (existing == null) {
        sessionsById[candidate.id] = candidate;
        return;
      }
      sessionsById[candidate.id] = BotRosterSession(
        id: existing.id,
        title: existing.title.isNotEmpty ? existing.title : candidate.title,
        preview: existing.preview.isNotEmpty
            ? existing.preview
            : candidate.preview,
        lastActive: existing.lastActive >= candidate.lastActive
            ? existing.lastActive
            : candidate.lastActive,
        isCanonical: existing.isCanonical || candidate.isCanonical,
        isWorker: existing.isWorker || candidate.isWorker,
      );
    }

    if (raw['sessions'] is List) {
      // Cap the scanned list (security deviation, see tryFromJson):
      // bounds sessions scanned per profile. Canonical/worker/last
      // below are still read.
      for (final item in (raw['sessions'] as List).take(
        BotRosterSession.maxSessionsPerProfile,
      )) {
        addSession(BotRosterSession.tryFromJson(item));
      }
    }
    addSession(BotRosterSession.tryFromJson(lastSession));
    addSession(BotRosterSession.tryFromJson(worker, isWorker: true));
    addSession(BotRosterSession.tryFromJson(canonical, isCanonical: true));
    return BotRosterProfile(
      name: name,
      path: _cappedRosterText(path, 1024),
      isDefault: raw['is_default'] == true,
      model: text(raw['model'], maxModelLength),
      provider: text(raw['provider'], maxProviderLength),
      description: text(raw['description'], maxDescriptionLength),
      // First non-blank string wins: a wrong-typed or blank
      // display_name falls through to the displayName alias.
      displayName: text(
        raw['display_name'] is String &&
                (raw['display_name'] as String).trim().isNotEmpty
            ? raw['display_name']
            : raw['displayName'],
        maxDisplayNameLength,
      ),
      skillCount: rawSkillCount is num && rawSkillCount.isFinite
          ? rawSkillCount.toInt().clamp(0, 100000)
          : 0,
      hasAvatar: raw['has_avatar'] == true,
      canonicalSessionId: sessionIdOf(canonical, ['id', 'resolved_id']),
      workerSessionId: sessionIdOf(worker, ['id']),
      lastSessionPreview: previewOf(lastSession),
      activityPreview: previewOf(activity),
      sessions: List<BotRosterSession>.unmodifiable(sessionsById.values),
      look: sanitizeLook(bots),
      lookRevision: () {
        final expected = revisions is! Map
            ? -1
            : switch (revisions['hermes-bots']) {
                final int n when n >= 0 => n,
                _ => 0,
              };
        final rustRevision = _kbCount(
          () => rust_kb.rbLookRevision(
            hasMap: revisions is Map,
            revision: revisions is Map && revisions['hermes-bots'] is int
                ? revisions['hermes-bots'] as int
                : null,
          ),
          expected,
          expected,
        );
        return rustRevision < 0 ? null : rustRevision;
      }(),
      aresMeta: sanitizeAresMeta(ares),
      aresRevision: revisions is Map
          ? switch (revisions['ares']) {
              final int n when n >= 0 => n,
              _ => 0,
            }
          : null,
      lastActive: lastActive,
    );
  }
}

/// The name Desktop's `displayName` (labels.ts) gives [bot] on a single
/// gateway: its Bot Mode title, else its profile display name, else
/// "Hermes" for an untitled default profile, else its id with `-`/`_` read
/// as spaces and each word capitalised.
String botDesktopDisplayName(BotRosterProfile bot) {
  final own = bot.look['title'];
  final ownTrimmed = own is String ? own.trim() : null;
  final ownNonempty = ownTrimmed != null && ownTrimmed.isNotEmpty;
  final displayTrimmed = bot.displayName.trim();
  final displayNonempty = !ownNonempty && displayTrimmed.isNotEmpty;
  final code = _kbCode(
    () => rust_kb.rbDesktopNameCode(
      hasOwn: own is String,
      ownTrimmedNonempty: ownNonempty,
      displayTrimmedNonempty: displayNonempty,
      nameIsDefault:
          !ownNonempty &&
          !displayNonempty &&
          bot.name.trim().toLowerCase() == 'default',
    ),
    3,
  );
  if (code == 0) {
    return _cappedRosterText(
      ownTrimmed,
      BotRosterProfile.maxProfileTitleLength,
    );
  }
  if (code == 1) {
    return _cappedRosterText(
      displayTrimmed,
      BotRosterProfile.maxDisplayNameLength,
    );
  }
  if (code == 2) return 'Hermes';
  return bot.name
      .replaceAll(RegExp(r'[-_]+'), ' ')
      .trim()
      .replaceAllMapped(RegExp(r'\b\w'), (match) => match[0]!.toUpperCase());
}

/// Desktop's `filterBots` (data.ts): [query], trimmed, lowercased and
/// without a leading `@`, matches a row by the title it shows (and Desktop's
/// spelling of it), its profile id, its @handle, its description and the
/// preview of its latest activity. The row's subtitle (model and provider)
/// and its last session's preview, which Ares shows, count too. Search
/// narrows the roster; it never re-ranks it.
List<BotRosterProfile> filterBotRoster(
  Iterable<BotRosterProfile> roster,
  String query,
) {
  final needle = query.trim().toLowerCase().replaceFirst(RegExp('^@'), '');
  if (needle.isEmpty) return roster.toList();
  bool matches(BotRosterProfile bot) {
    final texts = <String>[
      bot.title,
      botDesktopDisplayName(bot),
      bot.name,
      bot.handle,
      bot.displayName,
      if (bot.look['description'] case final String own)
        _cappedRosterText(own, BotRosterProfile.maxDescriptionLength),
      bot.description,
      ?bot.activityPreview,
      ?bot.lastSessionPreview,
      bot.model,
      bot.provider,
    ];
    final code = _kbCode(
      () => rust_kb.rbFilterMatchCode(
        matches: [
          for (final text in texts) text.toLowerCase().contains(needle),
        ],
      ),
      1,
    );
    return code == 1;
  }

  return [
    for (final bot in roster)
      if (matches(bot)) bot,
  ];
}

/// The profile id grammar (`hermes_constants.PROFILE_ID_RE`, mirrored by
/// Desktop's `PROFILE_ID_ARG_RE`).
final botProfileIdPattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

/// Desktop's `slugifyProfileName` (labels.ts at b7ee21c14e): the profile id
/// a typed bot name becomes. The name is NFC-normalised; each letter or
/// digit whose NFKD form, without its combining marks, is ASCII letters and
/// digits becomes those (`Résumé` → `resume`, `Ｂｏｔ２` → `bot2`, `ﬁ` →
/// `fi`); any other letter or digit becomes a `u<hex>` token of its NFC code
/// point (`小` → `u5c0f`); runs of `-` collapse; then Desktop's `slugify`
/// (lowercase, anything outside `a-z0-9_-` to `-`, no `-` at either end);
/// at most 64 characters, cut at a token boundary.
/// Rust slug plan failed or returned a malformed slug.
final class BotProfileSlugPlanError extends StateError {
  BotProfileSlugPlanError(super.message);
}

String botProfileSlug(String value) {
  // Rust port (`rust/src/api/slug.rs`, same Desktop grammar), Rust-only.
  // An unpaired surrogate cannot cross FFI; '!' is a separator in the
  // grammar exactly as the lone unit was.
  final units = value.codeUnits;
  final safe = <int>[];
  for (var i = 0; i < units.length; i++) {
    final u = units[i];
    if (u >= 0xd800 &&
        u <= 0xdbff &&
        i + 1 < units.length &&
        units[i + 1] >= 0xdc00 &&
        units[i + 1] <= 0xdfff) {
      safe.add(u);
      safe.add(units[++i]);
    } else if (u >= 0xd800 && u <= 0xdfff) {
      safe.add(0x21);
    } else {
      safe.add(u);
    }
  }
  final String slug;
  try {
    slug = rust_slug.botProfileSlug(value: String.fromCharCodes(safe));
  } catch (e) {
    throw BotProfileSlugPlanError('slug plan native failure: $e');
  }
  if (slug.length > 64 ||
      !RegExp(r'^[a-z0-9_-]*$').hasMatch(slug) ||
      slug.startsWith('-') ||
      slug.endsWith('-')) {
    throw BotProfileSlugPlanError('slug plan malformed');
  }
  return slug;
}

/// Desktop's `botProfileIdentity`: a name that is not plain ASCII cannot be
/// the profile id, so it becomes the title when the title is left empty.
({String slug, String title}) botProfileIdentity(String name, String title) {
  final entered = name.trim();
  final typed = title.trim();
  final code = _kbCode(
    () => rust_kb.rbIdentityCode(
      typedNonempty: typed.isNotEmpty,
      enteredNonprintable:
          typed.isEmpty && RegExp(r'[^\u0020-\u007e]').hasMatch(entered),
    ),
    2,
  );
  return (
    slug: botProfileSlug(entered),
    title: code == 0
        ? typed
        : code == 1
        ? entered
        : '',
  );
}

/// A Bot Mode profile request the gateway refused, in its own words (shown
/// inline in the form that sent it).
final class BotProfileRefusal extends WorkspaceException {
  const BotProfileRefusal(this.code, this.message)
    : super(WorkspaceFailure.unavailable);
  final int code;
  final String message;
}

/// `profiles.create`'s reply.
final class BotProfileCreated {
  const BotProfileCreated({required this.name, required this.warnings});
  final String name;
  final List<String> warnings;
}

/// One toggle in the profile editor's Skills, Toolsets or MCP list.
final class BotProfileToggle {
  const BotProfileToggle({
    required this.name,
    required this.enabled,
    this.label = '',
    this.detail = '',
  });
  final String name;
  final bool enabled;
  final String label;
  final String detail;
  BotProfileToggle withEnabled(bool on) =>
      BotProfileToggle(name: name, enabled: on, label: label, detail: detail);
}

/// `profiles.describe`: what Edit Profile's Advanced section shows.
final class BotProfileDescription {
  const BotProfileDescription({
    required this.description,
    required this.soul,
    required this.provider,
    required this.model,
    required this.skills,
    required this.toolsets,
    required this.mcpServers,
  });
  final String description;
  final String soul;
  final String provider;
  final String model;
  final List<BotProfileToggle> skills;
  final List<BotProfileToggle> toolsets;
  final List<BotProfileToggle> mcpServers;

  factory BotProfileDescription.fromJson(Map raw) {
    List<BotProfileToggle> toggles(Object? list, String label, String detail) =>
        [
          if (list is List)
            for (final item in list)
              if (item is Map && item['name'] is String)
                BotProfileToggle(
                  name: item['name'] as String,
                  enabled: item['enabled'] == true,
                  label: item[label] is String ? item[label] as String : '',
                  detail: item[detail] is String ? item[detail] as String : '',
                ),
        ];
    final model = raw['model'];
    return BotProfileDescription(
      description: _rwStr(raw['description']) ?? '',
      soul: _rwStr(raw['soul']) ?? '',
      provider: model is Map ? _rwStr(model['provider']) ?? '' : '',
      model: model is Map ? _rwStr(model['default']) ?? '' : '',
      skills: toggles(raw['skills'], 'name', ''),
      toolsets: toggles(raw['toolsets'], 'label', 'description'),
      mcpServers: toggles(raw['mcp_servers'], 'name', 'transport'),
    );
  }
}

/// `profiles.configure`'s reply: per-section results, and the expensive or
/// data-policy model gate (`confirm_required`, nothing written).
final class BotProfileConfigured {
  const BotProfileConfigured({
    required this.applied,
    this.confirmMessage,
    this.uiMetaConflict = false,
  });
  final Map<String, bool> applied;
  final String? confirmMessage;
  final bool uiMetaConflict;
  bool get confirmRequired => confirmMessage != null;
  List<String> get failed {
    final keys = applied.keys.toList();
    final plan = _kbIndices(
      () => rust_kb.rbFailedPlan(applied: applied.values.toList()),
      keys.length,
    );
    return [for (final i in plan) keys[i]];
  }

  factory BotProfileConfigured.fromJson(Map raw) {
    final applied = raw['applied'];
    final configuredCode = _kbCode(
      () => rust_kb.rbConfiguredCode(
        confirmRequired: raw['confirm_required'] == true,
        appliedIsMap: applied is Map,
        conflictsIsMap: applied is Map && applied['ui_meta_conflicts'] is Map,
      ),
      3,
    );
    return BotProfileConfigured(
      applied: {
        if (applied is Map)
          for (final e in applied.entries)
            if (e.value is bool) '${e.key}': e.value as bool,
      },
      confirmMessage: configuredCode ~/ 2 == 1
          ? (_rwStr(raw['confirm_message']) ?? '')
          : null,
      uiMetaConflict: configuredCode % 2 == 1,
    );
  }
}

/// Keys that must never ride `ui_meta['hermes-bots']` on either side
/// of a save: image/pet payloads and the chat record are not look
/// fields, whether they arrive in the caller's patch or sit in the
/// stored base record read back from the gateway.
const botLookForbiddenKeys = {'image', 'pet', 'chat'};

bool _metaValueEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.entries.every(
          (e) => b.containsKey(e.key) && _metaValueEquals(e.value, b[e.key]),
        );
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        [
          for (var i = 0; i < a.length; i++) _metaValueEquals(a[i], b[i]),
        ].every((v) => v);
  }
  return a == b;
}

/// Sanitizes a save patch. [ok] is false when an intended field
/// (anything except forbidden keys and [remove] keys) does not
/// survive sanitizing unchanged -- oversize, invalid, or evicted by
/// the entry/budget caps. The caller must then fail the save with
/// zero configure calls instead of silently persisting a partial
/// patch. Explicit null is an intended clearing write and survives.
({Map<String, dynamic> fields, bool ok}) botLookPatchFields(
  Map<String, dynamic> patch, {
  Set<String> remove = const {},
}) {
  final fields = Map<String, dynamic>.from(BotRosterProfile.sanitizeLook(patch))
    ..removeWhere((key, _) => botLookForbiddenKeys.contains(key));
  for (final entry in patch.entries) {
    if (botLookForbiddenKeys.contains(entry.key) ||
        remove.contains(entry.key)) {
      continue;
    }
    if (!fields.containsKey(entry.key) ||
        !_metaValueEquals(fields[entry.key], entry.value)) {
      return (fields: fields, ok: false);
    }
  }
  return (fields: fields, ok: true);
}

/// Merges sanitized [fields] over the stored [base] record and
/// re-sanitizes. Returns null when the merged sanitizing evicts or
/// alters an intended field (entry/budget caps): the save must fail
/// rather than configure a record missing what the user just set.
/// Forbidden keys are stripped from the base AND from [fields]
/// (a caller bypassing botLookPatchFields must not smuggle an
/// image/pet/chat record through the merge); explicit-null
/// fields stay present as null.
Map<String, dynamic>? botLookMergedRecord(
  Map<String, dynamic> base,
  Map<String, dynamic> fields, {
  Set<String> remove = const {},
}) {
  final cleanBase = Map<String, dynamic>.from(base)
    ..removeWhere((key, _) => botLookForbiddenKeys.contains(key));
  final cleanFields = Map<String, dynamic>.from(fields)
    ..removeWhere((key, _) => botLookForbiddenKeys.contains(key));
  final merged = Map<String, dynamic>.from(
    BotRosterProfile.sanitizeLook({...cleanBase, ...cleanFields}),
  )..removeWhere((key, _) => remove.contains(key));
  for (final entry in cleanFields.entries) {
    if (remove.contains(entry.key)) continue;
    if (!merged.containsKey(entry.key) ||
        !_metaValueEquals(merged[entry.key], entry.value)) {
      return null;
    }
  }
  return merged;
}

/// How a look save ended (Desktop's `serverOutcome`).
enum BotLookSave { persisted, failed, unsupported }

final class BotRoster {
  /// Cap for gateway-supplied roster size (security deviation from the
  /// verbatim Ares v5.5.2 port; same domain precedent as
  /// maxMentionRosterNames=256): a hostile/broken gateway must not make
  /// roster parsing/retention unbounded. First 256 in roster order win;
  /// the tail is not parsed at all. Accepted residual: a valid profile
  /// in the tail (even `default`) is absent from UI/find(), and a
  /// duplicate name in the tail stays hidden.
  static const maxProfiles = 256;

  /// install_id is an identity compared for equality: oversize is
  /// rejected to null, never truncated (truncation could make two
  /// distinct installs compare equal).
  static const maxInstallIdLength = 200;

  const BotRoster({
    required this.profiles,
    required this.botModeProtocol,
    required this.installId,
  });

  final List<BotRosterProfile> profiles;

  /// When true the gateway injects the teammate-messaging protocol itself;
  /// clients must NOT re-append the protocol to SOUL.md.
  final bool botModeProtocol;
  final String? installId;

  BotRosterProfile? find(String? name) =>
      name == null ? null : profiles.where((p) => p.name == name).singleOrNull;

  factory BotRoster.fromJson(Map raw) {
    final rawProfiles = raw['profiles'];
    if (_rwPlan(
          () => rust_kb.rb2ProfilesListInvalid(
            isList: rawProfiles is List,
            count: rawProfiles is List ? rawProfiles.length : 0,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    return BotRoster(
      profiles: List.unmodifiable(
        rawProfiles.take(maxProfiles).map((item) {
          if (_rwPlan(
                () => rust_kb.rb2ProfileRowInvalid(
                  isMap: item is Map,
                  isList: item is List,
                ),
                1,
              ) ==
              1) {
            _fail(WorkspaceFailure.invalid);
          }
          return BotRosterProfile.fromJson(item);
        }),
      ),
      botModeProtocol: raw['bot_mode_protocol'] == true,
      // A wrong-typed or oversize install_id degrades to null
      // (unknown install) rather than failing the roster on this field
      // alone; it is never truncated (see maxInstallIdLength). Padding
      // whitespace is rejected: the id is taken verbatim or not at all.
      installId: switch (raw['install_id']) {
        final String id
            when id.isNotEmpty &&
                id.length <= maxInstallIdLength * 2 &&
                id == id.trim() &&
                !_runesExceed(id, maxInstallIdLength) =>
          id,
        _ => null,
      },
    );
  }
}

/// One canonical Bot Chat resolution. [minted] says the chat was just created
/// by this call; [find] says an existing chat was adopted.
final class CanonicalChat {
  const CanonicalChat({
    required this.profile,
    required this.sessionId,
    required this.title,
    required this.minted,
  });

  final String profile;
  final String sessionId;
  final String title;
  final bool minted;
}

final class RoutineJob {
  const RoutineJob({
    required this.jobId,
    required this.name,
    this.schedule = '',
    this.nextRunAt,
    this.lastRunAt,
    this.lastStatus = '',
    this.lastError,
    this.enabled = true,
    this.state = '',
    this.repeat,
    this.promptPreview = '',
    this.deliver = '',
  });

  final String jobId;
  final String name;
  final String schedule;
  final String? nextRunAt;
  final String? lastRunAt;
  final String lastStatus;
  final String? lastError;
  final bool enabled;
  final String state;

  /// The gateway's own wording of the run limit (`cron/job_args.py`
  /// `_repeat_display`): `forever`, `once`, `3 times` or `1/3`. A string on
  /// the wire, never a count.
  final String? repeat;
  final String promptPreview;
  final String deliver;

  /// `[bot:<name>] <title>` → (bot, title). Untagged jobs keep an empty bot.
  static ({String bot, String title}) splitTags(String rawName) {
    final match = RegExp(
      r'^\[bot:([a-z0-9][a-z0-9_-]*)\]\s*(.*)$',
      caseSensitive: false,
    ).firstMatch(rawName.trim());
    if (match == null) return (bot: '', title: rawName.trim());
    return (bot: match.group(1)!.toLowerCase(), title: match.group(2)!.trim());
  }

  String get title => splitTags(name).title;

  String get bot => splitTags(name).bot;

  bool get isLegacyDelegated {
    final prefix = promptPreview.startsWith(
      'You are running the scheduled routine "',
    );
    final code = _kbCode(
      () => rust_kb.rbLegacyCode(
        prefixMatches: prefix,
        botNonempty: prefix && bot.isNotEmpty,
      ),
      1,
    );
    return code == 1;
  }

  factory RoutineJob.fromJson(Map raw) {
    final name = raw['name'];
    if (_rwPlan(
          () => rust_kb.rb2RoutineNameInvalid(
            isString: name is String,
            nonempty: name is String && name.isNotEmpty,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    final jobId = raw['job_id'] ?? raw['id'] ?? raw['name'];
    final repeatRaw = raw['repeat'];
    final String? repeat;
    if (repeatRaw is String) {
      final trimmed = repeatRaw.trim();
      final code = _kbCode(
        () =>
            rust_kb.rkCleanCode(hasValue: true, trimmedEmpty: trimmed.isEmpty),
        1,
      );
      repeat = code == 1 ? trimmed : null;
    } else if (repeatRaw is num) {
      repeat = '$repeatRaw';
    } else {
      repeat = null;
    }
    return RoutineJob(
      jobId: jobId is String && jobId.isNotEmpty ? jobId : name,
      name: name,
      schedule: _rwStr(raw['schedule']) ?? '',
      nextRunAt: _rwStr(raw['next_run_at']),
      lastRunAt: _rwStr(raw['last_run_at']),
      lastStatus: _rwStr(raw['last_status']) ?? '',
      lastError: _rwStr(raw['last_error']),
      enabled: () {
        final code = _kbCode(
          () => rust_kb.rbRoutineEnabledCode(
            enabledIsFalse: raw['enabled'] == false,
            stateIsPaused: raw['state'] == 'paused',
          ),
          1,
        );
        return code == 1;
      }(),
      state: _rwStr(raw['state']) ?? '',
      repeat: repeat,
      promptPreview:
          _rwStr(raw['prompt_preview']) ?? _rwStr(raw['prompt']) ?? '',
      deliver: _rwStr(raw['deliver']) ?? '',
    );
  }
}

final class RoomMember {
  const RoomMember({
    required this.memberId,
    required this.profile,
    this.handle = '',
    this.displayName = '',
    this.target,
  });

  final String memberId;
  final String profile;
  final String handle;
  final String displayName;
  final Map<String, dynamic>? target;

  String get title => displayName.isNotEmpty
      ? displayName
      : (handle.isNotEmpty ? handle : profile);

  factory RoomMember.fromJson(Map raw) {
    final profile = raw['profile'];
    if (_rwPlan(
          () => rust_kb.rb2RoutineProfileInvalid(
            isString: profile is String,
            nonempty: profile is String && profile.isNotEmpty,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    // F3 (integrate30): member_id joins by exact non-empty String id. A
    // present non-String or empty member_id fails closed; only an absent/null
    // member_id uses the validated profile id (never a display name).
    final rawMemberId = raw['member_id'];
    if (rawMemberId != null &&
        _rwPlan(
              () => rust_kb.rb2RoutineProfileInvalid(
                isString: rawMemberId is String,
                nonempty: rawMemberId is String && rawMemberId.isNotEmpty,
              ),
              1,
            ) ==
            1) {
      _fail(WorkspaceFailure.invalid);
    }
    final memberId = rawMemberId is String ? rawMemberId : profile as String;
    return RoomMember(
      memberId: memberId,
      profile: profile,
      handle: _rwStr(raw['handle']) ?? '',
      displayName: _rwStr(raw['display_name']) ?? '',
      target: _memberTarget(raw['target']),
    );
  }

  /// A bare profile name (an older room) is that profile's local target.
  static Map<String, dynamic>? _memberTarget(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (_rwPlan(
          () => rust_kb.rb2RawStringGate(
            isString: raw is String,
            nonempty: raw is String && raw.isNotEmpty,
          ),
          1,
        ) ==
        1) {
      return {'kind': 'local', 'profile': raw};
    }
    return null;
  }
}

final class RoomCapabilities {
  const RoomCapabilities({
    required this.protocolVersion,
    required this.driver,
    required this.persistentProcess,
    required this.authorityGatewayId,
    required this.roomLink,
    required this.features,
    required this.methods,
    required this.maxLogLimit,
    required this.seatableProfiles,
  });

  final int protocolVersion;
  final bool driver;
  final bool persistentProcess;
  final String authorityGatewayId;
  final Map<String, dynamic> roomLink;
  final List<String> features;
  final List<String> methods;
  final int maxLogLimit;
  final List<String>? seatableProfiles;

  bool supports(String method) => methods.contains(method);

  factory RoomCapabilities.fromJson(Map raw) {
    if (_rwPlan(
          () => rust_kb.rb2ProtocolVersionInvalid(
            isInt: raw['protocol_version'] is int,
            isNum: raw['protocol_version'] is num,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    return RoomCapabilities(
      protocolVersion: raw['protocol_version'] as int,
      driver: raw['driver'] == true,
      persistentProcess: raw['persistent_process'] == true,
      authorityGatewayId: _rwStr(raw['authority_gateway_id']) ?? '',
      roomLink: raw['room_link'] is Map
          ? Map<String, dynamic>.from(raw['room_link'])
          : const {},
      features: (raw['features'] is List ? raw['features'] as List : const [])
          .whereType<String>()
          .toList(),
      methods: (raw['methods'] is List ? raw['methods'] as List : const [])
          .whereType<String>()
          .toList(),
      maxLogLimit: _kbCount(
        () => rust_kb.rbMaxLog(value: _rwInt(raw['max_log_limit'])),
        _rwInt(raw['max_log_limit']) ?? 500,
        _rwInt(raw['max_log_limit']) ?? 500,
      ),
      seatableProfiles: raw['seatable_profiles'] is List
          ? (raw['seatable_profiles'] as List).whereType<String>().toList()
          : null,
    );
  }
}

final class RoomSummary {
  const RoomSummary({
    required this.roomId,
    required this.name,
    this.members = const [],
    this.authorityGatewayId = '',
    this.revision = 0,
    this.createdAt,
    this.updatedAt,
    this.disbandedAt,
    this.latestSeq,
    this.adopted = false,
  });

  final String roomId;
  final String name;
  final List<RoomMember> members;
  final String authorityGatewayId;
  final int revision;
  final double? createdAt;
  final double? updatedAt;
  final double? disbandedAt;
  final int? latestSeq;
  final bool adopted;

  bool get disbanded => disbandedAt != null;

  factory RoomSummary.fromJson(Map raw) {
    final roomId = raw['room_id'];
    if (_rwPlan(
          () => rust_kb.rb2RoomIdInvalid(
            isString: roomId is String,
            nonempty: roomId is String && roomId.isNotEmpty,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    final rawMembers = raw['members'];
    if (rawMembers != null && rawMembers is! List) {
      _fail(WorkspaceFailure.invalid);
    }
    final members = <RoomMember>[];
    for (final m in rawMembers is List ? rawMembers : const []) {
      // F3: a malformed sibling member row fails closed instead of being
      // silently dropped.
      if (m is! Map) _fail(WorkspaceFailure.invalid);
      members.add(RoomMember.fromJson(m));
    }
    return RoomSummary(
      roomId: roomId,
      name: _rwStr(raw['name']) ?? roomId,
      members: members,
      authorityGatewayId: _rwStr(raw['authority_gateway_id']) ?? '',
      revision: _rwInt(raw['revision']) ?? 0,
      createdAt:
          (raw['created_at'] is num && (raw['created_at'] as num).isFinite
          ? (raw['created_at'] as num).toDouble()
          : null),
      updatedAt:
          (raw['updated_at'] is num && (raw['updated_at'] as num).isFinite
          ? (raw['updated_at'] as num).toDouble()
          : null),
      disbandedAt:
          (raw['disbanded_at'] is num && (raw['disbanded_at'] as num).isFinite
          ? (raw['disbanded_at'] as num).toDouble()
          : null),
      latestSeq: _rwInt(raw['latest_seq']),
      adopted: raw['adopted'] == true,
    );
  }
}

final class RoomDriverStatus {
  const RoomDriverStatus({
    this.running = false,
    this.working = false,
    this.blocked = false,
    this.counts = const {},
    this.lastError,
  });

  final bool running;
  final bool working;
  final bool blocked;
  final Map<String, int> counts;
  final String? lastError;

  factory RoomDriverStatus.fromJson(Map raw) {
    final counts = <String, int>{};
    final rawCounts = raw['counts'];
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        // Integrate40: drop fractional/negative/absurd counts per-entry.
        final n = _rwInt(entry.value);
        if (entry.key is String && n != null) {
          counts[entry.key as String] = n;
        }
      }
    }
    return RoomDriverStatus(
      running: raw['running'] == true,
      working: raw['working'] == true,
      blocked: raw['blocked'] == true,
      counts: Map.unmodifiable(counts),
      lastError: _rwStr(raw['last_error']),
    );
  }
}

final class RoomContext {
  const RoomContext({
    this.purpose = '',
    this.notes = '',
    this.routing = 'everyone',
    this.leadMemberId = '',
  });

  final String purpose;
  final String notes;
  final String routing;
  final String leadMemberId;

  factory RoomContext.fromJson(Map raw) => RoomContext(
    purpose: _rwStr(raw['purpose']) ?? '',
    notes: _rwStr(raw['notes']) ?? '',
    routing: _rwStr(raw['routing']) ?? 'everyone',
    leadMemberId: _rwStr(raw['lead_member_id']) ?? '',
  );
}

final class RoomReadResult {
  const RoomReadResult({
    required this.room,
    this.driverStatus,
    this.context,
    this.changeEvents,
  });

  final RoomSummary room;
  final RoomDriverStatus? driverStatus;
  final RoomContext? context;
  final bool? changeEvents;

  factory RoomReadResult.fromJson(Map raw) {
    final room = raw['room'];
    if (_rwPlan(
          () =>
              rust_kb.rb2RoomInvalid(isMap: room is Map, isList: room is List),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    return RoomReadResult(
      room: RoomSummary.fromJson(room),
      driverStatus: raw['driver_status'] is Map
          ? RoomDriverStatus.fromJson(raw['driver_status'] as Map)
          : null,
      context: raw['context'] is Map
          ? RoomContext.fromJson(raw['context'] as Map)
          : null,
      changeEvents: raw['change_events'] is bool
          ? raw['change_events'] as bool
          : null,
    );
  }
}

final class RoomSendResult {
  const RoomSendResult({
    required this.clientEventId,
    required this.accepted,
    this.driverStarted,
  });

  final String? clientEventId;
  final bool accepted;
  final bool? driverStarted;

  factory RoomSendResult.fromJson(Map raw) => RoomSendResult(
    clientEventId: _rwStr(raw['client_event_id']),
    accepted: () {
      final code = _kbCode(
        () => rust_kb.rbSendAcceptedCode(
          acceptedIsFalse: raw['accepted'] == false,
        ),
        1,
      );
      return code == 1;
    }(),
    driverStarted: raw['driver_started'] is bool
        ? raw['driver_started'] as bool
        : null,
  );
}

final class RoomLogEvent {
  const RoomLogEvent({
    required this.seq,
    required this.eventId,
    required this.kind,
    this.actor = '',
  });

  final int seq;
  final String eventId;
  final String kind;
  final String actor;

  factory RoomLogEvent.fromJson(Map raw) => RoomLogEvent(
    seq: _rwInt(raw['seq']) ?? 0,
    eventId: _rwStr(raw['event_id']) ?? '',
    kind: _rwStr(raw['kind']) ?? '',
    actor: raw['actor'] is Map
        ? _rwStr(raw['actor']['id']) ?? ''
        : _rwStr(raw['actor']) ?? '',
  );
}

final class RoomLog {
  const RoomLog({
    required this.events,
    required this.cursor,
    required this.latestSeq,
    required this.hasMore,
  });

  final List<RoomLogEvent> events;
  final int cursor;
  final int latestSeq;
  final bool hasMore;

  factory RoomLog.fromJson(Map raw) {
    final events = raw['events'];
    if (_rwPlan(
          () => rust_kb.rb2EventsListInvalid(
            isList: events is List,
            count: events is List ? events.length : 0,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    return RoomLog(
      events: List.unmodifiable(
        events.whereType<Map>().map(RoomLogEvent.fromJson).toList(),
      ),
      cursor: _rwInt(raw['cursor']) ?? 0,
      latestSeq: _rwInt(raw['latest_seq']) ?? 0,
      hasMore: raw['has_more'] == true,
    );
  }
}

final class DisplayLease {
  const DisplayLease({
    required this.holder,
    required this.viewerHash,
    required this.since,
    required this.epoch,
    required this.reason,
  });

  final String holder; // 'agent' | 'human'
  final String? viewerHash;
  final double since;
  final int epoch;
  final String reason;

  bool get isAgent {
    final code = _kbCode(
      () => rust_kb.rbLeaseHolderCode(
        isAgent: holder == 'agent',
        isHuman: holder == 'human',
      ),
      2,
    );
    return code == 1;
  }

  factory DisplayLease.fromJson(Map raw) {
    final holder = raw['holder'];
    final holderCode = holder is String
        ? _kbCode(
            () => rust_kb.rbLeaseHolderCode(
              isAgent: holder == 'agent',
              isHuman: holder == 'human',
            ),
            2,
          )
        : null;
    if (holder is! String || holderCode == 2) {
      _fail(WorkspaceFailure.invalid);
    }
    return DisplayLease(
      holder: holder,
      viewerHash: _rwStr(raw['viewer_hash']),
      since:
          (raw['since'] is num && (raw['since'] as num).isFinite
              ? (raw['since'] as num).toDouble()
              : null) ??
          0.0,
      epoch: _rwInt(raw['epoch']) ?? 0,
      reason: _rwStr(raw['reason']) ?? '',
    );
  }

  static DisplayLease agent() => const DisplayLease(
    holder: 'agent',
    viewerHash: null,
    since: 0,
    epoch: 0,
    reason: '',
  );
}

final class DisplayStatus {
  const DisplayStatus({
    required this.profile,
    required this.supported,
    required this.installed,
    required this.missing,
    required this.running,
    this.pid,
    this.geometry = '',
    this.placement = 'gateway',
    this.blocker,
    this.memoryAvailableMb,
    this.memoryLimitMb,
    this.imageSwitch,
    required this.lease,
    this.profileKey,
  });

  final String profile;
  final bool supported;
  final bool installed;
  final List<String> missing;
  final bool running;
  final int? pid;
  final String geometry;
  final String placement;
  final String? blocker;
  final int? memoryAvailableMb;
  final int? memoryLimitMb;
  final Map<String, dynamic>? imageSwitch;
  final DisplayLease lease;
  final String? profileKey;

  factory DisplayStatus.fromJson(Map raw) {
    final missing = raw['missing'];
    return DisplayStatus(
      profile: _rwStr(raw['profile']) ?? '',
      supported: raw['supported'] == true,
      installed: raw['installed'] == true,
      missing: missing is List
          ? List<String>.from(missing.whereType<String>())
          : const [],
      running: raw['running'] == true,
      pid: _rwInt(raw['pid']),
      geometry: _rwStr(raw['geometry']) ?? '',
      placement: _rwStr(raw['placement']) ?? 'gateway',
      blocker: _rwStr(raw['blocker']),
      memoryAvailableMb: _rwInt(raw['memory_available_mb']),
      memoryLimitMb: _rwInt(raw['memory_limit_mb']),
      imageSwitch: raw['image_switch'] is Map
          ? Map<String, dynamic>.from(raw['image_switch'] as Map)
          : null,
      lease: raw['lease'] is Map
          ? DisplayLease.fromJson(raw['lease'] as Map)
          : DisplayLease.agent(),
      profileKey: _rwStr(raw['profile_key']),
    );
  }
}

final class DisplayObserveResult {
  const DisplayObserveResult({
    required this.status,
    required this.ticket,
    required this.path,
    required this.viewerId,
  });

  final DisplayStatus status;
  final String ticket;
  final String path;
  final String viewerId;

  factory DisplayObserveResult.fromJson(Map raw) {
    return DisplayObserveResult(
      status: DisplayStatus.fromJson(raw),
      ticket: _rwStr(raw['ticket']) ?? '',
      path: _rwStr(raw['path']) ?? '/api/display/ws',
      viewerId: _rwStr(raw['viewer_id']) ?? '',
    );
  }
}

/// The gateway asking for the sudo password of a Bot Desktop install
/// (`tui_gateway/methods_display.py`, server→client request). Answered once.
final class DisplayInstallSudoRequest {
  DisplayInstallSudoRequest._(this._request);
  final GatewayServerRequest _request;

  String get id => _request.id;

  /// Sends [password] as this request's response and nowhere else.
  bool answer(String password) => _request.respond({'value': password});

  /// The empty answer the gateway reads as "skipped": the install goes on
  /// without sudo and ends with the command to run by hand.
  bool skip() => _request.respond(const {'value': ''});
}

final class DisplayThumbnail {
  const DisplayThumbnail({this.dataUrl, this.suppressed, this.bytes});

  /// The frame as the gateway sends it: a `data:image/jpeg;base64,...` URL.
  final String? dataUrl;
  final String? suppressed;

  /// The image decoded from [dataUrl], or null when there is no frame or it
  /// is not a bounded image. A `data:` URL is decoded here; no HTTP client
  /// can fetch one (dart:io refuses a URI without a host).
  final Uint8List? bytes;

  /// A thumbnail is a small JPEG; anything past this is not one.
  static const maxBytes = 4 * 1024 * 1024;

  static Uint8List? decode(String? dataUrl) {
    final gate = _kbCode(
      () => rust_kb.rbThumbnailGateCode(
        hasDataUrl: dataUrl != null,
        startsWithDataImage: dataUrl?.startsWith('data:image/') ?? false,
        lenUtf16: dataUrl?.length ?? 0,
        maxBytes: maxBytes,
      ),
      1,
    );
    if (gate == 0) return null;
    if (dataUrl == null ||
        !dataUrl.startsWith('data:image/') ||
        // base64 carries 3 bytes in 4 characters.
        dataUrl.length > maxBytes ~/ 3 * 4 + 128) {
      return null;
    }
    try {
      final data = UriData.parse(dataUrl);
      if (_rwPlan(
            () => rust_kb.rb2MimeImageGate(
              isImage: data.mimeType.startsWith('image/'),
              mimeNonempty: data.mimeType.isNotEmpty,
            ),
            1,
          ) ==
          1) {
        return null;
      }
      final bytes = data.contentAsBytes();
      final bytesGate = _kbCode(
        () =>
            rust_kb.rbThumbnailBytesGate(len: bytes.length, maxBytes: maxBytes),
        1,
      );
      return bytesGate == 1 ? bytes : null;
    } on FormatException {
      return null;
    }
  }

  factory DisplayThumbnail.fromJson(Map raw) {
    final dataUrl = _rwStr(raw['data_url']);
    return DisplayThumbnail(
      dataUrl: dataUrl,
      suppressed: _rwStr(raw['suppressed']),
      bytes: decode(dataUrl),
    );
  }
}

int _botRpcErrorCode(Object? error) {
  final rawCode = error is Map ? error['code'] : null;
  final int? code = rawCode is int
      ? rawCode
      : rawCode is double &&
            rawCode.isFinite &&
            rawCode == rawCode.truncateToDouble()
      ? rawCode.toInt()
      : null;
  return _kbCode(() => rust_kb.rbRpcErrorCode(code: code), 2);
}

extension WorkspaceBots on WorkspaceTarget {
  /// Launch-home scoped JSON-RPC call (no `profile` param). Refusals are mapped
  /// through the same fences as workspace calls.
  Future<Map<String, dynamic>> _rpcLaunch(
    String method,
    Map<String, dynamic> params,
  ) => _guard(checkCurrent, () async {
    checkCurrent();
    final response = await _socket.send(method, params, includeProfile: false);
    checkCurrent();
    final error = response['error'];
    if (error != null) {
      final mapped = _botRpcErrorCode(error);
      _fail(
        mapped == 0
            ? WorkspaceFailure.unsupported
            : mapped == 1
            ? WorkspaceFailure.denied
            : WorkspaceFailure.unavailable,
      );
    }
    final result = response['result'];
    if (result is! Map<String, dynamic>) _fail(WorkspaceFailure.invalid);
    return result;
  });

  /// Target-profile scoped JSON-RPC call (profile param rewritten to the bot).
  Future<Map<String, dynamic>> _rpcBot(
    String? profile,
    String method,
    Map<String, dynamic> params,
  ) => _guard(checkCurrent, () async {
    checkCurrent();
    final response = await _socket.send(method, {
      ...params,
      'profile': ?profile,
    }, includeProfile: false);
    checkCurrent();
    final error = response['error'];
    if (error != null) {
      final mapped = _botRpcErrorCode(error);
      _fail(
        mapped == 0
            ? WorkspaceFailure.unsupported
            : mapped == 1
            ? WorkspaceFailure.denied
            : WorkspaceFailure.unavailable,
      );
    }
    final result = response['result'];
    if (result is! Map<String, dynamic>) _fail(WorkspaceFailure.invalid);
    return result;
  });

  // ── Roster ─────────────────────────────────────────────────────────────

  Future<BotRoster> botRoster({bool includeSessions = true}) async {
    final raw = await _rpcLaunch('profiles.list', {
      'include_sessions': includeSessions,
    });
    return BotRoster.fromJson(raw);
  }

  // ── Profiles (New Bot, Edit Profile) ────────────────────────────────────

  /// A `profiles.*` call (`tui_gateway/methods_profiles.py`): launch-scoped
  /// like `profiles.list`, the profile named by `name`. A refusal keeps the
  /// gateway's own message so the form can show it inline.
  Future<Map<String, dynamic>> _rpcProfile(
    String method,
    Map<String, dynamic> params,
  ) => _guard(checkCurrent, () async {
    checkCurrent();
    final response = await _socket.send(method, params, includeProfile: false);
    checkCurrent();
    final error = response['error'];
    if (error != null) {
      final code = error is Map ? error['code'] : null;
      final message = error is Map ? error['message'] : null;
      final otherCode =
          code is int && code != -32601 && code != 401 && code != 403;
      final errorCode = _kbCode(
        () => rust_kb.rbProfileErrorCode(
          code: code is int ? code : null,
          messageTrimmedNonempty:
              otherCode && message is String && message.trim().isNotEmpty,
        ),
        3,
      );
      if (errorCode == 0) _fail(WorkspaceFailure.unsupported);
      if (errorCode == 1) _fail(WorkspaceFailure.denied);
      if (errorCode == 2 && code is int && message is String) {
        throw BotProfileRefusal(code, message.trim());
      }
      _fail(WorkspaceFailure.unavailable);
    }
    final result = response['result'];
    if (result is! Map<String, dynamic>) _fail(WorkspaceFailure.invalid);
    return result;
  });

  /// `profiles.create`, as Desktop's New Bot sends it (create-dialog.tsx):
  /// [cloneFrom] null starts a fresh profile; [shareAuth] keeps one login
  /// pool with the default profile.
  Future<BotProfileCreated> botProfileCreate({
    required String name,
    String description = '',
    String? cloneFrom,
    bool noSkills = false,
    bool shareAuth = true,
    String? soul,
    String model = '',
    String provider = '',
  }) async {
    final modelCode = _kbCode(
      () => rust_kb.rbCreateModelCode(
        modelTrimmedNonempty: model.trim().isNotEmpty,
        providerTrimmedNonempty: provider.trim().isNotEmpty,
      ),
      1,
    );
    final raw = await _rpcProfile('profiles.create', {
      'name': name,
      'description': description,
      'clone_from': cloneFrom,
      'no_skills': noSkills,
      'share_auth': shareAuth,
      'soul': ?soul,
      if (modelCode == 1) ...{
        'model': model.trim(),
        'provider': provider.trim(),
      },
    });
    final warnings = raw['warnings'];
    return BotProfileCreated(
      name: _rwStr(raw['name']) ?? name,
      warnings: [
        if (warnings is List)
          for (final w in warnings)
            if (w is String) w,
      ],
    );
  }

  Future<BotProfileDescription> botProfileDescribe(String name) async =>
      BotProfileDescription.fromJson(
        await _rpcProfile('profiles.describe', {'name': name}),
      );

  /// `profiles.configure`: each section is independent and only the ones
  /// given are written; the lists replace what the profile had.
  Future<BotProfileConfigured> botProfileConfigure(
    String name, {
    Map<String, dynamic>? uiMeta,
    Map<String, int>? expectedRevisions,
    String? description,
    String? soul,
    String? model,
    String? provider,
    bool confirmExpensiveModel = false,
    List<String>? disabledSkills,
    List<String>? enabledToolsets,
    List<String>? enabledMcpServers,
  }) async => BotProfileConfigured.fromJson(
    await _rpcProfile('profiles.configure', {
      'name': name,
      'ui_meta': ?uiMeta,
      'ui_meta_expected_revisions': ?expectedRevisions,
      'description': ?description,
      'soul': ?soul,
      'model': ?model,
      'provider': ?provider,
      if (confirmExpensiveModel) 'confirm_expensive_model': true,
      'disabled_skills': ?disabledSkills,
      'enabled_toolsets': ?enabledToolsets,
      'enabled_mcp_servers': ?enabledMcpServers,
    }),
  );

  /// Stores (or with null, clears) the bot's avatar in the profile's asset
  /// store (`profiles.set_asset`, PNG/JPEG/WebP up to 2 MB).
  Future<void> botProfileSetAvatar(String name, String? dataUrl) =>
      _rpcProfile('profiles.set_asset', {
        'name': name,
        'asset': 'avatar',
        if (dataUrl == null) 'clear': true else 'data': dataUrl,
      });

  /// The bot's stored avatar as a data URL, or null when it has none (or it
  /// is not a bounded image).
  Future<String?> botProfileAvatarUrl(String name) async {
    final raw = await _rpcProfile('profiles.get_asset', {
      'name': name,
      'asset': 'avatar',
    });
    final data = raw['data'];
    final gate = _kbCode(
      () => rust_kb.rbAvatarGateCode(
        found: raw['found'] == true,
        hasData: data is String,
        decodeOk: data is String && DisplayThumbnail.decode(data) != null,
      ),
      1,
    );
    return gate == 1 ? data as String : null;
  }

  /// Desktop's `saveBotMeta` server half (data.ts `persistBotMetaPatch`):
  /// re-read the bot's record, write the patch over it with the revision it
  /// read, and re-read on a conflict. Image data never rides ui_meta.
  /// Keys in [remove] are dropped from the record (Desktop's `undefined`).
  Future<BotLookSave> botSaveLook(
    String name,
    Map<String, dynamic> patch, {
    Set<String> remove = const {},
  }) async {
    // The patch is capped with the same meta sanitizer as parsing, so
    // a save can never write an unbounded record back to the gateway.
    // An intended field that does not survive sanitizing fails the
    // whole save here, before any network call -- never a partial
    // persist reported as success.
    final plan = botLookPatchFields(patch, remove: remove);
    if (!plan.ok) return BotLookSave.failed;
    final fields = plan.fields;
    for (var attempt = 0; attempt < 3; attempt++) {
      final roster = await botRoster(includeSessions: false);
      final row = roster.find(name);
      if (row == null) return BotLookSave.failed;
      // Sanitize the merged record too: base+fields must not exceed
      // the meta caps either. Eviction of an intended field fails
      // the save with zero configure calls.
      final merged = botLookMergedRecord(row.look, fields, remove: remove);
      if (merged == null) return BotLookSave.failed;
      final revision = row.lookRevision;
      final BotProfileConfigured result;
      try {
        result = await botProfileConfigure(
          name,
          uiMeta: {'hermes-bots': merged},
          expectedRevisions: revision == null
              ? null
              : {'hermes-bots': revision},
        );
      } on WorkspaceException catch (e) {
        if (e.reason == WorkspaceFailure.unsupported) {
          return BotLookSave.unsupported;
        }
        rethrow;
      }
      if (result.uiMetaConflict) continue;
      final applied = result.applied['ui_meta'];
      final outcome = _kbCode(
        () => rust_kb.rbLookSaveCode(applied: applied),
        2,
      );
      return outcome == 0
          ? BotLookSave.persisted
          : outcome == 1
          ? BotLookSave.failed
          : BotLookSave.unsupported;
    }
    return BotLookSave.failed;
  }

  // ── Canonical bot chat ─────────────────────────────────────────────────

  /// Fail-closed find of the canonical "Bot Chat": returns the stored session
  /// id of the first live row titled "Bot Chat", or null when the gateway
  /// confirms there is none (zero rows, not an error).
  Future<String?> findCanonicalChat(String profile) async {
    final raw = await _rpcBot(profile, 'session.list', {
      'title': botCanonicalChatTitle,
      'limit': 200,
      'include_hidden': true,
    });
    final sessions = raw['sessions'];
    if (_rwPlan(
          () => rust_kb.rb2SessionsListInvalid(
            isList: sessions is List,
            count: sessions is List ? sessions.length : 0,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    for (final row in sessions) {
      if (row is! Map) continue;
      final title = row['title'];
      final id = row['id'] ?? row['session_id'];
      final titleMatch =
          title is String && title.trim() == botCanonicalChatTitle.trim();
      final idTrimmed = id is String ? id.trim() : null;
      final matchCode = _kbCode(
        () => rust_kb.rbCanonicalMatchCode(
          titleIsBotChat: titleMatch,
          idTrimmedNonempty:
              titleMatch && idTrimmed != null && idTrimmed.isNotEmpty,
        ),
        1,
      );
      if (matchCode == 1) return idTrimmed;
    }
    return null;
  }

  /// Create the canonical "Bot Chat" chat for [profile] and title it. Used
  /// only when a find-first proves the chat absent.
  Future<CanonicalChat> createCanonicalChat(String profile) async {
    final raw = await _rpcBot(profile, 'session.create', {
      'title': botCanonicalChatTitle,
      'hidden': true,
      'follow_profile_config': true,
      'source': 'desktop',
    });
    final stored = raw['stored_session_id'] ?? raw['session_id'];
    final runtime = raw['session_id'] ?? raw['stored_session_id'];
    final storedTrimmed = stored is String ? stored.trim() : null;
    final storedValid = storedTrimmed != null && storedTrimmed.isNotEmpty;
    final runtimeTrimmed = runtime is String ? runtime.trim() : null;
    final runtimeNonempty =
        storedValid && runtimeTrimmed != null && runtimeTrimmed.isNotEmpty;
    final storedCode = _kbCode(
      () => rust_kb.rbCanonicalStoredCode(
        hasStored: stored is String,
        storedTrimmedEmpty: stored is String && !storedValid,
        runtimeTrimmedNonempty: runtimeNonempty,
        runtimeNeStored: runtimeNonempty && runtime != stored,
      ),
      2,
    );
    if (storedCode == 0) {
      _fail(WorkspaceFailure.unavailable);
    }
    final sessionId = storedTrimmed!;
    final titleRuntime = storedCode == 2 ? runtime as String : null;
    if (titleRuntime != null) {
      try {
        await _rpcBot(profile, 'session.title', {
          'session_id': titleRuntime,
          'title': botCanonicalChatTitle,
        });
      } on KbPlanError {
        rethrow;
      } on _RwPlanError {
        rethrow;
      } catch (_) {
        // Older gateways may reject the eager write; the kickoff path is not
        // part of this mint and the chat is still usable.
      }
    }
    return CanonicalChat(
      profile: profile,
      sessionId: sessionId,
      title: botCanonicalChatTitle,
      minted: true,
    );
  }

  /// Find-first, minting only on explicit absence. Never mints on a probe
  /// error: an unknown outcome stays unknown (no duplicate chats).
  Future<CanonicalChat> resolveCanonicalChat(String profile) async {
    final found = await findCanonicalChat(profile);
    if (found != null) {
      return CanonicalChat(
        profile: profile,
        sessionId: found,
        title: botCanonicalChatTitle,
        minted: false,
      );
    }
    return createCanonicalChat(profile);
  }

  // ── Routines (per-bot cron) ─────────────────────────────────────────────

  Future<({List<RoutineJob> jobs, String? scoped})> botRoutines(
    String profile,
  ) async {
    final raw = await _rpcBot(profile, 'cron.manage', {
      'action': 'list',
      'include_disabled': true,
    });
    final jobs = raw['jobs'];
    final scoped = _rwStr(raw['scoped']);
    if (_rwPlan(
          () => rust_kb.rb2JobsListInvalid(
            isList: jobs is List,
            count: jobs is List ? jobs.length : 0,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    final List<RoutineJob> parsed = <RoutineJob>[
      for (final item in jobs)
        if (item is Map) RoutineJob.fromJson(item),
    ];
    return (jobs: List<RoutineJob>.unmodifiable(parsed), scoped: scoped);
  }

  /// Force-pauses legacy delegated routines on load and returns the cleaned list.
  Future<({List<RoutineJob> jobs, String? scoped})> botRoutinesWithLegacyPause(
    String profile,
  ) async {
    final raw = await botRoutines(profile);
    final pausedIds = <String>{};
    await Future.wait([
      for (final job in raw.jobs)
        if (_rwPlan(
              () => rust_kb.rb2LegacyJobKeep(
                legacyDelegated: job.isLegacyDelegated,
                enabled: job.enabled,
              ),
              1,
            ) ==
            1)
          () async {
            try {
              await _rpcBot(profile, 'cron.manage', {
                'action': 'pause',
                'name': job.jobId,
              });
              pausedIds.add(job.jobId);
            } on KbPlanError {
              rethrow;
            } on _RwPlanError {
              rethrow;
            } catch (_) {
              // Each pause swallows its own error; the next poll retries.
            }
          }(),
    ]);
    if (_rwPlan(
          () => rust_kb.rb2PausedIdsGate(
            pausedCount: pausedIds.length,
            rawPresent: true,
          ),
          1,
        ) ==
        1) {
      return raw;
    }
    final List<RoutineJob> jobs = [
      for (final job in raw.jobs)
        if (pausedIds.contains(job.jobId))
          RoutineJob(
            jobId: job.jobId,
            name: job.name,
            schedule: job.schedule,
            nextRunAt: job.nextRunAt,
            lastRunAt: job.lastRunAt,
            lastStatus: job.lastStatus,
            lastError: job.lastError,
            enabled: false,
            state: 'paused',
            repeat: job.repeat,
            promptPreview: job.promptPreview,
            deliver: job.deliver,
          )
        else
          job,
    ];
    return (jobs: List<RoutineJob>.unmodifiable(jobs), scoped: raw.scoped);
  }

  Future<RoutineJob> botRoutineAdd({
    required String profile,
    required String title,
    required String schedule,
    required String instruction,

    /// How many runs before the gateway retires the job (`cronjob_tools.py`:
    /// "Optional repeat count"). Null sends nothing: a recurring schedule
    /// then runs forever, a one-shot runs once.
    int? repeat,

    /// Each run continues from the previous run's session.
    bool continuity = false,

    /// Posts each run's output into the bot's own Bot Chat (one agent turn
    /// per run). Off leaves the output in the run's own history.
    bool deliverToBotChat = false,
  }) async {
    final bot = profile;
    final raw = await _rpcBot(profile, 'cron.manage', {
      'action': 'add',
      'name': '[bot:$bot] $title',
      'schedule': schedule,
      'prompt': instruction,
      if ((() {
            return _kbCode(() => rust_kb.rbRepeatGateCode(repeat: repeat), 1);
          })() ==
          1)
        'repeat': repeat,
      if (continuity) 'continuity': true,
      if (deliverToBotChat) 'deliver': 'bot-chat',
    });
    final job = raw['job'] ?? raw['job_id'];
    if (job is Map) return RoutineJob.fromJson(job);
    if (job is String) {
      // The gateway created the job but returned only an id; resolve it.
      final listed = await botRoutines(profile);
      for (final j in listed.jobs) {
        final idEq = j.jobId == job;
        final code = _kbCode(
          () => rust_kb.rbRoutineResolveCode(
            idEq: idEq,
            nameEq: !idEq && job == j.name,
          ),
          1,
        );
        if (code == 1) {
          return j;
        }
      }
      return RoutineJob(
        jobId: job,
        name: '[bot:$bot] $title',
        schedule: schedule,
      );
    }
    final jobId = raw['job_id'] ?? raw['id'];
    if (_rwPlan(
          () => rust_kb.rb2JobIdGate(
            isString: jobId is String,
            nonempty: jobId is String && jobId.isNotEmpty,
          ),
          1,
        ) ==
        1) {
      return RoutineJob(
        jobId: jobId,
        name: '[bot:$bot] $title',
        schedule: schedule,
      );
    }
    _fail(WorkspaceFailure.invalid);
  }

  Future<void> botRoutinePause(String profile, String jobId) => _guard(
    checkCurrent,
    () async {
      await _rpcBot(profile, 'cron.manage', {'action': 'pause', 'name': jobId});
    },
  );

  Future<void> botRoutineResume(String profile, String jobId) =>
      _guard(checkCurrent, () async {
        await _rpcBot(profile, 'cron.manage', {
          'action': 'resume',
          'name': jobId,
        });
      });

  Future<void> botRoutineRemove(String profile, String jobId) =>
      _guard(checkCurrent, () async {
        await _rpcBot(profile, 'cron.manage', {
          'action': 'remove',
          'name': jobId,
        });
      });

  // ── Multi-bot rooms ──────────────────────────────────────────────────────

  Future<RoomCapabilities> roomCapabilities() async {
    final raw = await _rpcLaunch('groups.capabilities', {});
    return RoomCapabilities.fromJson(raw);
  }

  Future<List<RoomSummary>> roomList({
    bool includeDisbanded = false,
    int limit = 50,
    int offset = 0,
  }) async {
    final raw = await _rpcLaunch('groups.list', {
      'include_disbanded': includeDisbanded,
      'limit': limit,
      'offset': offset,
    });
    final rooms = raw['rooms'];
    if (_rwPlan(
          () => rust_kb.rb2RoomsListInvalid(
            isList: rooms is List,
            count: rooms is List ? rooms.length : 0,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    // F3: a malformed sibling room row fails closed instead of being dropped.
    final parsed = <RoomSummary>[];
    for (final room in rooms) {
      if (room is! Map) _fail(WorkspaceFailure.invalid);
      parsed.add(RoomSummary.fromJson(room));
    }
    return List.unmodifiable(parsed);
  }

  Future<RoomReadResult> roomState(String roomId) async {
    final raw = await _rpcLaunch('groups.state', {'room_id': roomId});
    return RoomReadResult.fromJson(raw);
  }

  Future<RoomSummary> roomCreate({
    required String roomId,
    required String name,
    required List<RoomMember> members,
  }) async {
    final raw = await _rpcLaunch('groups.create', {
      'room_id': roomId,
      'name': name,
      'members': [
        for (final m in members)
          {
            'member_id': m.memberId,
            'profile': m.profile,
            if (m.handle.isNotEmpty) 'handle': m.handle,
            if (m.displayName.isNotEmpty) 'display_name': m.displayName,
            'target': ?m.target,
          },
      ],
    });
    final room = raw['room'];
    if (room is! Map) _fail(WorkspaceFailure.invalid);
    return RoomSummary.fromJson(room);
  }

  Future<RoomSummary> roomRename(
    String roomId,
    String eventId,
    String name,
  ) async {
    final raw = await _rpcLaunch('groups.rename', {
      'room_id': roomId,
      'event_id': eventId,
      'name': name,
    });
    final room = raw['room'];
    if (room is! Map) _fail(WorkspaceFailure.invalid);
    return RoomSummary.fromJson(room);
  }

  Future<RoomSendResult> roomSend(
    String roomId,
    Map<String, dynamic> payload, {
    String? eventId,
  }) async {
    final raw = await _rpcLaunch('groups.send', {
      'room_id': roomId,
      'event_id': ?eventId,
      'payload': payload,
    });
    return RoomSendResult.fromJson(raw);
  }

  Future<RoomContext> roomContext(
    String roomId, {
    required String eventId,
    required String purpose,
    required String notes,
    String routing = 'everyone',
    String leadMemberId = '',
  }) async {
    final raw = await _rpcLaunch('groups.context', {
      'room_id': roomId,
      'event_id': eventId,
      'purpose': purpose,
      'notes': notes,
      'routing': routing,
      if (leadMemberId.isNotEmpty) 'lead_member_id': leadMemberId,
    });
    final context = raw['context'];
    if (context is! Map) _fail(WorkspaceFailure.invalid);
    return RoomContext.fromJson(context);
  }

  Future<RoomLog> roomLog(
    String roomId, {
    int? sinceSeq,
    int limit = 100,
  }) async {
    final raw = await _rpcLaunch('groups.log', {
      'room_id': roomId,
      'since_seq': ?sinceSeq,
      'limit': limit,
    });
    return RoomLog.fromJson(raw);
  }

  Future<int> roomStop(String roomId) async {
    final raw = await _rpcLaunch('groups.stop', {'room_id': roomId});
    return _rwInt(raw['cancelled']) ?? 0;
  }

  // ── Bot Desktop ───────────────────────────────────────────────────────

  Future<DisplayStatus> displayStatus(String? profile) async {
    final raw = await _rpcBot(profile, 'display.status', {});
    return DisplayStatus.fromJson(raw);
  }

  Future<DisplayStatus> displayStart(String? profile) async {
    final raw = await _rpcBot(profile, 'display.start', {});
    return DisplayStatus.fromJson(raw);
  }

  Future<DisplayStatus> displayStop(
    String? profile, {
    bool force = false,
  }) async {
    final raw = await _rpcBot(profile, 'display.stop', {
      if (force) 'force': true,
    });
    return DisplayStatus.fromJson(raw);
  }

  Future<DisplayObserveResult> displayObserve(
    String? profile, {
    String? viewerId,
  }) async {
    final raw = await _rpcBot(profile, 'display.observe', {
      'viewer_id': ?viewerId,
    });
    return DisplayObserveResult.fromJson(raw);
  }

  /// The live screen for one `display.observe` ticket (single use, 30 s):
  /// raw RFB over `/api/display/ws`, same origin, no redirects.
  Future<BotDisplayChannel> openDisplayChannel(DisplayObserveResult observe) =>
      _guard(checkCurrent, () async {
        final socket = await _owner._dashboard.openBotDisplaySocket(
          displayTicket: observe.ticket,
          check: checkCurrent,
        );
        return WebSocketDisplayChannel(socket);
      });

  Future<DisplayThumbnail> displayThumbnail(String? profile) async {
    final raw = await _rpcBot(profile, 'display.thumbnail', {});
    return DisplayThumbnail.fromJson(raw);
  }

  /// Kick off the gateway's install flow and report the command it launched.
  Future<({bool started, String? command, String? profileKey})> displayInstall(
    String? profile,
  ) async {
    final raw = await _rpcBot(profile, 'display.install', {});
    return (
      started: raw['started'] == true,
      command: _rwStr(raw['command']),
      profileKey: _rwStr(raw['profile_key']),
    );
  }

  /// Follows the package install `display.install` starts for the profile
  /// whose key is [profileKey]: each `display.install.log` line, then
  /// `display.install.done` with the exit code (0 ok, -1 cancelled, -2 no
  /// sudo) and a fresh status. Returns the function that stops following.
  void Function() watchDisplayInstall({
    required String? profileKey,
    required void Function(String line) onLog,
    required void Function(int code, DisplayStatus? status) onDone,
  }) => _socket.watchEvents((event) {
    if (event.type != 'display.install.log' &&
        event.type != 'display.install.done') {
      return;
    }
    if (!isCurrent) return;
    final key = event.data['profile_key'];
    final code = event.data['code'];
    final eventKind = event.type == 'display.install.log'
        ? 1
        : event.type == 'display.install.done'
        ? 2
        : 0;
    final action = _kbCode(
      () => rust_kb.rbInstallEventCode(
        eventKind: eventKind,
        hasProfileKey: profileKey != null,
        keysEqual: profileKey != null && key == profileKey,
      ),
      2,
    );
    if (action == 0) return;
    if (action == 1) {
      final line = event.data['line'];
      if (line is String) onLog(line);
      return;
    }
    final status = event.data['status'];
    onDone(
      code is int ? code : 1,
      status is Map ? DisplayStatus.fromJson(status) : null,
    );
  });

  /// Takes the gateway's masked `display.install.sudo` prompt for
  /// [profileKey] (any profile when null). The password goes only into the
  /// response to that one request; it is never a param of any call.
  void Function() answerDisplayInstallSudo({
    required String? profileKey,
    required void Function(DisplayInstallSudoRequest request) onAsked,
  }) => _socket.handleServerRequests('display.install.sudo', (request) {
    final key = request.params['profile_key'];
    final gate = _kbCode(
      () => rust_kb.rbSudoGateCode(
        hasProfileKey: profileKey != null,
        keysEqual: profileKey != null && key == profileKey,
      ),
      1,
    );
    if (!isCurrent || gate == 0) {
      return false;
    }
    onAsked(DisplayInstallSudoRequest._(request));
    return true;
  });

  Future<DisplayLease> displayLeaseAcquire(
    String? profile,
    String viewerId, {
    String? reason,
  }) async {
    final raw = await _rpcBot(profile, 'display.lease.acquire', {
      'viewer_id': viewerId,
      'reason': ?reason,
    });
    final lease = raw['lease'];
    if (_rwPlan(
          () => rust_kb.rb2LeaseInvalid(
            isMap: lease is Map,
            isList: lease is List,
          ),
          1,
        ) ==
        1) {
      _fail(WorkspaceFailure.invalid);
    }
    return DisplayLease.fromJson(lease);
  }

  Future<DisplayLease> displayLeaseRelease(
    String? profile, {
    String? viewerId,
    bool force = false,
  }) async {
    final raw = await _rpcBot(profile, 'display.lease.release', {
      'viewer_id': ?viewerId,
      if (force) 'force': true,
    });
    final lease = raw['lease'];
    if (lease is! Map) _fail(WorkspaceFailure.invalid);
    return DisplayLease.fromJson(lease);
  }

  Future<DisplayStatus> displaySwitchSandboxImage(
    String? profile, {
    bool approve = true,
  }) async {
    final raw = await _rpcBot(profile, 'display.switchSandboxImage', {
      'approve': approve,
    });
    return DisplayStatus.fromJson(raw);
  }
}

const botCanonicalChatTitle = 'Bot Chat';
