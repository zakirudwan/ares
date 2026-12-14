import 'package:flutter/material.dart';
import '../composer/generation_speed.dart';
import '../theme/hermes_theme.dart';

import '../../src/rust/api/fallback_speed.dart' as rust_fs;

T _rustFs<T>(T Function() call) {
  try {
    return call();
  } catch (_) {
    throw GenerationSpeedPlanError('speed plan failed');
  }
}

class GenerationSpeedScope extends InheritedWidget {
  const GenerationSpeedScope({super.key, this.speed, required super.child});
  final GenerationSpeed? speed;
  static GenerationSpeed? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GenerationSpeedScope>()?.speed;
  @override
  bool updateShouldNotify(GenerationSpeedScope oldWidget) {
    final want = !identical(speed, oldWidget.speed);
    final code = _rustFs(
      () =>
          rust_fs.speedNotifyCode(identical: identical(speed, oldWidget.speed)),
    );
    if (code != (want ? 1 : 0)) {
      throw GenerationSpeedPlanError('speed notify plan mismatch');
    }
    return want;
  }
}

class GenerationSpeedLabel extends StatelessWidget {
  const GenerationSpeedLabel({super.key, this.speed});
  final GenerationSpeed? speed;
  @override
  Widget build(BuildContext context) {
    final current = speed?.live?.sample;
    final active = speed?.live != null && !speed!.live!.closed;
    final rate = active ? current?.rate : speed?.latest?.rate;
    final labelPlan = _rustFs(
      () => rust_fs.speedLabelPlan(
        hasLive: speed?.live != null,
        liveClosed: speed?.live?.closed ?? false,
        hasCurrentSample: current != null,
        currentRatePresent: current?.rate != null,
        latestRatePresent: speed?.latest?.rate != null,
      ),
    );
    final wantKind = rate == null
        ? 0
        : current != null
        ? 1
        : 2;
    if (labelPlan.length != 2 ||
        labelPlan[0] != wantKind ||
        labelPlan[1] != wantKind) {
      throw GenerationSpeedPlanError('speed label plan mismatch');
    }
    final labelKind = wantKind;
    final band = speedBand(rate);
    final color = rate == null
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : HermesTokens.of(context).colorForGenerationSpeed(rate);
    final label = labelKind == 0
        ? generationRateLabel(null)
        : '${labelKind == 1 ? 'Current' : 'Last'} ${generationRateLabel(rate)}';
    final description =
        '$label · $band. ${labelKind == 0
            ? 'Provider has not reported measured speed.'
            : labelKind == 1
            ? 'Actual cumulative native output tokens / local server generation elapsed time, including prompt processing. Not a hardware decode benchmark.'
            : 'Last completed API response, not live inference speed. Includes prompt processing and network time.'}';
    return Tooltip(
      message: description,
      child: Semantics(
        label: description,
        child: ExcludeSemantics(
          child: Text(
            label,
            key: const ValueKey('composer-generation-speed'),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(color: color, fontSize: 12),
          ),
        ),
      ),
    );
  }
}

int _speedBreakdownCode(GenerationSpeed? speed) {
  final want = speed == null
      ? 0
      : speed.live?.sample != null
      ? 1
      : 2;
  final code = _rustFs(
    () => rust_fs.speedBreakdownCode(
      hasSpeed: speed != null,
      hasLiveSample: speed?.live?.sample != null,
    ),
  );
  if (code != want) {
    throw GenerationSpeedPlanError('speed breakdown plan mismatch');
  }
  return want;
}

class GenerationSpeedBreakdown extends StatelessWidget {
  const GenerationSpeedBreakdown({super.key, this.speed});
  final GenerationSpeed? speed;
  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('composer-generation-breakdown'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: 8),
      Text('Session avg · ${generationRateLabel(speed?.average)}'),
      for (final row in speed?.models ?? const <GenerationSample>[])
        Text(
          '${row.provider} / ${row.model} · ${generationRateLabel(row.rate)}',
          softWrap: true,
        ),
      Text(
        speed == null
            ? 'Measured speed not reported by this server.'
            : '${speed!.calls} measured calls · ${speed!.outputTokens} output tokens · ${speed!.duration.toStringAsFixed(1)}s API time. Earlier or unsupported calls may not be covered.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      if (speed != null)
        Text(
          _speedBreakdownCode(speed) != 1
              ? 'Last completed response; not live. API time includes prompt processing and network, excludes time between calls.'
              : 'Current: actual native counters / local server elapsed time including prompt processing. Averages use completed API responses including network, not progress. Other providers may not supply live counters.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );
}
