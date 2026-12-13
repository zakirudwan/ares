import '../../src/rust/api/gateway_turn_contract.dart' as rust_gtc;

final class GatewayTurnContractPlanError extends StateError {
  GatewayTurnContractPlanError(super.message);
}

/// Rust-only decision; native failure is fail-loud, never a Dart fallback.
bool _gtcBool(bool Function() call) {
  try {
    return call();
  } catch (e) {
    throw GatewayTurnContractPlanError('gateway_turn_contract plan failed: $e');
  }
}

/// Rust plan code validated to 0..max; decline/out-of-range throws.
int _gtcInt(Object Function() call, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw GatewayTurnContractPlanError('gateway_turn_contract plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < 0 || code > max) {
    throw GatewayTurnContractPlanError(
      'gateway_turn_contract plan decline/out-of-range: $code (max $max)',
    );
  }
  return code;
}

/// Rust signed code validated to min..max (sentinel values are valid).
int _gtcSigned(Object Function() call, int min, int max) {
  final Object v;
  try {
    v = call();
  } catch (e) {
    throw GatewayTurnContractPlanError('gateway_turn_contract plan failed: $e');
  }
  final code = v is int ? v : (v as dynamic).toInt() as int;
  if (code < min || code > max) {
    throw GatewayTurnContractPlanError(
      'gateway_turn_contract plan decline/out-of-range: $code ($min..$max)',
    );
  }
  return code;
}

enum GatewayRecoveryTurnStatus {
  accepted('accepted'),
  running('running'),
  waitingInput('waiting_input'),
  completed('completed'),
  failed('failed'),
  interrupted('interrupted');

  const GatewayRecoveryTurnStatus(this.wireValue);

  final String wireValue;

  bool get isTerminal => _gtcBool(() => rust_gtc.gtcTerminal(status: index));

  static GatewayRecoveryTurnStatus? fromWire(Object? value) {
    if (value is! String) return null;
    final code = _gtcSigned(
      () => rust_gtc
          .gtcStatusFromWire(
            eq0: values[0].wireValue == value,
            eq1: values[1].wireValue == value,
            eq2: values[2].wireValue == value,
            eq3: values[3].wireValue == value,
            eq4: values[4].wireValue == value,
            eq5: values[5].wireValue == value,
          )
          .toInt(),
      -1,
      5,
    );
    return code < 0 ? null : values[code];
  }
}

enum GatewayTurnCapabilityFailure {
  none,
  notGatewayReady,
  missingProtocol,
  unsupportedProtocol,
  missingCapability,
  unsupportedCapabilityVersion,
  unsupportedCapability,
  unsafeShadowCapability,
  automaticResubmitNotDisabled,
  invalidRetention,
  invalidLimits,
}

/// Fail-closed parser for the exact server-side turn-recovery v2 capability.
///
/// This is source-only contract code. It does not enable the recovery route;
/// the application coordinator remains a separate, review-gated ChangeSet.
class GatewayTurnRecoveryCapability {
  static const protocolName = 'hermes-jsonrpc';
  static const protocolMajor = 2;
  static const capabilityVersion = 2;
  static const promptSubmitVersion = 2;
  static const executionRoute = 'single_process_in_process';
  static const sessionOpenMethod = 'session.open';
  static const reconcileMethod = 'turn.reconcile';
  static const interruptMethod = 'turn.interrupt';
  static const attachmentDetachMethod = 'attachment.detach@2';

  static const _coreMethods = <String>{
    sessionOpenMethod,
    reconcileMethod,
    interruptMethod,
  };
  static const _coreAppliesTo = <String>{
    sessionOpenMethod,
    'prompt.submit@2',
    reconcileMethod,
    interruptMethod,
  };

  final bool supported;
  final GatewayTurnCapabilityFailure failure;
  final bool attachmentsSupported;
  final int? eventRetentionSeconds;
  final int? turnRetentionSeconds;
  final int? maxEventBytes;
  final int? maxTurnBytes;
  final int? terminalEventReserveBytes;
  final int? maxPromptBytes;
  final int? reconcileMaxEvents;
  final int? reconcileMaxPageBytes;
  final int? maxAttachments;
  final int? maxFileAttachmentBytes;
  final int? maxImageAttachmentBytes;
  final int? maxPdfAttachmentBytes;
  final int? maxAttachmentRegistryBytes;

  const GatewayTurnRecoveryCapability._({
    required this.supported,
    required this.failure,
    this.attachmentsSupported = false,
    this.eventRetentionSeconds,
    this.turnRetentionSeconds,
    this.maxEventBytes,
    this.maxTurnBytes,
    this.terminalEventReserveBytes,
    this.maxPromptBytes,
    this.reconcileMaxEvents,
    this.reconcileMaxPageBytes,
    this.maxAttachments,
    this.maxFileAttachmentBytes,
    this.maxImageAttachmentBytes,
    this.maxPdfAttachmentBytes,
    this.maxAttachmentRegistryBytes,
  });

