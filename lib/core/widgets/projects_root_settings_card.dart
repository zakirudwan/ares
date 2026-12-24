/// Per-connection editor for the server-side Projects root (issue #232).
///
/// Hermes Projects live on the server, so the folder new Projects are created
/// under is a server path, not a device path. Users who run Hermes with its
/// Projects under `~/.hermes/projects` previously had no way to tell the phone
/// about that, and the app's own Projects landed in `<home>/Projects` where
/// Hermes never looked.
///
/// The only server interface consulted is `GET /api/files`
/// ([ProjectsRootResolver]), which reports the dashboard's `locked_root` and
/// browse home. When the dashboard is locked, the lock wins: the path is shown
/// read-only with an explanation and the local preference is ignored.
///
/// Hosted by [ProjectsRootScreen], an explicitly opened More destination —
/// never by the device Settings screen, which must stay free of
/// dashboard-backed editors and server discovery.
library;

import 'package:flutter/material.dart';

import '../services/connection_manager.dart';
import '../services/projects_root_preference.dart';
import '../services/projects_root_resolver.dart';
import '../theme/hermes_theme.dart';

import 'package:hermes_android/core/l10n/l10n.dart';

import '../../src/rust/api/projects_root_settings_card.dart' as rust_prsc;

final class _PrscPlanError extends StateError {
  _PrscPlanError(super.message);
}

int _prscRaw(Object Function() call) {
  try {
    final v = call();
    return v is int ? v : (v as dynamic).toInt() as int;
  } catch (e) {
    throw _PrscPlanError('projects_root_settings_card.dart plan failed: $e');
  }
}

