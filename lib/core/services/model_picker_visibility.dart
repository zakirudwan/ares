// Which providers and models the chat model pickers offer.
//
// Two inputs decide it. The gateway's own signal is the Automatic default, and
// the user's per-provider Show/Hide and per-model hides override it. Both the
// Classic chat picker and the NextGen model sheet go through
// [filterModelPickerChoices], so they always agree.
//
// The gateway signal needs care. Every `model/options` producer marks each
// provider it can find credentials for `authenticated: true`, including
// credentials that belong to another tool (a gh CLI token, another app's
// login). Only the dashboard's `explicit_only` filter removes those, and the
// response does not say whether the filter ran: the Hermes API server and
// older dashboards ignore the query and still answer 200. So an
// `authenticated` row is trusted only when the dashboard's OpenAPI schema
// declares `explicit_only` for `GET /api/model/options`
// ([DashboardClient.confirmsExplicitModelOptions]). Otherwise Automatic keeps
// only rows that are configured by their own flags (custom endpoints, the
// current provider, managed local models and the opt-in MoA row), the same
// rule Ares used before `explicit_only` existed.
import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../src/rust/api/model_picker.dart' as rust_model_picker;
import '../../src/rust/frb_generated.dart' show RustLib;
import 'connection_manager.dart';
import 'desktop_gateway_client.dart';

bool _rustModelPickerInitStarted = false;

bool _mpvBool(bool Function() call, bool Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustModelPickerFailure();
    return fallback();
  }
}

int _mpvCode(int Function() call, int Function() fallback) {
  try {
    return call();
  } catch (_) {
    _noteRustModelPickerFailure();
    return fallback();
  }
}

int _choiceCode(ProviderVisibility c) => switch (c) {
  ProviderVisibility.automatic => 0,
  ProviderVisibility.show => 1,
  ProviderVisibility.hide => 2,
};

