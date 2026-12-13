import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../nextgen/nextgen_preferences.dart';
import '../../nextgen/theme/nextgen_theme.dart';
import '../models/connection.dart';
import '../services/theme_preference.dart';
import '../theme/hermes_theme.dart';
import 'profile_presentation.dart';
import 'workspace_layout.dart';

import '../../src/rust/api/profile_store.dart' as rust_ps;

/// Rust-only plan failure: native throw or malformed/out-of-range plan.
/// Fail-loud; rollback cleanup stays plain Dart, never plan-gated.
final class ProfilePresentationPlanError extends StateError {
  ProfilePresentationPlanError(super.message);
}

T _rustPs<T>(T Function() call) {
  try {
    return call();
  } on ProfilePresentationPlanError {
    rethrow;
  } catch (err) {
    throw ProfilePresentationPlanError(
      'profile presentation plan failed: $err',
    );
  }
}

int _psCode(int code, String what) {
  if (code != 0 && code != 1) {
    throw ProfilePresentationPlanError(
      'profile presentation $what code invalid: $code',
    );
  }
  return code;
}

typedef InstalledPresentation = ({
  String generation,
  ProfilePresentation style,
});

/// Same non-secret partition as the workspace. Preserve original shell keys.
String _digest(SavedConnection c, bool? nextGen) => sha256
    .convert(
      utf8.encode(
        jsonEncode([
          c.id,
          c.baseUrl,
          c.gatewayPrefix,
          c.desktopGatewayUrl,
          c.dashboardPort,
          c.dashboardPrefix,
          c.dashboardProxied,
          c.singleLogin,
          c.signInMethod,
          c.dashboardUsername,
          c.gatewayProfile,
          nextGen,
        ]),
      ),
    )
    .toString();

String workspaceLayoutKey(
  SavedConnection c,
  bool nextGen,
  InstalledPresentation? installed,
) {
  final suffix = _rustPs(
    () => rust_ps.pstoreLayoutSuffix(
      hasGeometry: installed?.style.geometry != null,
      generation: installed?.generation ?? '',
    ),
  );
  final expectedSuffix = installed?.style.geometry == null
      ? ''
      : '.${installed!.generation}';
  if (suffix != expectedSuffix) {
    throw ProfilePresentationPlanError('profile layout suffix invalid');
  }
  return 'parallel.workspace.v1.${_digest(c, nextGen)}$suffix';
}

String _snapshotSkin(
  bool nextGen,
  String? importedSkin,
  String accentName,
  String paletteName,
) {
  final skin = _rustPs(
    () => rust_ps.pstoreSnapshotSkin(
      nextGen: nextGen,
      hasImportedSkin: importedSkin != null,
      importedSkin: importedSkin ?? '',
      accentName: accentName,
      paletteName: paletteName,
    ),
  );
  final expected = importedSkin ?? 'ares-${nextGen ? accentName : paletteName}';
  if (skin != expected) {
    throw ProfilePresentationPlanError('profile snapshot skin invalid');
  }
  return skin;
}

class ProfilePresentationStore {
  ProfilePresentationStore(this.prefs);
  final SharedPreferences prefs;
  static final revision = ValueNotifier<int>(0);
  String _key(SavedConnection c) =>
      'profile.presentation.v1.${_digest(c, null)}';

  InstalledPresentation? read(SavedConnection c) {
    final raw = prefs.get(_key(c));
    final gate = _rustPs(
      () => rust_ps.pstoreReadGateCode(
        isString: raw is String,
        length: raw is String ? raw.length.toDouble() : 0,
      ),
    );
    if (gate == -1) {
      // Decline: inexact length, Dart bound decides plain.
      if (raw is! String || raw.length > ProfilePresentation.sizeLimit) {
        return null;
      }
    } else if (_psCode(gate, 'readGate') == 0) {
      return null;
    }
    try {
      final r = jsonDecode(raw as String);
      if (r is! Map ||
          r['generation'] is! String ||
          !Uuid.isValidUUID(fromString: r['generation'] as String)) {
        return null;
      }
      final style = ProfilePresentation.parse(r['desktop']);
      return style == null
          ? null
          : (generation: r['generation'] as String, style: style);
    } on FormatException {
      return null;
    }
  }