  const GatewayTurnRecoveryCapability.unsupported(
    GatewayTurnCapabilityFailure failure,
  ) : this._(supported: false, failure: failure);

  static GatewayTurnRecoveryCapability fromGatewayReadyFrame(
    Map<String, dynamic> frame,
  ) {
    final params = _stringMap(frame['params']);
    final readyCode = _gtcInt(
      () => rust_gtc
          .gtcReadyGate(
            methodEq: frame['method'] == 'event',
            hasParams: params != null,
            typeEq: params?['type'] == 'gateway.ready',
          )
          .toInt(),
      1,
    );
    if (readyCode != 0) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.notGatewayReady,
      );
    }
    final payload = _stringMap(params?['payload']);
    final protocol = _stringMap(payload?['protocol']);
    final protocolCode = _gtcInt(
      () => rust_gtc
          .gtcProtocolGate(
            hasProtocol: protocol != null,
            nameEq: protocol?['name'] == protocolName,
            major: _exactInt(protocol?['major']) ?? -1,
          )
          .toInt(),
      2,
    );
    if (protocolCode == 1) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.missingProtocol,
      );
    }
    if (protocolCode == 2) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.unsupportedProtocol,
      );
    }

    final capabilities = _stringMap(payload?['capabilities']);
    final recovery = _stringMap(capabilities?['turn_recovery']);
    final capabilityCode = _gtcInt(
      () => rust_gtc.gtcCapabilityGate(hasRecovery: recovery != null).toInt(),
      1,
    );
    if (capabilityCode != 0) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.missingCapability,
      );
    }
    return _fromRecoveryPayload(recovery!);
  }

  /// Validates the route-specific capability returned by `session.open`.
  ///
  /// The open result is authoritative for this runtime. It may disable the
  /// optional attachment route advertised by the generic ready frame, but it
  /// may not add that route or weaken any core recovery invariant.
  static GatewayTurnRecoveryCapability fromSessionOpenResult(
    Map<String, dynamic> result, {
    required GatewayTurnRecoveryCapability readyCapability,
  }) {
    final capabilities = _stringMap(result['capabilities']);
    final recovery = _stringMap(capabilities?['turn_recovery']);
    final openGate = _gtcInt(
      () => rust_gtc
          .gtcSessionOpenGate(
            readySupported: readyCapability.supported,
            hasRecovery: recovery != null,
          )
          .toInt(),
      2,
    );
    if (openGate == 1) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.unsupportedCapability,
      );
    }
    if (openGate == 2) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.missingCapability,
      );
    }
    final openCapability = _fromRecoveryPayload(recovery!);
    final openRejected = _gtcBool(
      () => rust_gtc.gtcOpenRejected(
        openSupported: openCapability.supported,
        readyAttach: readyCapability.attachmentsSupported,
        openAttach: openCapability.attachmentsSupported,
      ),
    );
    if (openRejected) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.unsupportedCapability,
      );
    }
    final attachmentsSupported = _gtcBool(
      () => rust_gtc.gtcAttachments(
        ready: readyCapability.attachmentsSupported,
        open: openCapability.attachmentsSupported,
      ),
    );
    return GatewayTurnRecoveryCapability._(
      supported: true,
      failure: GatewayTurnCapabilityFailure.none,
      attachmentsSupported: attachmentsSupported,
      eventRetentionSeconds: _minimumSupported(
        readyCapability.eventRetentionSeconds,
        openCapability.eventRetentionSeconds,
      ),
      turnRetentionSeconds: _minimumSupported(
        readyCapability.turnRetentionSeconds,
        openCapability.turnRetentionSeconds,
      ),
      maxEventBytes: _minimumSupported(
        readyCapability.maxEventBytes,
        openCapability.maxEventBytes,
      ),
      maxTurnBytes: _minimumSupported(
        readyCapability.maxTurnBytes,
        openCapability.maxTurnBytes,
      ),
      terminalEventReserveBytes: _minimumSupported(
        readyCapability.terminalEventReserveBytes,
        openCapability.terminalEventReserveBytes,
      ),
      maxPromptBytes: _minimumSupported(
        readyCapability.maxPromptBytes,
        openCapability.maxPromptBytes,
      ),
      reconcileMaxEvents: _minimumSupported(
        readyCapability.reconcileMaxEvents,
        openCapability.reconcileMaxEvents,
      ),
      reconcileMaxPageBytes: _minimumSupported(
        readyCapability.reconcileMaxPageBytes,
        openCapability.reconcileMaxPageBytes,
      ),
      maxAttachments: attachmentsSupported
          ? _minimumSupported(
              readyCapability.maxAttachments,
              openCapability.maxAttachments,
            )
          : null,
      maxFileAttachmentBytes: attachmentsSupported
          ? _minimumSupported(
              readyCapability.maxFileAttachmentBytes,
              openCapability.maxFileAttachmentBytes,
            )
          : null,
      maxImageAttachmentBytes: attachmentsSupported
          ? _minimumSupported(
              readyCapability.maxImageAttachmentBytes,
              openCapability.maxImageAttachmentBytes,
            )
          : null,
      maxPdfAttachmentBytes: attachmentsSupported
          ? _minimumSupported(
              readyCapability.maxPdfAttachmentBytes,
              openCapability.maxPdfAttachmentBytes,
            )
          : null,
      maxAttachmentRegistryBytes: attachmentsSupported
          ? _minimumSupported(
              readyCapability.maxAttachmentRegistryBytes,
              openCapability.maxAttachmentRegistryBytes,
            )
          : null,
    );
  }

  static GatewayTurnRecoveryCapability _fromRecoveryPayload(
    Map<String, dynamic> recovery,
  ) {
    final advertisedVersion = _positiveInt(recovery['version']);
    final advertisedPromptVersion = _positiveInt(
      recovery['prompt_submit_version'],
    );
    final versionGate = _gtcInt(
      () => rust_gtc
          .gtcVersionGate(
            hasVersion: advertisedVersion != null,
            version: advertisedVersion ?? 0,
            hasPrompt: advertisedPromptVersion != null,
            prompt: advertisedPromptVersion ?? 0,
          )
          .toInt(),
      2,
    );
    if (versionGate == 1) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.unsupportedCapability,
      );
    }
    if (versionGate == 2) {
      final normalized = <String, dynamic>{
        ...recovery,
        'version': capabilityVersion,
        'prompt_submit_version': promptSubmitVersion,
      };
      final shape = _fromRecoveryPayload(normalized);
      final shapeCode = _gtcSigned(
        () => rust_gtc.gtcVersionShape(shapeSupported: shape.supported).toInt(),
        -1,
        5,
      );
      if (shapeCode != -1 && shapeCode != 5) {
        throw GatewayTurnContractPlanError(
          'gateway_turn_contract plan decline/out-of-range: $shapeCode ({-1, 5})',
        );
      }
      return shapeCode == 5
          ? const GatewayTurnRecoveryCapability.unsupported(
              GatewayTurnCapabilityFailure.unsupportedCapabilityVersion,
            )
          : shape;
    }
    final routeOk = _gtcBool(
      () => rust_gtc.gtcRouteOk(
        routeEq: recovery['execution_route'] == executionRoute,
        mobileFmtEq:
            recovery['mobile_session_id_format'] == 'canonical_lowercase_uuid',
        clientFmtEq:
            recovery['client_turn_id_format'] == 'canonical_lowercase_uuid',
      ),
    );
    if (!routeOk) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.unsupportedCapability,
      );
    }
    final shadowOk = _gtcBool(
      () => rust_gtc.gtcShadowOk(isFalse: recovery['shadow_only'] == false),
    );
    if (!shadowOk) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.unsafeShadowCapability,
      );
    }
    final resubmitOk = _gtcBool(
      () => rust_gtc.gtcResubmitOk(
        isFalse: recovery['automatic_resubmit'] == false,
      ),
    );
    if (!resubmitOk) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.automaticResubmitNotDisabled,
      );
    }

    final methods = _strictStringSet(recovery['methods']);
    final appliesTo = _strictStringSet(recovery['applies_to']);
    final attachmentsSupported =
        methods?.contains(attachmentDetachMethod) ?? false;
    final expectedMethods = <String>{
      ..._coreMethods,
      if (attachmentsSupported) attachmentDetachMethod,
    };
    final expectedAppliesTo = <String>{
      ..._coreAppliesTo,
      if (attachmentsSupported) attachmentDetachMethod,
    };
    final methodsOk = _gtcBool(
      () => rust_gtc.gtcMethodsOk(
        hasMethods: methods != null,
        hasApplies: appliesTo != null,
        methodsEq: methods != null && _setEquals(methods, expectedMethods),
        appliesEq:
            appliesTo != null && _setEquals(appliesTo, expectedAppliesTo),
      ),
    );
    if (!methodsOk) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.unsupportedCapability,
      );
    }

    final eventRetention = _positiveInt(recovery['event_retention_seconds']);
    final turnRetention = _positiveInt(recovery['turn_retention_seconds']);
    final retentionInvalid = _gtcBool(
      () => rust_gtc.gtcRetentionInvalid(
        hasEvent: eventRetention != null,
        event: eventRetention ?? 0,
        hasTurn: turnRetention != null,
        turn: turnRetention ?? 0,
      ),
    );
    if (retentionInvalid) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.invalidRetention,
      );
    }

    final maxEventBytes = _positiveInt(recovery['max_event_bytes']);
    final maxTurnBytes = _positiveInt(recovery['max_turn_bytes']);
    final terminalReserve = _positiveInt(
      recovery['terminal_event_reserve_bytes'],
    );
    final maxPromptBytes = _positiveInt(recovery['max_prompt_bytes']);
    final reconcileMaxEvents = _positiveInt(recovery['reconcile_max_events']);
    final reconcileMaxPageBytes = _positiveInt(
      recovery['reconcile_max_page_bytes'],
    );
    final limitsInvalid = _gtcBool(
      () => rust_gtc.gtcLimitsInvalid(
        hasEvent: maxEventBytes != null,
        event: maxEventBytes ?? 0,
        hasTurn: maxTurnBytes != null,
        hasReserve: terminalReserve != null,
        reserve: terminalReserve ?? 0,
        hasPrompt: maxPromptBytes != null,
        hasReconcileEvents: reconcileMaxEvents != null,
        hasPage: reconcileMaxPageBytes != null,
        page: reconcileMaxPageBytes ?? 0,
      ),
    );
    if (limitsInvalid) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.invalidLimits,
      );
    }
    final maxAttachments = _positiveInt(recovery['max_attachments']);
    final maxFileAttachmentBytes = _positiveInt(
      recovery['max_file_attachment_bytes'],
    );
    final maxImageAttachmentBytes = _positiveInt(
      recovery['max_image_attachment_bytes'],
    );
    final maxPdfAttachmentBytes = _positiveInt(
      recovery['max_pdf_attachment_bytes'],
    );
    final maxAttachmentRegistryBytes = _positiveInt(
      recovery['max_attachment_registry_bytes'],
    );
    final attachmentLimitsInvalid = _gtcBool(
      () => rust_gtc.gtcAttachmentLimitsInvalid(
        attach: attachmentsSupported,
        hasMax: maxAttachments != null,
        hasFile: maxFileAttachmentBytes != null,
        hasImage: maxImageAttachmentBytes != null,
        hasPdf: maxPdfAttachmentBytes != null,
        hasRegistry: maxAttachmentRegistryBytes != null,
      ),
    );
    if (attachmentLimitsInvalid) {
      return const GatewayTurnRecoveryCapability.unsupported(
        GatewayTurnCapabilityFailure.invalidLimits,
      );
    }

    return GatewayTurnRecoveryCapability._(
      supported: true,
      failure: GatewayTurnCapabilityFailure.none,
      attachmentsSupported: attachmentsSupported,
      eventRetentionSeconds: eventRetention,
      turnRetentionSeconds: turnRetention,
      maxEventBytes: maxEventBytes,
      maxTurnBytes: maxTurnBytes,
      terminalEventReserveBytes: terminalReserve,
      maxPromptBytes: maxPromptBytes,
      reconcileMaxEvents: reconcileMaxEvents,
      reconcileMaxPageBytes: reconcileMaxPageBytes,
      maxAttachments: attachmentsSupported ? maxAttachments : null,
      maxFileAttachmentBytes: attachmentsSupported
          ? maxFileAttachmentBytes
          : null,
      maxImageAttachmentBytes: attachmentsSupported
          ? maxImageAttachmentBytes
          : null,
      maxPdfAttachmentBytes: attachmentsSupported
          ? maxPdfAttachmentBytes
          : null,
      maxAttachmentRegistryBytes: attachmentsSupported
          ? maxAttachmentRegistryBytes
          : null,
    );
  }
}