void _noteRustModelPickerFailure() {
  if (!_rustModelPickerInitStarted) {
    _rustModelPickerInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// A user's choice for one provider.
enum ProviderVisibility {
  automatic,
  show,
  hide;

  static ProviderVisibility? fromStorage(Object? value) {
    if (value is String) {
      try {
        return switch (rust_model_picker.modelPickerVisibilityCode(
          value: value,
        )) {
          1 => show,
          2 => hide,
          _ => null,
        };
      } catch (_) {
        _noteRustModelPickerFailure();
      }
    }
    return switch (value) {
      'show' => show,
      'hide' => hide,
      _ => null,
    };
  }
}

/// One provider-and-model pair.
typedef ModelPickerPair = ({String provider, String model});

/// The saved overrides for one connection and gateway profile.
class ModelPickerVisibility {
  const ModelPickerVisibility({
    this.providers = const {},
    this.hiddenModels = const {},
  });

  /// Explicit Show/Hide choices by provider slug. Absent means Automatic.
  final Map<String, ProviderVisibility> providers;

  /// Individually hidden models.
  final Set<ModelPickerPair> hiddenModels;

  static const empty = ModelPickerVisibility();

  bool get isEmpty => _mpvBool(
    () => rust_model_picker.mpvIsEmpty(
      providersEmpty: providers.isEmpty,
      hiddenEmpty: hiddenModels.isEmpty,
    ),
    () => providers.isEmpty && hiddenModels.isEmpty,
  );

  ProviderVisibility providerChoice(String slug) {
    final stored = providers[slug];
    final code = _mpvCode(
      () => rust_model_picker.mpvChoiceCode(
        present: stored != null,
        storedCode: stored == null ? 0 : _choiceCode(stored),
      ),
      () => stored == null ? 0 : _choiceCode(stored),
    );
    return switch (code) {
      1 => ProviderVisibility.show,
      2 => ProviderVisibility.hide,
      _ => ProviderVisibility.automatic,
    };
  }

  bool isModelHidden(String provider, String model) =>
      hiddenModels.contains((provider: provider, model: model));

  /// Slugs the user asked to show. A dashboard that applied `explicit_only`
  /// leaves these out of its answer, so the loader asks for them separately.
  Set<String> get shownProviders => {
    for (final entry in providers.entries)
      if (_mpvCode(
            () => rust_model_picker.mpvShownProvider(
              choiceCode: _choiceCode(entry.value),
            ),
            () => entry.value == ProviderVisibility.show ? 1 : 0,
          ) ==
          1)
        entry.key,
  };

  ModelPickerVisibility withProvider(String slug, ProviderVisibility choice) {
    final next = Map<String, ProviderVisibility>.of(providers);
    if (_mpvCode(
          () => rust_model_picker.mpvWithProviderCode(
            choiceCode: _choiceCode(choice),
          ),
          () => choice == ProviderVisibility.automatic ? 0 : 1,
        ) ==
        0) {
      next.remove(slug);
    } else {
      next[slug] = choice;
    }
    return ModelPickerVisibility(providers: next, hiddenModels: hiddenModels);
  }

  ModelPickerVisibility withModelHidden(
    String provider,
    String model,
    bool hidden,
  ) {
    final next = Set<ModelPickerPair>.of(hiddenModels);
    final pair = (provider: provider, model: model);
    _mpvCode(
              () => rust_model_picker.mpvWithModelHiddenCode(hidden: hidden),
              () => hidden ? 1 : 0,
            ) ==
            1
        ? next.add(pair)
        : next.remove(pair);
    return ModelPickerVisibility(providers: providers, hiddenModels: next);
  }

  /// Drops every override for [slug], including its hidden models. Used for a
  /// provider the gateway no longer reports.
  ModelPickerVisibility forgetProvider(String slug) => ModelPickerVisibility(
    providers: Map.of(providers)..remove(slug),
    hiddenModels: {
      for (final pair in hiddenModels)
        if (_mpvBool(
          () => rust_model_picker.mpvForgetPairKept(
            providerEq: pair.provider == slug,
          ),
          () => pair.provider != slug,
        ))
          pair,
    },
  );

  Map<String, Object> toJson() => {
    'version': 1,
    'providers': {
      for (final entry in providers.entries)
        if (_mpvCode(
              () => rust_model_picker.mpvToJsonProviderKept(
                choiceCode: _choiceCode(entry.value),
              ),
              () => entry.value != ProviderVisibility.automatic ? 1 : 0,
            ) ==
            1)
          entry.key: entry.value.name,
    },
    'hidden_models': [
      for (final pair in hiddenModels) [pair.provider, pair.model],
    ],
  };

  /// Reads what [toJson] wrote. Anything malformed is skipped rather than
  /// failing the whole set, and an unreadable value is treated as no
  /// overrides: the pickers then fall back to Automatic.
  factory ModelPickerVisibility.fromJson(Object? json) {
    if (json is! Map) return empty;
    final providers = <String, ProviderVisibility>{};
    final rawProviders = json['providers'];
    if (rawProviders is Map) {
      for (final entry in rawProviders.entries) {
        final slug = entry.key;
        final choice = ProviderVisibility.fromStorage(entry.value);
        if (_mpvBool(
          () => rust_model_picker.mpvFromJsonProviderAccept(
            slugIsString: slug is String,
            slugTrimNonempty: slug is String && slug.trim().isNotEmpty,
            choicePresent: choice != null,
          ),
          () => slug is String && slug.trim().isNotEmpty && choice != null,
        )) {
          providers[(slug as String).trim()] = choice!;
        }
      }
    }
    final hidden = <ModelPickerPair>{};
    final rawHidden = json['hidden_models'];
    if (rawHidden is List) {
      for (final pair in rawHidden) {
        if (_mpvBool(
          () => rust_model_picker.mpvFromJsonHiddenAccept(
            pairIsList:
                pair is List &&
                _mpvCode(
                      () => rust_model_picker.mpvFromJsonHiddenLenCode(
                        pairLen: pair.length,
                      ),
                      () => pair.length == 2 ? 1 : 0,
                    ) ==
                    1,
            firstIsString:
                pair is List && pair.length == 2 && pair[0] is String,
            secondIsString:
                pair is List && pair.length == 2 && pair[1] is String,
            firstNonempty:
                pair is List &&
                pair.length == 2 &&
                pair[0] is String &&
                (pair[0] as String).isNotEmpty,
            secondNonempty:
                pair is List &&
                pair.length == 2 &&
                pair[1] is String &&
                (pair[1] as String).isNotEmpty,
          ),
          () =>
              pair is List &&
              pair.length == 2 &&
              pair[0] is String &&
              pair[1] is String &&
              (pair[0] as String).isNotEmpty &&
              (pair[1] as String).isNotEmpty,
        )) {
          hidden.add((
            provider: (pair as List)[0] as String,
            model: pair[1] as String,
          ));
        }
      }
    }
    return ModelPickerVisibility(providers: providers, hiddenModels: hidden);
  }
}

/// Persists [ModelPickerVisibility] per saved connection and gateway profile,
/// like the other model routing choices. Two profiles on one gateway, or two
/// connections to one host, never share overrides.
abstract final class ModelPickerVisibilityStore {
  static const _prefix = 'model_picker_visibility.v1';

  static final _writes = <String, Future<void>>{};

  /// The connection id and the selected profile. A host or port edit keeps
  /// the overrides; choosing another profile starts from Automatic.
  static String identityOf(SavedConnection connection) {
    try {
      return rust_model_picker.modelPickerIdentity(
        connectionId: connection.id,
        profile: connection.gatewayProfile,
      );
    } catch (_) {
      _noteRustModelPickerFailure();
    }
    final profile = connection.gatewayProfile?.trim() ?? '';
    return jsonEncode([connection.id, profile]);
  }

  static String keyFor(String identity) {
    try {
      return rust_model_picker.modelPickerKey(identity: identity);
    } catch (_) {
      _noteRustModelPickerFailure();
    }
    return '$_prefix.${Uri.encodeComponent(identity)}';
  }

  static ModelPickerVisibility read(
    SharedPreferences preferences,
    String identity,
  ) {
    try {
      final raw = preferences.getString(keyFor(identity));
      if (_mpvCode(
            () => rust_model_picker.mpvReadCode(
              rawPresent: raw != null,
              rawEmpty: raw?.isEmpty ?? false,
            ),
            () => raw != null && raw.isNotEmpty ? 1 : 0,
          ) ==
          0) {
        return ModelPickerVisibility.empty;
      }
      return ModelPickerVisibility.fromJson(jsonDecode(raw!));
    } catch (_) {
      return ModelPickerVisibility.empty;
    }
  }

  /// Reads the overrides for [connection], or none when preferences cannot be
  /// opened. A picker must still open without them.
  static Future<ModelPickerVisibility> load(SavedConnection connection) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return read(preferences, identityOf(connection));
    } catch (_) {
      return ModelPickerVisibility.empty;
    }
  }

  /// Saves [visibility], one write at a time per identity so a quick series
  /// of taps lands in order. Throws when the write is not confirmed by
  /// reading it back.
  static Future<void> save(
    SharedPreferences preferences,
    String identity,
    ModelPickerVisibility visibility,
  ) {
    final previous = _writes[identity];
    final ready = previous == null
        ? Future<void>.value()
        : previous.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    late final Future<void> operation;
    operation = ready
        .then((_) async {
          final key = keyFor(identity);
          if (_mpvCode(
                () =>
                    rust_model_picker.mpvSaveCode(isEmpty: visibility.isEmpty),
                () => visibility.isEmpty ? 0 : 1,
              ) ==
              0) {
            await preferences.remove(key);
            final readback = preferences.getString(key);
            if (_mpvCode(
                  () => rust_model_picker.mpvSaveVerifyCode(
                    isEmpty: true,
                    readbackPresent: readback != null,
                    setOk: false,
                    readbackEq: false,
                  ),
                  () => readback == null ? 1 : 0,
                ) ==
                0) {
              throw StateError('Model picker settings were not cleared.');
            }
            return;
          }
          final encoded = jsonEncode(visibility.toJson());
          final setOk = await preferences.setString(key, encoded);
          final readbackEq = preferences.getString(key) == encoded;
          if (_mpvCode(
                () => rust_model_picker.mpvSaveVerifyCode(
                  isEmpty: false,
                  readbackPresent: true,
                  setOk: setOk,
                  readbackEq: readbackEq,
                ),
                () => setOk && readbackEq ? 1 : 0,
              ) ==
              0) {
            throw StateError('Model picker settings were not saved.');
          }
        })
        .whenComplete(() {
          if (identical(_writes[identity], operation)) {
            _writes.remove(identity);
          }
        });
    _writes[identity] = operation;
    return operation;
  }
}

