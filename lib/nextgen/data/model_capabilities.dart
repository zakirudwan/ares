// What Hermes can do with each model on one dashboard: tool sets the server
// has enabled, which models run on this device, and the dashboard's default
// route. Read from the standard dashboard API (`tools/toolsets`,
// `model/info`, `model/options`); never inferred from the account type.
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/services/connection_manager.dart';
import '../../src/rust/api/model_search.dart' as rust_model_search;
import '../nextgen_l10n.dart';

/// Rust model-capability plan failed/malformed. Fail-loud, fence at
/// callers; never swallow as a dashboard/network failure.
final class NgModelCapabilitiesPlanError extends StateError {
  NgModelCapabilitiesPlanError(super.message);
}

int _mcapCode(int Function() call, Set<int> valid) {
  final int code;
  try {
    code = call();
  } on NgModelCapabilitiesPlanError {
    rethrow;
  } catch (_) {
    throw NgModelCapabilitiesPlanError('model capability plan failed');
  }
  if (!valid.contains(code)) {
    throw NgModelCapabilitiesPlanError('model capability code range');
  }
  return code;
}

bool _hasUnpairedSurrogate(String s) {
  final units = s.codeUnits;
  for (var i = 0; i < units.length; i++) {
    final c = units[i];
    if (c >= 0xd800 && c <= 0xdbff) {
      if (i + 1 >= units.length ||
          units[i + 1] < 0xdc00 ||
          units[i + 1] > 0xdfff) {
        return true;
      }
      i++;
    } else if (c >= 0xdc00 && c <= 0xdfff) {
      return true;
    }
  }
  return false;
}

T _mcapPlan<T>(T Function() call) {
  try {
    return call();
  } on NgModelCapabilitiesPlanError {
    rethrow;
  } catch (_) {
    throw NgModelCapabilitiesPlanError('model capability plan failed');
  }
}

/// The custom provider the embedded runtime registers for its llama.cpp
/// server (Qwen3 0.6B), in any of the spellings Hermes uses for it.
const String kAresLocalProvider = 'ares-local';

/// True for the on-device llama.cpp provider: `ares-local` or a
/// `custom:ares-local` / `custom-ares-local` named endpoint.
bool ngIsOnDeviceProvider(String? provider) {
  if (provider != null && _hasUnpairedSurrogate(provider)) {
    return _ngIsOnDeviceProviderDart(provider);
  }
  final code = _mcapCode(
    () => rust_model_search.onDeviceProviderCode(provider: provider),
    const {-1, 0, 1},
  );
  // Decline -1: non-ASCII slug, Dart Unicode trim/lowercase decides.
  if (code == -1) {
    if (provider == null || provider.codeUnits.every((c) => c < 128)) {
      throw NgModelCapabilitiesPlanError('onDeviceProviderCode decline');
    }
    return _ngIsOnDeviceProviderDart(provider);
  }
  if ((code == 1) != _ngIsOnDeviceProviderDart(provider)) {
    throw NgModelCapabilitiesPlanError('onDeviceProviderCode payload');
  }
  return code == 1;
}

bool _ngIsOnDeviceProviderDart(String? provider) {
  final slug = provider?.trim().toLowerCase();
  if (slug == null || slug.isEmpty) return false;
  return slug == kAresLocalProvider ||
      slug == 'custom:$kAresLocalProvider' ||
      slug == 'custom-$kAresLocalProvider';
}

enum NgToolAvailability {
  /// The server has not answered (yet): claim nothing.
  unknown,

  /// No tools run with this model.
  none,

  /// At least one tool set runs with this model.
  available,
}

@immutable
class NgModelCapability {
  const NgModelCapability({
    required this.onDevice,
    required this.tools,
    this.toolsetLabels = const [],
    bool? foregroundOnly,
  }) : foregroundOnly = foregroundOnly ?? onDevice;

  static const unknown = NgModelCapability(
    onDevice: false,
    tools: NgToolAvailability.unknown,
  );