class GatewaySessionBinding {
  final String runtimeSessionId;
  final String storedSessionId;
  final String mobileSessionId;
  final int bindingVersion;
  final GatewayTurnRecoveryCapability capability;

  const GatewaySessionBinding({
    required this.runtimeSessionId,
    required this.storedSessionId,
    required this.mobileSessionId,
    required this.bindingVersion,
    required this.capability,
  });

  static GatewaySessionBinding? fromWire(
    Map<String, dynamic> value, {
    required GatewayTurnRecoveryCapability readyCapability,
    required String expectedMobileSessionId,
    String? expectedStoredSessionId,
    int? minimumBindingVersion,
  }) {
    final bindingFlags = _gtcBool(
      () => rust_gtc.gtcBindingFlags(
        recoveryTrue: value['turn_recovery'] == true,
        resubmitFalse: value['automatic_resubmit'] == false,
      ),
    );
    if (!bindingFlags) {
      return null;
    }
    final runtimeSessionId = _requiredWireString(value['runtime_session_id']);
    final storedSessionId = _requiredWireString(value['stored_session_id']);
    final mobileSessionId = _canonicalUuid(value['mobile_session_id']);
    final bindingVersion = _positiveInt(value['binding_version']);
    final capability = GatewayTurnRecoveryCapability.fromSessionOpenResult(
      value,
      readyCapability: readyCapability,
    );
    final canonicalExpectedMobileSessionId = _canonicalUuid(
      expectedMobileSessionId,
    );
    final validExpectedStoredSessionId = expectedStoredSessionId == null
        ? null
        : _requiredWireString(expectedStoredSessionId);
    final bindingValid = _gtcBool(
      () => rust_gtc.gtcBindingValid(
        hasRuntime: runtimeSessionId != null,
        hasStored: storedSessionId != null,
        hasMobile: mobileSessionId != null,
        hasExpectedMobile: canonicalExpectedMobileSessionId != null,
        mobileEq: mobileSessionId == canonicalExpectedMobileSessionId,
        hasExpectedStored: expectedStoredSessionId != null,
        expectedStoredValid: validExpectedStoredSessionId != null,
        storedEq: storedSessionId == validExpectedStoredSessionId,
        hasVersion: bindingVersion != null,
        hasMinimum: minimumBindingVersion != null,
        minimum: minimumBindingVersion ?? 0,
        version: bindingVersion ?? 0,
        capabilitySupported: capability.supported,
      ),
    );
    if (!bindingValid) {
      return null;
    }
    return GatewaySessionBinding(
      runtimeSessionId: runtimeSessionId!,
      storedSessionId: storedSessionId!,
      mobileSessionId: mobileSessionId!,
      bindingVersion: bindingVersion!,
      capability: capability,
    );
  }
}