/// Why a provider is shown by Automatic, for the settings hints.
enum ProviderConfiguredReason {
  /// A `custom_providers`/`providers:` endpoint the user added.
  userDefined,

  /// The profile's current provider.
  current,

  /// A managed local model.
  localRuntime,

  /// The opt-in MoA routing row.
  virtual,

  /// The dashboard confirmed it filtered to explicitly configured providers.
  explicitlyConfigured,
}

/// One provider row from `model/options`, reduced to what the pickers and
/// the settings need. Endpoint addresses and key names are never kept.
class ModelPickerProvider {
  const ModelPickerProvider({
    required this.slug,
    required this.name,
    required this.models,
    required this.authenticated,
    required this.configuredReason,
  });

  final String slug;
  final String name;
  final List<String> models;

  /// The row's `authenticated` value; null when the row has none.
  final bool? authenticated;

  /// Why Automatic shows it, or null when Automatic hides it.
  final ProviderConfiguredReason? configuredReason;

  bool get automaticallyConfigured => configuredReason != null;
}

/// The `model/options` answer plus whether it can be trusted.
class ModelPickerInventory {
  ModelPickerInventory._({
    required this.options,
    required this.explicitFilterConfirmed,
    required this.providers,
  });

  /// Builds the inventory from an answer. [explicitSlugs], when the dashboard
  /// confirmed `explicit_only`, lists the rows that came from the filtered
  /// answer; rows merged in from an unfiltered read are not trusted.
  factory ModelPickerInventory.fromOptions(
    Map<String, dynamic> options, {
    required bool explicitFilterConfirmed,
    Set<String>? explicitSlugs,
  }) {
    final providers = <ModelPickerProvider>[];
    final seen = <String>{};
    final rows = options['providers'];
    if (rows is List) {
      for (final row in rows) {
        if (row is! Map) continue;
        final slugRaw = switch (_mpvCode(
          () => rust_model_picker.mpvSlugSourceCode(
            slugPresent: row['slug'] != null,
            idPresent: row['id'] != null,
          ),
          () => row['slug'] != null
              ? 1
              : row['id'] != null
              ? 2
              : 0,
        )) {
          1 => row['slug'],
          2 => row['id'],
          _ => null,
        };
        final slug = slugRaw?.toString().trim() ?? '';
        final slugSeen = seen.contains(slug);
        if (!_mpvBool(
          () => rust_model_picker.mpvInventoryRowAccept(
            rowIsMap: true,
            slugEmpty: slug.isEmpty,
            slugSeen: slugSeen,
          ),
          () => slug.isNotEmpty && !slugSeen,
        )) {
          continue;
        }
        seen.add(slug);
        final name = row['name']?.toString().trim();
        final authenticated = row['authenticated'];
        providers.add(
          ModelPickerProvider(
            slug: slug,
            name:
                _mpvCode(
                      () => rust_model_picker.mpvNameCode(
                        namePresent: name != null,
                        nameEmpty: name?.isEmpty ?? false,
                      ),
                      () => name != null && name.isNotEmpty ? 1 : 0,
                    ) ==
                    1
                ? name!
                : slug,
            models: _modelIds(row['models']),
            authenticated: switch (_mpvCode(
              () => rust_model_picker.mpvAuthenticatedCode(
                isBool: authenticated is bool,
                value: authenticated == true,
              ),
              () => authenticated is bool ? (authenticated ? 1 : 0) : -1,
            )) {
              1 => true,
              0 => false,
              _ => null,
            },
            configuredReason: _configuredReason(
              row,
              trustAuthenticated: _mpvBool(
                () => rust_model_picker.mpvTrustAuthenticated(
                  confirmed: explicitFilterConfirmed,
                  explicitSlugsPresent: explicitSlugs != null,
                  explicitContains: explicitSlugs?.contains(slug) ?? false,
                ),
                () =>
                    explicitFilterConfirmed &&
                    (explicitSlugs == null || explicitSlugs.contains(slug)),
              ),
            ),
          ),
        );
      }
    }
    return ModelPickerInventory._(
      options: options,
      explicitFilterConfirmed: explicitFilterConfirmed,
      providers: List.unmodifiable(providers),
    );
  }

