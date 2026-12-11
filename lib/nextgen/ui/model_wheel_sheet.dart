part of 'model_sheet.dart';

enum _WheelMode { providers, models }

/// A compact two-level picker. The same inertial rainbow presents providers,
/// then the selected provider's models; model IDs and selection stay canonical.
class _NgModelWheelSheet extends StatefulWidget {
  const _NgModelWheelSheet({required this.chat});
  final NgChatController chat;

  @override
  State<_NgModelWheelSheet> createState() => _NgModelWheelSheetState();
}

class _NgModelWheelSheetState extends State<_NgModelWheelSheet>
    with SingleTickerProviderStateMixin {
  static const _providerStep = 34 * math.pi / 180;
  static const _modelStep = 46 * math.pi / 180;
  double get _step => _mode == _WheelMode.models ? _modelStep : _providerStep;
  static const _stageHeight = 250.0;

  late final Ticker _ticker;
  List<NgProviderModels> _providers = const [];
  bool _loading = true;
  bool _hiddenByUser = false;
  Object? _error;
  _WheelMode _mode = _WheelMode.providers;
  int _provider = 0;
  double _position = 0;
  double _velocity = 0;
  double? _target;
  VoidCallback? _afterTarget;
  Duration? _lastTick;
  bool _dragging = false;
  bool _switching = false;
  Size _stageSize = Size.zero;
  NgModelCapabilities? _capabilities;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final scope = NgScope.of(context);
      if (scope.connection.isLocalDevice) {
        final caps = _capabilities = NgModelCapabilities.of(
          scope.gateway.dashboard,
        );
        unawaited(
          caps.load().whenComplete(() {
            if (mounted) setState(() {});
          }),
        );
      }
      final data = await _loadNgModelPickerData(context);
      if (!mounted) return;
      final filtered = _visibleNgProviders(
        data.providers,
        data.configuredSlugs,
        data.visibility,
        widget.chat,
      );
      final current = filtered.providers.indexWhere(
        (p) => p.slug == widget.chat.provider,
      );
      setState(() {
        _providers = filtered.providers;
        _hiddenByUser = filtered.hiddenByUser;
        _loading = false;
        if (current >= 0) {
          _provider = current;
          _position = current.toDouble();
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error;
          _loading = false;
        });
      }
    }
  }

  int get _count => _mwCode(
    () => rust_mw.mwCount(
      modelsMode: _mode == _WheelMode.models,
      providerCount: _providers.length,
      modelCountGuarded: _mode == _WheelMode.models
          ? _providers[_provider].models.length
          : 0,
    ),
    () => switch (_mode) {
      _WheelMode.providers => _providers.length,
      _WheelMode.models => _providers[_provider].models.length,
    },
  );

  int get _focus {
    final count = _count;
    return _mwCode(
      () => rust_mw.mwFocusIndex(count: count, position: _position),
      () => count == 0 ? 0 : _position.round() % count,
    );
  }

  NgProviderModels get _currentProvider => _providers[_provider];

  void _startTicker() {
    _lastTick = null;
    if (!_ticker.isActive) _ticker.start();
  }

  double _wrappedDelta(int index) {
    final count = _count;
    return _mwDouble(
      () => rust_mw.mwWrappedDelta(
        index: index,
        position: _position,
        count: count,
      ),
      () {
        var delta = index - _position;
        while (delta > count / 2) {
          delta -= count;
        }
        while (delta < -count / 2) {
          delta += count;
        }
        return delta;
      },
    );
  }

  void _animateTo(int index, {VoidCallback? after}) {
    if (_count == 0) return;
    _velocity = 0;
    _target = _position + _wrappedDelta(index);
    _afterTarget = after;
    _startTicker();
  }

  void _tapItem(int index) {
    final tapCountGuarded = _switching ? 0 : _count;
    if (_mwBool(
      () => rust_mw.mwTapRefused(switching: _switching, count: tapCountGuarded),
      () => _switching || tapCountGuarded == 0,
    )) {
      return;
    }
    if (_mode == _WheelMode.providers) {
      _provider = index;
      _animateTo(
        index,
        after: () {
          if (!mounted) return;
          final provider = _providers[_provider];
          final current = provider.models.indexOf(widget.chat.model ?? '');
          setState(() {
            _mode = _WheelMode.models;
            _position = _mwDouble(
              () => rust_mw.mwCurrentPosition(currentIndex: current),
              () => current < 0 ? 0 : current.toDouble(),
            );
            _target = null;
            _velocity = 0;
          });
        },
      );
      return;
    }
    final provider = _currentProvider;
    _animateTo(
      index,
      after: () => _pick(
        NgModelChoice(provider.slug, provider.name, provider.models[index]),
      ),
    );
  }

  Future<void> _pick(NgModelChoice choice) async {
    if (_switching) return;
    setState(() => _switching = true);
    try {
      await _pickNgModelChoice(context, widget.chat, choice);
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  void _backSwipe() {
    if (_mwCode(
          () => rust_mw.mwBackCode(modelsMode: _mode == _WheelMode.models),
          () => _mode == _WheelMode.models ? 0 : 1,
        ) ==
        0) {
      _ticker.stop();
      setState(() {
        _mode = _WheelMode.providers;
        _position = _provider.toDouble();
        _target = null;
        _velocity = 0;
      });
      return;
    }
    Navigator.of(context).pop();
  }

  void _tick(Duration elapsed) {
    final tickCountGuarded = (!mounted || _dragging) ? 0 : _count;
    if (_mwBool(
      () => rust_mw.mwTickRefused(
        mounted: mounted,
        dragging: _dragging,
        count: tickCountGuarded,
      ),
      () => !mounted || _dragging || tickCountGuarded == 0,
    )) {
      return;
    }
    final diffMicros = (elapsed - (_lastTick ?? elapsed)).inMicroseconds;
    final dt = _mwDouble(
      () => rust_mw.mwTickDt(diffMicros: diffMicros),
      () => math.min(0.04, diffMicros / 1e6),
    );
    _lastTick = elapsed;
    if (_target case final target?) {
      _position +=
          (target - _position) *
          _mwDouble(
            () => rust_mw.mwTargetFactor(dt: dt),
            () => math.min(1.0, dt * 15),
          );
      if (_mwBool(
        () => rust_mw.mwTargetSettled(diffAbs: (target - _position).abs()),
        () => (target - _position).abs() < 0.001,
      )) {
        _position = target;
        _target = null;
        final after = _afterTarget;
        _afterTarget = null;
        if (after != null) {
          after();
        } else if (_ticker.isActive) {
          _ticker.stop();
        }
      }
    } else {
      _position += _velocity * dt;
      _velocity *= _mwDouble(
        () => rust_mw.mwVelocityDecay(dt: dt),
        () => math.pow(0.035, dt).toDouble(),
      );
      if (_mwBool(
        () => rust_mw.mwVelocitySnap(velocityAbs: _velocity.abs()),
        () => _velocity.abs() < 0.7,
      )) {
        _target = _position.round().toDouble();
      }
    }
    if (mounted) setState(() {});
  }

  void _tapAt(Offset point) {
    if (_mwBool(
      () =>
          rust_mw.mwTapAtRefused(count: _count, stageEmpty: _stageSize.isEmpty),
      () => _count == 0 || _stageSize.isEmpty,
    )) {
      return;
    }
    final cx = _stageSize.width / 2;
    final outer = _mwDouble(
      () => rust_mw.mwOuterRadius(stageWidth: _stageSize.width),
      () => math.min(150.0, _stageSize.width * 0.39),
    );
    final inner = outer * 0.67;
    final dx = point.dx - cx;
    final dy = point.dy - 180;
    final radius = math.sqrt(dx * dx + dy * dy);
    if (_mwBool(
      () => rust_mw.mwTapRadiusRefused(
        radius: radius,
        inner: inner,
        outer: outer,
      ),
      () => radius < inner || radius > outer + 8,
    )) {
      return;
    }
    final angle = math.atan2(dy, dx);
    final relative = math.atan2(
      math.sin(angle + math.pi / 2),
      math.cos(angle + math.pi / 2),
    );
    final offset = relative / _step;
    if (_mwBool(
      () => rust_mw.mwTapOffsetRefused(offsetAbs: offset.abs()),
      () => offset.abs() > 2.7,
    )) {
      return;
    }
    final exact = _position + offset;
    if (_mwBool(
      () => rust_mw.mwTapExactRefused(exact: exact),
      () => (exact - exact.round()).abs() > 0.58,
    )) {
      return;
    }
    _tapItem(
      _mwCode(
        () => rust_mw.mwTapIndex(exact: exact, count: _count),
        () => exact.round() % _count,
      ),
    );
  }

  String _shortModel(String model, String provider) {
    final key = providerLogoKey(provider, model);
    var value = switch (key) {
      'anthropic' => model.replaceFirst(RegExp(r'^claude[- ]'), ''),
      'google' => model.replaceFirst(RegExp(r'^gemini[- ]'), ''),
      'moonshot' => model.replaceFirst(RegExp(r'^kimi[- ]'), ''),
      'deepseek' => model.replaceFirst(RegExp(r'^deepseek[- ]'), ''),
      'mistral' => model.replaceFirst(RegExp(r'^mistral[- ]'), ''),
      _ => model,
    };
    value = value
        .replaceAll(RegExp(r'^(sonnet|opus|haiku)[- ]'), '')
        .replaceAll('-', ' ');
    const words = {
      'sonnet': 'Sonnet',
      'opus': 'Opus',
      'haiku': 'Haiku',
      'codex': 'Codex',
      'thinking': 'Thinking',
      'mini': 'mini',
      'flash': 'Flash',
      'pro': 'Pro',
      'coder': 'Coder',
      'max': 'Max',
    };
    final family = switch (key) {
      'anthropic' when model.contains('sonnet') => 'Sonnet',
      'anthropic' when model.contains('opus') => 'Opus',
      'anthropic' when model.contains('haiku') => 'Haiku',
      _ => '',
    };
    for (final entry in words.entries) {
      value = value.replaceAll(
        RegExp('\\b${entry.key}\\b', caseSensitive: false),
        entry.value,
      );
    }
    if (_mwBool(
      () => rust_mw.mwFamilyPrepend(
        hasFamily: family.isNotEmpty,
        containsFamilyGuarded:
            family.isNotEmpty &&
            value.toLowerCase().contains(family.toLowerCase()),
      ),
      () =>
          family.isNotEmpty &&
          !value.toLowerCase().contains(family.toLowerCase()),
    )) {
      value = '$family $value';
    }
    final split = value.indexOf(' ', value.length ~/ 3);
    final splitCode = _mwCode(
      () => rust_mw.mwShortSplitCode(valueLen: value.length, splitIndex: split),
      () => value.length <= 15 ? 0 : (split > 0 ? 1 : 2),
    );
    return splitCode == 1
        ? '${value.substring(0, split)}\n${value.substring(split + 1)}'
        : value;
  }

  Widget _header(NgColors c) {
    final provider = _currentProvider;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 56),
                child: Text(
                  provider.name,
                  softWrap: true,
                  overflow: TextOverflow.visible,
                  textAlign: TextAlign.center,
                  style: NgType.heading.copyWith(color: c.text),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 56),
                child: Text(
                  '${provider.models.length} ${ngL.ng_models.toUpperCase()}',
                  softWrap: true,
                  overflow: TextOverflow.visible,
                  textAlign: TextAlign.center,
                  style: NgType.label.copyWith(
                    color: c.text3,
                    fontSize: 9,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            left: 12,
            top: 0,
            width: 48,
            height: 48,
            child: Tooltip(
              message: MaterialLocalizations.of(context).backButtonTooltip,
              child: GestureDetector(
                key: ValueKey(
                  _mode == _WheelMode.models
                      ? 'ng-wheel-back'
                      : 'ng-wheel-close',
                ),
                behavior: HitTestBehavior.opaque,
                onTap: _backSwipe,
                child: Container(
                  margin: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.surface3,
                  ),
                  child: Icon(Icons.chevron_left, color: c.text),
                ),
              ),
            ),
          ),
          Positioned(
            right: 8,
            top: 0,
            width: 48,
            height: 48,
            child: IconButton(
              key: const ValueKey('ng-model-sheet-management'),
              tooltip: ngL.model_picker_settings_title,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ModelPickerSettingsScreen(
                    connection: NgScope.of(context).connection,
                    preferences: NgScope.of(context).prefs,
                    nextGen: true,
                  ),
                ),
              ),
              icon: Icon(Icons.tune, color: c.text3),
            ),
          ),
        ],
      ),
    );
  }

  Widget _wheel(NgColors c) {
    final provider = _currentProvider;
    return SizedBox(
      height: _stageHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _stageSize = Size(constraints.maxWidth, _stageHeight);
          final cx = _stageSize.width / 2;
          final outer = _mwDouble(
            () => rust_mw.mwOuterRadius(stageWidth: _stageSize.width),
            () => math.min(150.0, _stageSize.width * 0.39),
          );
          final iconRadius = _mwDouble(
            () => rust_mw.mwIconRadius(
              modelsMode: _mode == _WheelMode.models,
              outer: outer,
            ),
            () => _mode == _WheelMode.models
                ? outer * (1 + 0.58) / 2
                : outer * 0.835,
          );
          final children = <Widget>[];
          for (var i = 0; i < _count; i++) {
            // _count is captured per item; _mode/_providers cannot change
            // during this synchronous build.
            final relative = _mwDouble(
              () => rust_mw.mwWrappedDelta(
                index: i,
                position: _position,
                count: _count,
              ),
              () {
                var delta = i - _position;
                while (delta > _count / 2) {
                  delta -= _count;
                }
                while (delta < -_count / 2) {
                  delta += _count;
                }
                return delta;
              },
            );
            if (!_mwBool(
              () => rust_mw.mwItemVisible(
                modelsMode: _mode == _WheelMode.models,
                relativeAbs: relative.abs(),
              ),
              () =>
                  relative.abs() <= (_mode == _WheelMode.models ? 1.35 : 2.65),
            )) {
              continue;
            }
            final angle = -math.pi / 2 + relative * _step;
            final x = cx + math.cos(angle) * iconRadius;
            final y = 180 + math.sin(angle) * iconRadius;
            final active = i == _focus;
            final isProvider = _mode == _WheelMode.providers;
            final itemProvider = isProvider ? _providers[i] : provider;
            final model = isProvider ? null : provider.models[i];
            final label = isProvider ? itemProvider.name : model!;
            final itemMask = _mwCode(
              () => rust_mw.mwItemMask(
                modelsMode: !isProvider,
                active: active,
                slugEqGuarded:
                    !isProvider && provider.slug == widget.chat.provider,
                modelEqGuarded: model != null && model == widget.chat.model,
              ),
              () {
                final committed =
                    !isProvider &&
                    provider.slug == widget.chat.provider &&
                    model == widget.chat.model;
                return (isProvider ? 1 : 0) |
                    (committed ? 2 : 0) |
                    ((active || committed) ? 4 : 0);
              },
            );
            children.add(
              Positioned(
                left: x - (isProvider ? 36 : 40),
                top: y - (isProvider ? 32 : 30),
                width: isProvider ? 72 : 80,
                height: isProvider ? 64 : 60,
                child: Semantics(
                  key: ValueKey(
                    isProvider
                        ? 'ng-wheel-provider-${itemProvider.slug}'
                        : 'ng-wheel-model-${itemProvider.slug}-$model',
                  ),
                  button: true,
                  selected: itemMask & 4 != 0,
                  label: label,
                  onTap: () => _tapItem(i),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _tapItem(i),
                    child: Opacity(
                      opacity: _mwDouble(
                        () => rust_mw.mwItemOpacity(
                          modelsMode: !isProvider,
                          relativeAbs: relative.abs(),
                        ),
                        () => isProvider
                            ? math.max(0.3, 1 - relative.abs() * 0.22)
                            : 1.0,
                      ),
                      child: isProvider
                          ? Center(
                              child: NgProviderLogo(
                                provider: itemProvider.slug,
                                size: 29,
                              ),
                            )
                          : const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            );
          }
          final hubProvider = _mode == _WheelMode.providers
              ? _providers[_focus]
              : provider;
          final hubName = _mode == _WheelMode.providers
              ? hubProvider.name
              : _shortModel(provider.models[_focus], provider.slug);
          return GestureDetector(
            key: const ValueKey('ng-wheel-stage'),
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _tapAt(details.localPosition),
            onHorizontalDragStart: (_) {
              _dragging = true;
              _target = null;
              _afterTarget = null;
              _velocity = 0;
              if (_ticker.isActive) _ticker.stop();
            },
            onHorizontalDragUpdate: (details) {
              final delta = -details.primaryDelta! / 62;
              setState(() {
                _position += delta;
                _velocity = 0;
              });
            },
            onHorizontalDragEnd: (details) {
              _dragging = false;
              final primaryVelocity = details.primaryVelocity ?? 0;
              // Fast swipes in either direction fling the wheel. Leaving the
              // picker is the system Back gesture / chevron, not a swipe.
              _velocity = -primaryVelocity / 62;
              if (_mwBool(
                () => rust_mw.mwDragSnap(velocityAbs: _velocity.abs()),
                () => _velocity.abs() < 0.2,
              )) {
                _target = _position.round().toDouble();
              }
              _startTicker();
            },
            onHorizontalDragCancel: () {
              _dragging = false;
              _target = _position.round().toDouble();
              _startTicker();
            },
            child: Listener(
              onPointerSignal: (event) {
                if (event is! PointerScrollEvent) return;
                final delta = _mwDouble(
                  () => rust_mw.mwScrollDelta(
                    dx: event.scrollDelta.dx,
                    dy: event.scrollDelta.dy,
                  ),
                  () => event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs()
                      ? -event.scrollDelta.dx
                      : event.scrollDelta.dy,
                );
                setState(() {
                  _target = null;
                  _afterTarget = null;
                  _velocity += delta * 0.018;
                });
                _startTicker();
              },
              child: Stack(
                children: [
                  CustomPaint(
                    size: Size(constraints.maxWidth, _stageHeight),
                    painter: _RainbowPainter(
                      position: _position,
                      count: _count,
                      focus: _focus,
                      center: Offset(cx, 180),
                      outer: outer,
                      colors: c,
                      committed:
                          _mode == _WheelMode.models &&
                              provider.slug == widget.chat.provider
                          ? provider.models.indexOf(widget.chat.model ?? '')
                          : -1,
                      visibleRange: _mode == _WheelMode.models ? 1.35 : 2.65,
                      step: _step,
                      labels: _mode == _WheelMode.models
                          ? [
                              for (final m in provider.models)
                                _shortModel(m, provider.slug),
                            ]
                          : const [],
                      textColor: c.text,
                      mutedTextColor: c.text2,
                    ),
                  ),
                  ...children,
                  Positioned(
                    left: cx - 44,
                    top: 136,
                    width: 88,
                    height: 88,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.well,
                          border: Border.all(color: c.strokeStrong),
                          boxShadow: [
                            BoxShadow(
                              color: c.text.withValues(alpha: 0.16),
                              blurRadius: 18,
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            NgProviderLogo(
                              provider: hubProvider.slug,
                              model: _mode == _WheelMode.models
                                  ? provider.models[_focus]
                                  : null,
                              size: 22,
                            ),
                            const SizedBox(height: 4),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                              ),
                              child: SizedBox(
                                height: 36,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    hubName,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    style: NgType.bodySmall.copyWith(
                                      color: c.text,
                                      fontSize: 10,
                                      height: 1.05,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop:
          _mwCode(
                () => rust_mw.mwPopCode(
                  modelsMode: _mode == _WheelMode.models,
                  didPop: true,
                ),
                () => _mode != _WheelMode.models ? 1 : 0,
              ) &
              1 !=
          0,
      onPopInvokedWithResult: (didPop, _) {
        final code = _mwCode(
          () => rust_mw.mwPopCode(
            modelsMode: _mode == _WheelMode.models,
            didPop: didPop,
          ),
          () =>
              (_mode != _WheelMode.models ? 1 : 0) |
              (!didPop && _mode == _WheelMode.models ? 2 : 0),
        );
        if (code & 2 != 0) _backSwipe();
      },
      child: _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final c = NgColors.of(context);
    final contentCode = _mwCode(
      () => rust_mw.mwContentCode(
        loading: _loading,
        errorPresent: _error != null,
        providersEmpty: _providers.isEmpty,
        hiddenByUser: _hiddenByUser,
      ),
      () => _loading
          ? 0
          : _error != null
          ? 1
          : _providers.isEmpty
          ? (_hiddenByUser ? 2 : 3)
          : 4,
    );
    if (contentCode == 0) {
      return const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (contentCode == 1) {
      return SizedBox(
        height: 220,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$_error', textAlign: TextAlign.center),
                TextButton(onPressed: _load, child: Text(ngL.ng_retry)),
              ],
            ),
          ),
        ),
      );
    }
    if (contentCode == 2 || contentCode == 3) {
      return SizedBox(
        height: 220,
        child: Center(
          child: Text(
            contentCode == 2
                ? ngL.model_picker_all_hidden
                : ngL.ng_no_models_match,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final currentProvider = _providers.where(
      (p) => p.slug == widget.chat.provider,
    );
    final pillProvider = currentProvider.isEmpty
        ? _providers[_provider]
        : currentProvider.first;
    final pillModel = widget.chat.model ?? pillProvider.models.first;
    final capabilityBadges = <Widget>[
      for (final provider in _providers)
        for (final model in provider.models)
          ?ngModelCapabilityBadge(
            NgModelChoice(provider.slug, provider.name, model),
            _capabilities,
          ),
    ];
    final isLocal = NgScope.of(context).connection.isLocalDevice;
    return ConstrainedBox(
      key: const ValueKey('ng-model-wheel'),
      constraints: BoxConstraints(
        maxHeight: _mwDouble(
          () => rust_mw.mwMaxHeight(
            isLocal: isLocal,
            mediaHeight: MediaQuery.sizeOf(context).height,
          ),
          () => math.min(
            isLocal ? 560.0 : 500.0,
            MediaQuery.sizeOf(context).height * 0.85,
          ),
        ),
      ),
      child: SingleChildScrollView(
        child: Column(
          children: [
            _header(c),
            _wheel(c),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
              child: Row(
                children: [
                  SizedBox(
                    width: 143,
                    child: NgCard(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          NgProviderLogo(
                            provider: pillProvider.slug,
                            model: pillModel,
                            size: 21,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              pillModel,
                              softWrap: true,
                              overflow: TextOverflow.visible,
                              style: NgType.bodySmall.copyWith(color: c.text),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(child: _NgSpaceThinkingSlider(chat: widget.chat)),
                ],
              ),
            ),
            if (capabilityBadges.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
                child: SizedBox(
                  height: 32,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final badge in capabilityBadges)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: badge,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (isLocal)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
                child: NgRow(
                  key: const ValueKey('ng-model-sheet-cloud-providers'),
                  icon: Icons.cloud_outlined,
                  title: ngL.ng_cloud_providers,
                  subtitle: ngL.ng_cloud_providers_subtitle,
                  onTap: () {
                    if (!mounted) return;
                    final scope = NgScope.of(context);
                    final navigator = Navigator.of(context);
                    navigator.pop();
                    navigator.push(
                      MaterialPageRoute<void>(
                        builder: (_) => NgCloudProvidersPage(
                          connection: scope.connection,
                          client: scope.gateway.dashboard,
                        ),
                      ),
                    );
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                _mode == _WheelMode.providers
                    ? ngL.ng_wheel_providers_hint
                    : ngL.ng_wheel_models_hint,
                style: NgType.bodySmall.copyWith(
                  color: c.textMuted,
                  fontSize: 9,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RainbowPainter extends CustomPainter {
  _RainbowPainter({
    required this.position,
    required this.count,
    required this.focus,
    required this.center,
    required this.outer,
    required this.colors,
    required this.committed,
    required this.visibleRange,
    required this.step,
    required this.labels,
    required this.textColor,
    required this.mutedTextColor,
  });

  final double position;
  final int count;
  final int focus;
  final Offset center;
  final double outer;
  final NgColors colors;
  final int committed;
  final double visibleRange;
  final double step;
  final List<String> labels;
  final Color textColor;
  final Color mutedTextColor;
  double get _step => step;
  bool get _labelled => labels.isNotEmpty;
  double get innerRatio => _mwDouble(
    () => rust_mw.mwInnerRatio(hasLabels: _labelled),
    () => _labelled ? 0.58 : 0.67,
  );

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < count; i++) {
      final relative = _mwDouble(
        () =>
            rust_mw.mwWrappedDelta(index: i, position: position, count: count),
        () {
          var delta = i - position;
          while (delta > count / 2) {
            delta -= count;
          }
          while (delta < -count / 2) {
            delta += count;
          }
          return delta;
        },
      );
      if (!_mwBool(
        () => rust_mw.mwPainterVisible(
          relativeAbs: relative.abs(),
          visibleRange: visibleRange,
        ),
        () => !(relative.abs() > visibleRange),
      )) {
        continue;
      }
      final mid = -math.pi / 2 + relative * _step;
      final start = mid - _step * 0.45;
      final end = mid + _step * 0.45;
      final path = Path()
        ..addArc(
          Rect.fromCircle(center: center, radius: outer),
          start,
          end - start,
        )
        ..arcTo(
          Rect.fromCircle(center: center, radius: outer * innerRatio),
          end,
          start - end,
          false,
        )
        ..close();
      final active = i == focus;
      final fillCode = _mwCode(
        () => rust_mw.mwPainterFillCode(
          committedEq: i == committed,
          active: active,
        ),
        () => i == committed ? 0 : (active ? 1 : 2),
      );
      final fill = fillCode == 0
          ? colors.accentSoft
          : fillCode == 1
          ? colors.surface3
          : colors.surface2;
      final opacity = _mwDouble(
        () => rust_mw.mwPainterOpacity(relativeAbs: relative.abs()),
        () => math.max(0.25, 1 - relative.abs() * 0.25),
      );
      if (active) {
        // Theme-colour glow: a soft blurred halo outside the wedge plus an
        // inner accent wash, instead of a thin outline only.
        canvas.drawPath(
          path,
          Paint()
            ..color = colors.accentText.withValues(alpha: 0.55 * opacity)
            ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 14),
        );
        canvas.drawPath(
          path,
          Paint()
            ..color = colors.accentText.withValues(alpha: 0.30 * opacity)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
      }
      canvas.drawPath(path, Paint()..color = fill.withValues(alpha: opacity));
      if (active) {
        canvas.drawPath(
          path,
          Paint()..color = colors.accentText.withValues(alpha: 0.14 * opacity),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 1.4 : 0.7
          ..color = (active ? colors.accentText : colors.stroke).withValues(
            alpha: opacity,
          ),
      );
      if (i < labels.length && labels[i].isNotEmpty) {
        _paintLabel(canvas, labels[i], mid, active, opacity);
      }
    }
  }

  void _paintLabel(
    Canvas canvas,
    String label,
    double mid,
    bool active,
    double opacity,
  ) {
    final parts = _splitLabel(label);
    final radius = outer * (1 + innerRatio) / 2;
    final centerPoint = Offset(
      center.dx + math.cos(mid) * radius,
      center.dy + math.sin(mid) * radius,
    );
    final maxWidth = outer * 0.5;
    final name = TextPainter(
      text: TextSpan(
        text: parts.$1,
        style: TextStyle(
          color: (active ? textColor : mutedTextColor).withValues(
            alpha: opacity,
          ),
          fontSize: 11,
          height: 1.1,
          fontWeight: active ? FontWeight.w600 : FontWeight.w500,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    final version = parts.$2.isEmpty
        ? null
        : (TextPainter(
            text: TextSpan(
              text: parts.$2,
              style: TextStyle(
                color: mutedTextColor.withValues(alpha: opacity),
                fontSize: 9.5,
                height: 1.1,
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            maxLines: 1,
            ellipsis: '…',
          )..layout(maxWidth: maxWidth));
    final total =
        name.height + (version?.height ?? 0) + (version == null ? 0 : 2);
    var top = centerPoint.dy - total / 2;
    name.paint(canvas, Offset(centerPoint.dx - name.width / 2, top));
    if (version != null) {
      top += name.height + 2;
      version.paint(canvas, Offset(centerPoint.dx - version.width / 2, top));
    }
  }

  (String, String) _splitLabel(String label) {
    final tokens = label.trim().split(RegExp(r'\s+'));
    final versionRe = RegExp(r'^v?\d+(\.\d+)*[a-z]*$', caseSensitive: false);
    var firstVersion = -1;
    for (var i = 1; i < tokens.length; i++) {
      if (versionRe.hasMatch(tokens[i])) {
        firstVersion = i;
        break;
      }
    }
    final split = _mwCode(
      () => rust_mw.mwLabelSplitCode(
        tokenCount: tokens.length,
        firstVersionIndex: firstVersion,
      ),
      () => tokens.length < 2 || firstVersion < 1 ? -1 : firstVersion,
    );
    if (split < 0) return (label, '');
    return (
      tokens.sublist(0, split).join(' '),
      tokens.sublist(split).join(' '),
    );
  }

  @override
  bool shouldRepaint(_RainbowPainter old) => _mwBool(
    () => rust_mw.mwRainbowRepaint(
      positionDiff: old.position != position,
      focusDiff: old.focus != focus,
      committedDiff: old.committed != committed,
      visibleRangeDiff: old.visibleRange != visibleRange,
      stepDiff: old.step != step,
      labelsDiff: old.labels != labels,
      textColorDiff: old.textColor != textColor,
      mutedTextColorDiff: old.mutedTextColor != mutedTextColor,
      colorsDiff: old.colors != colors,
    ),
    () =>
        old.position != position ||
        old.focus != focus ||
        old.committed != committed ||
        old.visibleRange != visibleRange ||
        old.step != step ||
        old.labels != labels ||
        old.textColor != textColor ||
        old.mutedTextColor != mutedTextColor ||
        old.colors != colors,
  );
}

/// Off→Ultra effort slider with a continuously moving nebula and starfield.
class _NgSpaceThinkingSlider extends StatefulWidget {
  const _NgSpaceThinkingSlider({required this.chat});
  final NgChatController chat;

  @override
  State<_NgSpaceThinkingSlider> createState() => _NgSpaceThinkingSliderState();
}

class _NgSpaceThinkingSliderState extends State<_NgSpaceThinkingSlider>
    with SingleTickerProviderStateMixin {
  /// Twice the original 18 px: a 24 px track inside a 36 px hit box.
  static const double trackBoxHeight = 36;
  static const double trackHeight = 24;
  late final AnimationController _space = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 10),
  );
  late double _ratio = _effortRatio(widget.chat.reasoningEffort);

  static double _effortRatio(String? wire) {
    final index = ngEfforts.indexWhere((e) => e.$1 == wire);
    return _mwDouble(
      () => rust_mw.mwEffortRatio(index: index, count: ngEfforts.length),
      () => (index < 0 ? 4 : index) / (ngEfforts.length - 1),
    );
  }

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _space.stop();
    } else if (!_space.isAnimating) {
      _space.repeat();
    }
  }

  @override
  void dispose() {
    _space.dispose();
    super.dispose();
  }

  void _change(double ratio) => setState(
    () => _ratio = _mwDouble(
      () => rust_mw.mwRatioClamp(ratio: ratio),
      () => ratio.clamp(0, 1),
    ),
  );

  /// The level the thumb is nearest to. Always a valid index: a mid-drag
  /// ratio just short of an end rounds to that end, not past it.
  static int _levelIndex(double ratio, int count) => _mwCode(
    () => rust_mw.mwLevelIndex(ratio: ratio, count: count),
    () => (ratio * (count - 1)).round().clamp(0, count - 1),
  );

  void _commit() {
    final efforts = ngEfforts;
    final index = _levelIndex(_ratio, efforts.length);
    _ratio = _mwDouble(
      () => rust_mw.mwEffortRatio(index: index, count: efforts.length),
      () => index / (efforts.length - 1),
    );
    setState(() {});
    unawaited(widget.chat.setReasoning(efforts[index].$1));
  }

  @override
  Widget build(BuildContext context) {
    final c = NgColors.of(context);
    final efforts = ngEfforts;
    final last = efforts.length - 1;
    final index = _levelIndex(_ratio, efforts.length);
    final effort = efforts[index].$2;
    final sliderMask = _mwCode(
      () => rust_mw.mwSliderMask(index: index, last: last),
      () =>
          (index < last ? 1 : 0) |
          (index > 0 ? 2 : 0) |
          (index < last ? 4 : 0) |
          (index > 0 ? 8 : 0),
    );
    // Step from the nearest level, not the raw ratio: a mid-drag ratio just
    // short of an end already shows that end and has no level beyond it.
    return Semantics(
      key: const ValueKey('ng-wheel-thinking'),
      slider: true,
      value: effort,
      increasedValue: sliderMask & 1 != 0 ? efforts[index + 1].$2 : null,
      decreasedValue: sliderMask & 2 != 0 ? efforts[index - 1].$2 : null,
      onIncrease: sliderMask & 4 == 0
          ? null
          : () {
              _change((index + 1) / last);
              _commit();
            },
      onDecrease: sliderMask & 8 == 0
          ? null
          : () {
              _change((index - 1) / last);
              _commit();
            },
      child: LayoutBuilder(
        builder: (context, constraints) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (details) {
            _change(details.localPosition.dx / constraints.maxWidth);
            _commit();
          },
          onHorizontalDragUpdate: (details) =>
              _change(_ratio + details.primaryDelta! / constraints.maxWidth),
          onHorizontalDragEnd: (_) => _commit(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(
                    ngL.ng_thinking_2,
                    style: NgType.bodySmall.copyWith(
                      color: c.text3,
                      fontSize: 9,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    effort,
                    style: NgType.bodySmall.copyWith(
                      color: c.text2,
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: _NgSpaceThinkingSliderState.trackBoxHeight,
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 100),
                  tween: Tween(end: _ratio),
                  builder: (_, value, _) => CustomPaint(
                    size: Size(
                      constraints.maxWidth,
                      _NgSpaceThinkingSliderState.trackBoxHeight,
                    ),
                    painter: _SpaceSliderPainter(
                      ratio: value,
                      phase: _space,
                      track: c.surface3,
                      thumb: c.text,
                      colors: c,
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    ngL.ng_off,
                    style: NgType.bodySmall.copyWith(
                      color: c.textMuted,
                      fontSize: 8,
                    ),
                  ),
                  Text(
                    ngL.ng_ultra,
                    style: NgType.bodySmall.copyWith(
                      color: c.textMuted,
                      fontSize: 8,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Test seam: build the thinking-slider painter at an exact phase so a test
/// can prove frame t=0 and t=1 are pixel-identical (seamless loop).
@visibleForTesting
CustomPainter debugSpaceSliderPainter({
  required double ratio,
  required double phase,
  required NgColors colors,
}) => _SpaceSliderPainter(
  ratio: ratio,
  phase: AlwaysStoppedAnimation<double>(phase),
  track: colors.surface3,
  thumb: colors.text,
  colors: colors,
);

class _SpaceSliderPainter extends CustomPainter {
  _SpaceSliderPainter({
    required this.ratio,
    required this.phase,
    required this.track,
    required this.thumb,
    required this.colors,
  }) : super(repaint: phase);

  final double ratio;
  final Animation<double> phase;
  final Color track;
  final Color thumb;
  final NgColors colors;

  static const double _h = _NgSpaceThinkingSliderState.trackHeight;
  static const double _box = _NgSpaceThinkingSliderState.trackBoxHeight;
  static const double _top = (_box - _h) / 2;

  /// Deterministic per-star pseudo-random in [0,1): stable across repaints.
  static double _hash(int i, int salt) =>
      _mwDouble(() => rust_mw.mwHash(index: i, salt: salt), () {
        var x = (i * 374761393 + salt * 668265263) & 0x7fffffff;
        x = ((x ^ (x >> 13)) * 1274126177) & 0x7fffffff;
        return (x & 0xffffff) / 0x1000000;
      });

  @override
  void paint(Canvas canvas, Size size) {
    final w = _mwDouble(
      () => rust_mw.mwSpaceExtent(width: size.width),
      () => math.max(size.width, 1.0),
    );
    final t = phase.value; // 0..1 looping every 10 s
    final rect = Offset(0, _top) & Size(size.width, _h);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(99));

    // Track well with a faint resting starfield so "Off" is not a dead bar.
    canvas.drawRRect(rrect, Paint()..color = track);
    canvas.save();
    canvas.clipRRect(rrect);
    final dim = Paint()..color = colors.text.withValues(alpha: 0.18);
    for (var i = 0; i < 18; i++) {
      final dimSeed = _hash(i, 1);
      final x = _mwDouble(
        () => rust_mw.mwSpaceWrapX(seed: dimSeed, t: t, speed: 1, width: w),
        () => ((dimSeed + t) % 1.0) * w,
      );
      final dimHash = _hash(i, 2);
      final y = _mwDouble(
        () => rust_mw.mwSpaceStarY(hash: dimHash, top: _top, height: _h),
        () => _top + 2 + dimHash * (_h - 4),
      );
      canvas.drawCircle(Offset(x, y), 0.6, dim);
    }
    canvas.restore();

    final active = Rect.fromLTWH(0, _top, size.width * ratio, _h);
    if (_mwCode(
              () => rust_mw.mwSpacePaintMask(
                activeWidth: active.width,
                x: 0,
                trail: 0,
                streak: 0,
                twinkle: 0,
                ratio: 0,
              ),
              () => active.width > 0.5 ? 1 : 0,
            ) &
            1 !=
        0) {
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(active, const Radius.circular(99)),
      );
      final aw = _mwDouble(
        () => rust_mw.mwSpaceExtent(width: active.width),
        () => math.max(active.width, 1.0),
      );

      // Base gradient sweep.
      // Mirror-tiled gradient translated by exactly one mirrored period
      // (2 * aw) per cycle, so t=0 and t=1 render identically. The line must
      // be horizontal: a diagonal line's period is along its own axis, so an
      // x-only shift would never land on a seam-free phase.
      final shift = -2 * aw * t;
      final gy = _top + _h / 2;
      canvas.drawRect(
        active,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(shift, gy),
            Offset(shift + aw, gy),
            [
              Color.lerp(colors.well, colors.accent, 0.38)!,
              colors.accent,
              colors.accentText,
            ],
            const [0, 0.5, 1],
            TileMode.mirror,
          ),
      );

      // Two drifting nebula blobs for depth.
      for (var n = 0; n < 2; n++) {
        final nebulaSeed = _hash(n, 7);
        final nx = _mwDouble(
          () => rust_mw.mwSpaceWrapX(
            seed: nebulaSeed,
            t: t,
            speed: n == 0 ? 1 : -1,
            width: aw,
          ),
          () => ((nebulaSeed + t * (n == 0 ? 1 : -1)) % 1.0) * aw,
        );
        final ny = _top + _h * (n == 0 ? 0.35 : 0.7);
        canvas.drawCircle(
          Offset(nx, ny),
          _h * 0.9,
          Paint()
            ..color = (n == 0 ? colors.accentText : colors.text).withValues(
              alpha: 0.10,
            )
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
        );
      }

      // Parallax star layers: far (slow, tiny), mid, near (fast, bright).
      // Near stars streak: trail length grows with effort so Ultra feels
      // like warp and Low like a gentle drift.
      const layers = [
        // Speeds are whole laps per 10 s cycle so every star returns to its
        // start exactly at the loop seam.
        (count: 22, speed: 1.0, radius: 0.55, alpha: 0.45, streak: 0.0),
        (count: 14, speed: 2.0, radius: 0.9, alpha: 0.75, streak: 0.5),
        (count: 8, speed: 4.0, radius: 1.3, alpha: 0.95, streak: 1.0),
      ];
      var salt = 10;
      for (final layer in layers) {
        for (var i = 0; i < layer.count; i++) {
          final seed = _hash(i, salt);
          final x = _mwDouble(
            () => rust_mw.mwSpaceWrapX(
              seed: seed,
              t: t,
              speed: layer.speed,
              width: w,
            ),
            () => ((seed + t * layer.speed) % 1.0) * w,
          );
          if (_mwCode(
                    () => rust_mw.mwSpacePaintMask(
                      activeWidth: active.width,
                      x: x,
                      trail: 0,
                      streak: 0,
                      twinkle: 0,
                      ratio: 0,
                    ),
                    () => x > active.width + 12 ? 2 : 0,
                  ) &
                  2 !=
              0) {
            continue;
          }
          final yHash = _hash(i, salt + 1);
          final y = _mwDouble(
            () => rust_mw.mwSpaceStarY(hash: yHash, top: _top, height: _h),
            () => _top + 2 + yHash * (_h - 4),
          );
          // Twinkle: each star has its own flash phase; near layer flashes
          // harder so some stars visibly pop.
          final tw = _mwDouble(
            () => rust_mw.mwSpaceTwinkle(t: t, seed: seed),
            () => 0.5 + 0.5 * math.sin((t * 2 * math.pi * 3) + seed * 40),
          );
          final a = _mwDouble(
            () =>
                rust_mw.mwSpaceStarAlpha(layerAlpha: layer.alpha, twinkle: tw),
            () => (layer.alpha * (0.55 + 0.45 * tw)).clamp(0.0, 1.0),
          );
          final star = Paint()..color = colors.text.withValues(alpha: a);
          final r = layer.radius * (0.8 + 0.4 * tw);
          final trail = layer.streak * (6 + 26 * ratio) * (0.4 + 0.6 * tw);
          if (_mwCode(
                    () => rust_mw.mwSpacePaintMask(
                      activeWidth: active.width,
                      x: x,
                      trail: trail,
                      streak: layer.streak,
                      twinkle: tw,
                      ratio: ratio,
                    ),
                    () =>
                        (trail > 1 ? 4 : 0) |
                        (layer.streak == 1.0 && tw > 0.92 ? 8 : 0),
                  ) &
                  4 !=
              0) {
            canvas.drawLine(
              Offset(x - trail, y),
              Offset(x, y),
              Paint()
                ..strokeWidth = r * 1.2
                ..strokeCap = StrokeCap.round
                ..shader =
                    ui.Gradient.linear(Offset(x - trail, y), Offset(x, y), [
                      colors.text.withValues(alpha: 0),
                      colors.text.withValues(alpha: a * 0.8),
                    ]),
            );
          }
          canvas.drawCircle(Offset(x, y), r, star);
          // Occasional bright flash halo on the near layer.
          if (_mwCode(
                    () => rust_mw.mwSpacePaintMask(
                      activeWidth: active.width,
                      x: x,
                      trail: trail,
                      streak: layer.streak,
                      twinkle: tw,
                      ratio: ratio,
                    ),
                    () => layer.streak == 1.0 && tw > 0.92 ? 8 : 0,
                  ) &
                  8 !=
              0) {
            canvas.drawCircle(
              Offset(x, y),
              r * 3.2,
              Paint()
                ..color = colors.accentText.withValues(alpha: 0.35)
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
            );
          }
        }
        salt += 2;
      }

      // Comet: sweeps left→right once per loop, offset so it's not always
      // at the same place as the gradient seam; visible above ~Medium.
      if (_mwCode(
                () => rust_mw.mwSpacePaintMask(
                  activeWidth: active.width,
                  x: 0,
                  trail: 0,
                  streak: 0,
                  twinkle: 0,
                  ratio: ratio,
                ),
                () => ratio > 0.3 ? 16 : 0,
              ) &
              16 !=
          0) {
        final cp = (t + 0.2) % 1.0;
        final cx = cp * (aw + 40) - 20;
        final cy = _top + _h * (0.3 + 0.4 * math.sin(cp * 2 * math.pi));
        final len = 18 + 30 * ratio;
        canvas.drawLine(
          Offset(cx - len, cy + len * 0.08),
          Offset(cx, cy),
          Paint()
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round
            ..shader =
                ui.Gradient.linear(Offset(cx - len, cy), Offset(cx, cy), [
                  colors.accentText.withValues(alpha: 0),
                  colors.text.withValues(alpha: 0.9),
                ]),
        );
        canvas.drawCircle(
          Offset(cx, cy),
          2.4,
          Paint()
            ..color = colors.text
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
        );
      }
      canvas.restore();
    }

    // Thumb: scaled for the taller track, with a soft accent glow.
    final center = Offset(size.width * ratio, _top + _h / 2);
    canvas.drawCircle(
      center,
      15,
      Paint()
        ..color = colors.accentText.withValues(alpha: 0.45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      center,
      13,
      Paint()
        ..color = thumb
        ..maskFilter = const MaskFilter.blur(BlurStyle.outer, 1.5),
    );
    canvas.drawCircle(center, 11, Paint()..color = thumb);
    canvas.drawCircle(
      center,
      4,
      Paint()..color = colors.accent.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_SpaceSliderPainter old) => _mwBool(
    () => rust_mw.mwSpaceRepaint(
      ratioDiff: old.ratio != ratio,
      trackDiff: old.track != track,
      thumbDiff: old.thumb != thumb,
      colorsDiff: old.colors != colors,
    ),
    () =>
        old.ratio != ratio ||
        old.track != track ||
        old.thumb != thumb ||
        old.colors != colors,
  );
}
