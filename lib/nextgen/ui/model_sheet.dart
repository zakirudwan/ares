// Model and thinking-level picker (Kyllene's model sheet): thinking levels,
// search, starred and recent models, then every configured provider.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/screens/model_picker_settings_screen.dart';
import '../../core/services/model_admin.dart';
import '../../core/services/model_picker_visibility.dart';
import '../data/chat_controller.dart';
import '../nextgen_preferences.dart';
import '../theme/nextgen_theme.dart';
import '../data/model_capabilities.dart';
import 'cloud_providers_page.dart';
import 'models_page.dart';
import 'nextgen_scope.dart';
import 'provider_logos.dart';
import 'widgets.dart';
import '../nextgen_l10n.dart';
import '../../src/rust/api/model_sheet.dart' as rust_msh;
import '../../src/rust/api/model_wheel.dart' as rust_mw;
import '../../src/rust/frb_generated.dart' show RustLib;

part 'model_wheel_sheet.dart';

bool _rustMwInitStarted = false;

void _noteRustMwFailure() {
  if (!_rustMwInitStarted) {
    _rustMwInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

bool _mwBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustMwFailure();
    return fallback();
  }
}

int _mwCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustMwFailure();
    return fallback();
  }
}

double _mwDouble(double Function() call, double Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustMwFailure();
    return fallback();
  }
}

/// Reasoning levels, weakest first, as `config.set reasoning` takes them.
List<(String, String)> get ngEfforts => [
  ('none', ngL.ng_off),
  ('minimal', ngL.ng_minimal),
  ('low', ngL.ng_low),
  ('medium', ngL.ng_medium),
  ('high', ngL.ng_high),
  ('xhigh', ngL.ng_extra_high),
  ('max', ngL.ng_max),
  ('ultra', ngL.ng_ultra),
];

String ngEffortLabel(String? wire) {
  final entry = ngEfforts.where((e) => e.$1 == wire).firstOrNull;
  final code = _mwCode(
    () => rust_msh.mshEffortLabelCode(found: entry != null),
    () => entry != null ? 1 : 0,
  );
  return code == 1 ? entry!.$2 : ngL.ng_default;
}

/// `Ultra→Max` when the gateway stamps a different wire effort, otherwise the
/// picked level. Nothing is inferred when the wire value is still unknown.
String ngRouteEffortLabel(String? effort, String? wire) {
  final clamp = reasoningEffortClamp(effort, wire);
  final picked = clamp == null
      ? null
      : ngEfforts.where((e) => e.$1 == clamp.picked).firstOrNull?.$2;
  final sent = clamp == null
      ? null
      : ngEfforts.where((e) => e.$1 == clamp.wire).firstOrNull?.$2;
  final code = _mwCode(
    () => rust_msh.mshRouteLabelCode(
      clampPresent: clamp != null,
      pickedFound: picked != null,
      sentFound: sent != null,
    ),
    () => clamp == null
        ? 0
        : picked != null && sent != null
        ? 1
        : picked != null
        ? 2
        : sent != null
        ? 3
        : 4,
  );
  return switch (code) {
    1 => '$picked→$sent',
    2 => '$picked→${clamp!.wire}',
    3 => '${clamp!.picked}→$sent',
    4 => '${clamp!.picked}→${clamp.wire}',
    _ => ngEffortLabel(effort),
  };
}

class NgModelChoice {
  final String provider;
  final String providerName;
  final String model;
  const NgModelChoice(this.provider, this.providerName, this.model);
  String get key => '$provider/$model';
}

class NgProviderModels {
  final String slug;
  final String name;
  final List<String> models;
  const NgProviderModels(this.slug, this.name, this.models);
}