  /// A new local generation cannot reopen a tab/PTY of an earlier profile
  /// with a recycled name. Owner-specific history remains untouched.
  Future<void> apply(
    SavedConnection c,
    ProfilePresentation style,
    void Function() check,
  ) async {
    final applyGate = _rustPs(
      () => rust_ps.pstoreApplyGateCode(
        hasProfile: c.gatewayProfile != null,
        profileLength: (c.gatewayProfile?.length ?? 0).toDouble(),
      ),
    );
    if (applyGate == -1) {
      if (c.gatewayProfile?.isNotEmpty != true) {
        throw ArgumentError('Explicit profile required');
      }
    } else if (_psCode(applyGate, 'applyGate') == 0) {
      throw ArgumentError('Explicit profile required');
    }
    final raw = jsonEncode({
      'generation': const Uuid().v4(),
      'desktop': jsonDecode(style.encode()),
    });
    final key = _key(c), previous = prefs.get(key);
    check();
    try {
      final setOk = await prefs.setString(key, raw);
      final storedMatches = prefs.get(key) == raw;
      final saveCode = _rustPs(
        () =>
            rust_ps.pstoreSaveCode(setOk: setOk, storedMatches: storedMatches),
      );
      if (_psCode(saveCode, 'save') == 0) {
        throw StateError('Presentation not saved');
      }
    } catch (_) {
      // Plain fence: rollback must never be plan-gated or mask the error.
      if (prefs.get(key) == raw) {
        if (previous is String) {
          await prefs.setString(key, previous);
        } else {
          await prefs.remove(key);
        }
      }
      rethrow;
    }
    revision.value++;
    check();
  }

  ProfilePresentation snapshot(SavedConnection c, bool nextGen) {
    final installed = read(c);
    final raw = prefs.get(workspaceLayoutKey(c, nextGen, installed));
    final geometrySource = _rustPs(
      () => rust_ps.pstoreGeometrySourceCode(
        rawIsString: raw is String,
        hasImportedGeometry: installed?.style.geometry != null,
      ),
    );
    final g = switch (geometrySource) {
      0 => geometryOf(WorkspaceLayout.decode(raw as String)),
      1 => installed!.style.geometry!,
      2 => geometryOf(WorkspaceLayout()),
      _ => throw ProfilePresentationPlanError(
        'profile geometry source invalid: $geometrySource',
      ),
    };
    final device = ThemePreferenceStore(prefs), ng = NextGenLook.instance;
    final palette = device.readPalette();
    final imported = installed?.style;
    ProfileColors colors(Brightness b) {
      final base = nextGen
          ? nextGenTheme(b, ng)
          : hermesTheme(b, palette: palette);
      final s = imported?.scheme(b) ?? base.colorScheme;
      return (
        background: s.surface,
        foreground: s.onSurface,
        primary: s.primary,
      );
    }

    return ProfilePresentation(
      skin: _snapshotSkin(
        nextGen,
        imported?.skin,
        ng.accent.name,
        palette.name,
      ),
      mode: imported?.mode ?? (nextGen ? ng.themeMode : device.readMode()),
      light: imported?.light ?? colors(Brightness.light),
      dark: imported?.dark ?? colors(Brightness.dark),
      rail: imported?.rail,
      geometry: g,
    );
  }
}

/// The device settings remain defaults; an imported appearance never recolours
/// a different profile, the account selector, or the other interface globally.
class ProfileTheme extends StatefulWidget {
  const ProfileTheme({
    super.key,
    required this.connection,
    required this.nextGen,
    required this.child,
  });
  final SavedConnection connection;
  final bool nextGen;
  final Widget child;
  @override
  State<ProfileTheme> createState() => _ProfileThemeState();
}

class _ProfileThemeState extends State<ProfileTheme> {
  SharedPreferences? prefs;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => prefs = p);
    }, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: ProfilePresentationStore.revision,
    child: widget.child,
    builder: (ctx, _, child) {
      final parent = Theme.of(ctx), p = prefs;
      final style = p == null
          ? null
          : ProfilePresentationStore(p).read(widget.connection)?.style;
      final themeGate = _rustPs(
        () => rust_ps.pstoreThemeGateCode(
          hasSkin: style?.skin != null,
          hasMode: style?.mode != null,
        ),
      );
      if (_psCode(themeGate, 'themeGate') == 1) {
        return Theme(data: parent, child: child!);
      }
      final brightnessCode = _rustPs(
        () => rust_ps.pstoreBrightnessCode(
          modeIndex: style!.mode?.index ?? -1,
          platformDark: MediaQuery.platformBrightnessOf(ctx) == Brightness.dark,
          parentDark: parent.brightness == Brightness.dark,
        ),
      );
      // mode.index is always 0..2 or -1 null, so decline is malformed.
      final b = switch (brightnessCode) {
        1 => Brightness.dark,
        0 => Brightness.light,
        _ => throw ProfilePresentationPlanError(
          'profile brightness code invalid: $brightnessCode',
        ),
      };
      final s = style!.scheme(b);
      final data = widget.nextGen
          ? nextGenTheme(b, NextGenLook.instance, profileScheme: s)
          : hermesTheme(
              b,
              palette: ThemePreferenceStore(p!).readPalette(),
              profileScheme: s,
            );
      return Theme(data: data, child: child!);
    },
  );
}
