// Integrate33: translate the ng_wheel filler strings in the 13 locales
// (pl was already translated, en is the template) and pin both the ARB values
// and the generated getters.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_android/l10n/app_localizations.dart';

const _keys = [
  'ng_wheel_providers_hint',
  'ng_wheel_models_hint',
  'ng_wheel_model_picker',
  'ng_wheel_model_picker_summary',
];

const _translatedLocales = [
  'ar',
  'de',
  'es',
  'fr',
  'ja',
  'ko',
  'pt',
  'pt_BR',
  'ru',
  'uk',
  'zh',
  'zh_Hans',
  'zh_Hant',
];

const _enValues = [
  'Swipe sideways · Tap a provider',
  'Swipe sideways · Tap a model to select',
  'Wheel model picker',
  'Spin through connected providers and their models. '
      'Turn off for the classic list.',
];

const _plValues = [
  'Przesuń w bok · dotknij providera',
  'Przesuń w bok · dotknij modelu, aby go wybrać',
  'Wybierak modeli w kole',
  'Przewijaj połączonych providerów i ich modele. '
      'Wyłącz, aby wrócić do klasycznej listy.',
];

const _expected = <String, List<String>>{
  'ar': [
    'مرّر جانبيًا · اضغط على مزوّد',
    'مرّر جانبيًا · اضغط على نموذج لاختياره',
    'عجلة اختيار النموذج',
    'أدِر العجلة للتنقل بين المزوّدين المتصلين ونماذجهم. '
        'عطّل هذا الخيار لاستخدام القائمة التقليدية.',
  ],
  'de': [
    'Seitlich wischen · Anbieter antippen',
    'Seitlich wischen · Modell zum Auswählen antippen',
    'Modellrad',
    'Durch die verbundenen Anbieter und ihre Modelle drehen. '
        'Für die klassische Liste deaktivieren.',
  ],
  'es': [
    'Desliza lateralmente · Toca un proveedor',
    'Desliza lateralmente · Toca un modelo para seleccionarlo',
    'Rueda de modelos',
    'Gira para recorrer los proveedores conectados y sus modelos. '
        'Desactívalo para usar la lista clásica.',
  ],
  'fr': [
    'Balayez latéralement · Touchez un fournisseur',
    'Balayez latéralement · Touchez un modèle pour le sélectionner',
    'Roue de modèles',
    'Tournez pour parcourir les fournisseurs connectés et leurs modèles. '
        'Désactivez-la pour retrouver la liste classique.',
  ],
  'ja': [
    '横にスワイプ · プロバイダーをタップ',
    '横にスワイプ · モデルをタップして選択',
    'モデル選択ホイール',
    '接続済みのプロバイダーとモデルを回して切り替えられます。'
        'オフにすると従来のリスト表示になります。',
  ],
  'ko': [
    '옆으로 스와이프 · 제공자 탭',
    '옆으로 스와이프 · 모델을 탭하여 선택',
    '모델 선택 휠',
    '연결된 제공자와 모델을 돌려가며 살펴보세요. '
        '끄면 클래식 목록이 표시됩니다.',
  ],
  'pt': [
    'Deslize lateralmente · Toque num fornecedor',
    'Deslize lateralmente · Toque num modelo para o selecionar',
    'Roda de modelos',
    'Rode para percorrer os fornecedores ligados e os respetivos modelos. '
        'Desative-a para usar a lista clássica.',
  ],
  'pt_BR': [
    'Deslize para o lado · Toque em um provedor',
    'Deslize para o lado · Toque em um modelo para selecioná-lo',
    'Roda de modelos',
    'Gire para percorrer os provedores conectados e seus modelos. '
        'Desative-a para usar a lista clássica.',
  ],
  'ru': [
    'Проведите вбок · Нажмите на провайдера',
    'Проведите вбок · Нажмите на модель, чтобы выбрать её',
    'Колесо выбора модели',
    'Прокручивайте подключённых провайдеров и их модели. '
        'Отключите, чтобы вернуться к классическому списку.',
  ],
  'uk': [
    'Проведіть убік · Торкніться провайдера',
    'Проведіть убік · Торкніться моделі, щоб вибрати її',
    'Колесо вибору моделі',
    'Прокручуйте підключених провайдерів та їхні моделі. '
        'Вимкніть, щоб повернутися до класичного списку.',
  ],
  'zh': [
    '左右滑动 · 点按提供商',
    '左右滑动 · 点按模型进行选择',
    '模型选择轮盘',
    '转动轮盘浏览已连接的提供商及其模型。关闭后将使用经典列表。',
  ],
  'zh_Hans': [
    '左右滑动 · 点按提供商',
    '左右滑动 · 点按模型进行选择',
    '模型选择轮盘',
    '转动轮盘浏览已连接的提供商及其模型。关闭后将使用经典列表。',
  ],
  'zh_Hant': [
    '左右滑動 · 點按供應商',
    '左右滑動 · 點按模型進行選擇',
    '模型選擇轉盤',
    '轉動轉盤瀏覽已連接的供應商及其模型。關閉後將使用經典清單。',
  ],
};