  /// The answer as the pickers already parse it. When the user showed a
  /// provider the filtered answer left out, its row is appended here.
  final Map<String, dynamic> options;

  /// True only when the dashboard declares `explicit_only` support.
  final bool explicitFilterConfirmed;

  final List<ModelPickerProvider> providers;

  Set<String> get automaticallyConfiguredSlugs => {
    for (final provider in providers)
      if (provider.automaticallyConfigured) provider.slug,
  };

  static ProviderConfiguredReason? _configuredReason(
    Map row, {
    required bool trustAuthenticated,
  }) {
    final source = row['source']?.toString();
    final sourceCode = source == 'local-runtime'
        ? 1
        : source == 'virtual'
        ? 2
        : 0;
    final code = _mpvCode(
      () => rust_model_picker.mpvConfiguredReasonCode(
        userDefinedTrue: row['is_user_defined'] == true,
        currentTrue: row['is_current'] == true,
        sourceCode: sourceCode,
        trust: trustAuthenticated,
        authenticatedIsFalse: row['authenticated'] == false,
      ),
      () => row['is_user_defined'] == true
          ? 1
          : row['is_current'] == true
          ? 2
          : sourceCode == 1
          ? 3
          : sourceCode == 2
          ? 4
          : trustAuthenticated && row['authenticated'] != false
          ? 5
          : 0,
    );
    return switch (code) {
      1 => ProviderConfiguredReason.userDefined,
      2 => ProviderConfiguredReason.current,
      3 => ProviderConfiguredReason.localRuntime,
      4 => ProviderConfiguredReason.virtual,
      5 => ProviderConfiguredReason.explicitlyConfigured,
      _ => null,
    };
  }