int _minimumSupported(int? left, int? right) {
  if (left == null || right == null) {
    throw StateError('Supported recovery capability is incomplete.');
  }
  final l = left;
  final r = right;
  return _gtcSigned(
    () => rust_gtc
        .gtcMinimum(hasLeft: true, left: l, hasRight: true, right: r)
        .toInt(),
    1,
    l < r ? l : r,
  );
}

class GatewayTurnAck {
  final String clientTurnId;
  final String turnId;
  final GatewayRecoveryTurnStatus status;
  final int lastSeq;
  final bool created;

  const GatewayTurnAck({
    required this.clientTurnId,
    required this.turnId,
    required this.status,
    required this.lastSeq,
    required this.created,
  });

  static GatewayTurnAck? fromWire(Map<String, dynamic> value) {
    final ackFlags = _gtcBool(
      () => rust_gtc.gtcAckFlags(
        acceptedTrue: value['accepted'] == true,
        resubmitFalse: value['automatic_resubmit'] == false,
      ),
    );
    if (!ackFlags) {
      return null;
    }
    final clientTurnId = _canonicalUuid(value['client_turn_id']);
    final turnId = _requiredWireString(value['turn_id']);
    final status = GatewayRecoveryTurnStatus.fromWire(value['status']);
    final lastSeq = _nonNegativeInt(value['last_seq']);
    final created = value['created'];
    final ackValid = _gtcBool(
      () => rust_gtc.gtcAckValid(
        hasClient: clientTurnId != null,
        hasTurn: turnId != null,
        hasStatus: status != null,
        hasSeq: lastSeq != null,
        createdIsBool: created is bool,
      ),
    );
    if (!ackValid) {
      return null;
    }
    return GatewayTurnAck(
      clientTurnId: clientTurnId!,
      turnId: turnId!,
      status: status!,
      lastSeq: lastSeq!,
      created: created as bool,
    );
  }
}