int _prscCode(Object Function() call, int max) {
  final code = _prscRaw(call);
  if (code < 0 || code > max) {
    throw _PrscPlanError(
      'projects_root_settings_card.dart plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

bool _prscBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw _PrscPlanError('projects_root_settings_card.dart plan failed: $e');
  }
}

class ProjectsRootSettingsCard extends StatefulWidget {
  final SavedConnection connection;

  /// Injected dashboard client. When null the card builds (and closes) its
  /// own from [connection]; supplying one keeps tests off the network.
  ///
  /// Construction is deferred to [_load], so a card that is built but whose
  /// connection names no dashboard never opens a client at all.
  final DashboardClient? dashboardClient;

  /// Injected preference store, so tests can seed a value.
  final ProjectsRootPreference? preference;

  const ProjectsRootSettingsCard({
    required this.connection,
    this.dashboardClient,
    this.preference,
    super.key,
  });

  @override
  State<ProjectsRootSettingsCard> createState() =>
      _ProjectsRootSettingsCardState();
}

class _ProjectsRootSettingsCardState extends State<ProjectsRootSettingsCard> {
  /// Fences every held read against connection replacement. A resolve started
  /// for the previous connection must not apply to the new one, and a resolve
  /// in flight at dispose must not touch state at all.
  int _generation = 0;

  DashboardClient? _ownedClient;
  ProjectsRootPreference? _preference;
  final _controller = TextEditingController();

  bool _loading = true;
  bool _supported = true;
  ProjectsRootResolution? _resolution;
  ProjectsRootIssue? _issue;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ProjectsRootSettingsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool rebind;
    try {
      rebind = _prscBool(
        () => rust_prsc.prscRebind(
          idNeq: oldWidget.connection.id != widget.connection.id,
          clientNeq: oldWidget.dashboardClient != widget.dashboardClient,
        ),
      );
    } on _PrscPlanError {
      // Plain fence: never keep the old connection's client/resolution.
      _ownedClient?.close();
      _ownedClient = null;
      _load();
      rethrow;
    }
    if (rebind) {
      try {
        if (_prscBool(
          () => rust_prsc.prscCloseOwnedOnRebind(
            rebind: rebind,
            ownedPresent: _ownedClient != null,
          ),
        )) {
          _ownedClient!.close();
        }
      } finally {
        // Plain fence: owned client never survives a rebind.
        _ownedClient?.close();
        _ownedClient = null;
      }
      _load();
    }
  }

  @override
  void dispose() {
    _generation++;
    _controller.dispose();
    try {
      if (_prscBool(
        () =>
            rust_prsc.prscDisposeCloseOwned(ownedPresent: _ownedClient != null),
      )) {
        _ownedClient!.close();
      }
    } finally {
      // Plain fence: dispose always completes.
      _ownedClient?.close();
      _ownedClient = null;
      super.dispose();
    }
  }

  String get _identity => ProjectsRootPreference.identityOf(widget.connection);

  /// Whether this connection names a dashboard at all. Projects (and the
  /// managed-files routes behind this setting) ride the Desktop Gateway; a
  /// legacy REST-only connection has nowhere to ask, which must be said out
  /// loud rather than rendered as an empty field.
  bool get _hasDashboardRoute => _prscBool(
    () => rust_prsc.prscHasDashboardRoute(
      injectedPresent: widget.dashboardClient != null,
      gatewayTrimNonempty: widget.dashboardClient == null
          ? (widget.connection.desktopGatewayUrl?.trim().isNotEmpty ?? false)
          : false,
    ),
  );

  /// Re-reads the server root. [keepSavedNotice] survives the reload that
  /// follows a save, so the confirmation is not wiped by its own refresh.
  Future<void> _load({bool keepSavedNotice = false}) async {
    final generation = ++_generation;
    try {
      await _loadInner(generation, keepSavedNotice: keepSavedNotice);
    } on _PrscPlanError {
      // Plain fence: loading never sticks.
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
      rethrow;
    }
  }

  Future<void> _loadInner(
    int generation, {
    required bool keepSavedNotice,
  }) async {
    final savedOnStart = _prscBool(
      () => rust_prsc.prscSavedOnLoadStart(
        saved: _saved,
        keepSavedNotice: keepSavedNotice,
      ),
    );
    setState(() {
      _loading = true;
      _issue = null;
      _saved = savedOnStart;
    });
    if (!_hasDashboardRoute) {
      if (!_prscBool(
        () => rust_prsc.prscContinueNoRoute(
          mounted: mounted,
          generationCurrent: generation == _generation,
        ),
      )) {
        return;
      }
      setState(() {
        _loading = false;
        _supported = false;
        _resolution = null;
      });
      return;
    }
    final preference = _preference ??= switch (_prscCode(
      () => rust_prsc.prscPreferenceSourceCode(
        cachedPresent: _preference != null,
        injectedPresent: widget.preference != null,
      ),
      2,
    )) {
      0 => _preference!,
      1 => widget.preference!,
      _ => await ProjectsRootPreference.open(),
    };
    if (!_prscBool(
      () => rust_prsc.prscContinueAfterPreference(
        mounted: mounted,
        generationCurrent: generation == _generation,
      ),
    )) {
      return;
    }
    final configured = preference.read(connectionIdentity: _identity);
    final client = switch (_prscCode(
      () => rust_prsc.prscClientSourceCode(
        injectedPresent: widget.dashboardClient != null,
        ownedPresent: _ownedClient != null,
      ),
      2,
    )) {
      0 => widget.dashboardClient!,
      1 => _ownedClient!,
      _ => _ownedClient ??= DashboardClient.fromConnection(widget.connection),
    };
    final resolution = await ProjectsRootResolver(
      dashboard: client,
      configuredRoot: configured,
    ).resolve();
    if (!_prscBool(
      () => rust_prsc.prscContinueAfterResolve(
        mounted: mounted,
        generationCurrent: generation == _generation,
      ),
    )) {
      return;
    }
    final controllerText = switch (_prscCode(
      () => rust_prsc.prscControllerTextCode(
        isLocked: resolution.isLocked,
        configuredPresent: configured != null,
      ),
      2,
    )) {
      1 => configured!,
      _ => '',
    };
    setState(() {
      _loading = false;
      _supported = true;
      _resolution = resolution;
      // Show the configured value; the server default stays the placeholder so
      // an untouched connection reads as "unchanged", not as a stored path.
      _controller.text = controllerText;
    });
  }

  Future<void> _save() async {
    final preference = _preference;
    if (_prscBool(
      () => rust_prsc.prscSaveBlocked(preferencePresent: preference != null),
    )) {
      return;
    }
    final validation = ProjectsRootPreference.validate(_controller.text);
    if (_prscBool(
      () => rust_prsc.prscValidationBlocked(isValid: validation.isValid),
    )) {
      setState(() {
        _issue = validation.issue;
        _saved = false;
      });
      return;
    }
    final generation = _generation;
    await preference!.save(
      connectionIdentity: _identity,
      path: validation.path!,
    );
    final bool continueAfterSave;
    try {
      continueAfterSave = _prscBool(
        () => rust_prsc.prscContinueAfterSave(
          mounted: mounted,
          generationCurrent: generation == _generation,
        ),
      );
    } on _PrscPlanError {
      // Plain fence: the save landed; refresh plainly, then fail loud.
      if (mounted && generation == _generation) {
        setState(() {
          _issue = null;
          _saved = true;
          _controller.text = validation.path!;
        });
        await _load(keepSavedNotice: true);
      }
      rethrow;
    }
    if (!continueAfterSave) {
      return;
    }
    setState(() {
      _issue = null;
      _saved = true;
      _controller.text = validation.path!;
    });
    await _load(keepSavedNotice: true);
  }

  Future<void> _reset() async {
    final preference = _preference;
    if (_prscBool(
      () => rust_prsc.prscResetBlocked(preferencePresent: preference != null),
    )) {
      return;
    }
    final generation = _generation;
    await preference!.clear(connectionIdentity: _identity);
    final bool continueAfterReset;
    try {
      continueAfterReset = _prscBool(
        () => rust_prsc.prscContinueAfterReset(
          mounted: mounted,
          generationCurrent: generation == _generation,
        ),
      );
    } on _PrscPlanError {
      // Plain fence: the clear landed; refresh plainly, then fail loud.
      if (mounted && generation == _generation) {
        setState(() {
          _issue = null;
          _saved = true;
          _controller.clear();
        });
        await _load(keepSavedNotice: true);
      }
      rethrow;
    }
    if (!continueAfterReset) {
      return;
    }
    setState(() {
      _issue = null;
      _saved = true;
      _controller.clear();
    });
    await _load(keepSavedNotice: true);
  }

  String? _issueText(AppLocalizations l10n) => switch (_prscCode(
    () => rust_prsc.prscIssueCode(
      issuePresent: _issue != null,
      issueIndex: _issue?.index ?? -1,
    ),
    3,
  )) {
    0 => l10n.projects_root_invalid_empty,
    1 => l10n.projects_root_invalid_absolute,
    2 => l10n.projects_root_invalid_segments,
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = HermesTokens.of(context);
    final resolution = _resolution;

    final List<Widget> children = [
      Text(
        l10n.projects_root_title,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 4),
      Text(
        l10n.projects_root_description,
        style: TextStyle(color: tokens.muted),
      ),
      const SizedBox(height: 12),
    ];

    final bodyCode = _prscCode(
      () => rust_prsc.prscBodyCode(
        loading: _loading,
        supported: _supported,
        resolutionPresent: resolution != null,
        sourceIndex: resolution?.source.index ?? -1,
      ),
      4,
    );
    if (bodyCode == 0) {
      children.add(
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: l10n.loading,
            ),
          ),
        ),
      );
    } else if (bodyCode == 1) {
      children.add(
        Text(
          l10n.projects_root_unsupported,
          key: const Key('projects-root-unsupported'),
          style: TextStyle(color: tokens.muted),
        ),
      );
    } else if (bodyCode == 2) {
      children.addAll([
        Text(
          l10n.projects_root_unavailable,
          key: const Key('projects-root-unavailable'),
          style: TextStyle(color: tokens.muted),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            key: const Key('projects-root-retry'),
            onPressed: _load,
            child: Text(l10n.retry),
          ),
        ),
      ]);
    } else if (bodyCode == 3) {
      // A server lock outranks the local preference: show the path, never a
      // field, so the UI cannot imply an override that would be ignored.
      children.addAll([
        Row(
          children: [
            Icon(Icons.lock_outline, size: 16, color: tokens.muted),
            const SizedBox(width: 6),
            Text(
              l10n.projects_root_locked_title,
              key: const Key('projects-root-locked'),
              style: TextStyle(color: tokens.muted),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SelectableText(
          resolution!.path!,
          style: tokens.typography.mono.copyWith(color: tokens.onSurface),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.projects_root_locked_explanation,
          style: TextStyle(color: tokens.muted),
        ),
      ]);
    } else {
      children.addAll([
        TextField(
          key: const Key('projects-root-field'),
          controller: _controller,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.text,
          decoration: InputDecoration(
            labelText: l10n.projects_root_label,
            hintText:
                _prscBool(
                  () => rust_prsc.prscHintPresent(
                    serverDefaultPresent: resolution!.serverDefault != null,
                  ),
                )
                ? l10n.projects_root_default_hint(resolution!.serverDefault!)
                : null,
            errorText: _issueText(l10n),
            prefixIcon: const Icon(Icons.folder_outlined),
          ),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              key: const Key('projects-root-save'),
              onPressed: _save,
              child: Text(l10n.save),
            ),
            if (_prscBool(
              () => rust_prsc.prscResetVisible(
                sourceIndex: resolution!.source.index,
              ),
            ))
              OutlinedButton(
                key: const Key('projects-root-reset'),
                onPressed: _reset,
                child: Text(l10n.projects_root_reset),
              ),
          ],
        ),
        if (_prscBool(
          () => rust_prsc.prscSavedVisible(
            saved: _saved,
            issuePresent: _issue != null,
          ),
        )) ...[
          const SizedBox(height: 8),
          Text(
            l10n.projects_root_saved,
            key: const Key('projects-root-saved'),
            style: TextStyle(color: tokens.muted),
          ),
        ],
      ]);
    }

    return Card(
      key: const Key('projects-root-card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}
