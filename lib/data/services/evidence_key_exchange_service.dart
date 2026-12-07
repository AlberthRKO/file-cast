import 'package:file_cast/core/errors/either.dart';
import 'package:file_cast/core/network/http.dart';
import 'package:file_cast/data/models/error_model.dart';
import 'package:file_cast/data/services/evidence_crypto_service.dart';
import 'package:file_cast/data/services/remote_request_exception.dart';

/// Registra la clave pública del dispositivo y prepara una única clave
/// simétrica por requisa. Cada evidencia solo envuelve su DEK con esa clave,
/// por lo que el costo de subir no crece con la cantidad de dispositivos.
class EvidenceKeyExchangeService {
  EvidenceKeyExchangeService({
    required Http http,
    required EvidenceCryptoService crypto,
  }) : _http = http,
       _crypto = crypto;

  final Http _http;
  final EvidenceCryptoService _crypto;
  final Set<String> _registeredForRequisitions = <String>{};
  final Set<String> _requisitionsWithoutPersistentKeyCache = <String>{};
  final Map<String, RequisitionKeyEnvelope> _keysByRequisition =
      <String, RequisitionKeyEnvelope>{};
  final Map<String, Future<RequisitionKeyEnvelope>> _keyRequests =
      <String, Future<RequisitionKeyEnvelope>>{};
  String? _sessionActorId;
  int _sessionEpoch = 0;

  void updateSessionScope(String? actorId) {
    if (_sessionActorId == actorId) return;
    _sessionActorId = actorId;
    _sessionEpoch++;
    _registeredForRequisitions.clear();
    _requisitionsWithoutPersistentKeyCache.clear();
    _keysByRequisition.clear();
    _keyRequests.clear();
    _crypto.clearSessionMemory();
  }

  Future<String> get deviceId => _crypto.encryptionDeviceId;

  Future<void> setPersistentKeyCacheAllowed(
    String requisitionId,
    bool allowed,
  ) async {
    final cacheKey = await _cacheKey(requisitionId);
    if (allowed) {
      _requisitionsWithoutPersistentKeyCache.remove(cacheKey);
      return;
    }
    // Solo purgar al cambiar de política. Una recarga del detalle no debe
    // borrar la RK temporal mientras se prepara una vista previa.
    if (!_requisitionsWithoutPersistentKeyCache.add(cacheKey)) return;
    _keysByRequisition.remove(cacheKey);
    _registeredForRequisitions.remove(cacheKey);
    await _crypto.forgetRequisitionKey(requisitionId);
  }

  Future<void> forgetRequisition(String requisitionId) async {
    final suffix = ':$requisitionId';
    _keysByRequisition.removeWhere((key, _) => key.endsWith(suffix));
    _keyRequests.removeWhere((key, _) => key.endsWith(suffix));
    _registeredForRequisitions.removeWhere((key) => key.endsWith(suffix));
    _requisitionsWithoutPersistentKeyCache.add(await _cacheKey(requisitionId));
    await _crypto.forgetRequisitionKey(requisitionId);
  }

  Future<void> ensureRegistered(
    String requisitionId, {
    String? administrativeReason,
  }) async {
    final sessionEpoch = _sessionEpoch;
    final cacheKey = await _cacheKey(requisitionId);
    if (_registeredForRequisitions.contains(cacheKey)) return;
    final deviceId = await _crypto.encryptionDeviceId;
    final result = await _http.request<dynamic>(
      '/api/v1/requisitions/$requisitionId/encryption/devices',
      method: HttpMethod.post,
      body: {
        'deviceId': deviceId,
        'platform': 'FLUTTER',
        'encryptionPublicKey': await _crypto.encryptionPublicKey(),
        'encryptionKeyAlgorithm': EvidenceCryptoService.deviceKeyAlgorithm,
        'encryptionKeyVersion': EvidenceCryptoService.formatVersion,
        if (administrativeReason != null)
          'administrativeReason': administrativeReason,
      },
      onSucces: (body) => body,
    );
    _successBody(result, 'No se pudo registrar el dispositivo de cifrado.');
    if (sessionEpoch != _sessionEpoch) {
      throw StateError('La sesión cambió durante el registro del dispositivo.');
    }
    _registeredForRequisitions.add(cacheKey);
  }