class GatewayTurnEvent {
  static const allowedTypes = <String>{
    'message.start',
    'message.delta',
    'message.complete',
    'turn.status',
  };

  final String turnId;
  final int seq;
  final String messageId;
  final String type;
  final Map<String, dynamic> payload;

  const GatewayTurnEvent({
    required this.turnId,
    required this.seq,
    required this.messageId,
    required this.type,
    required this.payload,
  });

  static GatewayTurnEvent? fromWire(Map<String, dynamic> value) {
    final turnId = _requiredWireString(value['turn_id']);
    final messageId = _requiredWireString(value['message_id']);
    final type = _requiredWireString(value['type']);
    final seq = _positiveInt(value['seq']);
    final payload = _stringMap(value['payload']);
    final eventValid = _gtcBool(
      () => rust_gtc.gtcEventValid(
        hasTurn: turnId != null,
        hasMessage: messageId != null,
        hasType: type != null,
        typeAllowed: type != null && allowedTypes.contains(type),
        hasSeq: seq != null,
        hasPayload: payload != null,
        payloadValid:
            type != null &&
            payload != null &&
            _validEventPayload(type, payload),
      ),
    );
    if (!eventValid) {
      return null;
    }
    return GatewayTurnEvent(
      turnId: turnId!,
      seq: seq!,
      messageId: messageId!,
      type: type!,
      payload: Map<String, dynamic>.unmodifiable(payload!),
    );
  }