Map<String, dynamic> _arb(String tag) =>
    jsonDecode(File('lib/l10n/app_$tag.arb').readAsStringSync())
        as Map<String, dynamic>;

String _localeTag(Locale locale) => [
  locale.languageCode,
  if (locale.scriptCode != null) locale.scriptCode,
  if (locale.countryCode != null) locale.countryCode,
].join('_');

String _generated(AppLocalizations l, String key) => switch (key) {
  'ng_wheel_providers_hint' => l.ng_wheel_providers_hint,
  'ng_wheel_models_hint' => l.ng_wheel_models_hint,
  'ng_wheel_model_picker' => l.ng_wheel_model_picker,
  'ng_wheel_model_picker_summary' => l.ng_wheel_model_picker_summary,
  _ => throw ArgumentError(key),
};

String _dartLiteral(String value) =>
    "'${value.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

String _generatedClassSource(String className) {
  final marker = 'class $className extends';
  for (final entity in Directory('lib/l10n').listSync()) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final text = entity.readAsStringSync();
    final start = text.indexOf(marker);
    if (start < 0) continue;
    final next = text.indexOf('\nclass ', start + 1);
    return next < 0 ? text.substring(start) : text.substring(start, next);
  }
  throw StateError('generated class $className not found');
}

void main() {
  test('ng_wheel filler: 52 strings differ from en across 13 locales', () {
    final en = _arb('en');
    final pl = _arb('pl');
    for (var i = 0; i < _keys.length; i++) {
      expect(en[_keys[i]], _enValues[i], reason: 'en ${_keys[i]}');
      expect(pl[_keys[i]], _plValues[i], reason: 'pl ${_keys[i]}');
    }

    var differing = 0;
    for (final locale in _translatedLocales) {
      final data = _arb(locale);
      for (var i = 0; i < _keys.length; i++) {
        final key = _keys[i];
        final value = data[key];
        expect(value, isA<String>(), reason: '$locale $key');
        expect(
          (value as String).trim(),
          isNotEmpty,
          reason: '$locale $key empty',
        );
        expect(value, isNot(_enValues[i]), reason: '$locale $key english');
        expect(value, _expected[locale]![i], reason: '$locale $key value');
        differing++;
      }
    }
    expect(differing, 52);
  });

  test('ng_wheel filler: generated getters match expected translations', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final tag = _localeTag(locale);
      final data = _arb(tag);
      final expected = tag == 'en'
          ? _enValues
          : tag == 'pl'
          ? _plValues
          : _expected[tag]!;
      final l = lookupAppLocalizations(locale);
      final className = l.runtimeType.toString();
      final source = _generatedClassSource(className);
      for (var i = 0; i < _keys.length; i++) {
        final key = _keys[i];
        final value = data[key] as String;
        expect(value, expected[i], reason: '$tag $key arb');
        expect(_generated(l, key), expected[i], reason: '$tag $key runtime');
        final getter = RegExp(
          'String get $key =>\\s*${RegExp.escape(_dartLiteral(expected[i]))};',
        );
        expect(
          getter.hasMatch(source),
          isTrue,
          reason: '$tag $key generated $className',
        );
      }
    }
  });
}