  /// Runs on this phone (llama.cpp), not a cloud provider.
  final bool onDevice;
  final NgToolAvailability tools;

  /// Labels of the enabled tool sets, in server order, when [tools] is
  /// [NgToolAvailability.available].
  final List<String> toolsetLabels;

  /// Only answers while Ares is in the foreground.
  final bool foregroundOnly;
}

/// Optional per-provider metadata a mobile Hermes adds to `model/options`
/// rows (`mobile_runtime: {on_device, tools, background}`). Absent fields
/// fall back to the rules in [NgModelCapabilities.forModel].
@immutable
class _ProviderRuntime {
  const _ProviderRuntime({this.onDevice, this.tools, this.background});
  final bool? onDevice;
  final bool? tools;
  final bool? background;

  static _ProviderRuntime? parse(Object? raw) {
    int tri(String key) =>
        raw is Map && raw[key] is bool ? ((raw[key] as bool) ? 1 : 0) : -1;
    final plan = _mcapPlan(
      () => rust_model_search.mcapRuntimeParsePlan(
        isMap: raw is Map,
        onDeviceCode: tri('on_device'),
        toolsCode: tri('tools'),
        backgroundCode: tri('background'),
      ),
    ).map((e) => e.toInt()).toList();
    if (plan.length != 4 ||
        (plan[0] != 0 && plan[0] != 1) ||
        plan.skip(1).any((v) => v < -1 || v > 1)) {
      throw NgModelCapabilitiesPlanError('mcapRuntimeParsePlan shape');
    }
    if (plan[0] == 0) {
      if (raw is Map) {
        throw NgModelCapabilitiesPlanError('mcapRuntimeParsePlan payload');
      }
      return null;
    }
    bool? untri(int code) => code < 0 ? null : code == 1;
    final parsed = _ProviderRuntime(
      onDevice: untri(plan[1]),
      tools: untri(plan[2]),
      background: untri(plan[3]),
    );
    if (raw is! Map ||
        parsed.onDevice != untri(tri('on_device')) ||
        parsed.tools != untri(tri('tools')) ||
        parsed.background != untri(tri('background'))) {
      throw NgModelCapabilitiesPlanError('mcapRuntimeParsePlan payload');
    }
    return parsed;
  }
}

class NgModelCapabilities extends ChangeNotifier {
  NgModelCapabilities(this.client);

  static final _owners = Expando<NgModelCapabilities>();

  /// One shared, lazily loaded view per dashboard client (account/profile).
  static NgModelCapabilities of(DashboardClient client) =>
      _owners[client] ??= NgModelCapabilities(client);

  final DashboardClient client;

  Future<void>? _pending;
  DateTime? _attemptedAt;
  int _generation = 0;
  bool _disposed = false;
  bool _loaded = false;
  Object? _error;
  String? _defaultProvider;
  String? _defaultModel;
  List<String>? _enabledToolsets;
  Map<String, _ProviderRuntime> _providers = const {};
  Set<String> _offeredProviders = const {};
  bool _inventoryLoaded = false;
  bool _modelInfoLoaded = false;

  bool get loaded => _loaded;
  bool get loading => _pending != null;
  Object? get error => _error;
  String? get defaultProvider => _defaultProvider;
  String? get defaultModel => _defaultModel;

  bool get hasConfirmedModelInfo => _modelInfoLoaded;

  /// Labels of the tool sets enabled on the server, or null when unknown.
  List<String>? get enabledToolsets => _enabledToolsets;