  bool sameWireEvent(GatewayTurnEvent other) {
    return turnId == other.turnId &&
        seq == other.seq &&
        messageId == other.messageId &&
        type == other.type &&
        _deepEquals(payload, other.payload);
  }
}

bool _validEventPayload(String type, Map<String, dynamic> payload) {
  final status = GatewayRecoveryTurnStatus.fromWire(payload['status']);
  final typeCode = switch (type) {
    'message.start' => 0,
    'message.delta' => 1,
    'message.complete' => 2,
    'turn.status' => 3,
    _ => -1,
  };
  return _gtcBool(
    () => rust_gtc.gtcPayloadValid(
      typeCode: typeCode,
      len: payload.length,
      textIsString: payload['text'] is String,
      hasStatus: status != null,
      statusTerminal: status?.isTerminal == true,
    ),
  );
}

class GatewayTurnSnapshotAssistant {
  final String messageId;
  final String text;
  final bool complete;

  const GatewayTurnSnapshotAssistant({
    required this.messageId,
    required this.text,
    required this.complete,
  });
}

class GatewayTurnPendingInput {
  static const allowedKinds = <String>{'approval', 'clarify', 'secret', 'sudo'};

  final String requestId;
  final String kind;
  final num createdAt;
  final num expiresAt;

  const GatewayTurnPendingInput({
    required this.requestId,
    required this.kind,
    required this.createdAt,
    required this.expiresAt,
  });

  static GatewayTurnPendingInput? fromWire(Object? raw) {
    final value = _stringMap(raw);
    if (value == null) return null;
    final requestId = _requiredWireString(value['request_id']);
    final kind = _requiredWireString(value['kind']);
    final createdAt = value['created_at'];
    final expiresAt = value['expires_at'];
    final pendingValid = _gtcBool(
      () => rust_gtc.gtcPendingValid(
        hasRequest: requestId != null,
        hasKind: kind != null,
        kindAllowed: kind != null && allowedKinds.contains(kind),
        createdIsNum: createdAt is num,
        expiresIsNum: expiresAt is num,
        expiresAfter:
            createdAt is num && expiresAt is num && expiresAt > createdAt,
      ),
    );
    if (!pendingValid) {
      return null;
    }
    return GatewayTurnPendingInput(
      requestId: requestId!,
      kind: kind!,
      createdAt: createdAt as num,
      expiresAt: expiresAt as num,
    );
  }
}

class GatewayTurnSnapshot {
  final String turnId;
  final String clientTurnId;
  final GatewayRecoveryTurnStatus status;
  final int lastSeq;
  final GatewayTurnSnapshotAssistant assistant;
  final String attachmentManifestDigest;
  final int finalMessageRef;
  final GatewayTurnPendingInput? pendingInput;

  const GatewayTurnSnapshot({
    required this.turnId,
    required this.clientTurnId,
    required this.status,
    required this.lastSeq,
    required this.assistant,
    required this.attachmentManifestDigest,
    required this.finalMessageRef,
    this.pendingInput,
  });

  static GatewayTurnSnapshot? fromWire(Map<String, dynamic> value) {
    final turnId = _requiredWireString(value['turn_id']);
    final clientTurnId = _canonicalUuid(value['client_turn_id']);
    final status = GatewayRecoveryTurnStatus.fromWire(value['status']);
    final lastSeq = _nonNegativeInt(value['last_seq']);
    final assistantRaw = _stringMap(value['assistant']);
    final assistantMessageId = _requiredWireString(assistantRaw?['message_id']);
    final assistantText = assistantRaw?['text'];
    final assistantComplete = assistantRaw?['complete'];
    final digest = _lowerHexDigest(value['attachment_manifest_digest']);
    final finalMessageRef = _positiveInt(value['final_message_ref']);
    final hasPendingInput = value.containsKey('pending_input');
    final pendingInput = hasPendingInput
        ? GatewayTurnPendingInput.fromWire(value['pending_input'])
        : null;
    final snapshotValid = _gtcBool(
      () => rust_gtc.gtcSnapshotValid(
        hasTurn: turnId != null,
        hasClient: clientTurnId != null,
        hasStatus: status != null,
        statusTerminal: status?.isTerminal == true,
        hasSeq: lastSeq != null,
        hasAssistantId: assistantMessageId != null,
        textIsString: assistantText is String,
        completeTrue: assistantComplete == true,
        hasDigest: digest != null,
        hasFinalRef: finalMessageRef != null,
        hasPendingKey: hasPendingInput,
        pendingValid: pendingInput != null,
      ),
    );
    if (!snapshotValid) {
      return null;
    }
    return GatewayTurnSnapshot(
      turnId: turnId!,
      clientTurnId: clientTurnId!,
      status: status!,
      lastSeq: lastSeq!,
      assistant: GatewayTurnSnapshotAssistant(
        messageId: assistantMessageId!,
        text: assistantText as String,
        complete: true,
      ),
      attachmentManifestDigest: digest!,
      finalMessageRef: finalMessageRef!,
      pendingInput: pendingInput,
    );
  }
}

