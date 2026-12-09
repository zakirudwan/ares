// Models: the selected profile's default model, fallback list and helper-task
// models, with what the gateway knows about each (context window, prices,
// abilities) and how much of each provider's allowance is used.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/fallback_config.dart';
import '../../core/screens/nous_portal_screen.dart';
import '../../core/screens/provider_oauth_screen.dart';
import '../../core/services/connection_manager.dart';
import '../../core/services/provider_oauth_flow_store.dart';
import '../data/model_catalog.dart';
import '../data/model_capabilities.dart';
import '../data/model_settings_controller.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';
import 'model_choice_sheet.dart';
import 'model_sheet.dart' show ngEfforts;
import 'nextgen_scope.dart';
import 'widgets.dart';
import '../../src/rust/api/models_page.dart' as rust_md;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _mdBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

int _mdCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

double _mdNum(double Function() call, double Function() fallback) {
  try {
    return call();
  } catch (_) {
    RustLib.init().catchError((Object _) {});
    return fallback();
  }
}

/// The name and one-line description of a helper task. Hermes's own tasks
/// are translated here; a plugin's task uses the names the plugin gave it.
(String, String?) ngAuxCopy(NgAuxTask task) => switch (task.task) {
  'vision' => (ngL.ng_aux_vision, ngL.ng_aux_vision_hint),
  'compression' => (ngL.ng_aux_compression, ngL.ng_aux_compression_hint),
  'approval' => (ngL.ng_aux_approval, ngL.ng_aux_approval_hint),
  'mcp' => (ngL.ng_aux_mcp, ngL.ng_aux_mcp_hint),
  'title_generation' => (
    ngL.ng_aux_title_generation,
    ngL.ng_aux_title_generation_hint,
  ),
  'review' => (ngL.ng_aux_review, ngL.ng_aux_review_hint),
  'voice_chat' => (ngL.ng_aux_voice_chat, ngL.ng_aux_voice_chat_hint),
  'triage_specifier' => (
    ngL.ng_aux_triage_specifier,
    ngL.ng_aux_triage_specifier_hint,
  ),
  'kanban_decomposer' => (
    ngL.ng_aux_kanban_decomposer,
    ngL.ng_aux_kanban_decomposer_hint,
  ),
  'profile_describer' => (
    ngL.ng_aux_profile_describer,
    ngL.ng_aux_profile_describer_hint,
  ),
  'curator' => (ngL.ng_aux_curator, ngL.ng_aux_curator_hint),
  _ => (task.label ?? _readableKey(task.task), task.hint),
};

// `web_extract` as `Web extract`, for tasks this app has no name for.
String _readableKey(String key) {
  final words = key.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
  return _mdBool(
        () => rust_md.mdReadableFallback(wordsEmpty: words.isEmpty),
        () => words.isEmpty,
      )
      ? key
      : words[0].toUpperCase() + words.substring(1);
}

String _effortName(String wire) {
  final found = ngEfforts.where((e) => e.$1 == wire).firstOrNull;
  return _mdBool(
        () => rust_md.mdEffortFallback(found: found != null),
        () => found == null,
      )
      ? wire
      : found!.$2;
}

class NgModelsPage extends StatefulWidget {
  const NgModelsPage({
    super.key,
    required this.connection,
    required this.client,
  });

  final SavedConnection connection;

  /// The gateway's own dashboard client. The page never closes it.
  final DashboardClient client;

  @override
  State<NgModelsPage> createState() => _NgModelsPageState();
}

class _NgModelsPageState extends State<NgModelsPage> {
  late NgModelSettingsController _c;

  @override
  void initState() {
    super.initState();
    _c = NgModelSettingsController(widget.client)..load();
  }

