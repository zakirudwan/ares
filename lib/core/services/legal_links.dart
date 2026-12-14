import 'package:url_launcher/url_launcher.dart';

import '../../src/rust/api/voice_legal.dart' as rust_legal;

/// Rust-only plan failure: native throw or malformed plan. Fail-loud;
/// Dart keeps only documented declines.
final class LegalLinksPlanError extends StateError {
  LegalLinksPlanError(super.message);
}

T _legalPlan<T>(T Function() call) {
  try {
    return call();
  } on LegalLinksPlanError {
    rethrow;
  } catch (err) {
    throw LegalLinksPlanError('plan failed: $err');
  }
}

Uri _legalUri(int code, Uri want) {
  final url = _legalPlan(() => rust_legal.legalLinkUrl(code: code));
  if (url.isEmpty || Uri.parse(url) != want) {
    throw LegalLinksPlanError('legal link mismatch: $code');
  }
  return want;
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
  Uri.https('github.com', '/rusty4444/hermes-android/issues/new', <
    String,
    String
  >{
    'title': 'Ares AI output report',
    'body':
        'Describe the AI output and why it was unsafe or offensive. '
        'Do not include private chats, credentials, personal data or attachment paths.',
  }),
);

Future<bool> openAresPrivacyPolicy() =>
    launchUrl(aresPrivacyPolicyUri, mode: LaunchMode.externalApplication);

Future<bool> reportAresAiOutput() =>
    launchUrl(aresAiOutputReportUri, mode: LaunchMode.externalApplication);
