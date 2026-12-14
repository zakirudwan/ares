import 'package:flutter/widgets.dart';

import '../../src/rust/api/keepalive_route.dart' as rust_route;

/// Rust-only plan failure: native throw or mismatched plan. Fail-loud.
final class HandsFreeRoutePlanError extends StateError {
  HandsFreeRoutePlanError(super.message);
}

/// Synchronous navigation revocation, including PopupRoutes. ModalRoute's
/// dependency is also checked by ChatScreen, for nested/test Navigators.
class HandsFreeRouteObserver extends NavigatorObserver {
  final Set<VoidCallback> _listeners = {};
  Route<dynamic>? _top;
  void addListener(VoidCallback listener) => _listeners.add(listener);
  void removeListener(VoidCallback listener) => _listeners.remove(listener);
  bool permits(Route<dynamic>? route) =>
      navigator == null || identical(_top, route);
  void _changed(Route<dynamic>? top) {
    _top = top;
    for (final listener in _listeners.toList()) {
      listener();
    }
  }

  int _code(int event, bool matchesTop) {
    final want = switch (event) {
      0 => 0,
      1 => 1,
      2 => matchesTop ? 1 : -1,
      3 => matchesTop ? 0 : -1,
      _ => -1,
    };
    final int code;
    try {
      code = rust_route.routeChangeCode(event: event, matchesTop: matchesTop);
    } catch (e) {
      throw HandsFreeRoutePlanError('route change plan failed');
    }
    if (code != want) {
      throw HandsFreeRoutePlanError('route change plan mismatch: $code');
    }
    return code;
  }

  // Revocation must land even when the plan throws: _changed runs in
  // finally, then the plan error propagates fail-loud.
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    try {
      _code(0, false);
    } finally {
      _changed(route);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    try {
      _code(1, false);
    } finally {
      _changed(previousRoute);
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final matches = identical(route, _top);
    try {
      _code(2, matches);
    } finally {
      if (matches) _changed(previousRoute);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final matches = identical(oldRoute, _top);
    try {
      _code(3, matches);
    } finally {
      if (matches) _changed(newRoute);
    }
  }
}

final handsFreeRouteObserver = HandsFreeRouteObserver();