  /// Loads once; concurrent callers share the read. [force] re-reads after a
  /// provider, key or model change.
  Future<void> load({
    bool force = false,
    Future<Map<String, dynamic>>? info,
    Future<Map<String, dynamic>>? options,
  }) {
    final ageMs = _attemptedAt == null
        ? 30000
        : DateTime.now().difference(_attemptedAt!).inMilliseconds;
    final gate = _mcapCode(
      () => rust_model_search.capabilityLoadGateCode(
        disposed: _disposed,
        force: force,
        pending: _pending != null,
        loaded: _loaded,
        hasError: _error != null,
        ageMs: ageMs,
      ),
      const {0, 1, 2},
    );
    final expectedGate = _disposed
        ? 0
        : (!force && _pending != null)
        ? 1
        : (!force && _loaded && (_error == null || ageMs < 30000))
        ? 0
        : 2;
    if (gate != expectedGate) {
      throw NgModelCapabilitiesPlanError('capabilityLoadGateCode payload');
    }
    if (gate == 0) return Future.value();
    if (gate == 1) {
      final pending = _pending;
      if (pending == null) {
        throw NgModelCapabilitiesPlanError('capabilityLoadGateCode pending');
      }
      return pending;
    }
    _attemptedAt = DateTime.now();
    final generation = ++_generation;
    final next = _load(generation, infoFuture: info, optionsFuture: options);
    _pending = next;
    return next.whenComplete(() {
      // Cleanup plain first so _pending never strands, then fail loud.
      final identicalPending = identical(_pending, next);
      final notify = !_disposed && generation == _generation;
      if (identicalPending) _pending = null;
      if (notify) notifyListeners();
      final plan = _mcapPlan(
        () => rust_model_search
            .mcapLoadCompletePlan(
              identicalPending: identicalPending,
              disposed: _disposed,
              generationEq: generation == _generation,
            )
            .map((e) => e.toInt())
            .toList(),
      );
      if (plan.length != 2 ||
          plan[0] != (identicalPending ? 1 : 0) ||
          plan[1] != (notify ? 1 : 0)) {
        throw NgModelCapabilitiesPlanError('mcapLoadCompletePlan payload');
      }
    });
  }

  /// Drops cached answers and re-reads them (e.g. after saving a key).
  /// [info]/[options] may carry futures already in flight for the same
  /// reload so the gateway is not asked twice for the same answer.
  Future<void> invalidate({
    Future<Map<String, dynamic>>? info,
    Future<Map<String, dynamic>>? options,
  }) => load(force: true, info: info, options: options);

