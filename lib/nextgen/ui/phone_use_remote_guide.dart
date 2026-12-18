import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/markdown_file_preview.dart';
import '../../l10n/app_localizations.dart';
import '../nextgen_l10n.dart';
import '../theme/nextgen_theme.dart';

import '../../src/rust/api/phone_use_remote_guide.dart' as rust_purg;

final class PhoneUseGuidePlanError extends StateError {
  PhoneUseGuidePlanError(super.message);
}

int _purgInt(int Function() c, int min, int max) {
  final int v;
  try {
    v = c();
  } catch (e) {
    throw PhoneUseGuidePlanError('phone use guide plan native failure: $e');
  }
  if (v < min || v > max) {
    throw PhoneUseGuidePlanError(
      'phone use guide plan out of range: $v (min $min, max $max)',
    );
  }
  return v;
}

/// The bundled "phone use on a remote Hermes server" guide, rendered offline
/// from the app's own asset (no network, nothing published needed).
class PhoneUseRemoteGuidePage extends StatefulWidget {
  const PhoneUseRemoteGuidePage({super.key});

  static const assetPath = 'docs/phone-use-remote-setup.md';

  /// Resolves only once the guide is merged to main.
  static final githubUrl = Uri.parse(
    'https://github.com/rusty4444/ares/blob/main/docs/phone-use-remote-setup.md',
  );

  @override
  State<PhoneUseRemoteGuidePage> createState() =>
      _PhoneUseRemoteGuidePageState();
}

class _PhoneUseRemoteGuidePageState extends State<PhoneUseRemoteGuidePage> {
  Future<String>? _text;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Uncached: a tiny file, and never a Future shared across widget lifetimes.
    // Like ??=, the bundle lookup only happens when no future exists yet;
    // an errored/pending/done future locks, there is no retry.
    final hasText = _text != null;
    if (_purgInt(
          () => rust_purg.purgShouldLoadCode(hasTextFuture: hasText),
          0,
          1,
        ) ==
        1) {
      _text = DefaultAssetBundle.of(
        context,
      ).loadString(PhoneUseRemoteGuidePage.assetPath, cache: false);
    }
  }

  Future<void> _openGitHub() async {
    final ok = await launchUrl(
      PhoneUseRemoteGuidePage.githubUrl,
      mode: LaunchMode.externalApplication,
    ).catchError((_) => false);
    // mounted is read after the await, once; launch exception and false
    // are the same (catchError above), unmounted failure stays silent.
    final isMounted = mounted;
    final showError =
        _purgInt(
          () => rust_purg.purgShowBrowserErrorCode(
            launchOk: ok,
            mounted: isMounted,
          ),
          0,
          1,
        ) ==
        1;
    // mounted re-read synchronously (no await since isMounted) so the
    // analyzer sees the guard; the value cannot have changed.
    if (showError && mounted) {
      final l = AppLocalizations.of(context) ?? ngL;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l.ng_phone_use_remote_guide_browser_error)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final l = AppLocalizations.of(context) ?? ngL;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        // Header semantics for the page title (WCAG 1.3.1).
        title: Semantics(
          container: true,
          header: true,
          label: l.ng_phone_use_remote_guide_title,
          child: ExcludeSemantics(
            child: Text(l.ng_phone_use_remote_guide_title),
          ),
        ),
        actions: [
          IconButton(
            key: const ValueKey('phone-use-guide-github'),
            tooltip: l.ng_phone_use_remote_guide_open_github,
            icon: const Icon(Icons.open_in_new),
            onPressed: () => unawaited(_openGitHub()),
          ),
        ],
      ),
      body: FutureBuilder<String>(
        future: _text,
        builder: (context, snap) {
          // Error beats data; connectionState is ignored, as before.
          final hasError = snap.hasError;
          final hasData = snap.hasData;
          final bodyCode = _purgInt(
            () => rust_purg.purgBodyStateCode(
              hasError: hasError,
              hasData: hasData,
            ),
            0,
            2,
          );
          if (bodyCode == 2) {
            return Center(
              // Load failure is a status message (WCAG 4.1.3).
              child: Semantics(
                container: true,
                liveRegion: true,
                label: l.ng_phone_use_remote_guide_load_error,
                child: ExcludeSemantics(
                  child: Text(
                    l.ng_phone_use_remote_guide_load_error,
                    style: NgType.body.copyWith(color: c.text2),
                  ),
                ),
              ),
            );
          }
          if (bodyCode == 0) {
            return Center(
              child: CircularProgressIndicator(semanticsLabel: l.loading),
            );
          }
          return MarkdownFilePreview(text: snap.data!);
        },
      ),
    );
  }
}
