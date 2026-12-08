import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/l10n.dart';
import '../../src/rust/api/locale.dart' as rust_locale;
import '../../src/rust/frb_generated.dart' show RustLib;

bool _rustLocaleInitStarted = false;

void _noteRustLocaleFailure() {
  if (!_rustLocaleInitStarted) {
    _rustLocaleInitStarted = true;
    RustLib.init().catchError((_) {});
  }
}

/// Only generated catalogues are selectable. Null follows the device preferences.
class LocalePreference {
  static const key = 'app_locale';
  static Locale? read(SharedPreferences preferences) {
    final tag = preferences.getString(key);
    try {
      final index = rust_locale.localeSupportedIndex(
        tag: tag,
        supportedTags: [
          for (final locale in AppLocalizations.supportedLocales)
            locale.toLanguageTag(),
        ],
      );
      if (index >= 0) return AppLocalizations.supportedLocales[index];
      if (index == -1) return null;
    } catch (_) {
      _noteRustLocaleFailure();
    }
    for (final locale in AppLocalizations.supportedLocales) {
      if (locale.toLanguageTag() == tag) return locale;
    }
    return null;
  }

  static Future<void> save(
    SharedPreferences preferences,
    Locale? locale,
  ) async {
    if (locale == null) {
      await preferences.remove(key);
    } else if (AppLocalizations.supportedLocales.contains(locale)) {
      await preferences.setString(key, locale.toLanguageTag());
    } else {
      throw ArgumentError('Unsupported application language');
    }
  }

  static String name(Locale locale) {
    try {
      final code = rust_locale.localeNameCode(tag: locale.toLanguageTag());
      if (code >= 0) {
        return const [
          'Українська',
          'English',
          'Deutsch',
          'Español',
          'Français',
          '日本語',
          '한국어',
          'Português',
          'Português (Brasil)',
          'Русский',
          'العربية',
          '中文',
          '中文（简体）',
          '中文（繁體）',
        ][code];
      }
      if (code == -1) return locale.toLanguageTag();
    } catch (_) {
      _noteRustLocaleFailure();
    }
    return _dartName(locale);
  }

  static String _dartName(Locale locale) => switch (locale.toLanguageTag()) {
    'uk' => 'Українська',
    'en' => 'English',
    'de' => 'Deutsch',
    'es' => 'Español',
    'fr' => 'Français',
    'ja' => '日本語',
    'ko' => '한국어',
    'pt' => 'Português',
    'pt-BR' => 'Português (Brasil)',
    'ru' => 'Русский',
    'ar' => 'العربية',
    'zh' => '中文',
    'zh-Hans' => '中文（简体）',
    'zh-Hant' => '中文（繁體）',
    _ => locale.toLanguageTag(),
  };
}