  Future<void> _load(
    int generation, {
    Future<Map<String, dynamic>>? infoFuture,
    Future<Map<String, dynamic>>? optionsFuture,
  }) async {
    Object? failure;
    String? provider;
    String? model;
    List<String>? toolsets;
    var providers = <String, _ProviderRuntime>{};
    var offeredProviders = <String>{};
    var inventoryRead = false;
    var modelInfoRead = false;
    await Future.wait([
      () async {
        try {
          final info = await (infoFuture ?? client.getModelInfo());
          provider = _string(info['provider']);
          model = _string(info['model']);
          modelInfoRead = true;
        } on NgModelCapabilitiesPlanError {
          rethrow;
        } catch (e) {
          final hadFailure = failure != null;
          final keepCode = _mcapCode(
            () => rust_model_search
                .mcapFailureKeepCode(hasFailure: hadFailure)
                .toInt(),
            const {0, 1},
          );
          if (keepCode != (hadFailure ? 1 : 0)) {
            throw NgModelCapabilitiesPlanError('mcapFailureKeepCode payload');
          }
          if (keepCode == 0) failure = e;
        }
      }(),
      () async {
        try {
          toolsets = await _readToolsets();
        } on NgModelCapabilitiesPlanError {
          rethrow;
        } catch (e) {
          final hadFailure = failure != null;
          final keepCode = _mcapCode(
            () => rust_model_search
                .mcapFailureKeepCode(hasFailure: hadFailure)
                .toInt(),
            const {0, 1},
          );
          if (keepCode != (hadFailure ? 1 : 0)) {
            throw NgModelCapabilitiesPlanError('mcapFailureKeepCode payload');
          }
          if (keepCode == 0) failure = e;
        }
      }(),
      () async {
        try {
          final options = await (optionsFuture ?? client.getModelOptions());
          final rows = options['providers'];
          final rowsCode = _mcapCode(
            () => rust_model_search
                .mcapInventoryRowsCode(rowsIsList: rows is List)
                .toInt(),
            const {0, 1},
          );
          if (rowsCode != (rows is List ? 1 : 0)) {
            throw NgModelCapabilitiesPlanError('mcapInventoryRowsCode payload');
          }
          if (rowsCode == 1) {
            for (final row in rows.whereType<Map>()) {
              final slug = _string(row['slug'] ?? row['id']);
              final meta = _ProviderRuntime.parse(row['mobile_runtime']);
              final rowCode = _mcapCode(
                () => rust_model_search
                    .mcapInventoryRowCode(
                      slugPresent: slug != null,
                      metaPresent: meta != null,
                    )
                    .toInt(),
                const {0, 1, 2, 3},
              );
              final expectedRow = slug == null ? 0 : 1 + (meta != null ? 2 : 0);
              if (rowCode != expectedRow) {
                throw NgModelCapabilitiesPlanError(
                  'mcapInventoryRowCode payload',
                );
              }
              if (rowCode & 1 != 0) offeredProviders.add(slug!);
              if (rowCode & 2 != 0) providers[slug!] = meta!;
            }
          }
          inventoryRead = true;
        } on NgModelCapabilitiesPlanError {
          rethrow;
        } catch (_) {
          // Optional metadata only; the fallback rules still apply.
        }
      }(),
    ]);
    final commitCode = _mcapCode(
      () => rust_model_search
          .mcapLoadCommitCode(
            disposed: _disposed,
            generationEq: generation == _generation,
          )
          .toInt(),
      const {0, 1},
    );
    if (commitCode != (!_disposed && generation == _generation ? 1 : 0)) {
      throw NgModelCapabilitiesPlanError('mcapLoadCommitCode payload');
    }
    if (commitCode == 0) return;
    _defaultProvider = provider;
    _defaultModel = model;
    _enabledToolsets = toolsets;
    _providers = Map.unmodifiable(providers);
    _offeredProviders = Set.unmodifiable(offeredProviders);
    _inventoryLoaded = inventoryRead;
    _modelInfoLoaded = modelInfoRead;
    _error = failure;
    _loaded = true;
  }