  @override
  void didUpdateWidget(covariant NgModelsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_mdBool(
      () => rust_md.mdRecreateController(
        clientChanged: !identical(oldWidget.client, widget.client),
        connectionChanged: oldWidget.connection != widget.connection,
      ),
      () =>
          !identical(oldWidget.client, widget.client) ||
          oldWidget.connection != widget.connection,
    )) {
      // Answers still on their way for the old gateway die with its controller.
      _c.dispose();
      _c = NgModelSettingsController(widget.client)..load();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Runs a change and reports how it ended. When the gateway asks first,
  /// shows its warning and sends the change again only if the user agrees.
  Future<void> _commit(
    Future<NgModelSave> Function(bool confirmed) run, {
    required String saved,
  }) async {
    // The gateway this change was started for. If the page is given another
    // one while a sheet or the warning is open, the change is dropped rather
    // than sent there.
    final c = _c;
    var result = await run(false);
    if (_mdBool(
      () => rust_md.mdCommitAbort(
        mounted: mounted,
        sameController: identical(c, _c),
      ),
      () => !mounted || !identical(c, _c),
    )) {
      return;
    }
    if (!mounted) return;
    if (result case NgModelNeedsConfirmation(:final message)) {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(ngL.ng_confirm_model_switch),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(ngL.ng_cancel),
            ),
            FilledButton(
              key: const ValueKey('ng-models-confirm'),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(ngL.ng_switch),
            ),
          ],
        ),
      );
      if (_mdBool(
        () => rust_md.mdConfirmAbort(
          agreed: agreed == true,
          mounted: mounted,
          sameController: identical(c, _c),
        ),
        () => agreed != true || !mounted || !identical(c, _c),
      )) {
        return;
      }
      result = await run(true);
      if (_mdBool(
        () => rust_md.mdCommitAbort(
          mounted: mounted,
          sameController: identical(c, _c),
        ),
        () => !mounted || !identical(c, _c),
      )) {
        return;
      }
    }
    if (!mounted) return;
    ngToast(
      context,
      _mdCode(
                () => rust_md.mdSavedCode(isSaved: result is NgModelSaved),
                () => result is NgModelSaved ? 0 : 1,
              ) ==
              0
          ? saved
          : ngL.model_management_unavailable,
    );
  }

  Future<void> _changeMain() async {
    final c = _c;
    final catalog = c.catalog;
    final main = c.main;
    if (_mdBool(
      () => rust_md.mdChangeMainRefused(
        catalogNull: catalog == null,
        mainNull: main == null,
        canChange: c.canChangeMain,
      ),
      () => catalog == null || main == null || !c.canChangeMain,
    )) {
      return;
    }
    final pick = await showNgModelChoice(
      context,
      catalog: catalog!,
      title: ngL.ng_models_default,
      selectedProvider: main!.provider,
      selectedModel: main.model,
    );
    if (_mdBool(
      () => rust_md.mdPickAbort(
        isPick: pick is NgPickModel,
        mounted: mounted,
        sameController: identical(c, _c),
      ),
      () => pick is! NgPickModel || !mounted || !identical(c, _c),
    )) {
      return;
    }
    if (_mdBool(
      () => rust_md.mdSameRoute(
        providerSame: (pick as NgPickModel).provider == main.provider,
        modelSame: pick.model == main.model,
      ),
      () =>
          (pick as NgPickModel).provider == main.provider &&
          pick.model == main.model,
    )) {
      return;
    }
    await _commit(
      (confirmed) => c.setMain(pick.provider, pick.model, confirmed: confirmed),
      saved: ngL.profile_default_set_to_chats_with_their_own_model_keep(
        (pick as NgPickModel).model,
      ),
    );
  }

  Future<void> _changeAux(NgAuxTask task) async {
    final c = _c;
    final catalog = c.catalog;
    if (_mdBool(
      () => rust_md.mdChangeAuxRefused(
        catalogNull: catalog == null,
        endpoint: task.endpoint,
        canEdit: c.canEditAux,
      ),
      () => catalog == null || task.endpoint || !c.canEditAux,
    )) {
      return;
    }
    final (label, hint) = ngAuxCopy(task);
    final pick = await showNgModelChoice(
      context,
      catalog: catalog!,
      title: label,
      subtitle: hint,
      selectedProvider:
          _mdCode(
                () => rust_md.mdAuxSelectedCode(usesDefault: task.usesDefault),
                () => task.usesDefault ? 0 : 1,
              ) ==
              0
          ? null
          : task.provider,
      selectedModel:
          _mdCode(
                () => rust_md.mdAuxSelectedCode(usesDefault: task.usesDefault),
                () => task.usesDefault ? 0 : 1,
              ) ==
              0
          ? null
          : task.model,
      offerDefault: true,
      offerEffort: task.effortSupported,
      effort: task.effort,
    );
    if (_mdBool(
      () => rust_md.mdPickNullAbort(
        pickNull: pick == null,
        mounted: mounted,
        sameController: identical(c, _c),
      ),
      () => pick == null || !mounted || !identical(c, _c),
    )) {
      return;
    }
    final id = task.task;
    switch (pick!) {
      case NgPickDefault():
        if (task.usesDefault) return;
        await _commit(
          (confirmed) => c.setAux(id, 'auto', '', confirmed: confirmed),
          saved: ngL.ng_models_saved,
        );
      case NgPickModel(:final provider, :final model):
        if (_mdBool(
          () => rust_md.mdSameRoute(
            providerSame: provider == task.provider,
            modelSame: model == task.model,
          ),
          () => provider == task.provider && model == task.model,
        )) {
          return;
        }
        await _commit(
          (confirmed) => c.setAux(id, provider, model, confirmed: confirmed),
          saved: ngL.ng_models_saved,
        );
      case NgPickEffort(:final effort):
        if (effort == task.effort) return;
        await _commit(
          (confirmed) => c.setAuxEffort(id, effort, confirmed: confirmed),
          saved: ngL.ng_models_saved,
        );
    }
  }

  Future<void> _addFallback() async {
    final c = _c;
    final catalog = c.catalog;
    if (_mdBool(
      () => rust_md.mdAddFallbackRefused(
        catalogNull: catalog == null,
        canEdit: c.canEditFallbacks,
      ),
      () => catalog == null || !c.canEditFallbacks,
    )) {
      return;
    }
    final pick = await showNgModelChoice(
      context,
      catalog: catalog!,
      title: ngL.fallback_add,
      taken: {for (final e in c.fallbackDraft) '${e.provider}/${e.model}'},
    );
    if (_mdBool(
      () => rust_md.mdAddFallbackProceed(
        isPick: pick is NgPickModel,
        sameController: identical(c, _c),
      ),
      () => pick is NgPickModel && identical(c, _c),
    )) {
      c.addFallback((pick as NgPickModel).provider, pick.model);
    }
  }

  Future<void> _changeFallback(int index) async {
    final c = _c;
    final catalog = c.catalog;
    if (_mdBool(
      () => rust_md.mdChangeFallbackRefused(
        catalogNull: catalog == null,
        canEdit: c.canEditFallbacks,
        index: index,
        length: c.fallbackDraft.length,
      ),
      () =>
          catalog == null ||
          !c.canEditFallbacks ||
          index >= c.fallbackDraft.length,
    )) {
      return;
    }
    final entry = c.fallbackDraft[index];
    if (c.fallbackLocked(entry)) return;
    final pick = await showNgModelChoice(
      context,
      catalog: catalog!,
      title: ngL.fallback_title,
      selectedProvider: entry.provider,
      selectedModel: entry.model,
      taken: {
        for (final e in c.fallbackDraft)
          if (!identical(e, entry)) '${e.provider}/${e.model}',
      },
    );
    // The list may have changed while the sheet was open; only the row that
    // was tapped is replaced.
    if (_mdBool(
      () => rust_md.mdReplaceFallbackProceed(
        isPick: pick is NgPickModel,
        sameController: identical(c, _c),
        index: index,
        length: c.fallbackDraft.length,
        sameEntry:
            index < c.fallbackDraft.length &&
            identical(c.fallbackDraft[index], entry),
      ),
      () =>
          pick is NgPickModel &&
          identical(c, _c) &&
          index < c.fallbackDraft.length &&
          identical(c.fallbackDraft[index], entry),
    )) {
      c.replaceFallback(index, (pick as NgPickModel).provider, pick.model);
    }
  }

  Future<void> _saveFallbacks() async {
    final c = _c;
    final result = await c.saveFallbacks();
    if (_mdBool(
      () => rust_md.mdCommitAbort(
        mounted: mounted,
        sameController: identical(c, _c),
      ),
      () => !mounted || !identical(c, _c),
    )) {
      return;
    }
    if (!mounted) return;
    ngToast(
      context,
      _mdCode(
                () => rust_md.mdSavedCode(isSaved: result is NgModelSaved),
                () => result is NgModelSaved ? 0 : 1,
              ) ==
              0
          ? ngL.fallback_saved
          : ngL.fallback_save_failed,
    );
  }

  void _browse(NgCatalogProvider provider) {
    final catalog = _c.catalog;
    if (_mdBool(
      () => rust_md.mdBrowseRefused(catalogNull: catalog == null),
      () => catalog == null,
    )) {
      return;
    }
    showNgModelChoice(
      context,
      catalog: catalog!,
      title: provider.name,
      subtitle: ngL.ng_models_count(provider.totalModels),
      selectable: false,
      onlyProvider: provider.slug,
    );
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) => NgPage(
      title: ngL.ng_models,
      actions: [
        IconButton(
          key: const ValueKey('ng-models-refresh'),
          tooltip: ngL.refresh,
          icon: const Icon(Icons.refresh),
          onPressed: _c.saving ? null : _c.load,
        ),
      ],
      body: Column(
        children: [
          SizedBox(
            height: 2,
            child:
                _mdBool(
                  () => rust_md.mdProgressVisible(
                    saving: _c.saving,
                    loading: _c.loading,
                  ),
                  () => _c.saving || _c.loading,
                )
                ? const LinearProgressIndicator(minHeight: 2)
                : null,
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                // A readable line length on tablets and desktop windows.
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  children: [
                    ..._defaultSection(context),
                    ..._fallbackSection(context),
                    ..._auxSection(context),
                    ..._providerSection(context),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  // ── Default model ─────────────────────────────────────────────────────

  List<Widget> _defaultSection(BuildContext context) {
    final main = _c.main;
    final sectionCode = _mdCode(
      () => rust_md.mdSectionCode(
        failed: _c.mainFailed,
        dataNull: main == null,
        loading: _c.mainLoading,
      ),
      () => _c.mainFailed || (main == null && !_c.mainLoading)
          ? 0
          : main == null
          ? 1
          : 2,
    );
    return [
      NgSectionLabel(ngL.ng_models_default),
      _Intro(
        ngL.changes_the_default_for_use_the_selector_in_a_chat(
          widget.connection.label,
        ),
      ),
      if (sectionCode == 0)
        _Unavailable(
          key: const ValueKey('ng-models-default-unavailable'),
          text: ngL.model_management_unavailable,
          onRetry:
              _mdBool(
                () => rust_md.mdRetryEnabled(saving: _c.saving),
                () => !_c.saving,
              )
              ? _c.load
              : null,
        )
      else if (sectionCode == 1)
        const _Loading()
      else
        NgCard(
          key: const ValueKey('ng-models-default'),
          child: _defaultCard(context, main!),
        ),
    ];
  }

  Widget _defaultCard(BuildContext context, NgMainModel main) {
    final c = NgColors.of(context);
    final catalog = _c.catalog;
    final entry = catalog?.model(main.provider, main.model);
    final price = entry?.price;
    // Only `model/info` says this. The model list marks every model it has
    // no record for as reasoning, so it cannot be used to fill the gap.
    final reasoning = main.reasoning;
    String each(String value) =>
        value == 'free' ? ngL.ng_models_free : ngL.ng_models_per_million(value);
    final pillMask = _mdCode(
      () => rust_md.mdPillMask(
        tools: main.tools == true,
        vision: main.vision == true,
        reasoning: reasoning == true,
        fast: entry?.fast == true,
        limited: entry?.limited == true,
      ),
      () =>
          (main.tools == true ? 1 : 0) |
          (main.vision == true ? 2 : 0) |
          (reasoning == true ? 4 : 0) |
          (entry?.fast == true ? 8 : 0) |
          (entry?.limited == true ? 16 : 0),
    );
    final pills = [
      if (pillMask & 1 != 0) NgPill(ngL.ng_tools),
      if (pillMask & 2 != 0) NgPill(ngL.ng_models_vision),
      if (pillMask & 4 != 0) NgPill(ngL.ng_models_reasoning),
      if (pillMask & 8 != 0) NgPill(ngL.ng_models_fast),
      if (pillMask & 16 != 0)
        NgPill(ngL.ng_models_rate_limited, tone: NgTone.warning),
    ];
    final overridden = _mdBool(
      () => rust_md.mdContextOverridden(
        configContext: main.configContext,
        autoContext: main.autoContext,
      ),
      () =>
          main.configContext > 0 &&
          main.autoContext > 0 &&
          main.autoContext != main.configContext,
    );
    final priceCode = _mdCode(
      () => rust_md.mdPriceCode(
        pricePresent: price != null,
        free: price?.free ?? false,
      ),
      () => price == null
          ? 0
          : price.free
          ? 1
          : 2,
    );
    final priceFacts = _mdCode(
      () => rust_md.mdPriceFactsMask(
        inputShown: price?.input.isNotEmpty ?? false,
        outputShown: price?.output.isNotEmpty ?? false,
        cachePresent: price?.cache != null,
      ),
      () =>
          ((price?.input.isNotEmpty ?? false) ? 1 : 0) |
          ((price?.output.isNotEmpty ?? false) ? 2 : 0) |
          (price?.cache != null ? 4 : 0),
    );
    final facts = [
      if (main.effectiveContext > 0)
        _Fact(
          label: ngL.ng_models_context_window,
          value: ngL.ng_models_token_count(ngTokenCount(main.effectiveContext)),
          note: overridden
              ? ngL.ng_models_context_override(ngTokenCount(main.autoContext))
              : null,
        ),
      if (main.maxOutput != null)
        _Fact(
          label: ngL.ng_models_max_output,
          value: ngL.ng_models_token_count(ngTokenCount(main.maxOutput!)),
        ),
      if (priceCode == 1)
        _Fact(label: ngL.ng_models_input_price, value: ngL.ng_models_free)
      else if (priceCode == 2) ...[
        if (priceFacts & 1 != 0)
          _Fact(label: ngL.ng_models_input_price, value: each(price!.input)),
        if (priceFacts & 2 != 0)
          _Fact(label: ngL.ng_models_output_price, value: each(price!.output)),
        if (priceFacts & 4 != 0)
          _Fact(label: ngL.ng_models_cache_price, value: each(price!.cache!)),
      ],
    ];
    // Shown while a change is possible in principle, so the button does not
    // come and go while something else is being saved.
    final changeable = _mdBool(
      () => rust_md.mdChangeable(
        endpointOnly: _c.endpointOnlyHere,
        catalogPresent: catalog != null,
      ),
      () => !_c.endpointOnlyHere && catalog != null,
    );
    final noteCode = _mdCode(
      () => rust_md.mdNoteCode(
        routeVerified: _c.routeVerified,
        endpointOnly: _c.endpointOnlyHere,
        catalogNull: catalog == null,
        catalogFailed: _c.catalogFailed,
      ),
      () => !_c.routeVerified
          ? 1
          : _c.endpointOnlyHere
          ? 2
          : catalog == null && _c.catalogFailed
          ? 3
          : 0,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    main.model.isEmpty ? '—' : main.model,
                    style: NgType.title.copyWith(color: c.text),
                  ),
                  if (main.provider.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      catalog?.providerName(main.provider) ?? main.provider,
                      style: NgType.bodySmall.copyWith(color: c.text3),
                    ),
                  ],
                ],
              ),
              if (changeable)
                OutlinedButton(
                  key: const ValueKey('ng-models-change-default'),
                  onPressed: _c.canChangeMain ? _changeMain : null,
                  child: Text(ngL.ng_models_change),
                ),
            ],
          ),
        ),
        if (pills.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: pills),
        ],
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 14),
          Divider(color: c.stroke, height: 1),
          const SizedBox(height: 6),
          ...facts,
        ],
        if (noteCode == 1)
          _Note(ngL.model_management_unavailable)
        else if (noteCode == 2)
          _Note(ngL.ng_models_custom_endpoint)
        else if (noteCode == 3)
          _Note(ngL.fallback_discovery_unavailable),
      ],
    );
  }

  // ── Fallback models ───────────────────────────────────────────────────

  List<Widget> _fallbackSection(BuildContext context) {
    final c = NgColors.of(context);
    final config = _c.fallback;
    final rows = _c.fallbackDraft;
    final edit = _c.canEditFallbacks;
    final sectionCode = _mdCode(
      () => rust_md.mdSectionCode(
        failed: _c.fallbackFailed,
        dataNull: config == null,
        loading: _c.fallbackLoading,
      ),
      () => _c.fallbackFailed || (config == null && !_c.fallbackLoading)
          ? 0
          : config == null
          ? 1
          : 2,
    );
    return [
      NgSectionLabel(ngL.fallback_title),
      _Intro(ngL.fallback_notice),
      if (sectionCode == 0)
        _Unavailable(
          key: const ValueKey('ng-fallback-unavailable'),
          text: ngL.fallback_unavailable,
          onRetry:
              _mdBool(
                () => rust_md.mdRetryEnabled(saving: _c.saving),
                () => !_c.saving,
              )
              ? _c.load
              : null,
        )
      else if (sectionCode == 1)
        const _Loading()
      else ...[
        NgCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                  child: Text(
                    ngL.fallback_empty,
                    style: NgType.bodySmall.copyWith(color: c.text3),
                  ),
                ),
              for (var i = 0; i < rows.length; i++) ...[
                _FallbackRow(
                  key: ValueKey('ng-fallback-row-$i'),
                  index: i,
                  entry: rows[i],
                  detail: _routeDetail(rows[i].provider, rows[i].model),
                  locked: _c.fallbackLocked(rows[i]),
                  onChange:
                      _mdCode(
                                () => rust_md.mdFallbackRowMask(
                                  edit: edit,
                                  catalogPresent: _c.catalog != null,
                                  locked: _c.fallbackLocked(rows[i]),
                                  index: i,
                                  length: rows.length,
                                ),
                                () =>
                                    (edit &&
                                            _c.catalog != null &&
                                            !_c.fallbackLocked(rows[i])
                                        ? 1
                                        : 0) |
                                    (edit && i > 0 ? 2 : 0) |
                                    (edit && i < rows.length - 1 ? 4 : 0) |
                                    (edit ? 8 : 0),
                              ) &
                              1 !=
                          0
                      ? () => _changeFallback(i)
                      : null,
                  onUp:
                      _mdCode(
                                () => rust_md.mdFallbackRowMask(
                                  edit: edit,
                                  catalogPresent: _c.catalog != null,
                                  locked: _c.fallbackLocked(rows[i]),
                                  index: i,
                                  length: rows.length,
                                ),
                                () =>
                                    (edit &&
                                            _c.catalog != null &&
                                            !_c.fallbackLocked(rows[i])
                                        ? 1
                                        : 0) |
                                    (edit && i > 0 ? 2 : 0) |
                                    (edit && i < rows.length - 1 ? 4 : 0) |
                                    (edit ? 8 : 0),
                              ) &
                              2 !=
                          0
                      ? () => _c.moveFallback(i, -1)
                      : null,
                  onDown:
                      _mdCode(
                                () => rust_md.mdFallbackRowMask(
                                  edit: edit,
                                  catalogPresent: _c.catalog != null,
                                  locked: _c.fallbackLocked(rows[i]),
                                  index: i,
                                  length: rows.length,
                                ),
                                () =>
                                    (edit &&
                                            _c.catalog != null &&
                                            !_c.fallbackLocked(rows[i])
                                        ? 1
                                        : 0) |
                                    (edit && i > 0 ? 2 : 0) |
                                    (edit && i < rows.length - 1 ? 4 : 0) |
                                    (edit ? 8 : 0),
                              ) &
                              4 !=
                          0
                      ? () => _c.moveFallback(i, 1)
                      : null,
                  onRemove:
                      _mdCode(
                                () => rust_md.mdFallbackRowMask(
                                  edit: edit,
                                  catalogPresent: _c.catalog != null,
                                  locked: _c.fallbackLocked(rows[i]),
                                  index: i,
                                  length: rows.length,
                                ),
                                () =>
                                    (edit &&
                                            _c.catalog != null &&
                                            !_c.fallbackLocked(rows[i])
                                        ? 1
                                        : 0) |
                                    (edit && i > 0 ? 2 : 0) |
                                    (edit && i < rows.length - 1 ? 4 : 0) |
                                    (edit ? 8 : 0),
                              ) &
                              8 !=
                          0
                      ? () => _c.removeFallback(i)
                      : null,
                ),
                Divider(height: 1, color: c.stroke),
              ],
              NgRow(
                key: const ValueKey('ng-fallback-add'),
                icon: Icons.add,
                title: ngL.fallback_add,
                onTap:
                    _mdBool(
                      () => rust_md.mdFallbackAddEnabled(
                        edit: edit,
                        catalogPresent: _c.catalog != null,
                      ),
                      () => edit && _c.catalog != null,
                    )
                    ? _addFallback
                    : null,
              ),
            ],
          ),
        ),
        if (_mdBool(
          () => rust_md.mdCatalogNote(
            catalogNull: _c.catalog == null,
            catalogFailed: _c.catalogFailed,
          ),
          () => _c.catalog == null && _c.catalogFailed,
        ))
          _Note(ngL.fallback_discovery_unavailable),
        if (_c.fallbackDirty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                NgPill(ngL.ng_models_unsaved, tone: NgTone.warning),
                TextButton(
                  key: const ValueKey('ng-fallback-discard'),
                  onPressed: edit ? _c.revertFallbacks : null,
                  child: Text(ngL.ng_models_discard),
                ),
                FilledButton(
                  key: const ValueKey('ng-fallback-save'),
                  onPressed: edit ? _saveFallbacks : null,
                  child: Text(ngL.fallback_save),
                ),
              ],
            ),
          ),
        if (config!.legacyEntries.isNotEmpty) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              ngL.fallback_legacy_title,
              style: NgType.label.copyWith(color: c.text2),
            ),
          ),
          _Intro(ngL.fallback_legacy_notice),
          NgCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in config.legacyEntries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: _RouteText(
                      model: entry.model,
                      detail: _routeDetail(entry.provider, entry.model),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    ];
  }

  /// `Anthropic · $3.00 in · $15.00 out per 1M tokens`.
  String _routeDetail(String provider, String model) {
    final catalog = _c.catalog;
    final price = ngPriceLine(catalog?.model(provider, model)?.price);
    final name = catalog?.providerName(provider) ?? provider;
    return price == null ? name : '$name · $price';
  }

  // ── Helper tasks ──────────────────────────────────────────────────────

  List<Widget> _auxSection(BuildContext context) {
    final tasks = _c.auxTasks;
    final sectionCode = _mdCode(
      () => rust_md.mdSectionCode(
        failed: _c.auxFailed,
        dataNull: tasks == null,
        loading: _c.auxLoading,
      ),
      () => _c.auxFailed || (tasks == null && !_c.auxLoading)
          ? 0
          : tasks == null
          ? 1
          : 2,
    );
    return [
      NgSectionLabel(ngL.auxiliary_models),
      _Intro(ngL.ng_models_aux_hint),
      if (sectionCode == 0)
        _Unavailable(
          key: const ValueKey('ng-aux-unavailable'),
          text: ngL.auxiliary_unavailable,
          onRetry:
              _mdBool(
                () => rust_md.mdRetryEnabled(saving: _c.saving),
                () => !_c.saving,
              )
              ? _c.load
              : null,
        )
      else if (sectionCode == 1)
        const _Loading()
      else
        NgCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _separated(context, [
              for (final task in tasks!) _auxRow(context, task),
            ]),
          ),
        ),
    ];
  }

  Widget _auxRow(BuildContext context, NgAuxTask task) {
    final c = NgColors.of(context);
    final catalog = _c.catalog;
    final (label, hint) = ngAuxCopy(task);
    final editable = _mdBool(
      () => rust_md.mdAuxEditable(
        endpoint: task.endpoint,
        catalogPresent: catalog != null,
      ),
      () => !task.endpoint && catalog != null,
    );
    final auxValueCode = _mdCode(
      () => rust_md.mdAuxValueCode(
        endpoint: task.endpoint,
        usesDefault: task.usesDefault,
        effectiveNull: task.effectiveModel == null,
      ),
      () => task.endpoint
          ? 0
          : task.usesDefault && task.effectiveModel == null
          ? 1
          : 2,
    );
    // The value is a pill so it reads as a setting, apart from the task's
    // name and description above it.
    final String model;
    final String? detail;
    if (auxValueCode == 0) {
      model = task.model;
      detail = ngL.ng_models_custom_endpoint;
    } else if (auxValueCode == 1) {
      model = '';
      detail = null;
    } else {
      final provider = task.usesDefault
          ? task.effectiveProvider ?? ''
          : task.provider;
      model = task.usesDefault ? task.effectiveModel! : task.model;
      detail = provider.isEmpty ? null : _routeDetail(provider, model);
    }
    final auxPillCode = _mdCode(
      () => rust_md.mdAuxPillCode(
        modelEmpty: model.isEmpty,
        endpoint: task.endpoint,
      ),
      () => model.isEmpty && !task.endpoint
          ? 0
          : model.isNotEmpty
          ? 1
          : 2,
    );
    final value = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (auxPillCode == 0)
              NgPill(ngL.ng_models_uses_default)
            else if (auxPillCode == 1)
              NgPill(
                model,
                tone:
                    _mdCode(
                          () => rust_md.mdAuxToneCode(endpoint: task.endpoint),
                          () => task.endpoint ? 0 : 1,
                        ) ==
                        0
                    ? NgTone.neutral
                    : NgTone.accent,
              ),
            if (task.effort != null)
              NgPill(
                _effortName(task.effort!),
                icon: Icons.psychology_outlined,
              ),
          ],
        ),
        if (detail != null) ...[
          const SizedBox(height: 6),
          Text(detail, style: NgType.caption.copyWith(color: c.text3)),
        ],
      ],
    );
    return InkWell(
      key: ValueKey('ng-aux-${task.task}'),
      borderRadius: BorderRadius.circular(NgRadii.md),
      onTap:
          _mdBool(
            () => rust_md.mdAuxTapEnabled(
              editable: editable,
              canEdit: _c.canEditAux,
            ),
            () => editable && _c.canEditAux,
          )
          ? () => _changeAux(task)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: _rowTitle.copyWith(color: c.text)),
                  if (_mdBool(
                    () => rust_md.mdDetailShown(
                      detailPresent: hint != null,
                      detailNonempty: hint?.isNotEmpty ?? false,
                    ),
                    () => hint != null && hint.isNotEmpty,
                  )) ...[
                    const SizedBox(height: 2),
                    Text(hint!, style: NgType.caption.copyWith(color: c.text3)),
                  ],
                  const SizedBox(height: 8),
                  value,
                ],
              ),
            ),
            if (editable) ...[
              const SizedBox(width: 12),
              Icon(Icons.chevron_right, size: 18, color: c.text3),
            ],
          ],
        ),
      ),
    );
  }

  // ── Providers ─────────────────────────────────────────────────────────

  List<Widget> _providerSection(BuildContext context) {
    final c = NgColors.of(context);
    final preferences = NgScope.maybeOf(context)?.prefs;
    final catalog = _c.catalog;
    final conn = widget.connection;
    final sectionCode = _mdCode(
      () => rust_md.mdProviderSectionCode(
        catalogNull: catalog == null,
        catalogLoading: _c.catalogLoading,
        providersEmpty: catalog?.providers.isEmpty ?? false,
      ),
      () => catalog == null && !_c.catalogLoading
          ? 0
          : catalog == null
          ? 1
          : catalog.providers.isEmpty
          ? 2
          : 3,
    );
    return [
      NgSectionLabel(ngL.ng_models_providers),
      if (sectionCode == 0)
        _Unavailable(
          key: const ValueKey('ng-providers-unavailable'),
          text: ngL.fallback_discovery_unavailable,
          onRetry:
              _mdBool(
                () => rust_md.mdRetryEnabled(saving: _c.saving),
                () => !_c.saving,
              )
              ? _c.load
              : null,
        )
      else if (sectionCode == 1)
        const _Loading()
      else if (sectionCode == 2)
        NgCard(
          child: Text(
            ngL.ng_no_providers_are_set_up_on,
            style: NgType.bodySmall.copyWith(color: c.text3),
          ),
        )
      else
        NgCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _separated(context, [
              for (final provider in catalog!.providers)
                _ProviderRow(
                  key: ValueKey('ng-provider-${provider.slug}'),
                  provider: provider,
                  inUse: provider.slug == _c.main?.provider,
                  onTap:
                      _mdBool(
                        () => rust_md.mdProviderTapEnabled(
                          modelsEmpty: provider.models.isEmpty,
                        ),
                        () => provider.models.isNotEmpty,
                      )
                      ? () => _browse(provider)
                      : null,
                ),
            ]),
          ),
        ),
      const SizedBox(height: 12),
      NgCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          children: [
            NgRow(
              icon: Icons.key_outlined,
              title: ngL.ng_provider_sign_in,
              subtitle: ngL.ng_connect_provider_accounts_with_oauth,
              onTap: () => _push(
                ProviderOAuthScreen(
                  connection: conn,
                  dashboardClient: widget.client,
                  flowStore:
                      _mdBool(
                        () => rust_md.mdFlowStorePresent(
                          preferencesNull: preferences == null,
                        ),
                        () => preferences != null,
                      )
                      ? ProviderOAuthFlowStore(preferences!)
                      : null,
                  onProviderChanged: () {
                    unawaited(
                      NgModelCapabilities.of(widget.client).invalidate(),
                    );
                    _c.load();
                  },
                ),
              ),
            ),
            NgRow(
              icon: Icons.account_balance_wallet_outlined,
              title: ngL.ng_nous_portal,
              subtitle: ngL.ng_subscription_credits_and_usage,
              onTap: () => _push(NousPortalScreen(connection: conn)),
            ),
          ],
        ),
      ),
    ];
  }
}

