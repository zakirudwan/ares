import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/composer/generation_speed.dart';
import '../../core/services/connection_mutation_barrier.dart';
import '../../core/services/ws_client.dart';
import '../data/chat_controller.dart';

import '../../core/widgets/generation_speed.dart';
import '../../src/rust/api/generation_speed_scope.dart' as rust_nggs;

final class _NggsPlanError extends StateError {
  _NggsPlanError(super.message);
}

int _nggsInt(int Function() c, int max, {int min = 0}) {
  final int code;
  try {
    code = c();
  } on _NggsPlanError {
    rethrow;
  } catch (e) {
    throw _NggsPlanError('generation_speed plan native failure: $e');
  }
  if (code < min || code > max) {
    throw _NggsPlanError('generation_speed plan decline/out-of-range: $code');
  }
  return code;
}

/// Owns exactly one chat visit. No timers and no global/session text cache.
class NgGenerationSpeedBoundary extends StatefulWidget {
  const NgGenerationSpeedBoundary({
    super.key,
    required this.chat,
    required this.child,
  });
  final NgChatController chat;
  final Widget child;
  @override
  State<NgGenerationSpeedBoundary> createState() =>
      _NgGenerationSpeedBoundaryState();
}

class _NgGenerationSpeedBoundaryState extends State<NgGenerationSpeedBoundary> {
  StreamSubscription<StreamEvent>? _events;
  GenerationSpeed? _speed;
  GenerationSpeedTracker _tracker = GenerationSpeedTracker();
  bool _connected = false;
  bool _liveReady = false;
  final List<Object?> _pendingLive = [];
  String? _stored, _runtime, _profile;
  Object? _epoch, _socket;
  bool _pending = false;
  int _generation = 0;

  int _connectedCode(Object? socket, bool? isConnected) => _nggsInt(
    () => rust_nggs.nggsConnectedCode(
      isConnectedTri: socket == null ? -1 : (isConnected! ? 1 : 0),
    ),
    1,
  );

  @override
  void initState() {
    super.initState();
    widget.chat.addListener(_ownerChanged);
    widget.chat.gateway.addListener(_ownerChanged);
    ConnectionMutationBarrier.addListener(_ownerChanged);
    _bind();
  }

  @override
  void didUpdateWidget(NgGenerationSpeedBoundary oldWidget) {
    super.didUpdateWidget(oldWidget);
    final identicalChat = identical(oldWidget.chat, widget.chat);
    if (!identicalChat) {
      oldWidget.chat.removeListener(_ownerChanged);
      oldWidget.chat.gateway.removeListener(_ownerChanged);
      widget.chat.addListener(_ownerChanged);
      widget.chat.gateway.addListener(_ownerChanged);
      _bind();
    }
  }

  void _ownerChanged() {
    final chat = widget.chat;
    final connectedDiff =
        _connected != (chat.gateway.socket?.isConnected ?? false);
    final pendingDiff =
        _pending !=
        ConnectionMutationBarrier.isPending(chat.gateway.connection.id);
    final socketDiff = !identical(_socket, chat.gateway.socket);
    final storedDiff = _stored != chat.storedId;
    final runtimeDiff = _runtime != chat.runtimeId;
    final profileDiff = _profile != chat.gateway.profile;
    final epochDiff = !identical(
      _epoch,
      ConnectionMutationBarrier.capture(chat.gateway.connection.id),
    );
    if (connectedDiff ||
        pendingDiff ||
        socketDiff ||
        storedDiff ||
        runtimeDiff ||
        profileDiff ||
        epochDiff) {
      _bind();
      if (mounted) setState(() {});
    }
  }