List<NgProviderModels> parseModelOptions(Map<String, dynamic> data) {
  final out = <NgProviderModels>[];
  final seen = <String>{};
  for (final row in (data['providers'] as List? ?? const [])) {
    if (row is! Map) continue;
    final slugRaw = row['slug'];
    final idRaw = slugRaw == null ? row['id'] : null;
    final slugSource = _mwCode(
      () => rust_msh.mshParseSlugSourceCode(
        slugPresent: slugRaw != null,
        idPresent: idRaw != null,
      ),
      () => slugRaw != null
          ? 1
          : idRaw != null
          ? 2
          : 0,
    );
    final slug = slugSource == 1
        ? slugRaw.toString()
        : slugSource == 2
        ? idRaw.toString()
        : null;
    final slugSeen = slug != null && slug.isNotEmpty
        ? seen.contains(slug)
        : false;
    final rowCode = _mwCode(
      () => rust_msh.mshParseRowCode(
        isMap: true,
        slugPresent: slug != null,
        slugEmpty: slug?.isEmpty ?? false,
        slugSeen: slugSeen,
      ),
      () => slug != null && slug.isNotEmpty && !slugSeen ? 1 : 0,
    );
    if (rowCode == 0) continue;
    seen.add(slug!);
    final unavailable = {
      for (final m in (row['unavailable_models'] as List? ?? const [])) '$m',
    };
    final models = <String>[];
    for (final m in (row['models'] as List? ?? const [])) {
      final modelIdRaw = m is Map ? m['id'] : null;
      final modelNameRaw = m is Map && modelIdRaw == null ? m['name'] : null;
      final idSource = _mwCode(
        () => rust_msh.mshParseModelIdSourceCode(
          isMap: m is Map,
          selfPresent: m != null,
          idPresent: modelIdRaw != null,
          namePresent: modelNameRaw != null,
        ),
        () => m is Map
            ? modelIdRaw != null
                  ? 1
                  : modelNameRaw != null
                  ? 2
                  : 0
            : m != null
            ? 3
            : 0,
      );
      final id = switch (idSource) {
        1 => modelIdRaw.toString(),
        2 => modelNameRaw.toString(),
        3 => m.toString(),
        _ => null,
      };
      final unavailableContains = id != null && id.isNotEmpty
          ? unavailable.contains(id)
          : false;
      final alreadyInModels =
          id != null && id.isNotEmpty && !unavailableContains
          ? models.contains(id)
          : false;
      final modelCode = _mwCode(
        () => rust_msh.mshParseModelCode(
          idPresent: id != null,
          idEmpty: id?.isEmpty ?? false,
          unavailableContains: unavailableContains,
          alreadyInModels: alreadyInModels,
        ),
        () =>
            id != null &&
                id.isNotEmpty &&
                !unavailableContains &&
                !alreadyInModels
            ? 1
            : 0,
      );
      if (modelCode == 1) models.add(id!);
    }
    final nameRaw = models.isEmpty ? null : row['name'];
    final name = nameRaw?.toString();
    final providerCode = _mwCode(
      () => rust_msh.mshParseProviderCode(
        modelsEmpty: models.isEmpty,
        namePresent: name != null,
        nameEmpty: name?.isEmpty ?? false,
      ),
      () => models.isEmpty
          ? 0
          : name != null && name.isNotEmpty
          ? 2
          : 1,
    );
    if (providerCode == 0) continue;
    out.add(NgProviderModels(slug, providerCode == 2 ? name! : slug, models));
  }
  return out;
}

typedef NgModelPickerData = ({
  List<NgProviderModels> providers,
  Set<String> configuredSlugs,
  ModelPickerVisibility visibility,
});

Future<NgModelPickerData> _loadNgModelPickerData(BuildContext context) async {
  final scope = NgScope.of(context);
  final visibility = ModelPickerVisibilityStore.read(
    scope.prefs,
    ModelPickerVisibilityStore.identityOf(scope.connection),
  );
  final inventory = await loadModelPickerInventory(
    ModelPickerSource.dashboard(scope.gateway.dashboard),
    visibility: visibility,
  );
  return (
    providers: parseModelOptions(inventory.options),
    configuredSlugs: inventory.automaticallyConfiguredSlugs,
    visibility: visibility,
  );
}

({List<NgProviderModels> providers, bool hiddenByUser}) _visibleNgProviders(
  List<NgProviderModels> providers,
  Set<String> configuredSlugs,
  ModelPickerVisibility visibility,
  NgChatController chat,
) {
  final pinnedProvider = chat.provider;
  final pinnedModel = chat.model;
  final result = filterModelPickerChoices(
    [
      for (final p in providers)
        for (final m in p.models) (provider: p.slug, model: m),
    ],
    automaticallyConfigured: configuredSlugs,
    visibility: visibility,
    pinned:
        _mwBool(
          () => rust_msh.mshPinnedPresent(
            providerPresent: pinnedProvider != null,
            modelPresent: pinnedModel != null,
          ),
          () => pinnedProvider != null && pinnedModel != null,
        )
        ? (provider: pinnedProvider!, model: pinnedModel!)
        : null,
  );
  final byProvider = <String, List<String>>{};
  for (final pair in result.visible) {
    byProvider.putIfAbsent(pair.provider, () => []).add(pair.model);
  }
  return (
    providers: [
      for (final p in providers)
        if (_mwBool(
          () => rust_msh.mshVisibleProviderShown(
            hasVisibleModels: byProvider[p.slug] != null,
          ),
          () => byProvider[p.slug] != null,
        ))
          NgProviderModels(p.slug, p.name, byProvider[p.slug]!),
    ],
    hiddenByUser: result.hiddenByUser,
  );
}