/// The name of a multi-line row: a step above the lines under it.
final _rowTitle = NgType.label.copyWith(
  fontSize: 14,
  fontWeight: FontWeight.w600,
);

/// [rows] with a hairline between each pair, for rows of several lines.
List<Widget> _separated(BuildContext context, List<Widget> rows) => [
  for (final (i, row) in rows.indexed) ...[
    if (_mdBool(() => rust_md.mdSeparator(index: i), () => i > 0))
      Divider(height: 1, color: NgColors.of(context).stroke),
    row,
  ],
];

/// A sentence under a section label saying what the section is for.
class _Intro extends StatelessWidget {
  const _Intro(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
    child: Text(
      text,
      style: NgType.bodySmall.copyWith(color: NgColors.of(context).text3),
    ),
  );
}

/// A sentence under a card's content explaining its state.
class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
    child: Text(
      text,
      style: NgType.bodySmall.copyWith(color: NgColors.of(context).text2),
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const NgCard(
    child: Center(
      child: SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
  );
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({super.key, required this.text, required this.onRetry});
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return NgCard(
      borderColor: c.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: NgType.bodySmall.copyWith(color: c.text)),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: onRetry, child: Text(ngL.ng_retry)),
        ],
      ),
    );
  }
}

/// One labelled value in the default model's card.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value, this.note});
  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: NgType.bodySmall.copyWith(color: c.text2),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: NgType.label.copyWith(color: c.text),
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 2),
            Text(note!, style: NgType.caption.copyWith(color: c.text3)),
          ],
        ],
      ),
    );
  }
}