  static List<String> _modelIds(Object? models) {
    if (models is! List) return const [];
    final ids = <String>[];
    for (final model in models) {
      final isMap = model is Map;
      final code = _mpvCode(
        () => rust_model_picker.mpvModelIdSourceCode(
          isString: model is String,
          isMap: isMap,
          idPresent: isMap && model['id'] != null,
          modelPresent: isMap && model['model'] != null,
          namePresent: isMap && model['name'] != null,
        ),
        () => model is String
            ? 1
            : !isMap
            ? 0
            : model['id'] != null
            ? 2
            : model['model'] != null
            ? 3
            : model['name'] != null
            ? 4
            : 0,
      );
      final raw = switch (code) {
        1 => model,
        2 => (model as Map)['id'],
        3 => (model as Map)['model'],
        4 => (model as Map)['name'],
        _ => null,
      };
      final id = raw?.toString().trim() ?? '';
      if (_mpvBool(
        () => rust_model_picker.mpvModelIdAccept(
          idNonempty: id.isNotEmpty,
          alreadyContains: ids.contains(id),
        ),
        () => id.isNotEmpty && !ids.contains(id),
      )) {
        ids.add(id);
      }
    }
    return List.unmodifiable(ids);
  }
}

/// The two calls every model-options client offers.
class ModelPickerSource {
  const ModelPickerSource({
    required this.fetch,
    required this.confirmExplicitOnly,
  });

  factory ModelPickerSource.dashboard(DashboardClient client) =>
      ModelPickerSource(
        fetch: ({required explicitOnly}) =>
            client.getModelOptions(explicitOnly: explicitOnly),
        confirmExplicitOnly: client.confirmsExplicitModelOptions,
      );

  factory ModelPickerSource.api(ApiClient client) => ModelPickerSource(
    fetch: ({required explicitOnly}) =>
        client.getModelOptions(explicitOnly: explicitOnly),
    confirmExplicitOnly: client.confirmsExplicitModelOptions,
  );