/// Shared selection path for the classic list and wheel, including deferred
/// sessions, model-switch confirmation, recents and user-facing failures.
Future<void> _pickNgModelChoice(
  BuildContext context,
  NgChatController chat,
  NgModelChoice choice,
) async {
  final prefs = NgScope.of(context).prefs;
  try {
    var result = await chat.setModel(
      provider: choice.provider,
      model: choice.model,
    );
    if (!context.mounted) return;
    if (result is NgModelSwitchNeedsConfirmation) {
      final confirmMessage = result.message;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(ngL.ng_confirm_model_switch),
          content: Text(confirmMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(ngL.ng_cancel),
            ),
            FilledButton(
              key: const Key('ng-confirm-model-switch'),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(ngL.ng_switch),
            ),
          ],
        ),
      );
      final confirmCode = _mwCode(
        () => rust_msh.mshPickConfirmCode(
          isNeedsConfirmation: true,
          confirmedTrue: confirmed == true,
          mounted: context.mounted,
        ),
        () => confirmed != true || !context.mounted ? 1 : 2,
      );
      if (confirmCode == 1) return;
      result = await chat.setModel(
        provider: choice.provider,
        model: choice.model,
        confirm: true,
      );
      if (!context.mounted) return;
    }
    final kind = switch (result) {
      NgModelSwitchDone() => 0,
      NgModelSwitchDeferred() => 1,
      NgModelSwitchNeedsConfirmation() => 2,
      NgModelSwitchFailed() => 3,
    };
    final outcome = _mwCode(
      () => rust_msh.mshPickOutcomeCode(kind: kind),
      () => kind == 0
          ? 0
          : kind == 1
          ? 1
          : 2,
    );
    if (outcome == 0) {
      await NextGenPreferences.pushRecentModel(prefs, choice.key);
      if (context.mounted) Navigator.pop(context);
    } else if (outcome == 1) {
      await NextGenPreferences.pushRecentModel(prefs, choice.key);
      if (context.mounted) {
        ngToast(context, ngL.ng_model_switches_next_turn(choice.model));
        Navigator.pop(context);
      }
    } else {
      final message = switch (result) {
        NgModelSwitchNeedsConfirmation(:final message) => message,
        NgModelSwitchFailed(:final message) => message,
        _ => '',
      };
      ngToast(context, message);
    }
  } catch (e) {
    if (context.mounted) ngToast(context, ngL.ng_couldn_t_switch_model(e));
  }
}

/// navigator's bottom sheet.
Future<void> showNgModelSheet(BuildContext context, NgChatController chat) {
  final scope = NgScope.of(context);
  final wheelPref = scope.prefs.getBool(NextGenPreferences.wheelModelPickerKey);
  final wheel =
      _mwCode(
        () => rust_msh.mshSheetKindCode(
          prefPresent: wheelPref != null,
          prefValue: wheelPref ?? false,
        ),
        () => wheelPref == null || wheelPref ? 1 : 0,
      ) ==
      1;
  return showNgSheet<void>(
    context,
    builder: (_) => NgScope(
      connManager: scope.connManager,
      gateway: scope.gateway,
      connections: scope.connections,
      switchTo: scope.switchTo,
      switchServerProfile: scope.switchServerProfile,
      testProfileLoader: scope.testProfileLoader,
      addGateway: scope.addGateway,
      signOut: scope.signOut,
      reload: scope.reload,
      signInAgain: scope.signInAgain,
      child: wheel ? _NgModelWheelSheet(chat: chat) : _ModelSheet(chat: chat),
    ),
  );
}

