import 'package:flutter/material.dart';

import '../../src/rust/api/render_provider.dart' as rust_render;
import '../theme/nextgen_theme.dart';

/// Rust-only plan failure: native throw or mismatched plan. Fail-loud;
/// Dart keeps only documented declines.
final class ProviderLogoPlanError extends StateError {
  ProviderLogoPlanError(super.message);
}

/// Resolves catalog aliases to the bundled brand used by the wheel picker.
/// Provider IDs stay untouched; this is presentation only.
String providerLogoKey(String provider, [String? model]) {
  final want = _providerLogoKeyOriginal(provider, model);
  // Non-ASCII decline: Dart Unicode lowercase stays authoritative.
  if (provider.codeUnits.any((c) => c > 0x7f) ||
      (model ?? '').codeUnits.any((c) => c > 0x7f)) {
    return want;
  }
  final String key;
  try {
    key = rust_render.providerLogoKey(provider: provider, model: model ?? '');
  } catch (_) {
    throw ProviderLogoPlanError('provider logo key plan failed');
  }
  if (key != want) {
    throw ProviderLogoPlanError('provider logo key plan mismatch');
  }
  return want;
}

String _providerLogoKeyOriginal(String provider, [String? model]) {
  final p = provider.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
  final m = (model ?? '').toLowerCase();
  bool hasAny(String value, List<String> values) => values.any(value.contains);

  // A known hosting provider wins over the model family it happens to serve.
  if (hasAny(p, const ['nous', 'hermes'])) return 'nous';
  if (hasAny(p, const ['openrouter'])) return 'openrouter';
  if (hasAny(p, const ['copilot', 'github'])) return 'copilot';
  if (hasAny(p, const ['anthropic', 'claude'])) return 'anthropic';
  if (hasAny(p, const ['openai', 'codex', 'gpt', 'azure'])) return 'openai';
  if (hasAny(p, const ['xai', 'cursor', 'grok'])) return 'xai';
  if (hasAny(p, const ['google', 'gemini', 'vertex'])) return 'google';
  if (hasAny(p, const ['moonshot', 'kimi'])) return 'moonshot';
  if (hasAny(p, const ['deepseek'])) return 'deepseek';
  if (hasAny(p, const ['qwen'])) return 'qwen';
  if (hasAny(p, const ['groq'])) return 'groq';
  if (hasAny(p, const ['mistral'])) return 'mistral';
  if (hasAny(p, const ['ollama'])) return 'ollama';
  if (hasAny(p, const ['together'])) return 'together';
  if (hasAny(p, const ['zhipu', 'zai'])) return 'zhipu';
  if (hasAny(p, const ['minimax'])) return 'minimax';
  if (hasAny(p, const ['perplexity'])) return 'perplexity';
  if (hasAny(p, const ['cohere'])) return 'cohere';
  if (hasAny(p, const ['fireworks'])) return 'fireworks';
  if (hasAny(p, const ['meta', 'llama'])) return 'meta';

  // Custom gateways often expose only a generic provider slug.
  if (m.contains('hermes')) return 'nous';
  if (m.contains('claude')) return 'anthropic';
  if (m.contains('gpt') || m.contains('codex')) return 'openai';
  if (m.contains('grok')) return 'xai';
  if (m.contains('gemini')) return 'google';
  if (m.contains('kimi')) return 'moonshot';
  if (m.contains('deepseek')) return 'deepseek';
  if (m.contains('qwen')) return 'qwen';
  if (m.contains('mistral')) return 'mistral';
  if (m.contains('ollama')) return 'ollama';
  if (m.contains('minimax')) return 'minimax';
  if (m.contains('llama')) return 'meta';
  return 'hermes';
}

const _monochromeLogos = {
  'openai',
  'xai',
  'moonshot',
  'openrouter',
  'nous',
  'copilot',
  'ollama',
  'fireworks',
  'hermes',
};

class NgProviderLogo extends StatelessWidget {
  const NgProviderLogo({
    super.key,
    required this.provider,
    this.model,
    this.size = 28,
  });

  final String provider;
  final String? model;
  final double size;

  @override
  Widget build(BuildContext context) {
    final key = providerLogoKey(provider, model);
    final wantAsset = key == 'hermes'
        ? 'assets/icon/ares_mark_white.png'
        : 'assets/providers/$key.png';
    final String asset;
    try {
      asset = rust_render.providerLogoAsset(key: key);
    } catch (_) {
      throw ProviderLogoPlanError('provider logo asset plan failed');
    }
    if (asset != wantAsset) {
      throw ProviderLogoPlanError('provider logo asset plan mismatch');
    }
    Widget image = Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => Icon(
        Icons.auto_awesome,
        size: size,
        color: NgColors.of(context).text3,
      ),
    );
    final wantMonochrome = _monochromeLogos.contains(key);
    final int monoCode;
    try {
      monoCode = rust_render.providerLogoMonochromeCode(key: key);
    } catch (_) {
      throw ProviderLogoPlanError('provider logo monochrome plan failed');
    }
    if (monoCode != (wantMonochrome ? 1 : 0)) {
      throw ProviderLogoPlanError(
        'provider logo monochrome plan mismatch: $monoCode',
      );
    }
    final monochrome = wantMonochrome;
    if (monochrome) {
      image = ColorFiltered(
        colorFilter: ColorFilter.mode(
          NgColors.of(context).text,
          BlendMode.srcIn,
        ),
        child: image,
      );
    }
    return Semantics(label: provider, image: true, child: image);
  }
}
