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
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustPsInitStarted = false;
void _rustPsFallbackInit() {
  if (_rustPsInitStarted) return;
  _rustPsInitStarted = true;
  RustLib.init().catchError((Object _) {});
}

T? _rustPs<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    _rustPsFallbackInit();
    return null;
  }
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
  final suffix =
      _rustPs(
        () => rust_ps.pstoreLayoutSuffix(
          hasGeometry: installed?.style.geometry != null,
          generation: installed?.generation ?? '',
        ),
      ) ??
      (installed?.style.geometry == null ? '' : '.${installed!.generation}');
  return 'parallel.workspace.v1.${_digest(c, nextGen)}$suffix';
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
    if (gate == null || gate < 0
        ? raw is! String || raw.length > ProfilePresentation.sizeLimit
        : gate == 0) {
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
    if (applyGate == null || applyGate < 0
        ? c.gatewayProfile?.isNotEmpty != true
        : applyGate == 0) {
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
      if (saveCode == null ? !setOk || !storedMatches : saveCode == 0) {
        throw StateError('Presentation not saved');
      }
    } catch (_) {
      final currentMatches = prefs.get(key) == raw;
      final rollback = _rustPs(
        () => rust_ps.pstoreRollbackCode(
          currentMatchesRaw: currentMatches,
          previousIsString: previous is String,
        ),
      );
      if (rollback == null) {
        if (currentMatches) {
          if (previous is String) {
            await prefs.setString(key, previous);
          } else {
            await prefs.remove(key);
          }
        }
      } else if (rollback == 1) {
        await prefs.setString(key, previous as String);
      } else if (rollback == 2) {
        await prefs.remove(key);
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
      _ =>
        raw is String
            ? geometryOf(WorkspaceLayout.decode(raw))
            : installed?.style.geometry ?? geometryOf(WorkspaceLayout()),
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
      skin:
          _rustPs(
            () => rust_ps.pstoreSnapshotSkin(
              nextGen: nextGen,
              hasImportedSkin: imported?.skin != null,
              importedSkin: imported?.skin ?? '',
              accentName: ng.accent.name,
              paletteName: palette.name,
            ),
          ) ??
          imported?.skin ??
          'ares-${nextGen ? ng.accent.name : palette.name}',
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
      if (themeGate == null
          ? style?.skin == null && style?.mode == null
          : themeGate == 1) {
        return Theme(data: parent, child: child!);
      }
      final brightnessCode = _rustPs(
        () => rust_ps.pstoreBrightnessCode(
          modeIndex: style!.mode?.index ?? -1,
          platformDark: MediaQuery.platformBrightnessOf(ctx) == Brightness.dark,
          parentDark: parent.brightness == Brightness.dark,
        ),
      );
      final b = switch (brightnessCode) {
        1 => Brightness.dark,
        0 => Brightness.light,
        _ => switch (style!.mode) {
          ThemeMode.system => MediaQuery.platformBrightnessOf(ctx),
          ThemeMode.dark => Brightness.dark,
          ThemeMode.light => Brightness.light,
          null => parent.brightness,
        },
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
