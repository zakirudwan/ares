import 'package:flutter/widgets.dart';
import '../../src/rust/api/scope_keys.dart' as rust_scope;
import '../models/connection.dart';

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class RenderScopePlanError extends StateError {
  RenderScopePlanError(super.message);
}

T _scopePlan<T>(T Function() call) {
  try {
    return call();
  } on RenderScopePlanError {
    rethrow;
  } catch (err) {
    throw RenderScopePlanError('plan failed: $err');
  }
}

/// The saved connection and gateway profile a render surface belongs to.
String renderConnectionKey(SavedConnection connection) {
  final want = '${connection.id}\u0000${connection.gatewayProfile ?? ''}';
  final plan = _scopePlan(
    () => rust_scope.renderConnectionKeyPlan(
      id: connection.id,
      profile: connection.gatewayProfile ?? '',
    ),
  );
  // Decline sah: non-ASCII keeps the plain Dart concat.
  if (plan == null) {
    if (want.codeUnits.every((unit) => unit <= 127)) {
      throw RenderScopePlanError('connection key declined plain input');
    }
    return want;
  }
  if (plan != want) throw RenderScopePlanError('connection key mismatch');
  return plan;
}

/// Names the chat that rich transcript pieces render for. Per-chat render
/// state is keyed by [chatKey] and contribution grants by [connection], so
/// nothing chosen in one chat (or on one gateway) shows up in another.
/// Classic and NextGen wrap each chat view in one.
class RenderScope extends InheritedWidget {
  const RenderScope({
    super.key,
    required this.connection,
    required this.chat,
    required super.child,
  });

  /// [renderConnectionKey] of the chat's connection.
  final String connection;

  /// The stored chat id, or a key unique to the view before it is stored.
  final String chat;

  /// Connection, profile and chat together.
  String get chatKey {
    final want = '$connection\u0000$chat';
    final plan = _scopePlan(
      () => rust_scope.renderChatKeyPlan(connection: connection, chat: chat),
    );
    // Decline sah: non-ASCII keeps the plain Dart concat.
    if (plan == null) {
      if (want.codeUnits.every((unit) => unit <= 127)) {
        throw RenderScopePlanError('chat key declined plain input');
      }
      return want;
    }
    if (plan != want) throw RenderScopePlanError('chat key mismatch');
    return plan;
  }

  static RenderScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RenderScope>();

  @override
  bool updateShouldNotify(RenderScope oldWidget) =>
      oldWidget.connection != connection || oldWidget.chat != chat;
}