enum GatewayTurnReconcileMode { events, snapshot }

class GatewayTurnReconcilePage {
  final GatewayTurnReconcileMode mode;
  final String turnId;
  final GatewayRecoveryTurnStatus status;
  final int earliestSeq;
  final int lastSeq;
  final int nextAfterSeq;
  final bool hasMore;
  final List<GatewayTurnEvent> events;
  final GatewayTurnSnapshot? snapshot;

  const GatewayTurnReconcilePage._({
    required this.mode,
    required this.turnId,
    required this.status,
    required this.earliestSeq,
    required this.lastSeq,
    required this.nextAfterSeq,
    required this.hasMore,
    required this.events,
    required this.snapshot,
  });

  static GatewayTurnReconcilePage? fromWire(
    Map<String, dynamic> value, {
    required int expectedAfterSeq,
    String? expectedTurnId,
    String? expectedClientTurnId,
  }) {
    final reconcilePre = _gtcBool(
      () => rust_gtc.gtcReconcilePre(
        expectedAfter: expectedAfterSeq,
        resubmitFalse: value['automatic_resubmit'] == false,
      ),
    );
    if (!reconcilePre) {
      return null;
    }
    final mode = value['mode'];
    final earliestSeq = _positiveInt(value['earliest_seq']);
    final lastSeq = _nonNegativeInt(value['last_seq']);
    final nextAfterSeq = _nonNegativeInt(value['next_after_seq']);
    final hasMore = value['has_more'];
    final seqValid = _gtcBool(
      () => rust_gtc.gtcReconcileSeqValid(
        hasEarliest: earliestSeq != null,
        hasLast: lastSeq != null,
        last: lastSeq ?? 0,
        hasNext: nextAfterSeq != null,
        next: nextAfterSeq ?? 0,
        hasMoreIsBool: hasMore is bool,
        expectedAfter: expectedAfterSeq,
      ),
    );
    if (!seqValid) {
      return null;
    }

    if (mode == 'snapshot') {
      final snapshotRaw = _stringMap(value['snapshot']);
      final snapshot = snapshotRaw == null
          ? null
          : GatewayTurnSnapshot.fromWire(snapshotRaw);
      final snapshotPageValid = _gtcBool(
        () => rust_gtc.gtcSnapshotPageValid(
          hasSnapshot: snapshot != null,
          hasMore: hasMore == true,
          snapshotLast: snapshot?.lastSeq ?? -1,
          last: lastSeq!,
          next: nextAfterSeq!,
          hasExpectedTurn: expectedTurnId != null,
          turnEq: snapshot?.turnId == expectedTurnId,
          hasExpectedClient: expectedClientTurnId != null,
          clientEq: snapshot?.clientTurnId == expectedClientTurnId,
        ),
      );
      if (!snapshotPageValid) {
        return null;
      }
      return GatewayTurnReconcilePage._(
        mode: GatewayTurnReconcileMode.snapshot,
        turnId: snapshot!.turnId,
        status: snapshot.status,
        earliestSeq: earliestSeq!,
        lastSeq: lastSeq!,
        nextAfterSeq: nextAfterSeq!,
        hasMore: false,
        events: const [],
        snapshot: snapshot,
      );
    }

    if (mode != 'events') return null;
    final turnId = _requiredWireString(value['turn_id']);
    final status = GatewayRecoveryTurnStatus.fromWire(value['status']);
    final rawEvents = value['events'];
    final eventsGate = _gtcBool(
      () => rust_gtc.gtcEventsGate(
        hasTurn: turnId != null,
        hasStatus: status != null,
        rawIsList: rawEvents is List,
        hasExpectedTurn: expectedTurnId != null,
        turnEq: turnId == expectedTurnId,
        expectedAfter: expectedAfterSeq,
        earliest: earliestSeq!,
      ),
    );
    if (!eventsGate) {
      return null;
    }
    final events = <GatewayTurnEvent>[];
    var expectedSeq = expectedAfterSeq + 1;
    for (final rawEvent in rawEvents as List) {
      final eventMap = _stringMap(rawEvent);
      final event = eventMap == null
          ? null
          : GatewayTurnEvent.fromWire(eventMap);
      final seqOk = _gtcBool(
        () => rust_gtc.gtcEventSeqOk(
          hasEvent: event != null,
          turnEq: event?.turnId == turnId,
          seq: event?.seq ?? -1,
          expectedSeq: expectedSeq,
        ),
      );
      if (!seqOk) {
        return null;
      }
      events.add(event!);
      expectedSeq += 1;
    }
    final appliedCursor = _gtcSigned(
      () => rust_gtc
          .gtcAppliedCursor(
            eventsEmpty: events.isEmpty,
            expectedAfter: expectedAfterSeq,
            lastSeq: events.isEmpty ? 0 : events.last.seq,
          )
          .toInt(),
      expectedAfterSeq,
      expectedAfterSeq + events.length,
    );
    final eventsFinal = _gtcBool(
      () => rust_gtc.gtcEventsFinal(
        next: nextAfterSeq!,
        applied: appliedCursor,
        hasMore: hasMore == true,
        last: lastSeq!,
        eventsEmpty: events.isEmpty,
        expectedAfter: expectedAfterSeq,
      ),
    );
    if (!eventsFinal) {
      return null;
    }
    return GatewayTurnReconcilePage._(
      mode: GatewayTurnReconcileMode.events,
      turnId: turnId!,
      status: status!,
      earliestSeq: earliestSeq!,
      lastSeq: lastSeq!,
      nextAfterSeq: nextAfterSeq!,
      hasMore: hasMore as bool,
      events: List<GatewayTurnEvent>.unmodifiable(events),
      snapshot: null,
    );
  }
}