  void _bind() {
    final chat = widget.chat, gateway = widget.chat.gateway;
    final generation = _generation = _generation + 1;
    _events?.cancel();
    _speed = null;
    _tracker = GenerationSpeedTracker();
    _liveReady = false;
    _pendingLive.clear();
    _stored = chat.storedId;
    _runtime = chat.runtimeId;
    _profile = gateway.profile;
    _epoch = ConnectionMutationBarrier.capture(gateway.connection.id);
    _socket = gateway.socket;
    _connected =
        _connectedCode(gateway.socket, gateway.socket?.isConnected) == 1;
    _pending = ConnectionMutationBarrier.isPending(gateway.connection.id);
    if (_nggsInt(() => rust_nggs.nggsBindProceedCode(pending: _pending), 1) ==
        0) {
      return;
    }
    bool current() {
      final isMounted = mounted;
      final chatIdentical = identical(chat, widget.chat);
      final storedSame = _stored == chat.storedId;
      final runtimeSame = _runtime == chat.runtimeId;
      final profileSame = _profile == gateway.profile;
      final socketIdentical = identical(_socket, gateway.socket);
      final epochCurrent = ConnectionMutationBarrier.isCurrent(
        gateway.connection.id,
        _epoch,
      );
      return _nggsInt(
            () => rust_nggs.nggsCurrentCode(
              mounted: isMounted,
              generation: generation,
              currentGeneration: _generation,
              chatIdentical: chatIdentical,
              storedSame: storedSame,
              runtimeSame: runtimeSame,
              profileSame: profileSame,
              socketIdentical: socketIdentical,
              epochCurrent: epochCurrent,
            ),
            1,
          ) ==
          1;
    }

    void accept(Object? raw) {
      final isCurrent = current();
      final hasLive =
          isCurrent &&
          !_liveReady &&
          GenerationSpeed.fromJson(raw)?.live != null;
      final queueCode = _nggsInt(
        () => rust_nggs.nggsAcceptQueueCode(
          current: isCurrent,
          liveReady: _liveReady,
          hasLive: hasLive,
          pendingLen: _pendingLive.length,
        ),
        3,
      );
      if (queueCode == 0) return;
      if (queueCode == 3) _pendingLive.removeAt(0);
      if (queueCode >= 2) _pendingLive.add(raw);
      final allowLive =
          _nggsInt(
            () => rust_nggs.nggsAllowLiveCode(
              liveReady: _liveReady,
              connected: _connected,
            ),
            1,
          ) ==
          1;
      final accepted = _tracker.accept(raw, allowLive: allowLive);
      if (_nggsInt(
            () => rust_nggs.nggsTrackerSetStateCode(accepted: accepted),
            1,
          ) ==
          1) {
        setState(() => _speed = _tracker.value);
      }
    }

    _events = gateway.events.listen((event) {
      final isCurrent = current();
      final sid = event.sessionId;
      final mapped = (isCurrent && sid != null)
          ? gateway.storedIdFor(sid)
          : null;
      final proceed =
          _nggsInt(
            () => rust_nggs.nggsEventProceedCode(
              current: isCurrent,
              sessionIdIsNull: sid == null,
              mappedIsNull: mapped == null,
              mappedSameAsStored: mapped != null && mapped == _stored,
              sidSameAsRuntime: sid != null && sid == _runtime,
            ),
            1,
          ) ==
          1;
      if (!proceed) return;
      final usage = event.data['usage'];
      final typeCode = _nggsInt(
        () => rust_nggs.nggsEventTypeCode(
          isUsage: event.type == 'session.usage',
          isComplete: event.type == 'message.complete',
          isInfo: event.type == 'session.info',
        ),
        1,
      );
      if (typeCode == 1) {
        final usageIsMap = usage is Map;
        final sourceCode = _nggsInt(
          () => rust_nggs.nggsUsageSourceCode(usageIsMap: usageIsMap),
          1,
        );
        accept(
          sourceCode == 1
              ? (usage as Map)['generation_speed']
              : event.data['generation_speed'],
        );
      }
    });
    final target = _runtime;
    final ready = gateway.readyFrame;
    final params = ready?['params'];
    final payload = params is Map ? params['payload'] : null;
    final capabilitiesCode = _nggsInt(
      () => rust_nggs.nggsCapabilitiesSourceCode(
        paramsIsMap: params is Map,
        payloadIsMap: payload is Map,
      ),
      1,
    );
    final capabilities = capabilitiesCode == 1 ? payload : ready;
    final statsCapability = capabilities?['generation_speed_stats'] == true;
    final liveCapability = capabilities?['generation_speed_live'] == true;
    final statsCurrent = (target != null && statsCapability)
        ? current()
        : false;
    final statsCode = _nggsInt(
      () => rust_nggs.nggsStatsCallCode(
        targetIsNull: target == null,
        statsCapability: statsCapability,
        current: statsCurrent,
      ),
      1,
    );
    if (statsCode == 1) {
      final liveParamCode = _nggsInt(
        () => rust_nggs.nggsLiveParamCode(liveCapability: liveCapability),
        1,
      );
      // One read per binding; old servers can decline it without affecting chat.
      unawaited(
        gateway
            .call('session.stats', {
              'session_id': target!,
              if (liveParamCode == 1) 'generation_live': true,
            })
            .then((result) {
              final isCurrent = current();
              final raw = result['generation_speed'];
              final hasLive =
                  isCurrent &&
                  liveCapability &&
                  GenerationSpeed.fromJson(raw)?.live != null;
              final resultCode = _nggsInt(
                () => rust_nggs.nggsStatsResultCode(
                  current: isCurrent,
                  liveCapability: liveCapability,
                  hasLive: hasLive,
                ),
                2,
              );
              if (resultCode == 0) return;
              _liveReady = resultCode == 2;
              accept(raw);
              if (_liveReady) {
                final pending = List<Object?>.of(_pendingLive);
                _pendingLive.clear();
                for (final observation in pending) {
                  accept(observation);
                }
              }
            })
            .catchError((Object _) {}, test: (e) => e is! _NggsPlanError),
      );
    }
  }

  @override
  void dispose() {
    try {
      _generation = _nggsInt(
        () => rust_nggs.nggsGenerationCode(generation: _generation),
        _generation + 1,
      );
    } finally {
      widget.chat.removeListener(_ownerChanged);
      widget.chat.gateway.removeListener(_ownerChanged);
      ConnectionMutationBarrier.removeListener(_ownerChanged);
      _events?.cancel();
      super.dispose();
    }
  }

  @override
  Widget build(BuildContext context) =>
      GenerationSpeedScope(speed: _speed, child: widget.child);
}
