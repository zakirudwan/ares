// Model picker settings: which providers and models the chat model pickers
// show for one connection and gateway profile.
//
// Opened from Settings → Connections in both layouts. Discovery runs only
// once this page is opened, never while Settings builds.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../nextgen/theme/nextgen_theme.dart';
import '../l10n/l10n.dart';
import '../services/connection_manager.dart';
import '../services/model_picker_visibility.dart';
import '../../src/rust/api/model_picker_settings.dart' as rust_mps;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _mpsInit = false;
void _noteMps() {
  if (!_mpsInit) {
    _mpsInit = true;
    RustLib.init().catchError((_) {});
  }
}

bool _mpsBool(bool Function() c, bool Function() f) {
  try {
    return c();
  } catch (_) {
    _noteMps();
    return f();
  }
}

int _mpsInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteMps();
    return f();
  }
}

class ModelPickerSettingsScreen extends StatefulWidget {
  const ModelPickerSettingsScreen({
    required this.connection,
    required this.preferences,
    this.dashboardClient,
    this.source,
    this.nextGen = false,
    super.key,
  });

  final SavedConnection connection;
  final SharedPreferences preferences;

  /// The layout's shared dashboard client, when it has one.
  final DashboardClient? dashboardClient;

  /// Overrides where the inventory comes from (tests).
  final ModelPickerSource? source;

  /// Styles the page for NextGen.
  final bool nextGen;

  @override
  State<ModelPickerSettingsScreen> createState() =>
      _ModelPickerSettingsScreenState();
}