/// On the device account, describes where a model runs and its actual tools.
/// Unknown capabilities deliberately produce no badge.
Widget? ngModelCapabilityBadge(
  NgModelChoice choice,
  NgModelCapabilities? capabilities,
) {
  final caps = capabilities;
  final cap = caps?.forModel(choice.provider, choice.model);
  final toolsCode = cap == null
      ? 0
      : switch (cap.tools) {
          NgToolAvailability.unknown => 0,
          NgToolAvailability.none => 1,
          NgToolAvailability.available => 2,
        };
  final badgeCode = _mwCode(
    () => rust_msh.mshBadgeCode(
      capsPresent: caps != null,
      onDevice: cap?.onDevice ?? false,
      toolsCode: toolsCode,
    ),
    () => caps == null
        ? 0
        : cap!.onDevice
        ? 1
        : toolsCode == 2
        ? 2
        : toolsCode == 1
        ? 3
        : 0,
  );
  if (badgeCode == 0) return null;
  final key = ValueKey('ng-model-badge-${choice.key}');
  if (badgeCode == 1) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: NgPill(
        ngL.ng_model_badge_on_device,
        key: key,
        icon: Icons.phone_android_rounded,
        tone: NgTone.warning,
      ),
    );
  }
  final text = badgeCode == 2
      ? ngL.ng_model_badge_tools(ngToolsetList(cap!.toolsetLabels))
      : ngL.ng_model_badge_no_tools;
  return Align(
    alignment: AlignmentDirectional.centerStart,
    child: NgPill(
      text,
      key: key,
      icon: Icons.build_outlined,
      tone: badgeCode == 2 ? NgTone.accent : NgTone.neutral,
    ),
  );
}

class _ModelSheet extends StatefulWidget {
  const _ModelSheet({required this.chat});
  final NgChatController chat;

  @override
  State<_ModelSheet> createState() => _ModelSheetState();
}

class _ModelSheetState extends State<_ModelSheet> {
  List<NgProviderModels>? _providers;
  Set<String> _configuredSlugs = const {};
  ModelPickerVisibility _visibility = ModelPickerVisibility.empty;
  String? _error;
  String _query = '';
  String? _providerFilter;
  bool _switching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Server-reported capabilities, for the device account only.
  NgModelCapabilities? _capabilities;

