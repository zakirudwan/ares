import 'package:url_launcher/url_launcher.dart';

import '../../src/rust/api/voice_legal.dart' as rust_legal;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustLegalInitStarted = false;

Uri _legalUri(int code, Uri fallback) {
  try {
    final url = rust_legal.legalLinkUrl(code: code);
    if (url.isNotEmpty) return Uri.parse(url);
  } catch (_) {
    if (!_rustLegalInitStarted) {
      _rustLegalInitStarted = true;
      RustLib.init().catchError((_) {});
    }
  }
  return fallback;
}

/// Public policy and safety pages for both distribution channels.
final Uri aresPrivacyPolicyUri = _legalUri(
  1,
  Uri.https('github.com', '/rusty4444/hermes-android/blob/main/PRIVACY.md'),
);

/// Opens a blank safety report. Chat text, credentials and attachment paths are
/// deliberately not added to the URL; the user chooses what to post publicly.
final Uri aresAiOutputReportUri = _legalUri(
  2,
  Uri.https(
    'github.com',
    '/rusty4444/hermes-android/issues/new',
    <String, String>{
      'title': 'Ares AI output report',
      'body':
          'Describe the AI output and why it was unsafe or offensive. '
          'Do not include private chats, credentials, personal data or attachment paths.',
    },
  ),
);

Future<bool> openAresPrivacyPolicy() =>
    launchUrl(aresPrivacyPolicyUri, mode: LaunchMode.externalApplication);

Future<bool> reportAresAiOutput() =>
    launchUrl(aresAiOutputReportUri, mode: LaunchMode.externalApplication);