  Future<RequisitionKeyEnvelope> requisitionKey(
    String requisitionId, {
    String? administrativeReason,
  }) async {
    final cacheKey = await _cacheKey(requisitionId);
    if (administrativeReason != null) {
      // Cada apertura administrativa debe pasar por la ruta auditada, incluso
      // si una envoltura anterior permanece en memoria.
      return _loadRequisitionKey(
        requisitionId,
        cacheKey: cacheKey,
        administrativeReason: administrativeReason,
      );
    }
    final cached = _keysByRequisition[cacheKey];
    if (cached != null) return cached;
    final inFlight = _keyRequests[cacheKey];
    if (inFlight != null) return inFlight;
    final request = _loadRequisitionKey(
      requisitionId,
      cacheKey: cacheKey,
      administrativeReason: administrativeReason,
    );
    _keyRequests[cacheKey] = request;
    try {
      return await request;
    } finally {
      if (identical(_keyRequests[cacheKey], request)) {
        _keyRequests.remove(cacheKey);
      }
    }
  }

  Future<RequisitionKeyEnvelope> _loadRequisitionKey(
    String requisitionId, {
    required String cacheKey,
    String? administrativeReason,
  }) async {
    final sessionEpoch = _sessionEpoch;
    await ensureRegistered(
      requisitionId,
      administrativeReason: administrativeReason,
    );
    final deviceId = await _crypto.encryptionDeviceId;
    final result = administrativeReason == null
        ? await _http.request<dynamic>(
            '/api/v1/requisitions/$requisitionId/encryption/requisition-key',
            queryParameters: {'deviceId': deviceId},
            onSucces: (body) => body,
          )
        : await _http.request<dynamic>(
            '/api/v1/requisitions/$requisitionId/encryption/requisition-key/access',
            method: HttpMethod.post,
            body: {
              'deviceId': deviceId,
              'reason': administrativeReason,
            },
            onSucces: (body) => body,
          );
    final response = _successBody(
      result,
      'No se pudo obtener la clave de la requisa.',
    );
    final envelope = RequisitionKeyEnvelope.fromMap(_responseData(response));
    if (envelope.recipientId != deviceId) {
      throw const FormatException(
        'La clave de requisa no corresponde al dispositivo actual.',
      );
    }
    if (sessionEpoch != _sessionEpoch) {
      throw StateError('La sesión cambió durante la consulta de la clave.');
    }
    if (administrativeReason == null) {
      await _crypto.cacheRequisitionKey(
        requisitionId: requisitionId,
        keyId: envelope.keyId,
        keyVersion: envelope.keyVersion,
        wrappedKey: envelope.wrappedKey,
        persist: !_requisitionsWithoutPersistentKeyCache.contains(cacheKey),
      );
      if (sessionEpoch != _sessionEpoch) {
        _crypto.clearSessionMemory();
        throw StateError(
          'La sesión cambió durante la preparación de la clave.',
        );
      }
      if (!_requisitionsWithoutPersistentKeyCache.contains(cacheKey)) {
        _keysByRequisition[cacheKey] = envelope;
      }
    }
    return envelope;
  }

  Future<EvidenceKeyEnvelope?> getEnvelope({
    required String requisitionId,
    required String evidenceId,
    String? administrativeReason,
  }) async {
    final requisitionEnvelope = await requisitionKey(
      requisitionId,
      administrativeReason: administrativeReason,
    );
    final deviceId = await _crypto.encryptionDeviceId;
    final result = administrativeReason == null
        ? await _http.request<dynamic>(
            '/api/v1/requisitions/$requisitionId/evidences/$evidenceId/key-envelope',
            queryParameters: {'deviceId': deviceId},
            onSucces: (body) => body,
          )
        : await _http.request<dynamic>(
            '/api/v1/requisitions/$requisitionId/evidences/$evidenceId/key-envelope/access',
            method: HttpMethod.post,
            body: {
              'deviceId': deviceId,
              'reason': administrativeReason,
            },
            onSucces: (body) => body,
          );
    final response = _successBody(
      result,
      'No se pudo obtener la clave de la evidencia.',
    );
    final data = _responseData(response);
    if (data.isEmpty) return null;
    final envelope = EvidenceKeyEnvelope.fromMap(data);
    if (envelope.requisitionKeyId != requisitionEnvelope.keyId ||
        envelope.requisitionKeyVersion != requisitionEnvelope.keyVersion) {
      throw StateError(
        'La evidencia usa una versión de clave de requisa no disponible.',
      );
    }
    if (administrativeReason == null) return envelope;
    return EvidenceKeyEnvelope(
      requisitionKeyId: envelope.requisitionKeyId,
      requisitionKeyVersion: envelope.requisitionKeyVersion,
      wrapAlgorithm: envelope.wrapAlgorithm,
      wrappedKey: envelope.wrappedKey,
      wrappedRequisitionKey: requisitionEnvelope.wrappedKey,
    );
  }