class _ModelPickerSettingsScreenState extends State<ModelPickerSettingsScreen> {
  late final String _identity = ModelPickerVisibilityStore.identityOf(
    widget.connection,
  );
  late final ValueNotifier<ModelPickerVisibility> _visibility = ValueNotifier(
    ModelPickerVisibilityStore.read(widget.preferences, _identity),
  );
  ModelPickerSource? _source;
  void Function()? _closeOwned;
  ModelPickerInventory? _inventory;
  Object? _error;
  bool _loading = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loading = true;
    _load(initial: true);
  }

  @override
  void dispose() {
    _generation++;
    _visibility.dispose();
    _closeOwned?.call();
    super.dispose();
  }

  /// The same transport the layout's chat picker uses: the dashboard for a
  /// NextGen or dashboard-backed Classic connection, else the API server.
  ModelPickerSource _resolveSource() {
    if (_source case final source?) return source;
    if (widget.source case final source?) return _source = source;
    final shared = widget.dashboardClient;
    final connection = widget.connection;
    final usesDashboard = _mpsBool(
      () => rust_mps.mpsUsesDashboard(
        nextGen: widget.nextGen,
        urlNonempty: connection.desktopGatewayUrl?.trim().isNotEmpty == true,
        hasAuth: connection.hasDashboardAuth,
      ),
      () =>
          widget.nextGen ||
          connection.desktopGatewayUrl?.trim().isNotEmpty == true ||
          connection.hasDashboardAuth,
    );
    if (usesDashboard) {
      if (shared != null) return _source = ModelPickerSource.dashboard(shared);
      final owned = DashboardClient.fromConnection(connection);
      _closeOwned = owned.close;
      return _source = ModelPickerSource.dashboard(owned);
    }
    final owned = ApiClient.forConnection(connection);
    _closeOwned = owned.close;
    return _source = ModelPickerSource.api(owned);
  }

  Future<void> _load({bool initial = false}) async {
    final generation = ++_generation;
    if (_mpsBool(
      () => rust_mps.mpsLoadReset(initial: initial),
      () => !initial,
    )) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final inventory = await loadModelPickerInventory(
        _resolveSource(),
        visibility: _visibility.value,
        everyProvider: true,
      );
      if (_mpsBool(
        () => rust_mps.mpsStale(
          mounted: mounted,
          generationEq: generation == _generation,
        ),
        () => !mounted || generation != _generation,
      )) {
        return;
      }
      setState(() {
        _inventory = inventory;
        _loading = false;
      });
    } catch (error) {
      if (_mpsBool(
        () => rust_mps.mpsStale(
          mounted: mounted,
          generationEq: generation == _generation,
        ),
        () => !mounted || generation != _generation,
      )) {
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _apply(ModelPickerVisibility next) async {
    final previous = _visibility.value;
    _visibility.value = next;
    setState(() {});
    try {
      await ModelPickerVisibilityStore.save(
        widget.preferences,
        _identity,
        next,
      );
    } catch (_) {
      if (!mounted) return;
      // Only undo this change; a later tap already owns the newer value.
      if (_mpsBool(
        () => rust_mps.mpsUndoSave(
          identicalValue: identical(_visibility.value, next),
        ),
        () => identical(_visibility.value, next),
      )) {
        _visibility.value = previous;
        setState(() {});
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(context.l10n.model_picker_save_failed)),
      );
    }
  }

  NgColors? get _ng =>
      _mpsBool(
        () => rust_mps.mpsNgEnabled(nextGen: widget.nextGen),
        () => widget.nextGen,
      )
      ? Theme.of(context).extension<NgColors>()
      : null;

  TextStyle? _titleStyle() {
    final c = _ng;
    return _mpsBool(
          () => rust_mps.mpsStyleNg(colorsPresent: c != null),
          () => c != null,
        )
        ? NgType.heading.copyWith(color: c!.text)
        : null;
  }

  TextStyle? _bodyStyle() {
    final c = _ng;
    return _mpsBool(
          () => rust_mps.mpsStyleNg(colorsPresent: c != null),
          () => c != null,
        )
        ? NgType.bodySmall.copyWith(color: c!.text2)
        : Theme.of(context).textTheme.bodySmall;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = _ng;
    final inventory = _inventory;
    final visibility = _visibility.value;
    final reported = {
      for (final provider in inventory?.providers ?? const []) provider.slug,
    };
    final missing = inventory == null
        ? const <String>[]
        : ({
            ...visibility.providers.keys,
            for (final pair in visibility.hiddenModels) pair.provider,
          }.where((slug) => !reported.contains(slug)).toList()..sort());
    return Scaffold(
      backgroundColor: c?.background,
      appBar: AppBar(
        title: Text(
          l.model_picker_settings_title,
          style: c == null ? null : NgType.title.copyWith(color: c.text),
        ),
        actions: [
          IconButton(
            key: const ValueKey('model-picker-refresh'),
            tooltip: l.refresh,
            icon: const Icon(Icons.refresh),
            onPressed:
                _mpsBool(
                  () => rust_mps.mpsRefreshEnabled(loading: _loading),
                  () => !_loading,
                )
                ? _load
                : null,
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: ListView(
            key: const ValueKey('model-picker-settings-list'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Card(
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.model_picker_settings_subtitle,
                        style: _titleStyle(),
                      ),
                      const SizedBox(height: 8),
                      if (inventory != null)
                        Text(
                          _mpsBool(
                                () => rust_mps.mpsExplainConfirmed(
                                  confirmed: inventory.explicitFilterConfirmed,
                                ),
                                () => inventory.explicitFilterConfirmed,
                              )
                              ? l.model_picker_explain_confirmed
                              : l.model_picker_explain_unconfirmed,
                          key: ValueKey(
                            _mpsBool(
                                  () => rust_mps.mpsExplainConfirmed(
                                    confirmed:
                                        inventory.explicitFilterConfirmed,
                                  ),
                                  () => inventory.explicitFilterConfirmed,
                                )
                                ? 'model-picker-confirmed'
                                : 'model-picker-unconfirmed',
                          ),
                          style: _bodyStyle(),
                        ),
                      const SizedBox(height: 4),
                      Text(l.model_picker_pinned_note, style: _bodyStyle()),
                      if (_mpsBool(
                        () => rust_mps.mpsResetShown(
                          visibilityEmpty: visibility.isEmpty,
                        ),
                        () => !visibility.isEmpty,
                      )) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            key: const ValueKey('model-picker-reset'),
                            icon: const Icon(Icons.restart_alt),
                            label: Text(l.model_picker_reset),
                            onPressed: () =>
                                _apply(ModelPickerVisibility.empty),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_loading) const LinearProgressIndicator(),
              if (_mpsBool(
                () => rust_mps.mpsErrorShown(errorPresent: _error != null),
                () => _error != null,
              ))
                Card(
                  elevation: 0,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.model_picker_load_failed('$_error'),
                          style: _bodyStyle(),
                        ),
                        TextButton(
                          key: const ValueKey('model-picker-retry'),
                          onPressed:
                              _mpsBool(
                                () => rust_mps.mpsRefreshEnabled(
                                  loading: _loading,
                                ),
                                () => !_loading,
                              )
                              ? _load
                              : null,
                          child: Text(l.retry),
                        ),
                      ],
                    ),
                  ),
                ),
              if (_mpsBool(
                () => rust_mps.mpsNoProviders(
                  inventoryPresent: inventory != null,
                  providersEmpty: inventory?.providers.isEmpty ?? false,
                ),
                () => inventory != null && inventory.providers.isEmpty,
              ))
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l.model_picker_no_providers, style: _bodyStyle()),
                ),
              if (inventory != null)
                for (final provider in inventory.providers)
                  _ProviderCard(
                    key: ValueKey('model-picker-card-${provider.slug}'),
                    provider: provider,
                    automaticShows: _mpsBool(
                      () => rust_mps.mpsAutomaticShows(
                        autoSlugsEmpty:
                            inventory.automaticallyConfiguredSlugs.isEmpty,
                        configured: provider.automaticallyConfigured,
                      ),
                      () =>
                          inventory.automaticallyConfiguredSlugs.isEmpty ||
                          provider.automaticallyConfigured,
                    ),
                    visibility: visibility,
                    titleStyle: _titleStyle(),
                    bodyStyle: _bodyStyle(),
                    onChoice: (choice) =>
                        _apply(visibility.withProvider(provider.slug, choice)),
                    onChooseModels: () => _openModels(provider),
                  ),
              if (_mpsBool(
                () => rust_mps.mpsMissingShown(missingEmpty: missing.isEmpty),
                () => missing.isNotEmpty,
              )) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                  child: Text(
                    l.model_picker_missing_title,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                for (final slug in missing)
                  Card(
                    elevation: 0,
                    child: ListTile(
                      key: ValueKey('model-picker-missing-$slug'),
                      title: Text(slug, style: _titleStyle()),
                      subtitle: Text(
                        _choiceLabel(l, visibility.providerChoice(slug)),
                        style: _bodyStyle(),
                      ),
                      trailing: TextButton(
                        key: ValueKey('model-picker-forget-$slug'),
                        onPressed: () =>
                            _apply(visibility.forgetProvider(slug)),
                        child: Text(l.model_picker_forget),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openModels(ModelPickerProvider provider) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ProviderModelsScreen(
          provider: provider,
          visibility: _visibility,
          nextGen: widget.nextGen,
          onToggle: (model, hidden) => _apply(
            _visibility.value.withModelHidden(provider.slug, model, hidden),
          ),
        ),
      ),
    );
  }
}

String _choiceLabel(AppLocalizations l, ProviderVisibility choice) =>
    switch (choice) {
      ProviderVisibility.automatic => l.model_picker_automatic,
      ProviderVisibility.show => l.model_picker_show,
      ProviderVisibility.hide => l.model_picker_hide,
    };

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.provider,
    required this.automaticShows,
    required this.visibility,
    required this.titleStyle,
    required this.bodyStyle,
    required this.onChoice,
    required this.onChooseModels,
    super.key,
  });

  final ModelPickerProvider provider;
  final bool automaticShows;
  final ModelPickerVisibility visibility;
  final TextStyle? titleStyle;
  final TextStyle? bodyStyle;
  final ValueChanged<ProviderVisibility> onChoice;
  final VoidCallback onChooseModels;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final choice = visibility.providerChoice(provider.slug);
    final reasonCode = switch (provider.configuredReason) {
      ProviderConfiguredReason.userDefined => 0,
      ProviderConfiguredReason.current => 1,
      ProviderConfiguredReason.localRuntime => 2,
      ProviderConfiguredReason.virtual => 3,
      ProviderConfiguredReason.explicitlyConfigured => 4,
      null => 5,
    };
    final authCode = switch (provider.authenticated) {
      true => 0,
      false => 1,
      null => 2,
    };
    final hintCode = _mpsInt(
      () => rust_mps.mpsHintCode(reasonCode: reasonCode, authCode: authCode),
      () => reasonCode < 5
          ? reasonCode
          : authCode == 0
          ? 5
          : authCode == 1
          ? 6
          : 7,
    );
    final hint = switch (hintCode) {
      0 => l.model_picker_hint_custom,
      1 => l.model_picker_hint_current,
      2 => l.model_picker_hint_local,
      3 => l.model_picker_hint_routing,
      4 => l.model_picker_hint_configured,
      5 => l.model_picker_hint_unconfirmed,
      6 => l.model_picker_hint_not_signed_in,
      _ => null,
    };
    final hiddenModels = provider.models
        .where((model) => visibility.isModelHidden(provider.slug, model))
        .length;
    final details = [
      ?hint,
      l.model_picker_model_count(provider.models.length),
      if (_mpsBool(
        () => rust_mps.mpsAutoDetailShown(
          choiceAutomatic: choice == ProviderVisibility.automatic,
        ),
        () => choice == ProviderVisibility.automatic,
      ))
        automaticShows ? l.model_picker_auto_shown : l.model_picker_auto_hidden,
    ];
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(provider.name, style: titleStyle),
            if (_mpsBool(
              () => rust_mps.mpsSlugShown(
                nameEqSlug: provider.name == provider.slug,
              ),
              () => provider.name != provider.slug,
            ))
              Text(provider.slug, style: bodyStyle),
            const SizedBox(height: 4),
            Text(
              details.join(' · '),
              key: ValueKey('model-picker-hint-${provider.slug}'),
              style: bodyStyle,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final option in ProviderVisibility.values)
                  ChoiceChip(
                    key: ValueKey(
                      'model-picker-provider-${provider.slug}-${option.name}',
                    ),
                    label: Text(_choiceLabel(l, option)),
                    selected: _mpsBool(
                      () => rust_mps.mpsChipSelected(
                        choiceEqOption: choice == option,
                      ),
                      () => choice == option,
                    ),
                    showCheckmark: false,
                    onSelected: (_) {
                      if (_mpsBool(
                        () => rust_mps.mpsChipChange(
                          choiceEqOption: choice == option,
                        ),
                        () => choice != option,
                      )) {
                        onChoice(option);
                      }
                    },
                  ),
              ],
            ),
            if (_mpsBool(
              () => rust_mps.mpsModelsButtonShown(
                modelsEmpty: provider.models.isEmpty,
              ),
              () => provider.models.isNotEmpty,
            ))
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: ValueKey('model-picker-models-${provider.slug}'),
                  onPressed: onChooseModels,
                  child: Text(
                    _mpsInt(
                              () => rust_mps.mpsHiddenLabelCode(
                                hiddenCount: hiddenModels,
                              ),
                              () => hiddenModels == 0 ? 0 : 1,
                            ) ==
                            0
                        ? l.model_picker_choose_models
                        : '${l.model_picker_choose_models} · '
                              '${l.model_picker_hidden_count(hiddenModels)}',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ProviderModelsScreen extends StatefulWidget {
  const _ProviderModelsScreen({
    required this.provider,
    required this.visibility,
    required this.nextGen,
    required this.onToggle,
  });

  final ModelPickerProvider provider;
  final ValueNotifier<ModelPickerVisibility> visibility;
  final bool nextGen;
  final void Function(String model, bool hidden) onToggle;

  @override
  State<_ProviderModelsScreen> createState() => _ProviderModelsScreenState();
}

class _ProviderModelsScreenState extends State<_ProviderModelsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c =
        _mpsBool(
          () => rust_mps.mpsNgEnabled(nextGen: widget.nextGen),
          () => widget.nextGen,
        )
        ? Theme.of(context).extension<NgColors>()
        : null;
    final provider = widget.provider;
    final query = _query.trim().toLowerCase();
    final models = [
      for (final model in provider.models)
        if (_mpsBool(
          () => rust_mps.mpsQueryMatch(
            queryEmpty: query.isEmpty,
            contains: model.toLowerCase().contains(query),
          ),
          () => query.isEmpty || model.toLowerCase().contains(query),
        ))
          model,
    ];
    return Scaffold(
      backgroundColor: c?.background,
      appBar: AppBar(
        title: Text(
          provider.name,
          style: c == null ? null : NgType.title.copyWith(color: c.text),
        ),
      ),
      body: ValueListenableBuilder<ModelPickerVisibility>(
        valueListenable: widget.visibility,
        builder: (context, visibility, _) => Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_mpsBool(
                          () => rust_mps.mpsProviderHiddenNote(
                            choiceHide:
                                visibility.providerChoice(provider.slug) ==
                                ProviderVisibility.hide,
                          ),
                          () =>
                              visibility.providerChoice(provider.slug) ==
                              ProviderVisibility.hide,
                        ))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(l.model_picker_provider_hidden_note),
                          ),
                        TextField(
                          key: const ValueKey('model-picker-model-search'),
                          decoration: InputDecoration(
                            labelText: l.search,
                            prefixIcon: const Icon(Icons.search),
                          ),
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (value) => setState(() => _query = value),
                        ),
                      ],
                    ),
                  ),
                ),
                if (models.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(l.no_matches, textAlign: TextAlign.center),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: models.length,
                    itemBuilder: (context, index) {
                      final model = models[index];
                      final hidden = visibility.isModelHidden(
                        provider.slug,
                        model,
                      );
                      return SwitchListTile(
                        key: ValueKey(
                          'model-picker-model-${provider.slug}/$model',
                        ),
                        title: Text(
                          model,
                          style: c == null
                              ? null
                              : NgType.label.copyWith(color: c.text),
                        ),
                        value: _mpsBool(
                          () => rust_mps.mpsModelShown(hidden: hidden),
                          () => !hidden,
                        ),
                        onChanged: (shown) => widget.onToggle(
                          model,
                          _mpsBool(
                            () => rust_mps.mpsToggleHidden(shown: shown),
                            () => !shown,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
