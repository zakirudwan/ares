import 'package:flutter/widgets.dart';

import '../../src/rust/api/keepalive_route.dart' as rust_route;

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

  int? _code(int event, bool matchesTop) {
    try {
      return rust_route.routeChangeCode(event: event, matchesTop: matchesTop);
    } catch (_) {
      return null;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _code(0, false);
    _changed(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _code(1, false);
    _changed(previousRoute);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final code = _code(2, identical(route, _top));
    if (code == 1) {
      _changed(previousRoute);
    } else if (code == null && identical(route, _top)) {
      _changed(previousRoute);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final code = _code(3, identical(oldRoute, _top));
    if (code == 0) {
      _changed(newRoute);
    } else if (code == null && identical(oldRoute, _top)) {
      _changed(newRoute);
    }
  }
}

final handsFreeRouteObserver = HandsFreeRouteObserver();
