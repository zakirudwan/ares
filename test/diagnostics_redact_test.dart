import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/core/capabilities/capability_admin.dart';
import 'package:hermes_android/core/composer/failure_recovery.dart';
import 'package:hermes_android/core/history/transcript_redaction.dart';

void main() {
  const secret = 'S3cr3tValue12345';

  group('redactSecrets strengthened', () {
    final positives = <String, String>{
      'Authorization: Basic dXNlcjpwYXNzd29yZA==':
          'Authorization: Basic [redacted]',
      'Authorization: ApiKey $secret': 'Authorization: ApiKey [redacted]',
      '{"authorization": "Basic dXNlcjpwYXNz"}':
          '{"authorization": "Basic [redacted]"}',
      'bearer $secret': 'bearer [redacted]',
      'BEARER $secret': 'BEARER [redacted]',
      'Basic dXNlcjpwYXNzd29yZA==': 'Basic [redacted]',
      'jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.signaturepart123':
          'jwt [redacted]',
      '{"a":1,"api_key":"$secret"}': '{"a":1,"api_key":"[redacted]"}',
      '- api_key: $secret': '- api_key: [redacted]',
      'curl -H "X-Api-Key: $secret" https://x':
          'curl -H "X-Api-Key: [redacted]" https://x',
      'Cookie: session=$secret; theme=dark': 'Cookie: [redacted]',
      'secret_key = $secret': 'secret_key = [redacted]',
      'private_key = $secret': 'private_key = [redacted]',
      'pwd = $secret': 'pwd = [redacted]',
      'password = "correct horse battery"': 'password = "[redacted]"',
      'password=noneOfYourBusiness1': 'password=[redacted]',
      'https://$secret@github.com/x': 'https://[redacted]@github.com/x',
      'ASIAIOSFODNN7EXAMPLE': '[redacted]',
      'whsec_1234567890abcdef': '[redacted]',
      'sbp_1234567890abcdef': '[redacted]',
      // Credential position: header value redacts even if word-like.
      'Authorization: pending-review': 'Authorization: [redacted]',
      'basic dXNlcjpwYXNzd29yZA==': 'basic [redacted]',
      '?session=S3cr3tValue12345': '?session=[redacted]',
      '?auth=S3cr3tValue12345': '?auth=[redacted]',
      'Authorization: Custom abcdefghijklmnop==':
          'Authorization: Custom [redacted]',
      'clientSecret=S3cr3tValue12345': 'clientSecret=[redacted]',
      'accessToken=S3cr3tValue12345': 'accessToken=[redacted]',
      'aws_secret_access_key=S3cr3tValue12345':
          'aws_secret_access_key=[redacted]',
      'note: api_key: S3cr3tValue12345': 'note: api_key: [redacted]',
      'basic dXNlcjpwYXNzd29yZDE': 'basic [redacted]',
      'Authorization: Custom abc123XYZ9': 'Authorization: Custom [redacted]',
      'note: api_key: abcdefghijklmnop': 'note: api_key: [redacted]',
      'sessionId=S3cr3tValue12345': 'sessionId=[redacted]',
      'session_id=S3cr3tValue12345': 'session_id=[redacted]',
      'password=\$$secret': 'password=[redacted]',
      'master_key=$secret': 'master_key=[redacted]',
      'otp=$secret': 'otp=[redacted]',
      'Cookie: $secret': 'Cookie: [redacted]',
      'password: correct horse battery staple': 'password: [redacted]',
      '{"password":"correct horse battery"}': '{"password":"[redacted]"}',
      'Bearer "$secret"': 'Bearer "[redacted]"',
      'api_key%3D$secret': 'api_key=[redacted]',
      'cvc: 123': 'cvc: [redacted]',
      'card_number: 4111111111111111': 'card_number: [redacted]',
      'note: password: correcthorse': 'note: password: [redacted]',
      'pin=123': 'pin=[redacted]',
    };
    positives.forEach((input, expected) {
      test('redacts: $input', () {
        expect(redactSecrets(input), expected);
        expect(containsSecret(redactSecrets(input)), isFalse);
      });
    });

    test('digest parameters and truncated private key', () {
      expect(
        redactSecrets('Authorization: Digest username="u", response="$secret"'),
        isNot(contains(secret)),
      );
      expect(
        redactSecrets('-----BEGIN RSA PRIVATE KEY-----\nabc'),
        '[redacted]',
      );
      expect(
        redactSecrets('https://x/?auth=$secret&session=$secret&jwt=$secret'),
        isNot(contains(secret)),
      );
    });

    test('quoted digest, AWS params, bare code query', () {
      expect(
        redactSecrets(
          '{"authorization": "Digest username="u", response="$secret""}',
        ),
        isNot(contains(secret)),
      );
      expect(
        redactSecrets(
          'Authorization: AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20260101, Signature=$secret',
        ),
        isNot(contains(secret)),
      );
      expect(
        redactSecrets('/cb?code=S3cr3tValue12345efgh'),
        isNot(contains(secret)),
      );
      expect(redactLogText('{"cvc":"123"}'), contains('[redacted]'));
    });

    final negatives = [
      'The secret: rotate-weekly-please is our policy',
      'api_key = os.environ["OPENAI_API_KEY"]',
      'the bearer certificate is ready',
      'basic training starts on monday',
      'basic understanding of the topic',
      'Cookie: chocolate chip recipe',
      'token_budget = 5000',
      'secret_recipe = rendang',
      'version 1.2.3 in file.tar.gz is out. See notes.',
      'https://user@example.com/path',
      'https://x/?key=sort&code=promo&page=2',
      'password=none',
      'token=null',
    ];
    for (final input in negatives) {
      test('leaves benign: $input', () {
        expect(redactSecrets(input), input);
      });
    }
  });

  group('diagnostics copy path', () {
    test('formatErrorDiagnostics redacts per field incl. prefix trap', () {
      final out = formatErrorDiagnostics(
        errorText: 'api_key: $secret',
        provider: 'Bearer $secret',
        model: 'm',
      );
      expect(out, isNot(contains(secret)));
      expect(out, contains('[redacted]'));
    });

    test('empty error omits the error line, long error truncates', () {
      expect(
        formatErrorDiagnostics(errorText: '  '),
        isNot(contains('error:')),
      );
      final long = formatErrorDiagnostics(
        errorText: 'x' * 100000 + ' api_key=$secret',
      );
      expect(long, contains('[truncated]'));
      expect(long.length, lessThan(20000));
    });

    test('normalization leaves non-secret text untouched', () {
      expect(redactSecrets('hello%20world'), 'hello%20world');
      expect(redactSecrets('a%3Db'), 'a%3Db');
    });

    test('must-fix transcript: quote, scheme tail, Bearer[:=]', () {
      for (final input in [
        'Authorization:" $secret',
        'Authorization:" Token $secret',
        "Authorization:' $secret",
        'Bearer" $secret',
        "Bearer' $secret",
        'Bearer"$secret"',
        'Bearer:$secret',
        'Bearer=$secret',
        'Bearer: abc123',
        'api_key=Token $secret',
        'password=ApiKey $secret',
        'api_key=Bearer ab12',
        'api_key=Basic ab12',
        'note: password: Bearer ab12',
        'X-Api-Key: Token $secret',
        'https://x/?token=Bearer ab12&ok=1',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, isNot(contains('ab12')), reason: input);
        expect(out, isNot(contains('abc123')), reason: input);
      }
      expect(
        redactSecrets('OPENAI_API_KEY=Token $secret denied'),
        'OPENAI_API_KEY=Token [redacted] denied',
      );
      expect(
        redactSecrets('https://x/?token=Bearer ab12&ok=1'),
        'https://x/?token=Bearer [redacted]&ok=1',
      );
      // Scheme + already-redacted tail is benign as a whole.
      expect(redactSecrets('api_key=Bearer ***'), 'api_key=Bearer ***');
      expect(
        redactSecrets('api_key=Token [redacted]'),
        'api_key=Token [redacted]',
      );
    });

    test('must-fix5 transcript: benign anchored to whole value', () {
      for (final input in [
        'api_key=***$secret',
        'api_key=[redacted]$secret',
        'api_key=<redacted>$secret',
        'api_key=...$secret',
        'password=none-$secret',
        'password=null.$secret',
        'api_key=os.environ-$secret',
        'api_key=\${TOKEN}$secret',
        'api_key={{TOKEN}}$secret',
        'api_key=<TOKEN>$secret',
        'api_key=%TOKEN%$secret',
      ]) {
        expect(redactSecrets(input), isNot(contains(secret)), reason: input);
      }
      for (final input in [
        'api_key=***',
        'api_key=[redacted]',
        'api_key=<redacted>',
        'api_key=...',
        'password=none',
        'token=null',
        'api_key=os.environ["OPENAI_API_KEY"]',
        'token=process.env.GITHUB_TOKEN',
        'Authorization: Bearer ***',
        'api_key=\$TOKEN',
        'api_key=\${TOKEN}',
        'api_key={{TOKEN}}',
        'api_key=<TOKEN>',
        'api_key=%TOKEN%',
      ]) {
        expect(redactSecrets(input), input, reason: input);
      }
    });

    test('must-fix6/plus transcript: percent and backslash-x', () {
      final bs = r'\';
      for (final input in [
        'api%5fkey=$secret',
        'Bearer%20$secret',
        'api%20_key=$secret',
        'Authorization:%22$secret%22',
        'api%00_key=$secret',
        'Bearer%00$secret',
        'api%255fkey=$secret',
        'Bearer%2520$secret',
        'api%2520_key=$secret',
        'Authorization:%2522$secret',
        'api%2500_key=$secret',
        'Bearer%2500$secret',
        'api${bs}x5fkey=$secret',
        'Bearer${bs}x20$secret',
        'api${bs}x20_key=$secret',
        'Authorization:${bs}x22$secret',
        'api${bs}x00_key=$secret',
        'api$bs\x00_key=$secret',
        'api\u1680_key=$secret',
        'Bearer\ufe0f$secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
      }
      expect(redactSecrets('hello%20world'), 'hello%20world');
      expect(
        redactSecrets('the secret\u00a0plan is ready'),
        'the secret\u00a0plan is ready',
      );
      // A real separator before a secret name is preserved, not
      // joined into the previous word.
      expect(
        redactSecrets('ordinary line\napi_key=$secret\n'),
        'ordinary line\napi_key=[redacted]\n',
      );
      expect(
        redactSecrets('hello\u00a0api_key=$secret'),
        'hello\u00a0api_key=[redacted]',
      );
    });

    test('must-fix7 transcript: private key spacing variants', () {
      for (final input in [
        '-----BEGINPRIVATEKEY-----\n$secret',
        '-----BEGIN  RSA   PRIVATE   KEY-----\n$secret',
        '-----BEGIN\x00RSA PRIVATE KEY-----\n$secret',
        '-----BEGIN\nRSA\nPRIVATE\nKEY-----\n$secret',
        '-----BEGIN RSA PRIVATEKEY-----\n$secret\n'
            '-----END RSA PRIVATEKEY-----',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
      }
    });

    test('benign prefix whole-line and token prose regressions', () {
      // Benign prefix + a second assignment: second secret redacts,
      // the line is not swallowed whole.
      expect(
        redactSecrets('cvc: [redacted] card_number: 4111111111111111'),
        'cvc: [redacted] card_number: [redacted]',
      );
      // Benign prefix + bare secret tail: whole value redacts.
      expect(
        redactSecrets('password: *** $secret'),
        isNot(contains(secret)),
      );
      expect(
        redactSecrets('Set the password in Settings, then pick a token '
            'budget.'),
        'Set the password in Settings, then pick a token budget.',
      );
    });

    test('redactLogText unified + card fields, no over-redact', () {
      expect(
        redactLogText('Authorization: Basic dXNlcjpwYXNz'),
        'Authorization: Basic [redacted]',
      );
      expect(
        redactLogText('cvc: 123 card_number: 4111 1111 1111 1111'),
        'cvc: [redacted] card_number: [redacted]',
      );
      expect(
        redactLogText('The secret: rotate-weekly-please is our policy'),
        'The secret: rotate-weekly-please is our policy',
      );
    });
  });
}
