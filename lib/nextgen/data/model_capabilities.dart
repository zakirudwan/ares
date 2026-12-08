// What Hermes can do with each model on one dashboard: tool sets the server
// has enabled, which models run on this device, and the dashboard's default
// route. Read from the standard dashboard API (`tools/toolsets`,
// `model/info`, `model/options`); never inferred from the account type.
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/services/connection_manager.dart';
import '../../src/rust/api/model_search.dart' as rust_model_search;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../nextgen_l10n.dart';

bool _rustModelSearchInitStarted = false;

void _rustModelSearchFallbackInit() {
  if (_rustModelSearchInitStarted) return;
  _rustModelSearchInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

/// The custom provider the embedded runtime registers for its llama.cpp
/// server (Qwen3 0.6B), in any of the spellings Hermes uses for it.
const String kAresLocalProvider = 'ares-local';

/// True for the on-device llama.cpp provider: `ares-local` or a
/// `custom:ares-local` / `custom-ares-local` named endpoint.
bool ngIsOnDeviceProvider(String? provider) {
  try {
    final code = rust_model_search.onDeviceProviderCode(provider: provider);
    if (code >= 0) return code == 1;
  } catch (_) {
    _rustModelSearchFallbackInit();
  }
  return _ngIsOnDeviceProviderDart(provider);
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
    if (raw is! Map) return null;
    bool? flag(String key) => raw[key] is bool ? raw[key] as bool : null;
    return _ProviderRuntime(
      onDevice: flag('on_device'),
      tools: flag('tools'),
      background: flag('background'),
    );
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
  static const _retryAfter = Duration(seconds: 30);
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
  Future<void> load({bool force = false}) {
    int? gate;
    try {
      gate = rust_model_search.capabilityLoadGateCode(
        disposed: _disposed,
        force: force,
        pending: _pending != null,
        loaded: _loaded,
        hasError: _error != null,
        ageMs: _attemptedAt == null
            ? -1
            : DateTime.now().difference(_attemptedAt!).inMilliseconds,
      );
    } catch (_) {
      _rustModelSearchFallbackInit();
    }
    if (gate != null) {
      if (gate == 0) return Future.value();
      if (gate == 1) return _pending!;
    } else {
      if (_disposed) return Future.value();
      if (!force && _pending != null) return _pending!;
      // Rebuilds call this freely: a settled answer is reused, and a failed
      // one is retried only after a pause (or an explicit [invalidate]).
      if (!force && _loaded) {
        final last = _attemptedAt;
        if (_error == null ||
            (last != null && DateTime.now().difference(last) < _retryAfter)) {
          return Future.value();
        }
      }
    }
    _attemptedAt = DateTime.now();
    final generation = ++_generation;
    final next = _load(generation);
    _pending = next;
    return next.whenComplete(() {
      if (identical(_pending, next)) _pending = null;
      if (!_disposed && generation == _generation) notifyListeners();
    });
  }

  /// Drops cached answers and re-reads them (e.g. after saving a key).
  Future<void> invalidate() => load(force: true);

  Future<void> _load(int generation) async {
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
          final info = await client.getModelInfo();
          provider = _string(info['provider']);
          model = _string(info['model']);
          modelInfoRead = true;
        } catch (e) {
          failure ??= e;
        }
      }(),
      () async {
        try {
          toolsets = await _readToolsets();
        } catch (e) {
          failure ??= e;
        }
      }(),
      () async {
        try {
          final options = await client.getModelOptions();
          final rows = options['providers'];
          if (rows is List) {
            for (final row in rows.whereType<Map>()) {
              final slug = _string(row['slug'] ?? row['id']);
              final meta = _ProviderRuntime.parse(row['mobile_runtime']);
              if (slug != null) {
                offeredProviders.add(slug);
                if (meta != null) providers[slug] = meta;
              }
            }
          }
          inventoryRead = true;
        } catch (_) {
          // Optional metadata only; the fallback rules still apply.
        }
      }(),
    ]);
    if (_disposed || generation != _generation) return;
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
    if (res.statusCode != 200) {
      throw StateError('tools/toolsets HTTP ${res.statusCode}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! List) throw const FormatException('tools/toolsets');
    return [
      for (final row in decoded.whereType<Map>())
        if (row['enabled'] == true)
          _string(row['label']) ?? _string(row['name']) ?? '',
    ]..removeWhere((label) => label.isEmpty);
  }

  /// False only after a successful inventory read omitted this provider.
  bool isProviderOffered(String? provider) {
    try {
      return rust_model_search.providerOfferedCode(
            providerPresent: provider != null,
            loaded: _loaded,
            inventoryLoaded: _inventoryLoaded,
            contains: provider != null && _offeredProviders.contains(provider),
          ) ==
          1;
    } catch (_) {
      _rustModelSearchFallbackInit();
    }
    if (provider == null || !_loaded || !_inventoryLoaded) return true;
    return _offeredProviders.contains(provider);
  }

  /// What [provider]/[model] can do here. A null provider means the
  /// dashboard default route.
  NgModelCapability forModel(String? provider, String? model) {
    final slug = provider ?? _defaultProvider;
    final meta = slug == null ? null : _providers[slug];
    try {
      int tri(bool? v) => v == null ? -1 : (v ? 1 : 0);
      final plan = rust_model_search.capabilityPlan(
        metaOnDevice: tri(meta?.onDevice),
        metaTools: tri(meta?.tools),
        metaBackground: tri(meta?.background),
        slugOnDevice: ngIsOnDeviceProvider(slug),
        enabledCount: _enabledToolsets?.length ?? -1,
        loaded: _loaded,
        metaPresent: meta != null,
      );
      if (plan.length == 4) {
        if (plan[0] == 0) return NgModelCapability.unknown;
        return NgModelCapability(
          onDevice: plan[1] == 1,
          tools: NgToolAvailability.values[plan[2]],
          toolsetLabels: plan[2] != 2 || _enabledToolsets == null
              ? const []
              : List.unmodifiable(_enabledToolsets!),
          foregroundOnly: plan[3] == 1,
        );
      }
    } catch (_) {
      _rustModelSearchFallbackInit();
    }
    return _forModelDart(slug, meta);
  }

  NgModelCapability _forModelDart(String? slug, _ProviderRuntime? meta) {
    final onDevice = meta?.onDevice ?? ngIsOnDeviceProvider(slug);
    final background = meta?.background ?? !onDevice;
    final NgToolAvailability tools;
    var labels = const <String>[];
    if (meta?.tools == false || (meta?.tools == null && onDevice)) {
      tools = NgToolAvailability.none;
    } else if (_enabledToolsets case final enabled?) {
      tools = enabled.isEmpty
          ? NgToolAvailability.none
          : NgToolAvailability.available;
      labels = List.unmodifiable(enabled);
    } else {
      tools = NgToolAvailability.unknown;
    }
    if (!_loaded && meta == null && !onDevice) {
      return NgModelCapability.unknown;
    }
    return NgModelCapability(
      onDevice: onDevice,
      tools: tools,
      toolsetLabels: labels,
      foregroundOnly: !background,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  static String? _string(Object? value) {
    try {
      final plan = rust_model_search.trimmedStringPlan(
        value: value?.toString(),
      );
      if (plan.isEmpty) return null;
      if (plan.length == 1 && plan[0].isNotEmpty) return plan[0];
    } catch (_) {
      _rustModelSearchFallbackInit();
    }
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }
}

/// Labels joined for display, at most [max] then an ellipsis.
String ngToolsetList(List<String> labels, {int max = 4}) {
  try {
    final listed = rust_model_search.toolsetList(labels: labels, max: max);
    if (listed != null) return listed;
  } catch (_) {
    _rustModelSearchFallbackInit();
  }
  return labels.length <= max
      ? labels.join(', ')
      : '${labels.take(max).join(', ')}, …';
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
  try {
    final code = rust_model_search.greetingCode(
      routeOnDevice: ngIsOnDeviceProvider(route),
      offered: caps.isProviderOffered(route),
      capOnDevice: cap.onDevice,
      namePresent: name != null && name.isNotEmpty,
      loaded: caps.loaded,
      confirmedModelInfo: caps.hasConfirmedModelInfo,
      tools: cap.tools.index,
    );
    return switch (code) {
      0 => ngL.ng_local_greeting_provider_required,
      1 => ngL.ng_local_greeting_on_device,
      3 => ngL.ng_local_greeting_tools(name!, ngToolsetList(cap.toolsetLabels)),
      4 => ngL.ng_local_greeting_no_tools(name!),
      _ => ngL.ng_local_greeting_checking,
    };
  } catch (_) {
    _rustModelSearchFallbackInit();
  }
  if (ngIsOnDeviceProvider(route) && !caps.isProviderOffered(route)) {
    return ngL.ng_local_greeting_provider_required;
  }
  if (cap.onDevice) return ngL.ng_local_greeting_on_device;
  if (name == null || name.isEmpty) {
    return caps.loaded && caps.hasConfirmedModelInfo
        ? ngL.ng_local_greeting_provider_required
        : ngL.ng_local_greeting_checking;
  }
  return switch (cap.tools) {
    NgToolAvailability.available => ngL.ng_local_greeting_tools(
      name,
      ngToolsetList(cap.toolsetLabels),
    ),
    NgToolAvailability.none => ngL.ng_local_greeting_no_tools(name),
    NgToolAvailability.unknown => ngL.ng_local_greeting_checking,
  };
}
