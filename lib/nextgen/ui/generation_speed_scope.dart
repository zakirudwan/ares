import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/composer/generation_speed.dart';
import '../../core/services/connection_mutation_barrier.dart';
import '../../core/services/ws_client.dart';
import '../data/chat_controller.dart';

import '../../core/widgets/generation_speed.dart';
import '../../src/rust/api/generation_speed_scope.dart' as rust_nggs;
import '../../src/rust/frb_generated.dart' show RustLib;

int _nggsInt(int Function() c, int Function() f) {
  try {
    return c();
  } catch (_) {
    _noteNggs();
    return f();
  }
}

bool _nggsInit = false;
void _noteNggs() {
  if (!_nggsInit) {
    _nggsInit = true;
    RustLib.init().catchError((_) {});
  }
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
    () => (isConnected ?? false) ? 1 : 0,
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
    if (_nggsInt(
          () => rust_nggs.nggsRebindCode(chatIdentical: identicalChat),
          () => identicalChat ? 0 : 1,
        ) ==
        1) {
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
    if (_nggsInt(
          () => rust_nggs.nggsOwnerChangedCode(
            connectedDiff: connectedDiff,
            pendingDiff: pendingDiff,
            socketDiff: socketDiff,
            storedDiff: storedDiff,
            runtimeDiff: runtimeDiff,
            profileDiff: profileDiff,
            epochDiff: epochDiff,
          ),
          () =>
              (connectedDiff ||
                  pendingDiff ||
                  socketDiff ||
                  storedDiff ||
                  runtimeDiff ||
                  profileDiff ||
                  epochDiff)
              ? 1
              : 0,
        ) ==
        1) {
      _bind();
      if (mounted) setState(() {});
    }
  }

  void _bind() {
    final chat = widget.chat, gateway = widget.chat.gateway;
    final generation = _generation = _nggsInt(
      () => rust_nggs.nggsGenerationCode(generation: _generation),
      () => _generation + 1,
    );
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
    if (_nggsInt(
          () => rust_nggs.nggsBindProceedCode(pending: _pending),
          () => _pending ? 0 : 1,
        ) ==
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
            () =>
                (isMounted &&
                    generation == _generation &&
                    chatIdentical &&
                    storedSame &&
                    runtimeSame &&
                    profileSame &&
                    socketIdentical &&
                    epochCurrent)
                ? 1
                : 0,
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
        () {
          if (!isCurrent) return 0;
          if (_liveReady || !hasLive) return 1;
          return _pendingLive.length == 64 ? 3 : 2;
        },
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
            () => (_liveReady && _connected) ? 1 : 0,
          ) ==
          1;
      final accepted = _tracker.accept(raw, allowLive: allowLive);
      if (_nggsInt(
            () => rust_nggs.nggsTrackerSetStateCode(accepted: accepted),
            () => accepted ? 1 : 0,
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
            () {
              if (!isCurrent || sid == null) return 0;
              if (mapped != null && mapped != _stored) return 0;
              if (sid != _runtime && (mapped == null || mapped != _stored)) {
                return 0;
              }
              return 1;
            },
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
        () =>
            (event.type == 'session.usage' ||
                event.type == 'message.complete' ||
                event.type == 'session.info')
            ? 1
            : 0,
      );
      if (typeCode == 1) {
        final usageIsMap = usage is Map;
        final sourceCode = _nggsInt(
          () => rust_nggs.nggsUsageSourceCode(usageIsMap: usageIsMap),
          () => usageIsMap ? 1 : 0,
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
      () => (params is Map && payload is Map) ? 1 : 0,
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
      () => (target != null && statsCapability && statsCurrent) ? 1 : 0,
    );
    if (statsCode == 1) {
      final liveParamCode = _nggsInt(
        () => rust_nggs.nggsLiveParamCode(liveCapability: liveCapability),
        () => liveCapability ? 1 : 0,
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
                () {
                  if (!isCurrent) return 0;
                  return (liveCapability && hasLive) ? 2 : 1;
                },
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
            .catchError((Object _) {}),
      );
    }
  }

  @override
  void dispose() {
    _generation = _nggsInt(
      () => rust_nggs.nggsGenerationCode(generation: _generation),
      () => _generation + 1,
    );
    widget.chat.removeListener(_ownerChanged);
    widget.chat.gateway.removeListener(_ownerChanged);
    ConnectionMutationBarrier.removeListener(_ownerChanged);
    _events?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      GenerationSpeedScope(speed: _speed, child: widget.child);
}