/// A model with its provider and price underneath.
class _RouteText extends StatelessWidget {
  const _RouteText({required this.model, this.detail});
  final String model;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(model, style: NgType.label.copyWith(color: c.text)),
        if (_mdBool(
          () => rust_md.mdDetailShown(
            detailPresent: detail != null,
            detailNonempty: detail?.isNotEmpty ?? false,
          ),
          () => detail != null && detail!.isNotEmpty,
        )) ...[
          const SizedBox(height: 2),
          Text(detail!, style: NgType.caption.copyWith(color: c.text3)),
        ],
      ],
    );
  }
}

class _FallbackRow extends StatelessWidget {
  const _FallbackRow({
    super.key,
    required this.index,
    required this.entry,
    required this.detail,
    required this.locked,
    required this.onChange,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final int index;
  final FallbackEntry entry;
  final String detail;
  final bool locked;

  /// Chooses another model for this row; null when it cannot be changed.
  final VoidCallback? onChange;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    Widget button(String name, IconData icon, String tip, VoidCallback? run) =>
        IconButton(
          key: ValueKey('ng-fallback-$name-$index'),
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: run,
          color: c.text2,
          icon: Icon(icon, size: 20),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  '${index + 1}',
                  style: NgType.label.copyWith(color: c.text3),
                ),
              ),
              Expanded(
                child: onChange == null
                    ? _RouteText(model: entry.model, detail: detail)
                    : Tooltip(
                        message: ngL.ng_models_change,
                        child: InkWell(
                          key: ValueKey('ng-fallback-change-$index'),
                          onTap: onChange,
                          borderRadius: BorderRadius.circular(NgRadii.md),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _RouteText(
                                    model: entry.model,
                                    detail: detail,
                                  ),
                                ),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: c.text3,
                                ),
                                const SizedBox(width: 4),
                              ],
                            ),
                          ),
                        ),
                      ),
              ),
              button('up', Icons.arrow_upward, ngL.fallback_move_up, onUp),
              button(
                'down',
                Icons.arrow_downward,
                ngL.fallback_move_down,
                onDown,
              ),
              button('remove', Icons.close, ngL.ng_remove, onRemove),
            ],
          ),
          if (locked)
            Padding(
              padding: const EdgeInsets.only(left: 26, top: 2),
              child: Text(
                ngL.fallback_routing_read_only,
                style: NgType.caption.copyWith(color: c.text3),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    super.key,
    required this.provider,
    required this.inUse,
    required this.onTap,
  });

  final NgCatalogProvider provider;
  final bool inUse;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final p = provider;
    final pillsMask = _mdCode(
      () => rust_md.mdProviderPillsMask(inUse: inUse, limited: p.limited),
      () => (inUse ? 1 : 0) | (p.limited ? 2 : 0),
    );
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(NgRadii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, style: _rowTitle.copyWith(color: c.text)),
                      const SizedBox(height: 2),
                      Text(
                        ngL.ng_models_count(p.totalModels),
                        style: NgType.caption.copyWith(color: c.text3),
                      ),
                      if (pillsMask != 0) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (pillsMask & 1 != 0)
                              NgPill(ngL.ng_models_in_use, tone: NgTone.accent),
                            if (pillsMask & 2 != 0)
                              NgPill(
                                ngL.ng_models_rate_limited,
                                tone: NgTone.warning,
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right, size: 18, color: c.text3),
                ],
              ],
            ),
            if (_mdBool(
              () => rust_md.mdLimitedResetShown(
                limited: p.limited,
                untilPresent: p.limitedUntil != null,
              ),
              () => p.limited && p.limitedUntil != null,
            ))
              _small(
                c,
                ngL.provider_quota_reset(ngStamp(context, p.limitedUntil!)),
              ),
            if (p.warning != null) _small(c, p.warning!, color: c.warning),
            for (final window in p.windows) _UsageBar(window),
            for (final (i, account) in p.accounts.indexed) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _mdBool(
                          () => rust_md.mdAccountLabelFallback(
                            labelEmpty: account.label.isEmpty,
                          ),
                          () => account.label.isEmpty,
                        )
                        ? '${ngL.provider_quota_account} ${i + 1}'
                        : account.label,
                    style: NgType.caption.copyWith(
                      color: c.text2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (account.state == 'limited')
                    NgPill(ngL.ng_models_rate_limited, tone: NgTone.warning),
                ],
              ),
              if (_mdBool(
                () => rust_md.mdAccountResetShown(
                  stateLimited: account.state == 'limited',
                  resetsPresent: account.resetsAt != null,
                ),
                () => account.state == 'limited' && account.resetsAt != null,
              ))
                _small(
                  c,
                  ngL.provider_quota_reset(ngStamp(context, account.resetsAt!)),
                ),
              for (final window in account.windows) _UsageBar(window),
            ],
          ],
        ),
      ),
    );
  }

  Widget _small(NgColors c, String text, {Color? color}) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Text(text, style: NgType.caption.copyWith(color: color ?? c.text3)),
  );
}

