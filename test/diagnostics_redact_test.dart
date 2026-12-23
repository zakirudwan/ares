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
      expect(redactSecrets('password: *** $secret'), isNot(contains(secret)));
      expect(
        redactSecrets(
          'Set the password in Settings, then pick a token '
          'budget.',
        ),
        'Set the password in Settings, then pick a token budget.',
      );
    });

    test('revise2-1: unknown scheme and benign head consume the tail', () {
      // Assignment / query / AWS: unknown scheme + tail and benign
      // head + space + tail are one span; benign only when the
      // whole remainder is benign.
      expect(
        redactSecrets('api_key=Custom $secret'),
        'api_key=Custom [redacted]',
      );
      expect(redactSecrets('api_key=Custom ab12'), 'api_key=Custom [redacted]');
      expect(
        redactSecrets('OPENAI_API_KEY=Custom $secret denied'),
        'OPENAI_API_KEY=Custom [redacted] denied',
      );
      expect(redactSecrets('api_key=*** $secret'), 'api_key=*** [redacted]');
      expect(
        redactSecrets('password=none $secret'),
        'password=none [redacted]',
      );
      expect(
        redactSecrets('api_key=\$TOKEN $secret'),
        'api_key=\$TOKEN [redacted]',
      );
      expect(
        redactSecrets('https://x/?token=Custom $secret&ok=1'),
        'https://x/?token=Custom [redacted]&ok=1',
      );
      expect(
        redactSecrets('https://x/?token=*** $secret&ok=1'),
        'https://x/?token=*** [redacted]&ok=1',
      );
      expect(
        redactSecrets('Credential=Custom $secret, Signature=abc123'),
        'Credential=Custom [redacted], Signature=[redacted]',
      );
      expect(
        redactSecrets('Credential=*** $secret, x=1'),
        'Credential=*** [redacted], x=1',
      );
      expect(
        redactSecrets('Signature=none $secret'),
        'Signature=none [redacted]',
      );
      // Whole remainder benign stays byte-identical.
      for (final input in [
        'api_key=*** ***',
        'api_key=*** [redacted]',
        'password=none none',
        'api_key=Custom ***',
        'https://x/?token=*** ***&ok=1',
        'Credential=*** ***, x=1',
        'api_key=[redacted] denied',
        'api_key=*** is set',
      ]) {
        expect(redactSecrets(input), input, reason: input);
      }
      // Already-redacted head plus a token-shaped tail still redacts.
      expect(
        redactSecrets('api_key=[redacted] abc123'),
        'api_key=[redacted] [redacted]',
      );
    });

    test('revise2-2: invisible splits scheme/value/prefix/dashes', () {
      for (final input in [
        'Bea\u00a0rer $secret',
        'Tok\u200ben $secret',
        'Auth\u00a0orization: $secret',
        'Bearer abc123\u00a0tail456',
        'Bearer super\u200b$secret',
        'Authorization: abc123\u00a0tail456',
        'sk\u00a0-proj1234abcdefghij',
        'ghp\u200b_abcdefgh12345678',
        'AK\u00a0IAIOSFODNN7EXAMPLE',
        '--\u00a0---BEGIN RSA PRIVATE KEY-----\n$secret',
        '-----BEGIN RSA PRIVATE KEY--\u00a0---\n$secret',
        'api\u070f_key=$secret',
        'api\u08e2_key=$secret',
        'api\ufffc_key=$secret',
        'Bearer\u070f$secret',
        'Bearer\u08e2$secret',
        'Bearer\ufffc$secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, isNot(contains('tail456')), reason: input);
        expect(containsSecret(out), isFalse, reason: input);
      }
      // Benign invisible prose stays intact.
      expect(
        redactSecrets('hello\u070fworld api_key=***'),
        'hello\u070fworld api_key=***',
      );
      expect(
        redactSecrets('the bearer certificate\u00a0is ready'),
        'the bearer certificate\u00a0is ready',
      );
    });

    test('revise2-3: PGP private key block', () {
      expect(
        redactSecrets(
          '-----BEGIN PGP PRIVATE KEY BLOCK-----\n$secret\n'
          '-----END PGP PRIVATE KEY BLOCK-----',
        ),
        '[redacted]',
      );
      expect(
        redactSecrets('-----BEGIN PGP PRIVATE KEY BLOCK-----\n$secret'),
        isNot(contains(secret)),
      );
    });

    test('revise2-4: JSON escapes and unicode brace escapes', () {
      final bs = r'\';
      for (final input in [
        'Bearer${bs}n$secret',
        'Bearer${bs}t$secret',
        'Token${bs}r$secret',
        'pass${bs}tword=$secret',
        'api_key${bs}n=$secret',
        'password${bs}b=$secret',
        'api_key:${bs}f$secret',
        'Bearer${bs}f$secret',
        'api_key=${bs}b$secret',
        'Authorization:${bs}n$secret',
        'api${bs}u{5f}key=$secret',
        'Bearer${bs}u{20}$secret',
        'api${bs}u{0}_key=$secret',
        '${bs}u{22}api_key${bs}u{22}:$secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
      }
      // Benign JSON escapes in prose stay literal.
      expect(
        redactSecrets('line1${bs}nline2 api_key=***'),
        'line1${bs}nline2 api_key=***',
      );
      expect(
        redactSecrets('hello${bs}tworld password=none'),
        'hello${bs}tworld password=none',
      );
    });

    test('revise2-5: non-ASCII quote after scheme', () {
      expect(
        redactSecrets('Bearer\u201c$secret\u201d'),
        'Bearer\u201c[redacted]\u201d',
      );
      expect(
        redactSecrets('Bearer \u201c$secret\u201d'),
        'Bearer \u201c[redacted]\u201d',
      );
      expect(redactSecrets('Bearer`$secret`'), 'Bearer`[redacted]`');
      expect(
        redactSecrets('Bearer\u00ab$secret\u00bb'),
        'Bearer\u00ab[redacted]\u00bb',
      );
      expect(
        redactSecrets('Bearer\u00bb$secret\u00ab'),
        'Bearer\u00bb[redacted]\u00ab',
      );
      expect(
        redactSecrets('Token\u2018$secret\u2019'),
        'Token\u2018[redacted]\u2019',
      );
      for (final input in [
        'Basic\u201e$secret\u201c',
        'api_key=Bearer \u201c$secret\u201d',
        'api_key=Bearer "$secret"',
        'Authorization: Bearer\u201c$secret\u201d',
        'Authorization: Custom \u201c$secret\u201d',
      ]) {
        expect(redactSecrets(input), isNot(contains(secret)), reason: input);
      }
      expect(
        redactSecrets('Bearer \u201ccertificate\u201d is ready'),
        'Bearer \u201ccertificate\u201d is ready',
      );
    });

    test('revise2-6/7: perf clusters and benign fidelity', () {
      // Invisible clusters are one decision, not a rescan per rune.
      expect(
        redactSecrets('Bearer${'\u0000' * 50000}$secret'),
        isNot(contains(secret)),
      );
      expect(
        redactSecrets('api${'\u00a0' * 50000}_key=$secret'),
        isNot(contains(secret)),
      );
      final benignCluster = 'the secret${'\u00a0' * 50000}plan is ready';
      expect(redactSecrets(benignCluster), benignCluster);
      // Benign percent/quote forms touching the normaliser stay
      // byte-faithful, alone and beside a redacted secret.
      final bs = r'\';
      for (final input in [
        'hello%20world',
        'api_key=%2A%2A%2A',
        '{$bs"api_key$bs":$bs"***$bs"}',
        '{"api_key":"***","note":"hi%20there"}',
      ]) {
        expect(redactSecrets(input), input, reason: input);
      }
      expect(
        redactSecrets('api_key=$secret hello%20world'),
        'api_key=[redacted] hello%20world',
      );
      expect(
        redactSecrets('api_key=$secret {$bs"note$bs":$bs"hi$bs"}'),
        'api_key=[redacted] {$bs"note$bs":$bs"hi$bs"}',
      );
    });

    test('must-fix: escaped slash decode and extra quote runes', () {
      final bs = r'\';
      // JSON \/ decodes contextually: separator after a scheme,
      // joiner inside/before a secret name. Benign path stays literal.
      expect(redactSecrets('Bearer$bs/$secret'), 'Bearer [redacted]');
      expect(redactSecrets('Token$bs/$secret'), 'Token [redacted]');
      expect(redactSecrets('api_key$bs/=$secret'), 'api_key=[redacted]');
      expect(redactSecrets('api$bs/_key=$secret'), 'api_key=[redacted]');
      // JSON quoted-key forms: slash inside the key name, slash
      // before the closing quote (scheme name token must join, not
      // space), slash between closing quote and colon.
      expect(
        redactSecrets('{"api$bs/_key":"$secret"}'),
        '{"api_key":"[redacted]"}',
      );
      expect(
        redactSecrets('{"token$bs/":"$secret"}'),
        '{"token":"[redacted]"}',
      );
      expect(
        redactSecrets('{"api_key"$bs/:"$secret"}'),
        '{"api_key":"[redacted]"}',
      );
      // Benign JSON slash forms stay byte-faithful.
      expect(
        redactSecrets('{"note":"path$bs/to/file"}'),
        '{"note":"path$bs/to/file"}',
      );
      expect(
        redactSecrets('{"note"$bs/:"path$bs/to"}'),
        '{"note"$bs/:"path$bs/to"}',
      );
      expect(
        redactSecrets('path$bs/to/file is ready'),
        'path$bs/to/file is ready',
      );
      expect(
        redactSecrets('path$bs/to api_key=$secret'),
        'path$bs/to api_key=[redacted]',
      );
      // Extra quote runes delimit a scheme credential like the
      // existing typographic quotes.
      for (final q in [
        '\u201b',
        '\uff40',
        '\u00b4',
        '\u2032',
        '\u02bc',
        '\u2033',
        '\u02b9',
        '\u02bb',
        '\u02bd',
        '\u2035',
        '\u275b',
        '\u201f',
        '\u301d',
      ]) {
        expect(
          redactSecrets('Bearer$q$secret$q'),
          'Bearer$q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Bearer $q$secret$q'),
          'Bearer $q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Authorization: Bearer$q$secret$q'),
          isNot(contains(secret)),
          reason: q,
        );
        expect(
          redactSecrets('api_key=Custom $q$secret$q'),
          isNot(contains(secret)),
          reason: q,
        );
      }
      expect(
        redactSecrets('Bearer \u201bcertificate\u201b is ready'),
        'Bearer \u201bcertificate\u201b is ready',
      );
      // Benign prose with the new quote runes stays whole.
      for (final q in [
        '\u2033',
        '\u02b9',
        '\u02bb',
        '\u02bd',
        '\u2035',
        '\u275b',
        '\u201f',
        '\u301d',
      ]) {
        expect(
          redactSecrets('Bearer ${q}certificate$q is ready'),
          'Bearer ${q}certificate$q is ready',
          reason: q,
        );
      }
    });

    test('must-fix2: scheme quote-nempel, JSON key shapes, quote runes', () {
      final bs = r'\';
      // 1. Unknown scheme with the quote attached to the scheme
      // word: the scheme stays, the tail redacts, in assignment,
      // Authorization, env, AWS and query positions.
      expect(
        redactSecrets('api_key=Custom"$secret"'),
        'api_key=Custom"[redacted]"',
      );
      expect(
        redactSecrets("api_key=Custom'$secret'"),
        "api_key=Custom'[redacted]'",
      );
      expect(
        redactSecrets('api_key=Custom\u201c$secret\u201d'),
        'api_key=Custom\u201c[redacted]\u201d',
      );
      expect(
        redactSecrets('api_key=Custom" $secret"'),
        'api_key=Custom" [redacted]"',
      );
      expect(
        redactSecrets('Authorization: Custom"$secret"'),
        'Authorization: Custom"[redacted]"',
      );
      expect(
        redactSecrets('Authorization: Custom" $secret"'),
        'Authorization: Custom" [redacted]"',
      );
      expect(
        redactSecrets('OPENAI_API_KEY=Custom"$secret"'),
        'OPENAI_API_KEY=Custom"[redacted]"',
      );
      expect(
        redactSecrets('Credential=Custom"$secret", Signature=abc123'),
        'Credential=Custom"[redacted]", Signature=[redacted]',
      );
      expect(
        redactSecrets('Signature=Custom"$secret"'),
        'Signature=Custom"[redacted]"',
      );
      expect(
        redactSecrets('https://x/?token=Custom"$secret"&ok=1'),
        'https://x/?token=Custom"[redacted]"&ok=1',
      );
      expect(redactSecrets('api_key=***"$secret"'), 'api_key=***"[redacted]"');
      expect(
        redactSecrets('Authorization: ***"$secret"'),
        'Authorization: ***"[redacted]"',
      );
      expect(
        redactSecrets('{"api_key":"Custom$bs"$secret$bs""}'),
        isNot(contains(secret)),
      );
      // Closing quote plus prose is not a scheme tail.
      expect(redactSecrets('api_key="***" denied'), 'api_key="***" denied');
      expect(
        redactSecrets('Authorization: "***" denied'),
        'Authorization: "***" denied',
      );
      expect(
        redactSecrets('api_key="Custom" denied'),
        'api_key="[redacted]" denied',
      );

      // 2. Invisible (ZWSP/NBSP) inside a JSON quoted key, before
      // the slash form and in the other key positions.
      for (final inv in ['\u200b', '\u00a0']) {
        for (final input in [
          '{"api$inv$bs/_key":"$secret"}',
          '{"token$inv$bs/":"$secret"}',
          '{"api_key"$inv$bs/:"$secret"}',
          '{"api_key"$bs/$inv:"$secret"}',
          '{"api_key"$inv:"$secret"}',
          '{"api_key$inv":"$secret"}',
          '{$inv"api_key":"$secret"}',
          '{"${inv}api_key":"$secret"}',
          '{"api$inv/_key":"$secret"}',
        ]) {
          expect(
            redactSecrets(input),
            '{"api_key":"[redacted]"}'.replaceAll(
              'api_key',
              input.contains('token') ? 'token' : 'api_key',
            ),
            reason: input,
          );
        }
        expect(
          redactSecrets('api$inv$bs/_key=$secret'),
          'api_key=[redacted]',
          reason: inv,
        );
        // Benign note key keeps its invisible and slash literal.
        final benign = '{"note$inv$bs/:"path$bs/to"}';
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 3. JSON key delimited by non-ASCII quotes.
      for (final (open, close) in [
        ('\u201c', '\u201d'),
        ('\u301e', '\u301f'),
        ('\u301d', '\u301e'),
        ('`', '`'),
        ('\u00ab', '\u00bb'),
      ]) {
        expect(
          redactSecrets(
            '{$open'
            'api_key$close:"$secret"}',
          ),
          '{$open'
          'api_key$close:"[redacted]"}',
          reason: open,
        );
        expect(
          redactSecrets(
            '{$open'
            'api_key$close:$secret}',
          ),
          '{$open'
          'api_key$close:[redacted]}',
          reason: open,
        );
        expect(
          redactSecrets(
            'x {$open'
            'token$close:"$secret"} y',
          ),
          'x {$open'
          'token$close:"[redacted]"} y',
          reason: open,
        );
        final benign =
            '{$open'
            'note$close:"path$bs/to"}';
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 4. Quoted key with `=` separator.
      expect(
        redactSecrets('{"api_key"="$secret"}'),
        '{"api_key"="[redacted]"}',
      );
      expect(redactSecrets('{"api_key"=$secret}'), '{"api_key"=[redacted]}');
      expect(
        redactSecrets("{'api_key'='$secret'}"),
        "{'api_key'='[redacted]'}",
      );
      expect(
        redactSecrets('{"api_key" = "$secret"}'),
        '{"api_key" = "[redacted]"}',
      );
      expect(redactSecrets('"api_key"="$secret"'), '"api_key"="[redacted]"');
      expect(
        redactSecrets('{"OPENAI_API_KEY"="$secret"}'),
        '{"OPENAI_API_KEY"="[redacted]"}',
      );
      expect(
        redactSecrets('{"api_key" = Custom"$secret"}'),
        '{"api_key" = Custom"[redacted]"}',
      );
      expect(
        redactSecrets('{\u301eapi_key\u301f=\u301e$secret\u301f}'),
        '{\u301eapi_key\u301f=\u301e[redacted]\u301f}',
      );
      expect(
        redactSecrets('"password"="correct horse battery"'),
        '"password"="[redacted]"',
      );
      expect(
        redactSecrets('password=\u201ccorrect horse battery\u201d'),
        'password=\u201c[redacted]\u201d',
      );
      expect(
        redactSecrets('{"password":\u201ccorrect horse battery\u201d}'),
        '{"password":\u201c[redacted]\u201d}',
      );
      expect(redactSecrets('{"note"="path$bs/to"}'), '{"note"="path$bs/to"}');
      expect(redactSecrets('{"api_key"="***"}'), '{"api_key"="***"}');

      // 5. Extra quote runes delimit a scheme credential.
      for (final q in [
        '\u2036',
        '\u2037',
        '\u275c',
        '\u275d',
        '\u275e',
        '\u301e',
        '\u301f',
        '\u300a',
        '\u300b',
        '\u276e',
        '\u276f',
        '\ua78c',
        '\ua78d',
        '\u02c8',
        '\u02ca',
        '\u02cb',
      ]) {
        expect(
          redactSecrets('Bearer$q$secret$q'),
          'Bearer$q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Bearer $q$secret$q'),
          'Bearer $q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('api_key=Custom$q$secret$q'),
          'api_key=Custom$q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Authorization: Bearer$q$secret$q'),
          isNot(contains(secret)),
          reason: q,
        );
        expect(
          redactSecrets('Bearer ${q}certificate$q is ready'),
          'Bearer ${q}certificate$q is ready',
          reason: q,
        );
      }
    });

    test('must-fix3: JSON key invisible+space, brackets, == assignment', () {
      final bs = r'\';
      // 1. Invisible and/or real space in a JSON quoted key, every
      // position: inside the name, after the opening quote/brace,
      // before the closing quote, between closing quote and
      // separator, around the slash form. Two-word names join with
      // their underscore.
      for (final inv in ['\u200b', '\u00a0']) {
        for (final input in [
          '{"api$inv _key":"$secret"}',
          '{"api $inv'
              '_key":"$secret"}',
          '{"pass$inv word":"$secret"}',
          '{"api$inv key":"$secret"}',
          '{"$inv api_key":"$secret"}',
          '{" $inv'
              'api_key":"$secret"}',
          '{ $inv"api_key":"$secret"}',
          '{$inv "api_key":"$secret"}',
          '{"api_key$inv ":"$secret"}',
          '{"api_key $inv":"$secret"}',
          '{"api_key"$inv :"$secret"}',
          '{"api_key" $inv:"$secret"}',
          '{"token$inv ":"$secret"}',
          '{"api$inv $bs/_key":"$secret"}',
          '{"api $inv$bs/_key":"$secret"}',
          '{"api_key" $inv$bs/:"$secret"}',
        ]) {
          final name = input.contains('token')
              ? 'token'
              : input.contains('pass')
              ? 'password'
              : input.contains('api$inv key') || input.contains('api key')
              ? 'apikey'
              : 'api_key';
          final expected = input.startsWith('{ $inv')
              ? '{ $inv"api_key":"[redacted]"}'
              : input.startsWith('{$inv ')
              ? '{ "api_key":"[redacted]"}'
              : input.contains('" $inv$bs/') ||
                    input.contains('"$inv :') ||
                    input.contains('" $inv:')
              ? '{"api_key" :"[redacted]"}'
              : '{"$name":"[redacted]"}';
          expect(redactSecrets(input), expected, reason: input);
        }
        final benign = '{"note$inv ":"path$bs/to"}';
        expect(redactSecrets(benign), benign, reason: benign);
      }
      for (final (input, expected) in [
        ('{"api _key":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{" api_key":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key ":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"pass word":"$secret"}', '{"password":"[redacted]"}'),
        ('{"api key":"$secret"}', '{"apikey":"[redacted]"}'),
        ('{"access token":"$secret"}', '{"access_token":"[redacted]"}'),
        ('{"secret key":"$secret"}', '{"secret_key":"[redacted]"}'),
        ('{"client secret":"$secret"}', '{"client_secret":"[redacted]"}'),
        ('{"private key":"$secret"}', '{"private_key":"[redacted]"}'),
        ('{"token value":"$secret"}', '{"token_value":"[redacted]"}'),
        ('{"api_ke y":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"tok en":"$secret"}', '{"token":"[redacted]"}'),
        ('{"api $bs/_key":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api$bs/ _key":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api /_key":"$secret"}', '{"api_key":"[redacted]"}'),
        ("{'api _key':'$secret'}", "{'api_key':'[redacted]'}"),
        ('x "api _key":"$secret"', 'x "api_key":"[redacted]"'),
        ('api _key=$secret', 'api_key=[redacted]'),
        ('pass word=$secret', 'password=[redacted]'),
        ('access token=$secret', 'access_token=[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      // Benign spaced keys and prose stay byte-identical.
      for (final benign in [
        '{"note ":"path/to"}',
        '{"my note":"hello world"}',
        '{"api note":"hello world"}',
        '{"token budget":"hello world"}',
        'the access token is ready',
        'hello api_key=$secret'.replaceAll(secret, '***'),
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 2. Bracket pairs delimit keys, values and scheme
      // credentials like quotes.
      for (final (open, close) in [
        ('\u27e8', '\u27e9'),
        ('\u27ea', '\u27eb'),
        ('\u3014', '\u3015'),
        ('\u3010', '\u3011'),
        ('\uff3b', '\uff3d'),
      ]) {
        expect(
          redactSecrets('Bearer$open$secret$close'),
          'Bearer$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('Bearer $open$secret$close'),
          'Bearer $open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('Token$open$secret$close'),
          'Token$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('api_key=$open$secret$close'),
          'api_key=$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('api_key=Custom$open$secret$close'),
          'api_key=Custom$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('Authorization: Bearer$open$secret$close'),
          'Authorization: Bearer$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets(
            '{$open'
            'api_key$close:"$secret"}',
          ),
          '{$open'
          'api_key$close:"[redacted]"}',
          reason: open,
        );
        expect(
          redactSecrets('{"api_key":$open$secret$close}'),
          '{"api_key":$open[redacted]$close}',
          reason: open,
        );
        expect(
          redactSecrets(
            '{"api_key":$open'
            'correct horse battery$close}',
          ),
          '{"api_key":$open[redacted]$close}',
          reason: open,
        );
        expect(
          redactSecrets('Bearer ${open}certificate$close is ready'),
          'Bearer ${open}certificate$close is ready',
          reason: open,
        );
        final benign =
            '{$open'
            'note$close:"path/to"}';
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 3. Extra quote runes U+275F/U+2760 plus the bracket
      // closers/openers used as quote delimiters.
      for (final q in ['\u275f', '\u2760', '\u3011', '\u3015', '\uff3b']) {
        expect(
          redactSecrets('Bearer$q$secret$q'),
          'Bearer$q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Bearer $q$secret$q'),
          'Bearer $q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('api_key=Custom$q$secret$q'),
          'api_key=Custom$q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Authorization: Bearer$q$secret$q'),
          isNot(contains(secret)),
          reason: q,
        );
        expect(
          redactSecrets('Bearer ${q}certificate$q is ready'),
          'Bearer ${q}certificate$q is ready',
          reason: q,
        );
      }

      // 4. `==` assignment in every position.
      for (final (input, expected) in [
        ('api_key==$secret', 'api_key==[redacted]'),
        ('api_key == $secret', 'api_key == [redacted]'),
        ('api_key=="$secret"', 'api_key=="[redacted]"'),
        ('api_key == "$secret"', 'api_key == "[redacted]"'),
        ('OPENAI_API_KEY==$secret', 'OPENAI_API_KEY==[redacted]'),
        ('password==$secret', 'password==[redacted]'),
        ('password=="correct horse battery"', 'password=="[redacted]"'),
        ('{"api_key"=="$secret"}', '{"api_key"=="[redacted]"}'),
        ('{"api_key" == "$secret"}', '{"api_key" == "[redacted]"}'),
        ("{'api_key'=='$secret'}", "{'api_key'=='[redacted]'}"),
        ('{"api _key"=="$secret"}', '{"api_key"=="[redacted]"}'),
        ('token==$secret', 'token==[redacted]'),
        ('api_key==Custom $secret', 'api_key==Custom [redacted]'),
        ('api_key==Custom"$secret"', 'api_key==Custom"[redacted]"'),
        ('Bearer==$secret', 'Bearer==[redacted]'),
        ('Token==$secret', 'Token==[redacted]'),
        ('Authorization==Bearer $secret', 'Authorization==Bearer [redacted]'),
        ('X-Api-Key==$secret', 'X-Api-Key==[redacted]'),
        ('Credential==Custom"$secret"', 'Credential==Custom"[redacted]"'),
        ('cvc==123', 'cvc==[redacted]'),
        ('api_key==***', 'api_key==***'),
        ('api_key == null', 'api_key == null'),
        ('note==hello', 'note==hello'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      expect(
        redactSecrets('https://x/?token==$secret&ok=1'),
        isNot(contains(secret)),
      );
    });

    test('must-fix4: nested delimiters, split ==, two-word names', () {
      // 1. Bracket+quote nested after a standalone scheme.
      for (final input in [
        'Bearer\u27e8"$secret"\u27e9',
        'Bearer \u27e8"$secret"\u27e9',
        "Bearer\u27e8'$secret'\u27e9",
        'Bearer"\u27e8$secret\u27e9"',
        'Token\u27e8"$secret"\u27e9',
        'Basic\u27e8"$secret"\u27e9',
        'ApiKey\u27e8"$secret"\u27e9',
        'Bearer\u27e8\u27e8$secret\u27e9\u27e9',
        'Bearer""$secret""',
        'Authorization: Bearer\u27e8"$secret"\u27e9',
        'api_key=Bearer\u27e8"$secret"\u27e9',
      ]) {
        final out = redactSecrets(input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, contains('[redacted]'), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      expect(
        redactSecrets('Bearer\u27e8"$secret"\u27e9'),
        'Bearer\u27e8"[redacted]"\u27e9',
      );
      for (final benign in [
        'Bearer \u27e8"certificate"\u27e9 is ready',
        'Bearer\u27e8"certificate"\u27e9 is ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 2. `==` split by space/invisible, quoted and bare values.
      for (final (input, expected) in [
        ('api_key = = "$secret"', 'api_key = = "[redacted]"'),
        ('api_key= = "$secret"', 'api_key= = "[redacted]"'),
        ('api_key =\u200b= "$secret"', 'api_key == "[redacted]"'),
        ('api_key= \u200b= "$secret"', 'api_key= = "[redacted]"'),
        ('api_key =\u00a0= "$secret"', 'api_key == "[redacted]"'),
        ('api_key = = $secret', 'api_key = = [redacted]'),
        ('{"api_key" = = "$secret"}', '{"api_key" = = "[redacted]"}'),
        ('{"api_key" =\u200b= "$secret"}', '{"api_key" == "[redacted]"}'),
        ('Bearer = = $secret', 'Bearer = = [redacted]'),
        ('Bearer=\u200b= $secret', 'Bearer== [redacted]'),
        ('Authorization = = $secret', 'Authorization = = [redacted]'),
        ('token = = "$secret"', 'token = = "[redacted]"'),
        ('x-api-key = = $secret', 'x-api-key = = [redacted]'),
        ('password = = "correct horse battery"', 'password = = "[redacted]"'),
        ('cvc = = 123', 'cvc = = [redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      expect(
        redactSecrets('https://x/?token = = $secret'),
        isNot(contains(secret)),
      );
      for (final benign in [
        'api_key = = "***"',
        'api_key = = null',
        'note = = hello',
        'Bearer = = certificate is ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 3. Two-word bare names in any capitalisation, token values.
      for (final (input, expected) in [
        ('Access Token=$secret', 'Access_Token=[redacted]'),
        ('ACCESS TOKEN=$secret', 'ACCESS_TOKEN=[redacted]'),
        ('Api Key=$secret', 'ApiKey=[redacted]'),
        ('API KEY=$secret', 'APIKEY=[redacted]'),
        ('Secret Key=$secret', 'Secret_Key=[redacted]'),
        ('Client Secret=$secret', 'Client_Secret=[redacted]'),
        ('Private Key=$secret', 'Private_Key=[redacted]'),
        ('Token Value=$secret', 'Token_Value=[redacted]'),
        ('Master Key=$secret', 'Master_Key=[redacted]'),
        ('Pass Word=$secret', 'PassWord=[redacted]'),
        ('Secret Key: $secret', 'Secret_Key: [redacted]'),
        ('Private Key: $secret', 'Private_Key: [redacted]'),
        ('Access Token == $secret', 'Access_Token == [redacted]'),
        ('Api Key == $secret', 'ApiKey == [redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        'the Access Token is ready',
        'Access Token is ready',
        'the secret key is ready',
        'api key is ready',
        'hello password=***',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 4. JSON api secret / bearer token, pass-word, api__key,
      // api--key (bare forms too).
      for (final (input, expected) in [
        ('{"api secret":"$secret"}', '{"api_secret":"[redacted]"}'),
        ('{"bearer token":"$secret"}', '{"bearer_token":"[redacted]"}'),
        ('{"pass-word":"$secret"}', '{"pass-word":"[redacted]"}'),
        ('{"api__key":"$secret"}', '{"api__key":"[redacted]"}'),
        ('{"api--key":"$secret"}', '{"api--key":"[redacted]"}'),
        ('api secret=$secret', 'api_secret=[redacted]'),
        ('bearer token=$secret', 'bearer_token=[redacted]'),
        ('pass-word=$secret', 'pass-word=[redacted]'),
        ('api__key=$secret', 'api__key=[redacted]'),
        ('api--key=$secret', 'api--key=[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        '{"note":"hello world"}',
        '{"api note":"hello world"}',
        '{"api secret recipe":"hello world"}',
        '{"pass-word":"***"}',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 5. Sibling brackets and extra quote runes.
      for (final (open, close) in [
        ('\u3008', '\u3009'),
        ('\u3016', '\u3017'),
        ('\u3018', '\u3019'),
        ('\u301a', '\u301b'),
        ('\u27e6', '\u27e7'),
        ('\uff08', '\uff09'),
        ('\uff5b', '\uff5d'),
      ]) {
        expect(
          redactSecrets('Bearer$open$secret$close'),
          'Bearer$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('Bearer $open$secret$close'),
          'Bearer $open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('Token$open$secret$close'),
          'Token$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('api_key=$open$secret$close'),
          'api_key=$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets('Authorization: Bearer$open$secret$close'),
          'Authorization: Bearer$open[redacted]$close',
          reason: open,
        );
        expect(
          redactSecrets(
            '{$open'
            'api_key$close:"$secret"}',
          ),
          '{$open'
          'api_key$close:"[redacted]"}',
          reason: open,
        );
        expect(
          redactSecrets('{"api_key":$open$secret$close}'),
          '{"api_key":$open[redacted]$close}',
          reason: open,
        );
        final benign = 'Bearer ${open}certificate$close is ready';
        expect(redactSecrets(benign), benign, reason: benign);
        final note =
            '{$open'
            'note$close:"path/to"}';
        expect(redactSecrets(note), note, reason: note);
      }
      for (final q in [
        '\uff62',
        '\uff63',
        '\ufe41',
        '\ufe43',
        '\u2034',
        '\u2017',
      ]) {
        expect(
          redactSecrets('Bearer$q$secret$q'),
          'Bearer$q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Bearer $q$secret$q'),
          'Bearer $q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('api_key=$q$secret$q'),
          'api_key=$q[redacted]$q',
          reason: q,
        );
        expect(
          redactSecrets('Authorization: Bearer$q$secret$q'),
          isNot(contains(secret)),
          reason: q,
        );
        final benign = 'Bearer ${q}certificate$q is ready';
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 6. Benign comparisons stay byte-identical.
      for (final benign in [
        'access token == ready',
        'api key == null',
        'Access Token == ready',
        'Api Key == null',
        'secret key == ready',
        'client secret == null',
        'api_key == ready',
        'access token == ***',
        '{"access token" == ready}',
        '{"api key" == null}',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }
    });

    test('must-fix5: benign == continuation, separator runs, perf', () {
      // 1. Benign comparison plus following plain words stays
      // byte-identical for every secret name, bare and quoted-key.
      for (final name in [
        'api_key',
        'apikey',
        'api-key',
        'token',
        'secret',
        'password',
        'passwd',
        'passphrase',
        'access_token',
        'refresh_token',
        'client_secret',
        'private_key',
        'secret_key',
        'master_key',
        'api_secret',
        'bearer_token',
        'session',
        'session_id',
        'auth',
        'jwt',
        'credential',
        'otp',
        'pin',
        'cvc',
        'card_number',
        'signature',
        'pwd',
        'OPENAI_API_KEY',
        'access token',
        'api key',
        'secret key',
        'client secret',
        'Access Token',
        'Api Key',
        'tokenValue',
        'apiKey',
        'my_secret',
        'x-api-key',
        'Authorization',
        'Token',
        'Credential',
        'Signature',
      ]) {
        for (final benign in [
          '$name == ready',
          '$name == ready now please',
          '$name == null now',
          '{"$name" == ready}',
          '{"$name" == ready now please}',
        ]) {
          expect(redactSecrets(benign), benign, reason: benign);
        }
      }
      for (final benign in [
        'api_key == ready.',
        '(api_key == ready)',
        'api_key == ready, now please',
        'api_key == ready; token == ready now',
        'password == correct horse battery',
        'secret == rotate weekly please',
        'api_key == *** ready now',
        'api_key == Bearer certificate is ready',
        'Authorization == Bearer ready now',
        'Authorization == Custom ready now',
        'https://x/?token == ready now',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }
      // Token-shaped or quoted comparison values still redact.
      for (final (input, expected) in [
        ('api_key == ready $secret', 'api_key == ready [redacted]'),
        ('api_key == Custom $secret', 'api_key == Custom [redacted]'),
        (
          'Authorization == Custom $secret',
          'Authorization == Custom [redacted]',
        ),
        ('api_key == "ready"', 'api_key == "[redacted]"'),
        ('{"api_key" == "ready"}', '{"api_key" == "[redacted]"}'),
        (
          '{"api_key" == \u27e8ready\u27e9}',
          '{"api_key" == \u27e8[redacted]\u27e9}',
        ),
        ('Authorization == "ready"', 'Authorization == "[redacted]"'),
        ('api_key == Bearer $secret', 'api_key == Bearer [redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }

      // 2. Separator runs of three or more in secret names.
      for (final (input, expected) in [
        ('api___key=$secret', 'api___key=[redacted]'),
        ('api---key=$secret', 'api---key=[redacted]'),
        ('api_-_key=$secret', 'api_-_key=[redacted]'),
        ('api____key=$secret', 'api____key=[redacted]'),
        ('pass___word=$secret', 'pass___word=[redacted]'),
        ('pass---word=$secret', 'pass---word=[redacted]'),
        ('access___token=$secret', 'access___token=[redacted]'),
        ('secret___key=$secret', 'secret___key=[redacted]'),
        ('api___secret=$secret', 'api___secret=[redacted]'),
        ('bearer___token=$secret', 'bearer___token=[redacted]'),
        ('session___id=$secret', 'session___id=[redacted]'),
        ('session___cookie=$secret', 'session___cookie=[redacted]'),
        ('client___secret=$secret', 'client___secret=[redacted]'),
        ('token___value=$secret', 'token___value=[redacted]'),
        ('access_token___value=$secret', 'access_token___value=[redacted]'),
        ('my___key=$secret', 'my___key=[redacted]'),
        ('my___pass=$secret', 'my___pass=[redacted]'),
        ('OPENAI_API___KEY=$secret', 'OPENAI_API___KEY=[redacted]'),
        ('API___KEY=$secret', 'API___KEY=[redacted]'),
        ('PASS___WORD=$secret', 'PASS___WORD=[redacted]'),
        ('{"api___key":"$secret"}', '{"api___key":"[redacted]"}'),
        ('{"pass___word":"$secret"}', '{"pass___word":"[redacted]"}'),
        ('api___key: $secret', 'api___key: [redacted]'),
        ('x---api---key=$secret', 'x---api---key=[redacted]'),
        ('x---api---key: $secret', 'x---api---key: [redacted]'),
        ('Api---Key $secret', 'Api---Key [redacted]'),
        ('set---cookie: session=$secret', 'set---cookie: [redacted]'),
        ('card___number=4111 1111 1111 1111', 'card___number=[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      expect(
        redactSecrets('https://x/?access___token=$secret&ok=1'),
        isNot(contains(secret)),
      );
      expect(
        redactSecrets('https://x/?api___key=$secret&ok=1'),
        isNot(contains(secret)),
      );
      for (final benign in [
        'api___key == ready now',
        'pass___word == ready now',
        '{"api___key" == ready now}',
        '{"note___x":"hello world"}',
        'Api---Key certificate is ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 3. Nested delimiter run after Bearer stays linear: the
      // Authorization rules must not rescan the run per delimiter.
      final run = '\u27e8"' * 4000;
      final sw = Stopwatch()..start();
      final out = redactSecrets('Bearer $run$secret');
      sw.stop();
      expect(out, isNot(contains(secret)));
      expect(out, contains('[redacted]'));
      expect(sw.elapsedMilliseconds, lessThan(2000));
      final benignRun = 'Bearer ${run}certificate is ready';
      expect(redactSecrets(benignRun), benignRun);
      expect(
        redactSecrets('Authorization: $run$secret'),
        isNot(contains(secret)),
      );
      expect(
        redactSecrets('Authorization$run: $secret'),
        isNot(contains(secret)),
      );
    });

    test('must-fix6: plain words cannot shield, escape runs, punctuation', () {
      // 1. Benign == plus several plain words must not shield a
      // secret behind them, in every form.
      for (final input in [
        'api_key == ready now please $secret',
        'password == correct horse battery $secret',
        '{"api_key" == ready now please $secret}',
        'Authorization == ready now please $secret',
        'Authorization == Custom ready now $secret',
        'api_key == Bearer ready now $secret',
        'api_key == *** ready now $secret',
        'api_key == null ready now $secret',
        'OPENAI_API_KEY == ready now please $secret',
        'https://x/?token == ready now please $secret',
        'Credential == ready now please $secret',
        'Signature == ready now please $secret',
        'x-api-key == ready now please $secret',
        'api_key == ready, $secret',
        'api_key == ready. $secret',
        'api_key == ready; $secret',
        'api_key == ready! $secret',
        'api_key == ready: $secret',
        'api_key == ready now, please $secret',
        'api_key == ready now;please $secret',
        // Assignment and header forms with the same plain shield.
        'api_key = ready now please $secret',
        'api_key=ready now please $secret',
        'note api_key: ready now please $secret',
        'X-Api-Key: ready now please $secret',
        'Authorization: ready now please $secret',
        '{"api_key" = ready now please $secret}',
        'https://x/?token=ready now please $secret',
        'Credential=ready now please $secret',
        'note secret: rotate weekly please $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, contains('[redacted]'), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      // Plain prose after the secret stays.
      expect(
        redactSecrets('api_key == ready now please $secret denied'),
        'api_key == ready [redacted] denied',
      );
      expect(
        redactSecrets('OPENAI_API_KEY=Custom $secret denied'),
        'OPENAI_API_KEY=Custom [redacted] denied',
      );

      // 2. Escaped separator runs in secret names.
      for (final (input, expected) in [
        (r'api\_\_key=' + secret, 'api__key=[redacted]'),
        (r'api\_\_\_key=' + secret, 'api___key=[redacted]'),
        (r'api\-\-key=' + secret, 'api--key=[redacted]'),
        (r'api\_\-key=' + secret, 'api_-key=[redacted]'),
        (r'api\\_\\_key=' + secret, 'api__key=[redacted]'),
        (r'pass\_\_word=' + secret, 'pass__word=[redacted]'),
        (r'access\_\_token=' + secret, 'access__token=[redacted]'),
        ('{"api\\_\\_key":"$secret"}', '{"api__key":"[redacted]"}'),
        (r'api\_\_key: ' + secret, 'api__key: [redacted]'),
        (r'OPENAI_API\_\_KEY=' + secret, 'OPENAI_API__KEY=[redacted]'),
        (r'x\-\-api\-\-key: ' + secret, 'x--api--key: [redacted]'),
        (r'api%5f%5fkey=' + secret, 'api__key=[redacted]'),
        (r'api\u005f\u005fkey=' + secret, 'api__key=[redacted]'),
        (r'api_key\_\_=' + secret, 'api_key=[redacted]'),
        ('{"api_key\\_":"$secret"}', '{"api_key":"[redacted]"}'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        r'api\_\_key == ready now please',
        r'path\_to\_file is ready',
        r'note\_\_x hello world',
        r'secret\_plan is ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // Minor: benign sentence punctuation around plain words.
      for (final benign in [
        'api_key == ready!',
        'api_key == ready?',
        'api_key == ready:',
        'api_key == ready…',
        'api_key == (ready)',
        'api_key == ready now!',
        'api_key == ready, now please!',
        'password == correct horse!',
        '{"api_key" == ready!}',
        'Authorization == ready!',
        'api_key == ready-now please',
        'api_key == ready_now please',
        'api_key == pending-review now',
        'api_key == ready! Next sentence here',
        'api_key=[redacted] denied access now please',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // Perf: long plain-word tail stays linear.
      final plainRun = 'ready now please ' * 7000;
      final sw = Stopwatch()..start();
      final out = redactSecrets('api_key == $plainRun$secret');
      sw.stop();
      expect(out, isNot(contains(secret)));
      expect(sw.elapsedMilliseconds, lessThan(2000));
      final benignRun = 'api_key == $plainRun';
      expect(redactSecrets(benignRun), benignRun);
    });

    test('must-fix8: ellipsis/ampersand shield, trailing mixed, newline', () {
      // 1. Ellipsis/dot runs and &/&& between plain words and a
      // secret are one span, in every form.
      for (final input in [
        'api_key == ready... $secret',
        'api_key == ready.. $secret',
        'api_key == ready.... $secret',
        'api_key == ready…… $secret',
        'api_key == ready & $secret',
        'api_key == ready && $secret',
        'api_key == ready & now $secret',
        'api_key == ready && now please $secret',
        'api_key == ready now & $secret',
        'password == correct... horse $secret',
        '{"api_key" == ready... $secret}',
        '{"api_key" == ready && $secret}',
        'Authorization == ready... $secret',
        'Authorization: ready... $secret',
        'Authorization: ready && now $secret',
        'api_key = ready... $secret',
        'api_key=ready & $secret',
        'X-Api-Key: ready && $secret',
        'https://x/?token == ready && $secret',
        'Credential == ready... $secret',
        'api_key == ready... denied $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, contains('[redacted]'), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      expect(
        redactSecrets('api_key == ready... $secret'),
        'api_key == ready... [redacted]',
      );
      expect(
        redactSecrets('api_key == ready && now $secret denied'),
        'api_key == ready && [redacted] denied',
      );
      for (final benign in [
        'api_key == ready... denied',
        'api_key == ready.. denied now',
        'api_key == ready…… denied',
        'api_key == ready & denied',
        'api_key == ready && denied now',
        'password == correct... horse battery',
        'token=process.env.GITHUB_TOKEN',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 2. Trailing mixed separator runs after a whole secret name
      // drop whole: escaped+plain, plain+escaped, slash forms,
      // percent/unicode forms, spaces between units, plain runs.
      for (final (input, expected) in [
        (r'api_key\_-=' + secret, 'api_key=[redacted]'),
        (r'api_key-\_=' + secret, 'api_key=[redacted]'),
        (r'api_key_\_=' + secret, 'api_key=[redacted]'),
        (r'api_key\-_=' + secret, 'api_key=[redacted]'),
        (r'api_key\/\_=' + secret, 'api_key=[redacted]'),
        (r'api_key\_\/=' + secret, 'api_key=[redacted]'),
        (r'api_key%5f-=' + secret, 'api_key=[redacted]'),
        (r'api_key-%5f=' + secret, 'api_key=[redacted]'),
        (r'api_key\u005f-=' + secret, 'api_key=[redacted]'),
        (r'api_key--=' + secret, 'api_key=[redacted]'),
        (r'api_key__=' + secret, 'api_key=[redacted]'),
        (r'api_key-_=' + secret, 'api_key=[redacted]'),
        (r'api_key_-=' + secret, 'api_key=[redacted]'),
        (r'api_key - = ' + secret, 'api_key = [redacted]'),
        (r'api_key\- - = ' + secret, 'api_key = [redacted]'),
        (r'password\_-=' + secret, 'password=[redacted]'),
        (r'x-api-key--: ' + secret, 'x-api-key: [redacted]'),
        (r'OPENAI_API_KEY--=' + secret, 'OPENAI_API_KEY=[redacted]'),
        ('{"api_key\\_-":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key-\\_":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key" - : "$secret"}', '{"api_key" : "[redacted]"}'),
        (r'Authorization\_-: ' + secret, 'Authorization: [redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        r'api_key\_- == ready now please',
        r'api_key-- == ready now',
        r'api_key--denied is ready',
        r'note\_-x hello world',
        r'path\_-to file is ready',
        'secret-key=$secret',
        'token- budget is ready',
        '{"pass-word":"$secret"}',
      ]) {
        final out = redactSecrets(benign);
        if (benign.contains(secret)) {
          expect(out, isNot(contains(secret)), reason: benign);
          expect(
            out,
            benign.startsWith('{')
                ? '{"pass-word":"[redacted]"}'
                : 'secret-key=[redacted]',
            reason: benign,
          );
        } else {
          expect(out, benign, reason: benign);
        }
      }

      // 3. Plain shield across a transcript newline is one span;
      // plain prose across the newline stays byte-identical and a
      // following label is never swallowed.
      for (final input in [
        'api_key == ready\nnow please $secret',
        'api_key == ready now\nplease $secret',
        'api_key == ready\n\nnow $secret',
        'api_key == ready\r\nnow $secret',
        'api_key = ready\nnow $secret',
        'note api_key: ready\nnow $secret',
        'api_key: ready\nnow $secret',
        'X-Api-Key: ready\nnow $secret',
        'Authorization: ready\nnow $secret',
        '{"api_key" == ready\nnow $secret}',
        'api_key == ready &\n$secret',
        'api_key == ready\n& $secret',
        'api_key == ready...\nnow $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, contains('[redacted]'), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      for (final benign in [
        'api_key == ready\nnow please denied',
        'password == correct horse\nbattery staple',
        'api_key == ready\nnote: hello world',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // Minor: benign em-dash, slash, plus, apostrophe and
      // accented plain words stay; behind them a secret redacts.
      for (final benign in [
        'api_key == ready—now please',
        'api_key == ready — now please',
        'api_key == ready/now please',
        'api_key == ready / now please',
        'api_key == ready+now please',
        'api_key == ready + now please',
        "api_key == don't worry now",
        'api_key == don’t worry now',
        'api_key == café résumé naïve',
        'api_key == über ready',
        'password == correct—horse battery',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }
      for (final input in [
        'api_key == ready—now $secret',
        'api_key == ready/now $secret',
        'api_key == ready+now $secret',
        "api_key == don't worry $secret",
        'api_key == ready don’t worry $secret',
        'api_key == café résumé $secret',
        'api_key == ready — $secret',
        'api_key == ready / $secret',
        'api_key == ready + $secret',
        'api_key == internationalization now $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, contains('[redacted]'), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      expect(
        redactSecrets('api_key == internationalization is ready'),
        'api_key == internationalization is ready',
      );

      // Perf: long ellipsis/ampersand/newline plain runs linear.
      final sw = Stopwatch()..start();
      final dots = redactSecrets('api_key == ready${'.' * 4000} $secret');
      final amps = redactSecrets('api_key == ready${' &' * 2000} $secret');
      final lines = redactSecrets('api_key == ${'ready now\n' * 2000}$secret');
      sw.stop();
      expect(dots, isNot(contains(secret)));
      expect(amps, isNot(contains(secret)));
      expect(lines, isNot(contains(secret)));
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('must-fix9: following label is never swallowed as a tail', () {
      // A benign head at the end of a line plus the next line's
      // assignment (the session-history R2 export shape): the
      // whole transcript stays byte-identical.
      const r2 =
          '# Chat\n\n```python\n'
          'api_key = os.environ["OPENAI_API_KEY"]\n```\n'
          'api_key=***\n';
      expect(redactSecrets(r2), r2);
      for (final benign in [
        'api_key = os.environ["X"]\nhello world\n',
        'api_key=*** note: hello\n',
        'api_key=***\napi_key=***\n',
        'OPENAI_API_KEY=***\napi_key=***\n',
        'X-Api-Key: ***\napi_key=***\n',
        'https://x/?api_key=***\napi_key=***\n',
        'api_key=*** "api_key": "***"\n',
        'api_key=*** {"api_key": "***"}\n',
        'Bearer\napi_key=***\n',
        'Token\napi_key=***\n',
        'hello\u00a0api_key=***\n',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }
      // The following label still gets its own match: a secret
      // there redacts, and the head before it is judged alone.
      for (final (input, expected) in [
        (
          'api_key = os.environ["X"]\napi_key=$secret\n',
          'api_key = os.environ["X"]\napi_key=[redacted]\n',
        ),
        (
          'Authorization: Custom\napi_key=***\n',
          'Authorization: [redacted]\napi_key=***\n',
        ),
        (
          'Authorization: Custom\napi_key=$secret\n',
          'Authorization: [redacted]\napi_key=[redacted]\n',
        ),
        (
          'Authorization: Custom\u00a0api_key=***\n',
          'Authorization: [redacted]\u00a0api_key=***\n',
        ),
        ('api_key=Bearer\napi_key=***\n', 'api_key=[redacted]\napi_key=***\n'),
        (
          'Authorization: Bearer\napi_key=***\n',
          'Authorization: [redacted]\napi_key=***\n',
        ),
        (
          'api_key=Custom Signature=abc123\n',
          'api_key=[redacted] Signature=[redacted]\n',
        ),
        (
          'Credential=Custom $secret, Signature=abc123\n',
          'Credential=Custom [redacted], Signature=[redacted]\n',
        ),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      // Token-shaped tails and split shapes still redact/join.
      for (final input in [
        'api_key=*** abc123:def456',
        'api_key=*** abc123==',
        'api_key=Custom "abc:def123"',
        'Bearer abc123:def456',
        'api\n_key=$secret',
        'Bearer abc123\ntail456',
        '{"api\n_key": "$secret"}',
        'api_key = ready\nnow $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
    });

    test('must-fix10: trailing punct, JSON closing-quote escape, pipe', () {
      // 1. Trailing ellipsis/dot/&/dash (and |) after a whole
      // secret name, before the separator, inside or after a
      // quoted key, and after a scheme name before its value.
      for (final (input, expected) in [
        ('api_key...=$secret', 'api_key=[redacted]'),
        ('api_key..=$secret', 'api_key=[redacted]'),
        ('api_key.=$secret', 'api_key=[redacted]'),
        ('api_key…=$secret', 'api_key=[redacted]'),
        ('api_key……=$secret', 'api_key=[redacted]'),
        ('api_key&=$secret', 'api_key=[redacted]'),
        ('api_key&&=$secret', 'api_key=[redacted]'),
        ('api_key & =$secret', 'api_key =[redacted]'),
        ('api_key... =$secret', 'api_key=[redacted]'),
        ('api_key—=$secret', 'api_key=[redacted]'),
        ('api_key–=$secret', 'api_key=[redacted]'),
        ('api_key — =$secret', 'api_key =[redacted]'),
        ('api_key|=$secret', 'api_key=[redacted]'),
        ('api_key||=$secret', 'api_key=[redacted]'),
        ('api_key...: $secret', 'api_key: [redacted]'),
        ('password...=$secret', 'password=[redacted]'),
        ('password&=$secret', 'password=[redacted]'),
        ('token—=$secret', 'token=[redacted]'),
        ('Authorization...: $secret', 'Authorization: [redacted]'),
        ('Authorization& : $secret', 'Authorization: [redacted]'),
        ('Authorization—: $secret', 'Authorization: [redacted]'),
        ('x-api-key...: $secret', 'x-api-key: [redacted]'),
        ('x-api-key&: $secret', 'x-api-key: [redacted]'),
        ('OPENAI_API_KEY...=$secret', 'OPENAI_API_KEY=[redacted]'),
        ('{"api_key...":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key.":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key&":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key—":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"...:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key".:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"&:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"—:"$secret"}', '{"api_key":"[redacted]"}'),
        ('Bearer... $secret', 'Bearer [redacted]'),
        ('Bearer. $secret', 'Bearer [redacted]'),
        ('Bearer& $secret', 'Bearer [redacted]'),
        ('Bearer— $secret', 'Bearer [redacted]'),
        ('Bearer| $secret', 'Bearer [redacted]'),
        ('Bearer- $secret', 'Bearer [redacted]'),
        ('Token... $secret', 'Token [redacted]'),
        ('ApiKey... $secret', 'ApiKey [redacted]'),
        ('api_key... $secret', 'api_key [redacted]'),
        ('api_key... "$secret"', 'api_key "[redacted]"'),
        ('api_key\\.=$secret', 'api_key=[redacted]'),
        ('api_key\\&=$secret', 'api_key=[redacted]'),
        ('api_key\\|=$secret', 'api_key=[redacted]'),
        ('api_key%2e=$secret', 'api_key=[redacted]'),
        ('api_key%26=$secret', 'api_key=[redacted]'),
        ('api_key\\u002e=$secret', 'api_key=[redacted]'),
        ('api_key\\u2026=$secret', 'api_key=[redacted]'),
        ('api_key\\u2014=$secret', 'api_key=[redacted]'),
        ('api_key...\\_=$secret', 'api_key=[redacted]'),
        ('api_key\\_...=$secret', 'api_key=[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        'api_key... == ready now',
        'api_key& == ready now',
        'api_key— == ready',
        '{"api_key"... == ready}',
        'note...: hello',
        'note& = hello',
        'hello... world',
        'ready & denied',
        'Bearer... certificate is ready',
        'token- budget is ready',
        'secret-key == ready now',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 2. Trailing escape after the closing quote of a JSON
      // secret key, plain/escaped mixes and encoded forms.
      for (final (input, expected) in [
        ('{"api_key"\\_:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"\\-:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"\\.:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"\\&:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"\\|:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"\\_-:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"-\\_:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key" \\_ : "$secret"}', '{"api_key"  : "[redacted]"}'),
        ('{"api_key"\\_ : "$secret"}', '{"api_key" : "[redacted]"}'),
        ('{"api_key"%5f:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"\\u005f:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"...\\_:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"\\_...:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"password"\\_:"$secret"}', '{"password":"[redacted]"}'),
        ("{'api_key'\\_:'$secret'}", "{'api_key':'[redacted]'}"),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        r'{"note"\_:"path/to"}',
        r'{"note"\-:"hello"}',
        r'{"note"\.:"hello"}',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 3. Benign | / || in a comparison stays byte-identical,
      // in every form; a secret behind the pipe still redacts.
      for (final benign in [
        'api_key == ready | denied',
        'api_key == ready || denied now',
        'api_key == ready|denied',
        'api_key == ready||denied',
        'api_key == ready | denied | now',
        'api_key == ready || denied || now please',
        'api_key == ready |',
        'api_key == ready ||',
        'api_key == ready|',
        'api_key == |ready',
        'api_key == ||ready',
        'password == correct | horse battery',
        'password == correct|horse battery',
        'Authorization == ready | denied',
        '{"api_key" == ready || denied}',
        'https://x/?token == ready | denied',
        'Credential == ready | denied',
        'api_key... == ready | denied',
        'note | denied',
        'a | b || c',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }
      for (final input in [
        'api_key == ready | $secret',
        'api_key == ready || $secret',
        'api_key == ready| $secret',
        'api_key == ready | now $secret',
        'api_key == |ready $secret',
        'Authorization: ready | $secret',
        'api_key = ready | $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, contains('[redacted]'), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      expect(
        redactSecrets('api_key == ready | $secret denied'),
        'api_key == ready | [redacted] denied',
      );

      // Perf: long trailing plain/escape runs are one scan.
      final sw = Stopwatch()..start();
      final dots = redactSecrets('api_key${'.' * 4000}=$secret');
      final escapes = redactSecrets('api_key${r'\.' * 4000}=$secret');
      final quoted = redactSecrets('{"api_key"${r'\_' * 4000}:"$secret"}');
      final pipes = redactSecrets('api_key == ready${' |' * 2000} $secret');
      sw.stop();
      expect(dots, isNot(contains(secret)));
      expect(escapes, isNot(contains(secret)));
      expect(quoted, isNot(contains(secret)));
      expect(pipes, isNot(contains(secret)));
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('must-fix11: all trailing punct, encoded, scheme space, pipe, '
        'fullwidth', () {
      // 1. Every ASCII punctuation/symbol trailing a whole secret
      // name before its separator, a scheme name before its
      // value, inside a quoted key and after its closing quote
      // (quote/bracket delimiters included).
      const puncts = '!"#\$%&\'()*+,-./:;<=>?@[\\]^_`{|}~';
      for (final ch in puncts.split('')) {
        final bare = 'api_key$ch=$secret';
        final out = redactSecrets(bare);
        expect(out, isNot(contains(secret)), reason: bare);
        expect(out, contains('[redacted]'), reason: bare);
        expect(redactSecrets(out), out, reason: 'idempotent $bare');
        final scheme = 'Bearer$ch $secret';
        final schemeOut = redactSecrets(scheme);
        expect(schemeOut, isNot(contains(secret)), reason: scheme);
        expect(schemeOut, contains('[redacted]'), reason: scheme);
        final inside = '{"api_key$ch":"$secret"}';
        expect(redactSecrets(inside), isNot(contains(secret)), reason: inside);
        final after = '{"api_key"$ch:"$secret"}';
        expect(redactSecrets(after), isNot(contains(secret)), reason: after);
      }
      for (final (input, expected) in [
        ('api_key!=$secret', 'api_key!=[redacted]'),
        ('api_key#=$secret', 'api_key=[redacted]'),
        ('api_key(=$secret', 'api_key=[redacted]'),
        ('api_key[=$secret', 'api_key=[redacted]'),
        ('api_key{=$secret', 'api_key=[redacted]'),
        ('api_key<=$secret', 'api_key<=[redacted]'),
        ('api_key"=$secret', 'api_key=[redacted]'),
        ("api_key'=$secret", 'api_key=[redacted]'),
        ('api_key`=$secret', 'api_key=[redacted]'),
        ('api_key@=$secret', 'api_key=[redacted]'),
        ('api_key~=$secret', 'api_key=[redacted]'),
        ('api_key%=$secret', 'api_key=[redacted]'),
        ('{"api_key!":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"!: "$secret"}', '{"api_key": "[redacted]"}'),
        ('{"api_key(":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"(":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key:":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key=":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"=:"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"" :"$secret"}', '{"api_key":"[redacted]"}'),
        ('api_key""=$secret', 'api_key=[redacted]'),
        ('Bearer! $secret', 'Bearer [redacted]'),
        ('Bearer($secret)', 'Bearer [redacted])'),
        ('api_key($secret)', 'api_key [redacted])'),
        ('password!$secret', 'password=[redacted]'),
        ('Authorization!$secret', 'Authorization=[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        'api_key! == ready',
        'note!: hello',
        'Bearer! certificate is ready',
        '{"note!":"hello"}',
        'password! certificate',
        'bearer___token == ready',
        'Bearer [redacted]',
        'Bearer <redacted>',
        'curl -H "Authorization: Bearer ***"',
        'curl -H "Authorization: Bearer ..."',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 2. Escaped/encoded trailing forms of the same set.
      for (final e in [
        r'\!',
        r'\#',
        r'\(',
        r'\[',
        r'\@',
        r'\~',
        r'\%',
        r"\'",
        r'\"',
        '%21',
        '%23',
        '%28',
        '%5b',
        '%40',
        '%7e',
        '%25',
        '%2521',
        r'\u0021',
        r'\u0023',
        r'\u0028',
        r'\u0025',
        r'\x21',
        r'\\!',
        r'\\u0021',
        r'\uFF01',
      ]) {
        for (final input in [
          'api_key$e=$secret',
          'Bearer$e $secret',
          '{"api_key"$e:"$secret"}',
          '{"api_key$e":"$secret"}',
        ]) {
          final out = redactSecrets(input);
          expect(out, isNot(contains(secret)), reason: input);
          expect(out, contains('[redacted]'), reason: input);
          expect(redactSecrets(out), out, reason: 'idempotent $input');
        }
      }
      expect(redactSecrets('Bearer\\! $secret'), 'Bearer [redacted]');
      expect(redactSecrets('api_key\\!= $secret'), 'api_key= [redacted]');

      // 3. Space/invisible before the trailing run.
      for (final (input, expected) in [
        ('Bearer ... $secret', 'Bearer [redacted]'),
        ('Bearer ! $secret', 'Bearer [redacted]'),
        ('Bearer\u200b... $secret', 'Bearer [redacted]'),
        ('Bearer ...\u200b$secret', 'Bearer [redacted]'),
        ('Bearer \u200b... $secret', 'Bearer [redacted]'),
        ('Bearer\u00a0! $secret', 'Bearer [redacted]'),
        ('Token ... $secret', 'Token [redacted]'),
        ('Basic ! $secret', 'Basic [redacted]'),
        ('ApiKey ... $secret', 'ApiKey [redacted]'),
        ('Authorization\u200b...: $secret', 'Authorization: [redacted]'),
        ('{"api_key ...":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key !":"$secret"}', '{"api_key":"[redacted]"}'),
        ('password ! $secret', 'password=[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        'Bearer ... certificate',
        'Bearer ! certificate is ready',
        'api_key ! == ready',
        '{"api_key !":"***"}',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 4. Secret behind a pipe after scheme+plain / plain words:
      // the plain clause stays, the secret redacts.
      for (final (input, expected) in [
        ('Bearer certificate | $secret', 'Bearer certificate | [redacted]'),
        ('Bearer certificate || $secret', 'Bearer certificate || [redacted]'),
        ('Token certificate | plain $secret', 'Token certificate | [redacted]'),
        ('Basic certificate | $secret', 'Basic certificate | [redacted]'),
        ('ApiKey certificate | $secret', 'ApiKey certificate | [redacted]'),
        (
          'Bearer certificate ready | $secret',
          'Bearer certificate ready | [redacted]',
        ),
        (
          'api_key=Bearer certificate | $secret',
          'api_key=Bearer certificate | [redacted]',
        ),
        (
          'Authorization: Custom certificate | $secret',
          'Authorization: Custom certificate | [redacted]',
        ),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        'Bearer certificate | denied',
        'Bearer certificate | ready now',
        'api_key == ready | Bearer certificate denied',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // 5. Fullwidth punctuation and separators.
      const fullwidth = '！＂＃＄％＆＇（）＊＋，－．／：；＜＝＞？＠［＼］＾＿｀｛｜｝～';
      for (final ch in fullwidth.split('')) {
        for (final input in [
          'api_key$ch=$secret',
          'Bearer$ch $secret',
          '{"api_key$ch":"$secret"}',
          '{"api_key"$ch:"$secret"}',
        ]) {
          final out = redactSecrets(input);
          expect(out, isNot(contains(secret)), reason: input);
          expect(out, contains('[redacted]'), reason: input);
        }
      }
      for (final (input, expected) in [
        ('api_key！=$secret', 'api_key！=[redacted]'),
        ('Bearer！ $secret', 'Bearer [redacted]'),
        ('{"api_key！":"$secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key"！:"$secret"}', '{"api_key":"[redacted]"}'),
        ('api_key＝$secret', 'api_key=[redacted]'),
        ('api_key：$secret', 'api_key:[redacted]'),
        ('Authorization：$secret', 'Authorization:[redacted]'),
        ('{"api_key"： "$secret"}', '{"api_key": "[redacted]"}'),
        ('api_key == ready｜$secret', 'api_key == ready｜[redacted]'),
        ('Bearer certificate｜$secret', 'Bearer certificate｜[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        'note： hello',
        'api_key！ == ready',
        'Bearer！ certificate',
        '{"note！":"hello"}',
        'hello！ world',
        'api_key＝＝ready',
        'api_key == ready｜denied',
        'password == correct｜horse',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
      }

      // Perf: long all-punct trailing runs stay one scan.
      final sw = Stopwatch()..start();
      final bangs = redactSecrets('api_key${'!' * 4000}=$secret');
      final escapes = redactSecrets('api_key${r'\!' * 4000}=$secret');
      final spaced = redactSecrets('Bearer ${'!' * 4000} $secret');
      final pipes = redactSecrets('Bearer certificate${' |' * 2000} $secret');
      sw.stop();
      expect(bangs, isNot(contains(secret)));
      expect(escapes, isNot(contains(secret)));
      expect(spaced, isNot(contains(secret)));
      expect(pipes, isNot(contains(secret)));
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('must-fix12: benign var form after scheme (CI shard 0 perf)', () {
      // The trailing-punctuation drop ate the leading punctuation
      // of a benign variable form after a scheme word
      // (`Bearer $TOKEN` -> `Bearer TOKEN`), destroying the
      // benign marker so the Authorization rule redacted the
      // name; the gateway perf test caught it on CI shard 0.
      for (final benign in [
        r'curl -H "Authorization: Bearer $TOKEN"',
        r'Authorization: Bearer $TOKEN',
        r'Authorization: Bearer ${TOKEN}',
        r'Authorization: Bearer {{TOKEN}}',
        r'Authorization: Bearer <TOKEN>',
        r'Authorization: Bearer %TOKEN%',
        r'Authorization: Bearer $TOKEN_VALUE',
        r'Authorization: Bearer $TOKEN_1A',
        r'Authorization: Bearer ${TOKEN_1A}',
        r'Authorization: Bearer {{TOKEN.PATH1}}',
        r'Authorization: Bearer <TOKEN-1A>',
        r'Authorization: Bearer %TOKEN_1A%',
        r'Authorization: Bearer $MY_TOKEN_2',
        r'Authorization: Token $TOKEN',
        r'Authorization: Basic $CREDS',
        r'Bearer $TOKEN_VALUE',
        r'api_key=Bearer $TOKEN',
        r'Authorization: Bearer !$TOKEN',
        r'Authorization: Bearer ...$TOKEN',
        r'Authorization: Bearer ($TOKEN)',
        r'Authorization: Bearer \$TOKEN',
        r'Authorization: Bearer %24TOKEN',
        r'Authorization: Bearer $TOKEN!',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }
      // A costume, a glued lowercase tail and a secret behind
      // the benign form still redact.
      for (final input in [
        r'Authorization: Bearer $abc123secret456',
        r'Authorization: Bearer $TOKENabc123secret',
        r'Authorization: Bearer !$abc123secret456',
        'Authorization: Bearer \$TOKEN $secret',
        'Bearer \$TOKEN $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(out, isNot(contains('abc123secret456')), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
    });

    test('must-fix13: comparison ops and wrapped scheme punct', () {
      // 1. `!=`/`>=`/`<=` are comparisons like `==`: a plain
      // value stays byte-identical for every secret name/form, a
      // token-shaped or quoted value redacts with the operator
      // preserved. Dropping the `!`/`>`/`<` as trailing
      // punctuation turned the benign form into an assignment.
      for (final benign in [
        'api_key != ready',
        'api_key != ready now please',
        'password != correct horse',
        'api_key >= ready',
        'api_key <= ready now',
        'access token != ready',
        'access token >= ready',
        '{"api_key" != ready}',
        'api_key!=ready',
        'api_key != Bearer certificate',
        'api_key != Custom certificate',
        'Authorization != ready',
        'Authorization >= Custom certificate',
        'x-api-key != ready',
        'API_KEY != ready',
        'Credential != ready',
        'cvc != ready',
        'api_key != ready | denied',
        'api_key != ready.',
        '(api_key != ready)',
        'Bearer != certificate',
        'Token >= certificate',
        'api_key !== ready',
        'api_key ! = ready',
        'api_key！＝ready',
        'api_key≠ready',
        'api_key≥ready',
        'api_key != ***',
        r'api_key != $TOKEN',
        '?api_key!=ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }
      for (final (input, expected) in [
        ('api_key != $secret', 'api_key != [redacted]'),
        ('api_key >= $secret', 'api_key >= [redacted]'),
        ('api_key <= $secret', 'api_key <= [redacted]'),
        ('api_key != ready $secret', 'api_key != ready [redacted]'),
        ('api_key != "ready"', 'api_key != "[redacted]"'),
        ('api_key != Bearer $secret', 'api_key != Bearer [redacted]'),
        ('api_key != Custom $secret', 'api_key != Custom [redacted]'),
        ('Authorization != $secret', 'Authorization != [redacted]'),
        ('x-api-key >= $secret', 'x-api-key >= [redacted]'),
        ('API_KEY >= $secret', 'API_KEY >= [redacted]'),
        ('Signature >= $secret', 'Signature >= [redacted]'),
        ('cvc != 123', 'cvc != [redacted]'),
        ('api_key != ready | $secret', 'api_key != ready | [redacted]'),
        ('Bearer != $secret', 'Bearer != [redacted]'),
        ('Basic <= $secret', 'Basic <= [redacted]'),
        ('api_key !== $secret', 'api_key !== [redacted]'),
        ('api_key > = $secret', 'api_key > = [redacted]'),
        ('api_key！＝$secret', 'api_key！＝[redacted]'),
        ('api_key≠$secret', 'api_key≠[redacted]'),
        ('api_key≤$secret', 'api_key≤[redacted]'),
        ('?api_key!=$secret', '?api_key!=[redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }

      // 2. Punctuation wrapped in quotes/brackets after a scheme
      // word is a separator substitute: the secret redacts, the
      // benign plain word stays byte-identical.
      for (final (input, expected) in [
        ('Bearer"!" $secret', 'Bearer [redacted]'),
        ("Bearer'!' $secret", 'Bearer [redacted]'),
        ('Bearer⟨!⟩ $secret', 'Bearer [redacted]'),
        ('Bearer("!") $secret', 'Bearer [redacted]'),
        ('Bearer["!"] $secret', 'Bearer [redacted]'),
        ('Bearer{"!"} $secret', 'Bearer [redacted]'),
        ('Bearer "!" $secret', 'Bearer [redacted]'),
        ('Bearer"!"$secret', 'Bearer [redacted]'),
        ('Token"!" $secret', 'Token [redacted]'),
        ('Basic"!" $secret', 'Basic [redacted]'),
        ('ApiKey"!" $secret', 'ApiKey [redacted]'),
        ('Bearer"..." $secret', 'Bearer [redacted]'),
        ('Bearer"!" abcdefghijklmnop', 'Bearer [redacted]'),
        (
          'Authorization: Bearer"!" $secret',
          'Authorization: Bearer [redacted]',
        ),
        ('api_key=Bearer"!" $secret', 'api_key=Bearer [redacted]'),
        ('api_key=Custom"!" $secret', 'api_key=Custom [redacted]'),
        (
          'Authorization: Custom"!" $secret',
          'Authorization: Custom [redacted]',
        ),
        ('Bearer: "!" $secret', 'Bearer: [redacted]'),
        ('Authorization: "!" $secret', 'Authorization: [redacted]'),
        ('api_key="!" $secret', 'api_key= [redacted]'),
        ('api_key=Custom "!" $secret', 'api_key=Custom [redacted]'),
        ('Bearer != "!" $secret', 'Bearer != [redacted]'),
        ('password"!" $secret', 'password=[redacted]'),
        ('secret"!" $secret', 'secret=[redacted]'),
        ('api_key"!" $secret', 'api_key [redacted]'),
        ('{"api_key":"Custom\\"!\\" $secret"}', '{"api_key":"[redacted]"}'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final input in [
        'Bearer\\"!\\" $secret',
        'Bearer%22!%22 $secret',
        'Bearer"\\!" $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      for (final benign in [
        'Bearer"!" certificate',
        'Bearer"!" certificate is ready',
        'Bearer⟨!⟩ certificate',
        'Bearer("!") certificate',
        'Bearer "!" certificate',
        'Bearer"!"certificate',
        'Token"!" certificate',
        'Bearer"..." certificate',
        'Bearer"!" ready now please',
        'Bearer"!" abc',
        'Bearer"!" ***',
        r'Bearer"!" $TOKEN',
        'Bearer"!" [redacted]',
        'Bearer: "!" certificate',
        'password"!" certificate',
        'secret"!" certificate',
        'api_key"!" ready',
        'note"!" hello',
        'Bearer"!certificate"',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }

      // Perf: a long wrapped/delimiter run stays one bounded scan.
      final sw = Stopwatch()..start();
      final wrapped = redactSecrets('Bearer"${'!' * 4000}" $secret');
      final quoted = redactSecrets('Bearer${'"' * 4000}$secret');
      sw.stop();
      expect(wrapped, isNot(contains(secret)));
      expect(quoted, isNot(contains(secret)));
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('must-fix14: wrapped structural/wrapper-only + split comparison', () {
      // 1. Structural (`;`, `,`, `:`, `=`) and wrapper-only
      // (ASCII bracket/angle) interiors are wrapped separator
      // substitutes in scheme/head/separator context; the benign
      // plain word and the JSON masked form stay byte-identical.
      for (final (input, expected) in [
        ('Bearer";" $secret', 'Bearer [redacted]'),
        ('Bearer":" $secret', 'Bearer [redacted]'),
        ('Bearer"," $secret', 'Bearer [redacted]'),
        ('Bearer"=" $secret', 'Bearer [redacted]'),
        ("Bearer';' $secret", 'Bearer [redacted]'),
        ('Bearer⟨;⟩ $secret', 'Bearer [redacted]'),
        ('Bearer";"$secret', 'Bearer [redacted]'),
        ('Bearer";;" $secret', 'Bearer [redacted]'),
        ('Bearer";," $secret', 'Bearer [redacted]'),
        ('Token";" $secret', 'Token [redacted]'),
        ('Basic":" $secret', 'Basic [redacted]'),
        ('ApiKey"," $secret', 'ApiKey [redacted]'),
        (
          'Authorization: Bearer";" $secret',
          'Authorization: Bearer [redacted]',
        ),
        ('api_key=Bearer";" $secret', 'api_key=Bearer [redacted]'),
        ('api_key=Custom";" $secret', 'api_key=Custom [redacted]'),
        (
          'Authorization: Custom";" $secret',
          'Authorization: Custom [redacted]',
        ),
        ('Bearer: ";" $secret', 'Bearer: [redacted]'),
        ('Authorization: ";" $secret', 'Authorization: [redacted]'),
        ('api_key=";" $secret', 'api_key= [redacted]'),
        ('password";" $secret', 'password=[redacted]'),
        ('api_key";" $secret', 'api_key [redacted]'),
        ('Bearer"<" $secret', 'Bearer [redacted]'),
        ('Bearer">" $secret', 'Bearer [redacted]'),
        ('Bearer"(" $secret', 'Bearer [redacted]'),
        ('Bearer")" $secret', 'Bearer [redacted]'),
        ('Bearer"[" $secret', 'Bearer [redacted]'),
        ('Bearer"]" $secret', 'Bearer [redacted]'),
        ('Bearer"{" $secret', 'Bearer [redacted]'),
        ('Bearer"}" $secret', 'Bearer [redacted]'),
        ('Bearer"<>" $secret', 'Bearer [redacted]'),
        ('Bearer"()" $secret', 'Bearer [redacted]'),
        ('Bearer"[]" $secret', 'Bearer [redacted]'),
        ('Bearer"{}" $secret', 'Bearer [redacted]'),
        ('Token"<" $secret', 'Token [redacted]'),
        ('api_key=Custom"<" $secret', 'api_key=Custom [redacted]'),
        ('password"<" $secret', 'password=[redacted]'),
        ('{"api_key":"Custom\\";\\" $secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key":"Custom\\"<\\" $secret"}', '{"api_key":"[redacted]"}'),
        ('{"api_key";" $secret}', '{"api_key=[redacted]}'),
        ('{"api_key"<" $secret}', '{"api_key=[redacted]}'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final input in [
        r'Bearer\";\" ' + secret,
        'Bearer%22;%22 $secret',
        'Bearer ⟨;⟩ $secret',
        'Bearer ";" $secret',
      ]) {
        final out = redactSecrets(input);
        expect(out, contains('[redacted]'), reason: input);
        expect(out, isNot(contains(secret)), reason: input);
        expect(redactSecrets(out), out, reason: 'idempotent $input');
      }
      for (final benign in [
        'Bearer";" certificate',
        'Bearer":" certificate',
        'Bearer"," certificate',
        'Bearer"=" certificate',
        'Bearer"<" certificate',
        'Bearer"(" certificate',
        'Bearer<> certificate',
        'Bearer() certificate',
        'Bearer";" ***',
        r'Bearer";" $TOKEN',
        'Bearer";" [redacted]',
        'Bearer: ";" certificate',
        'note";" hello',
        '{"note":";"}',
        '{"note":"<"}',
        '{"api_key":"***"}',
        '{"api_key": "***"}',
        '{"a":1,"api_key":"***"}',
        '{"api_key":";"}',
        '{"api_key":"<"}',
        '{"api_key":"secret"}'.replaceAll('secret', '***'),
        'api_key="***"',
        'Bearer "***"',
        'Authorization: Bearer ***',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }
      // The JSON separator form itself is untouched.
      expect(
        redactSecrets('{"api_key":"$secret"}'),
        '{"api_key":"[redacted]"}',
      );

      // 2. Split comparisons with multi-space/tab/newline and
      // mixed ASCII/fullwidth operator chars are benign state
      // checks; a token-shaped value redacts, operator preserved.
      for (final benign in [
        'api_key !  = ready',
        'api_key !\t= ready',
        'api_key !\n= ready',
        'api_key ! \t = ready',
        'api_key !\t\t= ready',
        'api_key ! \n = ready',
        'api_key ！ = ready',
        'api_key ! ＝ ready',
        'api_key ！\t= ready',
        'api_key !\t＝ ready',
        'api_key >  = ready',
        'api_key >\t= ready',
        'api_key >\n= ready',
        'api_key ＜ ＝ ready',
        'api_key <\t＝ ready',
        'api_key ＞ = ready',
        'api_key > ＝ ready',
        'api_key ! ! = ready',
        'api_key !  !  = ready',
        'api_key ！ ！ ＝ ready',
        'api_key ! ！ = ready',
        'api_key ！ ! ＝ ready',
        'api_key !\n! = ready',
        'api_key !!= ready',
        'access token !  = ready',
        'access token !\n= ready',
        '{"api_key" !  = ready}',
        '{"access token" != ready}',
        '{"access token" !  = ready}',
        '{"access token" !\t= ready}',
        '{"access token" ！ = ready}',
        'Authorization !  = ready',
        'Authorization !  = Custom certificate',
        'x-api-key !\t= ready',
        'API_KEY !  = ready',
        'cvc !  = ready',
        'password !\n= correct horse',
        'Bearer !  = certificate',
        'api_key !  = Bearer certificate',
        'api_key !  = ***',
        'api_key ＝ ＝ ready',
        'api_key = ＝ ready',
        'api_key ＝ = ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }
      for (final (input, expected) in [
        ('api_key !  = $secret', 'api_key !  = [redacted]'),
        ('api_key !\t= $secret', 'api_key !\t= [redacted]'),
        ('api_key !\n= $secret', 'api_key !\n= [redacted]'),
        ('api_key ！  ＝ $secret', 'api_key ！  ＝ [redacted]'),
        ('api_key >  = $secret', 'api_key >  = [redacted]'),
        ('api_key <\n= $secret', 'api_key <\n= [redacted]'),
        ('api_key ! ! = $secret', 'api_key ! ! = [redacted]'),
        ('api_key ! = = $secret', 'api_key ! = = [redacted]'),
        ('api_key !  = ready $secret', 'api_key !  = ready [redacted]'),
        ('api_key !  = "ready"', 'api_key !  = "[redacted]"'),
        ('api_key ＝ ＝ $secret', 'api_key = ＝ [redacted]'),
        ('api_key = ＝ $secret', 'api_key = ＝ [redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
    });

    test('must-fix15: wrapped+plain shield, invisible/unicode-space '
        'split comparison', () {
      // 1. A wrapped structural segment plus plain words cannot
      // shield a secret: the segment drops in normalisation and
      // the plain words stay, only the credential tail redacts.
      // The unwrapped scheme/name + plain form is the same shape.
      for (final (input, expected) in [
        ('Bearer";" ready $secret', 'Bearer ready [redacted]'),
        ('Bearer";" certificate $secret', 'Bearer certificate [redacted]'),
        ('Bearer"<" ready $secret', 'Bearer ready [redacted]'),
        ('Token";" ready $secret', 'Token ready [redacted]'),
        ('Bearer: ";" ready $secret', 'Bearer: ready [redacted]'),
        ('api_key=Custom";" ready $secret', 'api_key=Custom [redacted]'),
        (
          'Authorization: Custom";" ready $secret',
          'Authorization: Custom [redacted]',
        ),
        ('api_key=";" ready $secret', 'api_key= ready [redacted]'),
        ('Authorization: ";" ready $secret', 'Authorization: ready [redacted]'),
        ('password";" ready $secret', 'password=ready [redacted]'),
        ('api_key";" ready $secret', 'api_key ready [redacted]'),
        ('{"api_key";" ready $secret}', '{"api_key=ready [redacted]}'),
        (
          'Bearer";" ready now please $secret',
          'Bearer ready now please [redacted]',
        ),
        ('Bearer";" ready, $secret', 'Bearer ready, [redacted]'),
        ('api_key="***" ready $secret', 'api_key= ready [redacted]'),
        ('Bearer ready $secret', 'Bearer ready [redacted]'),
        ('password ready $secret', 'password ready [redacted]'),
        ('Bearer ready abc123', 'Bearer ready [redacted]'),
      ]) {
        expect(redactSecrets(input), expected, reason: input);
        expect(redactSecrets(expected), expected, reason: 'idempotent');
      }
      for (final benign in [
        'Bearer";" ready denied',
        'Bearer";" certificate',
        'password";" ready denied',
        'api_key=";" certificate',
        'Authorization: ";" certificate',
        'Bearer ready denied',
        'the bearer certificate is ready',
        'password correct horse battery',
        'Bearer ready hello%20world',
        '{"api_key":";"}',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }

      // 2. Invisible runes between comparison operator chars are
      // the same split comparison as `! =`: benign plain stays
      // byte-identical, a secret redacts with the operator bytes
      // preserved.
      for (final inv in [
        '\u200b',
        '\u200c',
        '\u200d',
        '\ufeff',
        '\u00ad',
        '\u2060',
        '\u034f',
        '\u061c',
        '\u{e0020}',
      ]) {
        final benign = 'api_key !$inv= ready';
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
        expect(
          redactSecrets('api_key !$inv= $secret'),
          'api_key !$inv= [redacted]',
          reason: 'secret $inv',
        );
        expect(
          redactSecrets('api_key !$inv= ready $secret'),
          'api_key !$inv= ready [redacted]',
          reason: 'shield $inv',
        );
      }
      for (final benign in [
        'access token !\u200b= ready',
        '{"api_key" !\u200b= ready}',
        'Authorization !\u200b= ready',
        'API_KEY !\u200b= ready',
        'x-api-key !\u200b= ready',
        'cvc !\u200b= ready',
        'api_key !\u200b! = ready',
        'api_key ！\u200b＝ ready',
        'api_key =\u200b= ready',
        'api_key !\x00= ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }
      expect(
        redactSecrets('api_key >\u200b= $secret'),
        'api_key >\u200b= [redacted]',
      );
      expect(
        redactSecrets('api_key !\u200b= "ready"'),
        'api_key !\u200b= "[redacted]"',
      );
      expect(redactSecrets('api_key !\x00= $secret'), 'api_key != [redacted]');

      // 3. Unicode spaces between comparison operator chars are
      // the same split comparison: benign plain stays
      // byte-identical, a secret redacts, operator preserved.
      for (final sp in [
        '\u00a0',
        '\u1680',
        '\u2002',
        '\u2003',
        '\u2009',
        '\u200a',
        '\u202f',
        '\u205f',
        '\u3000',
      ]) {
        final benign = 'api_key !$sp= ready';
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
        expect(
          redactSecrets('api_key !$sp= $secret'),
          'api_key !$sp= [redacted]',
          reason: 'secret $sp',
        );
        expect(
          redactSecrets('api_key !$sp= ready $secret'),
          'api_key !$sp= ready [redacted]',
          reason: 'shield $sp',
        );
      }
      for (final benign in [
        'access token !\u00a0= ready',
        '{"api_key" !\u00a0= ready}',
        'Authorization !\u00a0= ready',
        'api_key >\u00a0= ready',
        'api_key =\u00a0= ready',
        'api_key !\u00a0 = ready',
        'api_key ! \u00a0= ready',
      ]) {
        expect(redactSecrets(benign), benign, reason: benign);
        expect(containsSecret(benign), isFalse, reason: benign);
      }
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
