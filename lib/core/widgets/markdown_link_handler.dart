import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../src/rust/api/link_plugin.dart' as rust_link;
import '../../src/rust/frb_generated.dart' show RustLib;
import '../l10n/l10n.dart';

/// Opens web, email and phone links only after an explicit tap. Gateway
/// artifacts are handled by their owning message; local files, relative paths,
/// app intents and every other scheme stay inert.
Future<void> openMarkdownWebLink(BuildContext context, String? href) async {
  if (!context.mounted || href == null) return;
  final uri = Uri.tryParse(href);
  if (uri == null || !_isOpenableLink(uri)) return;

  final originatingRoute = ModalRoute.of(context);
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    // Missing browser/plugin and rejected platform intents have the same UI.
  }
  if (opened || !context.mounted || originatingRoute?.isActive == false) return;
  // Popped routes remain mounted during their reverse animation. Only the
  // originating active route may present failure feedback above its modal.
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(dialogContext.l10n.could_not_open_link),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(dialogContext.l10n.close),
        ),
      ],
    ),
  );
}

bool _isWebLink(Uri uri) =>
    (uri.scheme == 'https' || uri.scheme == 'http') &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty;

/// `mailto:someone@example.com` and `tel:+61...`: handed to the system's mail
/// or phone app. An address or number is required, and no authority part.
bool _isContactLink(Uri uri) =>
    (uri.scheme == 'mailto' || uri.scheme == 'tel') &&
    !uri.hasAuthority &&
    uri.path.trim().isNotEmpty;

bool _rustLinkInitStarted = false;

/// Rust link code, or null to use the original Dart checks.
int? _linkCode(Uri uri) {
  try {
    final code = rust_link.markdownLinkCode(
      scheme: uri.scheme,
      hostEmpty: uri.host.isEmpty,
      userInfoEmpty: uri.userInfo.isEmpty,
      hasAuthority: uri.hasAuthority,
      path: uri.path,
    );
    if (code >= 0) return code;
  } catch (_) {
    if (!_rustLinkInitStarted) {
      _rustLinkInitStarted = true;
      RustLib.init().catchError((_) {});
    }
  }
  return null;
}

bool _isOpenableLink(Uri uri) {
  final code = _linkCode(uri);
  if (code != null) return code != 0;
  return _isWebLink(uri) || _isContactLink(uri);
}