/// One allowance window: its name, how much is used and when it resets.
class _UsageBar extends StatelessWidget {
  const _UsageBar(this.window);
  final NgUsageWindow window;

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final used = window.usedPercent.round();
    final reset = window.resetsAt;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 2,
              children: [
                Text(
                  window.label,
                  style: NgType.caption.copyWith(color: c.text2),
                ),
                Text(
                  ngL.provider_quota_percent(
                    '$used',
                    '${_mdCode(() => rust_md.mdUsageRemaining(usedRounded: used), () => 100 - used)}',
                  ),
                  style: NgType.caption.copyWith(color: c.text3),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(NgRadii.full),
            child: LinearProgressIndicator(
              value: _mdNum(
                () => rust_md.mdUsageFraction(usedPercent: window.usedPercent),
                () => window.usedPercent / 100,
              ),
              minHeight: 4,
              color:
                  _mdBool(
                    () => rust_md.mdUsageWarning(usedRounded: used),
                    () => used >= 90,
                  )
                  ? c.warning
                  : c.accent,
              backgroundColor: c.surface3,
            ),
          ),
          if (reset != null) ...[
            const SizedBox(height: 4),
            Text(
              ngL.provider_quota_reset(ngStamp(context, reset)),
              style: NgType.caption.copyWith(color: c.text3),
            ),
          ],
        ],
      ),
    );
  }
}