  factory ModelPickerSource.desktop(DesktopGatewayClient client) =>
      ModelPickerSource(
        fetch: ({required explicitOnly}) =>
            client.getModelOptions(explicitOnly: explicitOnly),
        confirmExplicitOnly: client.confirmsExplicitModelOptions,
      );

  final Future<Map<String, dynamic>> Function({required bool explicitOnly})
  fetch;
  final Future<bool> Function() confirmExplicitOnly;
}

/// Reads the inventory a picker or the settings page shows.
///
/// The picker read is `explicit_only`. When the dashboard confirmed that
/// filter and the user explicitly shows a provider it leaves out (or
/// [everyProvider] asks for the full list, as the settings page does), one
/// unfiltered read adds the missing rows. They are added untrusted, so only
/// the user's Show makes them visible. A failed extra read keeps the filtered
/// answer.
Future<ModelPickerInventory> loadModelPickerInventory(
  ModelPickerSource source, {
  ModelPickerVisibility visibility = ModelPickerVisibility.empty,
  bool everyProvider = false,
}) async {
  final confirmation = source.confirmExplicitOnly().then<bool>(
    (value) => value,
    onError: (Object _, StackTrace _) => false,
  );
  final options = await source.fetch(explicitOnly: true);
  final confirmed = await confirmation;
  // load code needs wanted; computed below only when confirmed (original order).
  if (!confirmed) {
    return ModelPickerInventory.fromOptions(
      options,
      explicitFilterConfirmed: false,
    );
  }
  final explicitSlugs = <String>{
    for (final row
        in (options['providers'] is List
            ? options['providers'] as List
            : const []))
      if (_mpvBool(
        () => rust_model_picker.mpvExplicitSlugKept(
          rowIsMap: row is Map,
          slugEmpty:
              ((row is Map ? (row['slug'] ?? row['id']) : null)
                          ?.toString()
                          .trim() ??
                      '')
                  .isEmpty,
        ),
        () =>
            row is Map &&
            ((row['slug'] ?? row['id'])?.toString().trim() ?? '').isNotEmpty,
      ))
        ((row as Map)['slug'] ?? row['id'])?.toString().trim() ?? '',
  }..remove('');
  final wanted = visibility.shownProviders.difference(explicitSlugs);
  var merged = options;
  if (_mpvCode(
        () => rust_model_picker.mpvLoadCode(
          confirmed: true,
          everyProvider: everyProvider,
          wantedNonempty: wanted.isNotEmpty,
        ),
        () => everyProvider || wanted.isNotEmpty ? 2 : 1,
      ) ==
      2) {
    try {
      final full = await source.fetch(explicitOnly: false);
      final extra = [
        for (final row
            in (full['providers'] is List
                ? full['providers'] as List
                : const []))
          if (_mpvBool(
            () => rust_model_picker.mpvExtraRowAccept(
              rowIsMap: row is Map,
              explicitContains:
                  row is Map &&
                  explicitSlugs.contains(
                    (row['slug'] ?? row['id'])?.toString().trim() ?? '',
                  ),
              everyProvider: everyProvider,
              wantedContains:
                  row is Map &&
                  wanted.contains(
                    (row['slug'] ?? row['id'])?.toString().trim() ?? '',
                  ),
            ),
            () =>
                row is Map &&
                !explicitSlugs.contains(
                  (row['slug'] ?? row['id'])?.toString().trim() ?? '',
                ) &&
                (everyProvider ||
                    wanted.contains(
                      (row['slug'] ?? row['id'])?.toString().trim() ?? '',
                    )),
          ))
            row,
      ];
      if (_mpvBool(
        () => rust_model_picker.mpvMergeExtra(extraNonempty: extra.isNotEmpty),
        () => extra.isNotEmpty,
      )) {
        merged = {
          ...options,
          'providers': [
            ...(options['providers'] is List
                ? options['providers'] as List
                : const []),
            ...extra,
          ],
        };
      }
    } catch (_) {
      // The filtered answer is still a complete, trusted picker inventory.
    }
  }
  return ModelPickerInventory.fromOptions(
    merged,
    explicitFilterConfirmed: true,
    explicitSlugs: explicitSlugs,
  );
}