Map<String, dynamic>? _stringMap(Object? value) {
  if (value is! Map) return null;
  try {
    return Map<String, dynamic>.from(value);
  } on TypeError {
    return null;
  }
}

Set<String>? _strictStringSet(Object? value) {
  final isList = value is List;
  final anyNonString = isList && value.any((item) => item is! String);
  final strings = isList && !anyNonString
      ? value.cast<String>()
      : const <String>[];
  final result = strings.toSet();
  final ok = _gtcBool(
    () => rust_gtc.gtcStrictSetOk(
      isList: isList,
      anyNonString: anyNonString,
      len: strings.length,
      setLen: result.length,
    ),
  );
  return ok ? result : null;
}

bool _setEquals(Set<String> left, Set<String> right) => _gtcBool(
  () => rust_gtc.gtcSetEquals(
    lenEq: left.length == right.length,
    containsAll: left.containsAll(right),
  ),
);

int? _exactInt(Object? value) => value is int && value is! bool ? value : null;

int? _positiveInt(Object? value) {
  final parsed = _exactInt(value);
  final ok = _gtcBool(
    () => rust_gtc.gtcPositive(hasExact: parsed != null, value: parsed ?? 0),
  );
  return ok ? parsed : null;
}

int? _nonNegativeInt(Object? value) {
  final parsed = _exactInt(value);
  final ok = _gtcBool(
    () => rust_gtc.gtcNonNegative(hasExact: parsed != null, value: parsed ?? 0),
  );
  return ok ? parsed : null;
}

String? _requiredWireString(Object? value) {
  final ok = _gtcBool(
    () => rust_gtc.gtcRequiredStringOk(
      isString: value is String,
      empty: value is String && value.isEmpty,
      trimEq: value is String && value.trim() == value,
      utf16Len: value is String ? value.length : 0,
      controlCount: value is String
          ? value.codeUnits.where((unit) => unit < 32).length
          : 0,
    ),
  );
  return ok ? value as String : null;
}

String? _canonicalUuid(Object? value) {
  final candidate = _requiredWireString(value);
  final regexMatch =
      candidate != null &&
      RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      ).hasMatch(candidate);
  final ok = _gtcBool(
    () => rust_gtc.gtcUuidOk(
      hasCandidate: candidate != null,
      regexMatch: regexMatch,
      isZero: candidate == '00000000-0000-0000-0000-000000000000',
    ),
  );
  return ok ? candidate : null;
}

String? _lowerHexDigest(Object? value) {
  final ok = _gtcBool(
    () => rust_gtc.gtcDigestOk(
      isString: value is String,
      regexMatch: value is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(value),
    ),
  );
  return ok ? value as String : null;
}

bool _deepEquals(Object? left, Object? right) {
  final kind = _gtcInt(
    () => rust_gtc
        .gtcDeepKind(
          identical: identical(left, right),
          bothMaps: left is Map && right is Map,
          bothLists: left is List && right is List,
        )
        .toInt(),
    3,
  );
  if (kind == 0) return true;
  if (kind == 1 && left is Map && right is Map) {
    final lenOk = _gtcBool(
      () => rust_gtc.gtcDeepMapLenOk(
        leftLen: left.length,
        rightLen: right.length,
      ),
    );
    if (!lenOk) return false;
    for (final entry in left.entries) {
      if (!right.containsKey(entry.key) ||
          !_deepEquals(entry.value, right[entry.key])) {
        return false;
      }
    }
    return true;
  }
  if (kind == 2 && left is List && right is List) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index += 1) {
      if (!_deepEquals(left[index], right[index])) return false;
    }
    return true;
  }
  return left == right;
}
