import 'package:flutter/foundation.dart';
import '../../src/rust/api/link_plugin.dart' as rust_plugin;
import 'artifact_library.dart';
import 'rich_blocks.dart';
import 'rich_transcript.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class PluginSlotsPlanError extends StateError {
  PluginSlotsPlanError(super.message);
}

T _pluginPlan<T>(T Function() call) {
  try {
    return call();
  } on PluginSlotsPlanError {
    rethrow;
  } catch (err) {
    throw PluginSlotsPlanError('plan failed: $err');
  }
}

/// A contribution compiled into the client. Chat text and downloaded packages
/// cannot add one of these. The only slot Ares draws is a reply card for a
/// `::name{…}` directive; the Desktop's pane, page, composer, command and
/// tool-player slots have no Ares surface, so they are not modelled here.
class PluginDescriptor {
  const PluginDescriptor({
    required this.id,
    required this.title,
    required this.directive,
  });

  final String id;
  final String title;
  final String directive;
}

/// The reviewed contributions. Notes draws `::notes{text="…"}` directives
/// from a reply as a card once it is granted for that connection.
const reviewedPlugins = <PluginDescriptor>[
  PluginDescriptor(id: 'notes', title: 'Notes', directive: 'notes'),
];

PluginDescriptor? reviewedPlugin(String id) {
  final index = _pluginPlan(
    () => rust_plugin.pluginIndex(
      ids: [for (final plugin in reviewedPlugins) plugin.id],
      id: id,
    ),
  );
  final want = reviewedPlugins.indexWhere((plugin) => plugin.id == id);
  // Decline sah: non-ASCII id keeps the plain Dart scan.
  if (index < -1) {
    if (id.codeUnits.every((unit) => unit <= 127)) {
      throw PluginSlotsPlanError('plugin index declined plain input');
    }
    return want < 0 ? null : reviewedPlugins[want];
  }
  if (index != want) {
    throw PluginSlotsPlanError('plugin index mismatch: $index');
  }
  return index < 0 ? null : reviewedPlugins[index];
}

/// Grants per connection ([scope] is a render connection key). A grant on
/// one gateway or profile does nothing on another.
class PluginGrants extends ChangeNotifier {
  final _granted = <String, Set<String>>{};

  bool granted(String scope, String id) =>
      _granted[scope]?.contains(id) ?? false;

  /// Only a reviewed descriptor can receive a grant. Revocation is immediate.
  bool grant(String scope, String id) {
    if (reviewedPlugin(id) == null) return false;
    if ((_granted[scope] ??= <String>{}).add(id)) notifyListeners();
    return true;
  }

  void revoke(String scope, String id) {
    if (_granted[scope]?.remove(id) ?? false) notifyListeners();
  }

  bool showsDirective(String scope, String name) {
    final index = _pluginPlan(
      () => rust_plugin.pluginShowsIndex(
        directives: [for (final plugin in reviewedPlugins) plugin.directive],
        granted: [
          for (final plugin in reviewedPlugins) granted(scope, plugin.id),
        ],
        name: name,
      ),
    );
    final want = reviewedPlugins.indexWhere(
      (plugin) => plugin.directive == name && granted(scope, plugin.id),
    );
    if (index < -1) {
      // Decline sah only for a non-ASCII name.
      if (name.codeUnits.every((unit) => unit <= 127)) {
        throw PluginSlotsPlanError('shows index declined plain input');
      }
      return want >= 0;
    }
    if (index != want) {
      throw PluginSlotsPlanError('shows index mismatch: $index');
    }
    return index >= 0;
  }

  void reset() {
    _granted.clear();
    notifyListeners();
  }
}

final pluginGrants = PluginGrants();

/// Clears every renderer store and parse cache. Tests call it between cases.
void resetSandboxedRenderer() {
  pluginGrants.reset();
  resetArtifactCaches();
  resetRichBlockCaches();
  resetInspectedImagePaths();
  resetSandboxedPages();
}