  Future<List<String>> _readToolsets() async {
    final query = client.gatewayProfile == null
        ? null
        : {'profile': client.gatewayProfile!};
    final res = await client.apiRequest(
      'GET',
      'tools/toolsets',
      queryParameters: query,
    );
    final statusCode = _mcapCode(
      () => rust_model_search
          .mcapToolsetsStatusCode(status: res.statusCode)
          .toInt(),
      const {0, 1},
    );
    if (statusCode != (res.statusCode == 200 ? 1 : 0)) {
      throw NgModelCapabilitiesPlanError('mcapToolsetsStatusCode payload');
    }
    if (statusCode == 0) {
      throw StateError('tools/toolsets HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body);
    final decodeCode = _mcapCode(
      () => rust_model_search
          .mcapToolsetsDecodeCode(decodedIsList: decoded is List)
          .toInt(),
      const {0, 1},
    );
    if (decodeCode != (decoded is List ? 1 : 0)) {
      throw NgModelCapabilitiesPlanError('mcapToolsetsDecodeCode payload');
    }
    if (decodeCode == 0) {
      throw const FormatException('tools/toolsets');
    }
    final labels = <String>[];
    for (final row in (decoded as List).whereType<Map>()) {
      final label = _string(row['label']);
      final name = label == null ? _string(row['name']) : null;
      final keep = _mcapCode(
        () => rust_model_search
            .mcapToolsetRowCode(
              enabledIsTrue: row['enabled'] == true,
              labelPresent: label != null,
              namePresent: name != null,
            )
            .toInt(),
        const {0, 1},
      );
      final expectedKeep =
          row['enabled'] == true && (label != null || name != null) ? 1 : 0;
      if (keep != expectedKeep) {
        throw NgModelCapabilitiesPlanError('mcapToolsetRowCode payload');
      }
      if (keep == 1) labels.add((label ?? name)!);
    }
    return labels;
  }

  /// False only after a successful inventory read omitted this provider.
  bool isProviderOffered(String? provider) {
    final code = _mcapCode(
      () => rust_model_search.providerOfferedCode(
        providerPresent: provider != null,
        loaded: _loaded,
        inventoryLoaded: _inventoryLoaded,
        contains: provider != null && _offeredProviders.contains(provider),
      ),
      const {0, 1},
    );
    final expected =
        provider == null ||
        !_loaded ||
        !_inventoryLoaded ||
        _offeredProviders.contains(provider);
    if ((code == 1) != expected) {
      throw NgModelCapabilitiesPlanError('providerOfferedCode payload');
    }
    return code == 1;
  }

  /// What [provider]/[model] can do here. A null provider means the
  /// dashboard default route.
  NgModelCapability forModel(String? provider, String? model) {
    final slug = provider ?? _defaultProvider;
    final meta = slug == null ? null : _providers[slug];
    int tri(bool? v) => v == null ? -1 : (v ? 1 : 0);
    final plan = _mcapPlan(
      () => rust_model_search.capabilityPlan(
        metaOnDevice: tri(meta?.onDevice),
        metaTools: tri(meta?.tools),
        metaBackground: tri(meta?.background),
        slugOnDevice: ngIsOnDeviceProvider(slug),
        enabledCount: _enabledToolsets?.length ?? -1,
        loaded: _loaded,
        metaPresent: meta != null,
      ),
    );
    if (plan.length != 4 ||
        (plan[0] != 0 && plan[0] != 1) ||
        (plan[1] != 0 && plan[1] != 1) ||
        plan[2] < 0 ||
        plan[2] > 2 ||
        (plan[3] != 0 && plan[3] != 1)) {
      throw NgModelCapabilitiesPlanError('capabilityPlan shape');
    }
    // Exact payload vs the Dart rules.
    final expOnDevice = meta?.onDevice ?? ngIsOnDeviceProvider(slug);
    final expBackground = meta?.background ?? !expOnDevice;
    final expTools =
        (meta?.tools == false || (meta?.tools == null && expOnDevice))
        ? 1
        : _enabledToolsets != null
        ? (_enabledToolsets!.isEmpty ? 1 : 2)
        : 0;
    final expKind = (!_loaded && meta == null && !expOnDevice) ? 0 : 1;
    if (plan[0] != expKind ||
        (expKind == 1 &&
            (plan[1] != (expOnDevice ? 1 : 0) ||
                plan[2] != expTools ||
                plan[3] != (!expBackground ? 1 : 0)))) {
      throw NgModelCapabilitiesPlanError('capabilityPlan payload');
    }
    if (plan[0] == 0) return NgModelCapability.unknown;
    final labelsCode = _mcapCode(
      () => rust_model_search
          .mcapLabelsCode(
            toolsCode: plan[2],
            toolsetsPresent: _enabledToolsets != null,
          )
          .toInt(),
      const {0, 1},
    );
    if (labelsCode != (plan[2] == 2 && _enabledToolsets != null ? 1 : 0)) {
      throw NgModelCapabilitiesPlanError('mcapLabelsCode payload');
    }
    if (labelsCode == 1 && _enabledToolsets == null) {
      throw NgModelCapabilitiesPlanError('mcapLabelsCode payload');
    }
    return NgModelCapability(
      onDevice: plan[1] == 1,
      tools: NgToolAvailability.values[plan[2]],
      toolsetLabels: labelsCode == 1
          ? List.unmodifiable(_enabledToolsets!)
          : const [],
      foregroundOnly: plan[3] == 1,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static String? _string(Object? value) {
    final raw = value?.toString();
    if (raw != null && _hasUnpairedSurrogate(raw)) {
      final text = raw.trim();
      return text.isEmpty ? null : text;
    }
    final plan = _mcapPlan(
      () => rust_model_search.trimmedStringPlan(value: value?.toString()),
    );
    if (plan.isEmpty) {
      final text = value?.toString().trim();
      if (text != null && text.isNotEmpty) {
        throw NgModelCapabilitiesPlanError('trimmedStringPlan payload');
      }
      return null;
    }
    if (plan.length == 1 && plan[0].isEmpty) {
      // Decline: non-ASCII, Dart Unicode trim decides.
      final raw = value?.toString();
      if (raw == null || raw.codeUnits.every((c) => c < 128)) {
        throw NgModelCapabilitiesPlanError('trimmedStringPlan decline');
      }
      final text = raw.trim();
      return text.isEmpty ? null : text;
    }
    if (plan.length != 1 || plan[0] != value?.toString().trim()) {
      throw NgModelCapabilitiesPlanError('trimmedStringPlan payload');
    }
    return plan[0];
  }
}

/// Labels joined for display, at most [max] then an ellipsis.
String ngToolsetList(List<String> labels, {int max = 4}) {
  if (max > 2147483647 ||
      max < -2147483648 ||
      labels.any(_hasUnpairedSurrogate)) {
    return labels.length <= max
        ? labels.join(', ')
        : '${labels.take(max).join(', ')}, \u2026';
  }
  final listed = _mcapPlan(
    () => rust_model_search.toolsetList(labels: labels, max: max),
  );
  if (listed == null) {
    // Decline only for negative max; Dart take() raises its RangeError.
    if (max >= 0) {
      throw NgModelCapabilitiesPlanError('toolsetList decline');
    }
    return labels.length <= max
        ? labels.join(', ')
        : '${labels.take(max).join(', ')}, \u2026';
  }
  if (max < 0) {
    throw NgModelCapabilitiesPlanError('toolsetList decline');
  }
  final expected = labels.length <= max
      ? labels.join(', ')
      : '${labels.take(max).join(', ')}, \u2026';
  if (listed != expected) {
    throw NgModelCapabilitiesPlanError('toolsetList payload');
  }
  return listed;
}

/// The empty-chat line for the device account: what [provider]/[model] (or
/// the dashboard default) can do here, claiming nothing the server has not
/// confirmed.
String ngLocalGreeting(
  NgModelCapabilities caps,
  String? provider,
  String? model,
) {
  final route = provider ?? caps.defaultProvider;
  final name = model ?? caps.defaultModel;
  final cap = caps.forModel(route, name);
  final code = _mcapCode(
    () => rust_model_search.greetingCode(
      routeOnDevice: ngIsOnDeviceProvider(route),
      offered: caps.isProviderOffered(route),
      capOnDevice: cap.onDevice,
      namePresent: name != null && name.isNotEmpty,
      loaded: caps.loaded,
      confirmedModelInfo: caps.hasConfirmedModelInfo,
      tools: switch (cap.tools) {
        NgToolAvailability.unknown => 0,
        NgToolAvailability.none => 1,
        NgToolAvailability.available => 2,
      },
    ),
    const {0, 1, 2, 3, 4},
  );
  final expectedCode =
      (ngIsOnDeviceProvider(route) && !caps.isProviderOffered(route))
      ? 0
      : cap.onDevice
      ? 1
      : (name == null || name.isEmpty)
      ? (caps.loaded && caps.hasConfirmedModelInfo ? 0 : 2)
      : switch (cap.tools) {
          NgToolAvailability.available => 3,
          NgToolAvailability.none => 4,
          NgToolAvailability.unknown => 2,
        };
  if (code != expectedCode) {
    throw NgModelCapabilitiesPlanError('greetingCode payload');
  }
  if ((code == 3 || code == 4) && (name == null || name.isEmpty)) {
    throw NgModelCapabilitiesPlanError('greetingCode payload');
  }
  return switch (code) {
    0 => ngL.ng_local_greeting_provider_required,
    1 => ngL.ng_local_greeting_on_device,
    3 => ngL.ng_local_greeting_tools(name!, ngToolsetList(cap.toolsetLabels)),
    4 => ngL.ng_local_greeting_no_tools(name!),
    _ => ngL.ng_local_greeting_checking,
  };
}