  Object? _successBody(Either<ErrorModel, dynamic> result, String message) {
    return switch (result) {
      Left(leftValue: final error) => throw RemoteRequestException(
        message: error.message ?? message,
        statusCode: error.status,
      ),
      Right(rightValue: final body) => body,
      Either() => throw StateError(message),
    };
  }

  Map<String, dynamic> _responseData(Object? body) {
    final response = _asMap(_asMap(body)['response']);
    return _asMap(response['data']);
  }

  Map<String, dynamic> _asMap(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  Future<String> _cacheKey(String requisitionId) async =>
      '${await _crypto.encryptionDeviceId}:$requisitionId';
}

final class RequisitionKeyEnvelope {
  const RequisitionKeyEnvelope({
    required this.keyId,
    required this.keyVersion,
    required this.algorithm,
    required this.recipientId,
    required this.wrappedKey,
  });

  final String keyId;
  final int keyVersion;
  final String algorithm;
  final String recipientId;
  final String wrappedKey;

  factory RequisitionKeyEnvelope.fromMap(Map value) {
    final keyId = value['requisitionKeyId']?.toString() ?? '';
    final keyVersion =
        int.tryParse(value['requisitionKeyVersion']?.toString() ?? '') ?? 0;
    final algorithm = value['requisitionKeyAlgorithm']?.toString() ?? '';
    final recipientType = value['recipientType']?.toString() ?? '';
    final recipientId = value['recipientId']?.toString() ?? '';
    final wrapAlgorithm = value['wrapAlgorithm']?.toString() ?? '';
    final wrappedKey = value['wrappedKey']?.toString() ?? '';
    if (keyId.isEmpty ||
        keyVersion <= 0 ||
        algorithm != EvidenceCryptoService.requisitionKeyAlgorithm ||
        recipientType != 'DEVICE' ||
        recipientId.isEmpty ||
        wrapAlgorithm != EvidenceCryptoService.deviceKeyAlgorithm ||
        wrappedKey.isEmpty) {
      throw const FormatException(
        'La API devolvió una clave de requisa incompleta.',
      );
    }
    return RequisitionKeyEnvelope(
      keyId: keyId,
      keyVersion: keyVersion,
      algorithm: algorithm,
      recipientId: recipientId,
      wrappedKey: wrappedKey,
    );
  }
}

final class EvidenceKeyEnvelope {
  const EvidenceKeyEnvelope({
    required this.requisitionKeyId,
    required this.requisitionKeyVersion,
    required this.wrapAlgorithm,
    required this.wrappedKey,
    this.wrappedRequisitionKey,
  });

  final String requisitionKeyId;
  final int requisitionKeyVersion;
  final String wrapAlgorithm;
  final String wrappedKey;
  final String? wrappedRequisitionKey;

  factory EvidenceKeyEnvelope.fromMap(Map value) {
    final keyId = value['recipientId']?.toString() ?? '';
    final keyVersion = int.tryParse(value['keyVersion']?.toString() ?? '') ?? 0;
    final wrapAlgorithm = value['wrapAlgorithm']?.toString() ?? '';
    final wrappedKey = value['wrappedKey']?.toString() ?? '';
    if (keyId.isEmpty ||
        keyVersion <= 0 ||
        wrapAlgorithm != EvidenceCryptoService.requisitionKeyWrapAlgorithm ||
        wrappedKey.isEmpty) {
      throw const FormatException(
        'La API devolvió una envoltura de evidencia incompleta.',
      );
    }
    return EvidenceKeyEnvelope(
      requisitionKeyId: keyId,
      requisitionKeyVersion: keyVersion,
      wrapAlgorithm: wrapAlgorithm,
      wrappedKey: wrappedKey,
    );
  }
}