  Future<void> _load() async {
    try {
      final scope = NgScope.of(context);
      if (scope.connection.isLocalDevice) {
        final caps = _capabilities = NgModelCapabilities.of(
          scope.gateway.dashboard,
        );
        unawaited(
          caps.load().whenComplete(() {
            if (mounted) setState(() {});
          }),
        );
      }
      final data = await _loadNgModelPickerData(context);
      if (mounted) {
        setState(() {
          _providers = data.providers;
          _configuredSlugs = data.configuredSlugs;
          _visibility = data.visibility;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _pick(NgModelChoice choice) async {
    if (!_mwBool(
      () => rust_msh.mshPickAllowed(switching: _switching),
      () => !_switching,
    )) {
      return;
    }
    setState(() => _switching = true);
    try {
      await _pickNgModelChoice(context, widget.chat, choice);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _toggleStar(String key) async {
    final prefs = NgScope.of(context).prefs;
    final starred = [...NextGenPreferences.starredModels(prefs)];
    final toggleCode = _mwCode(
      () => rust_msh.mshStarToggleCode(contains: starred.contains(key)),
      () => starred.contains(key) ? 0 : 1,
    );
    if (toggleCode == 0) {
      starred.remove(key);
    } else {
      starred.insert(0, key);
    }
    await NextGenPreferences.setStarredModels(prefs, starred);
    if (mounted) setState(() {});
  }

  /// On the device account: where [m] runs and which tools it gets, from
  /// the server. Nothing is shown for an unconfirmed answer.
  Widget? _badge(NgModelChoice m) => ngModelCapabilityBadge(m, _capabilities);

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final prefs = NgScope.of(context).prefs;
    final chat = widget.chat;
    final providers = _providers;
    // Automatic offers the providers the gateway reports as configured, and
    // the user's Model picker settings adjust that (filterModelPickerChoices,
    // shared with the Classic picker). The provider+model pair the session is
    // pinned to always stays visible, but only that exact pair and only when
    // it really exists in the inventory.
    List<NgProviderModels>? shownProviders;
    var hiddenByUser = false;
    if (providers != null) {
      final result = _visibleNgProviders(
        providers,
        _configuredSlugs,
        _visibility,
        chat,
      );
      shownProviders = result.providers;
      hiddenByUser = result.hiddenByUser;
    }
    final visibleProviders = [
      for (final p in shownProviders ?? const <NgProviderModels>[])
        if (_mwBool(
          () => rust_msh.mshProviderFilterShown(
            filterPresent: _providerFilter != null,
            slugEq: p.slug == _providerFilter,
          ),
          () => _providerFilter == null || p.slug == _providerFilter,
        ))
          p,
    ];
    final all = <String, NgModelChoice>{
      for (final p in visibleProviders)
        for (final m in p.models)
          '${p.slug}/$m': NgModelChoice(p.slug, p.name, m),
    };
    final starred = NextGenPreferences.starredModels(prefs);
    final recent = NextGenPreferences.recentModels(prefs);
    final q = _query.toLowerCase();
    bool matches(NgModelChoice m) {
      final modelContains = q.isEmpty
          ? false
          : m.model.toLowerCase().contains(q);
      final providerNameContains = q.isEmpty || modelContains
          ? false
          : m.providerName.toLowerCase().contains(q);
      final providerContains =
          q.isEmpty || modelContains || providerNameContains
          ? false
          : m.provider.toLowerCase().contains(q);
      return _mwBool(
        () => rust_msh.mshMatch(
          qEmpty: q.isEmpty,
          modelContains: modelContains,
          providerNameContains: providerNameContains,
          providerContains: providerContains,
        ),
        () =>
            q.isEmpty ||
            modelContains ||
            providerNameContains ||
            providerContains,
      );
    }

    Widget modelTile(NgModelChoice m) {
      final current = _mwBool(
        () => rust_msh.mshCurrent(
          modelEq: m.model == chat.model,
          providerPresent: chat.provider != null,
          providerEq: chat.provider == m.provider,
        ),
        () =>
            m.model == chat.model &&
            (chat.provider == null || chat.provider == m.provider),
      );
      final isStarred = starred.contains(m.key);
      return ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        leading: Icon(
          current ? Icons.check_circle : Icons.circle_outlined,
          size: 20,
          color: current ? c.accent : c.text3,
        ),
        title: Text(m.model, style: NgType.label.copyWith(color: c.text)),
        subtitle: switch (_badge(m)) {
          final badge? => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                m.providerName,
                style: NgType.caption.copyWith(color: c.text3),
              ),
              const SizedBox(height: 4),
              badge,
            ],
          ),
          null => Text(
            m.providerName,
            style: NgType.caption.copyWith(color: c.text3),
          ),
        },
        trailing: IconButton(
          icon: Icon(
            isStarred ? Icons.star : Icons.star_border,
            color: isStarred ? c.warning : c.text3,
            size: 20,
          ),
          onPressed: () => _toggleStar(m.key),
        ),
        onTap:
            _mwBool(
              () => rust_msh.mshPickAllowed(switching: _switching),
              () => !_switching,
            )
            ? () => _pick(m)
            : null,
      );
    }

    final bodyCode = _mwCode(
      () => rust_msh.mshBodyCode(
        errorPresent: _error != null,
        providersPresent: shownProviders != null,
        providersEmpty: shownProviders?.isEmpty ?? false,
        hiddenByUser: shownProviders != null && shownProviders.isEmpty
            ? hiddenByUser
            : false,
      ),
      () => _error != null
          ? 0
          : shownProviders == null
          ? 1
          : shownProviders.isEmpty
          ? hiddenByUser
                ? 2
                : 3
          : 4,
    );
    final anyStarredInAll = q.isEmpty ? starred.any(all.containsKey) : false;
    final anyRecentUnstarredInAll = q.isEmpty
        ? recent.any((k) => all.containsKey(k) && !starred.contains(k))
        : false;
    final anyMatch = all.values.any(matches);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              ngL.ng_model,
              style: NgType.title.copyWith(color: c.text),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: NgRow(
              key: const ValueKey('ng-model-sheet-management'),
              icon: Icons.tune,
              title: ngL.ng_model_management,
              subtitle: ngL.ng_default_fallback_and_auxiliary_models,
              onTap: () {
                final scope = NgScope.of(context);
                final navigator = Navigator.of(context);
                navigator.pop();
                navigator.push(
                  MaterialPageRoute<void>(
                    builder: (_) => NgModelsPage(
                      connection: scope.connection,
                      client: scope.gateway.dashboard,
                    ),
                  ),
                );
              },
            ),
          ),
          if (_mwBool(
            () => rust_msh.mshCloudRowShown(
              isLocalDevice: NgScope.of(context).connection.isLocalDevice,
            ),
            () => NgScope.of(context).connection.isLocalDevice,
          ))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: NgRow(
                key: const ValueKey('ng-model-sheet-cloud-providers'),
                icon: Icons.cloud_outlined,
                title: ngL.ng_cloud_providers,
                subtitle: ngL.ng_cloud_providers_subtitle,
                onTap: () {
                  if (!mounted) return;
                  final scope = NgScope.of(context);
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(
                    MaterialPageRoute<void>(
                      builder: (_) => NgCloudProvidersPage(
                        connection: scope.connection,
                        client: scope.gateway.dashboard,
                      ),
                    ),
                  );
                },
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: NgSectionLabel(ngL.ng_thinking_2),
          ),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              children: [
                for (final (wire, label) in ngEfforts.skip(2))
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _mwBool(
                        () => rust_msh.mshEffortChipSelected(
                          eq: chat.reasoningEffort == wire,
                        ),
                        () => chat.reasoningEffort == wire,
                      ),
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      onSelected: (_) async {
                        await chat.setReasoning(wire);
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
            child: TextField(
              key: const ValueKey('ng-model-search'),
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: c.input,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: ngL.ng_search_models,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(NgRadii.full),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          if (_mwBool(
            () => rust_msh.mshProviderChipsShown(
              providersPresent: shownProviders != null,
              providerCount: shownProviders?.length ?? 0,
            ),
            () => shownProviders != null && shownProviders.length > 1,
          ))
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 2),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: const ValueKey('ng-model-provider-all'),
                      label: Text(ngL.ng_all),
                      selected: _mwBool(
                        () => rust_msh.mshFilterAllSelected(
                          filterPresent: _providerFilter != null,
                        ),
                        () => _providerFilter == null,
                      ),
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      onSelected: (_) => setState(() => _providerFilter = null),
                    ),
                  ),
                  for (final p in shownProviders!)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        key: ValueKey('ng-model-provider-${p.slug}'),
                        label: Text(p.name),
                        selected: _mwBool(
                          () => rust_msh.mshFilterChipSelected(
                            eq: _providerFilter == p.slug,
                          ),
                          () => _providerFilter == p.slug,
                        ),
                        showCheckmark: false,
                        shape: const StadiumBorder(),
                        onSelected: (_) => setState(() {
                          final toggle = _mwCode(
                            () => rust_msh.mshFilterToggleCode(
                              currentEq: _providerFilter == p.slug,
                            ),
                            () => _providerFilter == p.slug ? 0 : 1,
                          );
                          _providerFilter = toggle == 0 ? null : p.slug;
                        }),
                      ),
                    ),
                ],
              ),
            ),
          if (bodyCode == 0)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                ngL.ng_couldn_t_load_models(_error ?? ''),
                style: NgType.bodySmall.copyWith(color: c.danger),
              ),
            )
          else if (bodyCode == 1)
            const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (bodyCode == 2 || bodyCode == 3)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                bodyCode == 2
                    ? ngL.model_picker_all_hidden
                    : ngL.ng_no_providers_are_set_up_on,
                style: NgType.bodySmall.copyWith(color: c.text3),
              ),
            )
          else ...[
            if (q.isEmpty) ...[
              if (_mwBool(
                () => rust_msh.mshStarredSectionShown(
                  qEmpty: q.isEmpty,
                  anyStarredInAll: anyStarredInAll,
                ),
                () => q.isEmpty && anyStarredInAll,
              )) ...[
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: NgSectionLabel(ngL.ng_starred),
                ),
                for (final k in starred)
                  if (all[k] != null) modelTile(all[k]!),
              ],
              if (_mwBool(
                () => rust_msh.mshRecentSectionShown(
                  qEmpty: q.isEmpty,
                  anyRecentUnstarredInAll: anyRecentUnstarredInAll,
                ),
                () => q.isEmpty && anyRecentUnstarredInAll,
              )) ...[
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: NgSectionLabel(ngL.ng_recent),
                ),
                for (final k in recent)
                  if (_mwBool(
                    () => rust_msh.mshRecentTileShown(
                      inAll: all[k] != null,
                      isStarred: starred.contains(k),
                    ),
                    () => all[k] != null && !starred.contains(k),
                  ))
                    modelTile(all[k]!),
              ],
            ],
            if (_mwBool(
              () => rust_msh.mshNoMatchShown(anyMatch: anyMatch),
              () => !anyMatch,
            ))
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  ngL.ng_no_models_match,
                  style: NgType.bodySmall.copyWith(color: c.text3),
                ),
              ),
            for (final p in visibleProviders)
              if (p.models.any(
                (m) => matches(NgModelChoice(p.slug, p.name, m)),
              )) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: NgSectionLabel(p.name),
                ),
                for (final m in p.models)
                  if (matches(NgModelChoice(p.slug, p.name, m)))
                    modelTile(NgModelChoice(p.slug, p.name, m)),
              ],
            const SizedBox(height: 24),
          ],
        ],
      ),
    );
  }
}
