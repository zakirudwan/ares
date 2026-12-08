// Responsive layout helpers.
// Breakpoints: phone < 600dp, tablet >= 600dp.
import 'package:flutter/material.dart';

import '../../src/rust/api/layout_time.dart' as rust_layout;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustLayoutInitStarted = false;

void _noteRustLayoutFailure() {
  if (!_rustLayoutInitStarted) {
    _rustLayoutInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}


class Responsive {
  /// 600dp breakpoint — the Material Design standard for phone/tablet.
  static const double tabletBreakpoint = 600;

  /// Whether the current screen is wide enough for tablet layout.
  static bool isTablet(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    try {
      return rust_layout.layoutIsTablet(width: width);
    } catch (_) {
      _noteRustLayoutFailure();
      return width >= tabletBreakpoint;
    }
  }

  /// Returns appropriate cross-axis count for grid layouts.
  static int gridColumns(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    try {
      return rust_layout.layoutGridColumns(width: width);
    } catch (_) {
      _noteRustLayoutFailure();
    }
    if (width >= 1200) return 4;
    if (width >= 900) return 3;
    if (width >= 600) return 2;
    return 1;
  }
}
