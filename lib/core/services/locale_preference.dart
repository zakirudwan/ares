import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/l10n.dart';
import '../../src/rust/api/locale.dart' as rust_locale;

/// Rust-only preference plan failure; never masked as a Dart fallback.
final class LocalePreferencePlanError extends StateError {
  LocalePreferencePlanError(super.message);
}

/// Only generated catalogues are selectable. Null follows the device preferences.
class LocalePreference {
  static const key = 'app_locale';
  static Locale? read(SharedPreferences preferences) {
    final tag = preferences.getString(key);
    final int index;
    try {
      index = rust_locale.localeSupportedIndex(
        tag: tag,
        supportedTags: [
          for (final locale in AppLocalizations.supportedLocales)
            locale.toLanguageTag(),
        ],
      );
    } catch (e) {
      throw LocalePreferencePlanError('locale index plan failed: $e');
    }
    if (index >= 0) {
      if (index >= AppLocalizations.supportedLocales.length) {
        throw LocalePreferencePlanError(
          'locale index plan out-of-range: $index',
        );
      }
      return AppLocalizations.supportedLocales[index];
    }
    if (index == -1) return null;
    if (index == -2) {
      // Decline sah: non-ASCII equality stays Dart plain.
      for (final locale in AppLocalizations.supportedLocales) {
        if (locale.toLanguageTag() == tag) return locale;
      }
      return null;
    }
    throw LocalePreferencePlanError('locale index plan decline: $index');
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
    final int code;
    try {
      code = rust_locale.localeNameCode(tag: locale.toLanguageTag());
    } catch (e) {
      throw LocalePreferencePlanError('locale name plan failed: $e');
    }
    if (code >= 0) {
      const names = [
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
        'Polski',
      ];
      if (code >= names.length) {
        throw LocalePreferencePlanError('locale name plan out-of-range: $code');
      }
      return names[code];
    }
    // -1 unknown and -2 non-ASCII decline both show the tag itself;
    // no Dart name twin remains.
    if (code == -1 || code == -2) return locale.toLanguageTag();
    throw LocalePreferencePlanError('locale name plan decline: $code');
  }
}