/// What a picker shows after Automatic and the user's overrides.
class ModelPickerFilterResult {
  const ModelPickerFilterResult({
    required this.visible,
    required this.hiddenByUser,
  });

  /// Visible pairs, in inventory order.
  final List<ModelPickerPair> visible;

  /// True when the inventory has models but the user's overrides hide them
  /// all (apart from none being pinned). The picker explains that instead of
  /// saying the gateway has no models.
  final bool hiddenByUser;
}

/// Applies Automatic and the user's overrides to [choices].
///
/// - Automatic shows [automaticallyConfigured] providers. When there is no
///   such signal (a legacy answer with no flags), or it would leave nothing
///   to pick, it shows everything, as Ares always has.
/// - Show and Hide replace Automatic for that provider; a hidden model is
///   hidden whatever its provider's setting.
/// - [pinned] (the model the chat is on) always stays visible, so a hidden
///   provider or model can never make the picker lose the current selection.
ModelPickerFilterResult filterModelPickerChoices(
  List<ModelPickerPair> choices, {
  required Set<String> automaticallyConfigured,
  ModelPickerVisibility visibility = ModelPickerVisibility.empty,
  ModelPickerPair? pinned,
}) {
  final automatic = choices
      .where((pair) => automaticallyConfigured.contains(pair.provider))
      .toSet();
  // A configured provider with no models still counts as a signal: then only
  // the pinned model shows, never the unconfigured catalogue. With no signal
  // at all, or nothing left to pick, Automatic is the whole inventory.
  final pinnedPresent = _mpvBool(
    () => rust_model_picker.mpvPinnedPresentCode(
      pinnedPresent: pinned != null,
      choicesContainsPinned: pinned != null && choices.contains(pinned),
    ),
    () => pinned != null && choices.contains(pinned),
  );
  final base =
      _mpvCode(
            () => rust_model_picker.mpvFilterBaseCode(
              autoConfiguredEmpty: automaticallyConfigured.isEmpty,
              automaticEmpty: automatic.isEmpty,
              pinnedPresent: pinnedPresent,
            ),
            () =>
                automaticallyConfigured.isEmpty ||
                    (automatic.isEmpty && !pinnedPresent)
                ? 0
                : 1,
          ) ==
          0
      ? choices.toSet()
      : automatic;
  final visible = <ModelPickerPair>[];
  final seen = <ModelPickerPair>{};
  for (final pair in choices) {
    final seenContains = seen.contains(pair);
    seen.add(pair);
    if (!_mpvBool(
      () => rust_model_picker.mpvPairFirstCode(seenContains: seenContains),
      () => !seenContains,
    )) {
      continue;
    }
    final choiceShown =
        _mpvCode(
          () => rust_model_picker.mpvPairShownChoiceCode(
            choiceCode: _choiceCode(visibility.providerChoice(pair.provider)),
            baseContains: base.contains(pair),
          ),
          () => switch (visibility.providerChoice(pair.provider)) {
            ProviderVisibility.show => 1,
            ProviderVisibility.hide => 0,
            ProviderVisibility.automatic => base.contains(pair) ? 1 : 0,
          },
        ) ==
        1;
    final shown = _mpvBool(
      () => rust_model_picker.mpvPairShown(
        pairEqPinned: pair == pinned,
        baseContains: choiceShown,
        modelHidden: visibility.isModelHidden(pair.provider, pair.model),
      ),
      () =>
          pair == pinned ||
          (choiceShown && !visibility.isModelHidden(pair.provider, pair.model)),
    );
    if (shown) visible.add(pair);
  }
  return ModelPickerFilterResult(
    visible: List.unmodifiable(visible),
    hiddenByUser: _mpvBool(
      () => rust_model_picker.mpvHiddenByUser(
        visibleEmpty: visible.isEmpty,
        choicesNonempty: choices.isNotEmpty,
      ),
      () => visible.isEmpty && choices.isNotEmpty,
    ),
  );
}
