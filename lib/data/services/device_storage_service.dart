import 'dart:async';
import 'dart:math';

import 'package:file_cast/data/services/local_evidence_database_service.dart';
import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Consulta el volumen que contiene los archivos privados de File Cast.
class DeviceStorageService {
  const DeviceStorageService({LocalEvidenceDatabaseService? database})
    : _database = database;

  final LocalEvidenceDatabaseService? _database;

  static const _channel = MethodChannel('com.fiscalia.file_cast/storage');
  static const safetyReserveBytes = 256 * 1024 * 1024;
  static const reservationLeaseDuration = Duration(minutes: 15);
  static const reservationRenewalInterval = Duration(minutes: 1);

  static int automaticOfflineQuotaFor(int totalBytes) => (totalBytes ~/ 5)
      .clamp(2 * 1024 * 1024 * 1024, 20 * 1024 * 1024 * 1024)
      .toInt();

  bool get _supportsCapacity =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<EvidenceStorageCapacity> capacity() async {
    final raw = await _channel.invokeMapMethod<String, int>('capacity');
    final total = raw?['totalBytes'];
    final available = raw?['availableBytes'];
    if (total == null || available == null || total <= 0 || available < 0) {
      throw StateError('No se pudo medir el almacenamiento del dispositivo.');
    }
    return EvidenceStorageCapacity(
      totalBytes: total,
      availableBytes: available,
      measuredAt: DateTime.now().toUtc(),
    );
  }

  Future<void> requireAdditionalBytes(int bytes) async {
    if (bytes < 0) {
      throw ArgumentError.value(
        bytes,
        'bytes',
        'El tamaño no puede ser negativo.',
      );
    }
    if (!_supportsCapacity) return;
    final snapshot = await capacity();
    if (snapshot.availableBytes < bytes + safetyReserveBytes) {
      throw const InsufficientEvidenceStorageException();
    }
  }

  /// Reserva el pico previsto en SQLCipher para coordinar app y WorkManager.
  /// La medición física se repite en cada operación porque el SO y otras apps
  /// pueden consumir espacio fuera de esta reserva lógica.
  Future<EvidenceStorageReservation> reserveAdditionalBytes(
    int bytes, {
    String? evidenceId,
  }) async {
    if (bytes < 0) {
      throw ArgumentError.value(
        bytes,
        'bytes',
        'El tamaño no puede ser negativo.',
      );
    }
    if (!_supportsCapacity) return EvidenceStorageReservation.untracked();
    final snapshot = await capacity();
    final database = _database;
    if (database == null) {
      if (snapshot.availableBytes < bytes + safetyReserveBytes) {
        throw const InsufficientEvidenceStorageException();
      }
      return EvidenceStorageReservation.untracked();
    }
    final random = Random.secure();
    final id =
        '${DateTime.now().microsecondsSinceEpoch}-${random.nextInt(1 << 32)}';
    final reserved = await database.tryReserveStorage(
      id: id,
      bytes: bytes,
      availableBytes: snapshot.availableBytes,
      safetyReserveBytes: safetyReserveBytes,
      leaseDuration: reservationLeaseDuration,
      evidenceId: evidenceId,
    );
    if (!reserved) throw const InsufficientEvidenceStorageException();
    return EvidenceStorageReservation._(database, id);
  }
}

final class EvidenceStorageReservation {
  EvidenceStorageReservation._(this._database, this._id) {
    _timer = Timer.periodic(DeviceStorageService.reservationRenewalInterval, (
      _,
    ) {
      if (_closed) return;
      unawaited(
        _database!
            .renewStorageReservation(
              _id!,
              DeviceStorageService.reservationLeaseDuration,
            )
            .catchError((Object _) {}),
      );
    });
  }

  EvidenceStorageReservation.untracked() : _database = null, _id = null;

  final LocalEvidenceDatabaseService? _database;
  final String? _id;
  Timer? _timer;
  bool _closed = false;

  Future<void> release() async {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    if (_database != null && _id != null) {
      try {
        await _database.releaseStorageReservation(_id);
      } on Object {
        // El vencimiento recuperará el registro tras un cierre brusco.
      }
    }
  }
}

class InsufficientEvidenceStorageException implements Exception {
  const InsufficientEvidenceStorageException();

  @override
  String toString() =>
      'No hay espacio suficiente para preparar esta evidencia. Libera espacio en el dispositivo e inténtalo nuevamente.';
}
