import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:file_cast/data/services/device_storage_service.dart';
import 'package:file_cast/data/services/evidence_key_exchange_service.dart';
import 'package:file_cast/data/services/local_evidence_database_service.dart';
import 'package:file_cast/data/services/requisition_detail_service.dart';
import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/repositories/evidence_storage_repository.dart';

class EvidenceStorageRepositoryImpl implements EvidenceStorageRepository {
  EvidenceStorageRepositoryImpl({
    required DeviceStorageService device,
    required LocalEvidenceDatabaseService database,
    required RequisitionDetailService detailService,
    required EvidenceKeyExchangeService keyExchange,
  }) : _device = device,
       _database = database,
       _detailService = detailService,
       _keyExchange = keyExchange;

  final DeviceStorageService _device;
  final LocalEvidenceDatabaseService _database;
  final RequisitionDetailService _detailService;
  final EvidenceKeyExchangeService _keyExchange;

  @override
  Future<EvidenceStorageSummary> summary({String? requisitionId}) async {
    await _reconcileInterruptedOperations();
    EvidenceStorageCapacity? capacity;
    String? errorMessage;
    try {
      capacity = await _device.capacity();
    } on Object {
      errorMessage = 'No se pudo consultar el espacio disponible.';
    }
    final records = await _database.allEvidence();
    var pendingBytes = 0;
    var offlineBytes = 0;
    var automaticOfflineBytes = 0;
    var requisitionLocalBytes = 0;
    var requisitionOfflineBytes = 0;
    var offlineCount = 0;
    var requisitionOfflineCount = 0;
    for (final record in records) {
      if (record.localCopyState == 'REMOTE_ONLY') continue;
      final file = File(record.encryptedPath);
      if (!await file.exists()) continue;
      final bytes = await file.length();
      if (record.requisitionId == requisitionId) {
        requisitionLocalBytes += bytes;
      }
      if (record.state == 'SINCRONIZADA') {
        offlineBytes += bytes;
        if (record.copyOrigin == 'REMOTE_DOWNLOAD') {
          automaticOfflineBytes += bytes;
        }
        offlineCount++;
        if (record.requisitionId == requisitionId) {
          requisitionOfflineBytes += bytes;
          requisitionOfflineCount++;
        }
      } else {
        pendingBytes += bytes;
      }
    }
    return EvidenceStorageSummary(
      capacity: capacity,
      pendingBytes: pendingBytes,
      offlineBytes: offlineBytes,
      requisitionLocalBytes: requisitionLocalBytes,
      requisitionOfflineBytes: requisitionOfflineBytes,
      thumbnailBytes: await _database.thumbnailBytes(),
      temporaryBytes: await _temporaryEvidenceBytes(),
      automaticOfflineBytes: automaticOfflineBytes,
      automaticOfflineQuotaBytes: capacity == null
          ? 0
          : DeviceStorageService.automaticOfflineQuotaFor(capacity.totalBytes),
      reservedBytes: await _database.activeStorageReservationBytes(),
      offlineCount: offlineCount,
      requisitionOfflineCount: requisitionOfflineCount,
      errorMessage: errorMessage,
    );
  }

  Future<int> _temporaryEvidenceBytes() async {
    final directory = File(
      await _database.persistentEncryptedPath('inventory'),
    ).parent;
    var bytes = 0;
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File ||
            !RegExp(r'^[A-Za-z0-9_-]+\.fce\.(part|backup)$').hasMatch(
              entity.uri.pathSegments.last,
            )) {
          continue;
        }
        bytes += await entity.length();
      }
    } on FileSystemException {
      // El tamaño de temporales es informativo; no oculta el inventario.
    }
    return bytes;
  }

  Future<void> _reconcileInterruptedOperations() async {
    final records = await _database.allEvidence();
    final hasActiveReservations =
        await _database.activeStorageReservationBytes() > 0;
    for (final record in records) {
      final target = File(record.encryptedPath);
      final backup = File('${record.encryptedPath}.backup');
      if (!hasActiveReservations && await backup.exists()) {
        final targetMatches = await _matchesRecordedFce(target, record);
        final backupMatches = targetMatches
            ? false
            : await _matchesRecordedFce(backup, record);
        final targetStat = targetMatches ? await target.stat() : null;
        final backupStat = backupMatches ? await backup.stat() : null;
        await _database.withSyncLock(() async {
          final current = await _database.evidenceRecord(
            requisitionId: record.requisitionId,
            evidenceId: record.id,
          );
          if (current == null ||
              current.ciphertextSha256 != record.ciphertextSha256 ||
              await _database.activeStorageReservationBytes() > 0 ||
              !await backup.exists()) {
            return;
          }
          if (targetMatches && await target.exists()) {
            final currentStat = await target.stat();
            if (currentStat.size != targetStat?.size ||
                currentStat.modified != targetStat?.modified) {
              return;
            }
            await backup.delete();
          } else if (backupMatches) {
            final currentStat = await backup.stat();
            if (currentStat.size != backupStat?.size ||
                currentStat.modified != backupStat?.modified) {
              return;
            }
            if (await target.exists()) await target.delete();
            await backup.rename(target.path);
          }
        });
      }
      if (record.localCopyState == 'EVICTING' &&
          await File(record.encryptedPath).exists()) {
        await _database.withSyncLock(() async {
          final current = await _database.evidenceRecord(
            requisitionId: record.requisitionId,
            evidenceId: record.id,
          );
          if (current != null &&
              current.localCopyState == 'EVICTING' &&
              await File(current.encryptedPath).exists()) {
            await _database.markLocalCopyPresent(
              requisitionId: current.requisitionId,
              evidenceId: current.id,
            );
          }
        });
        continue;
      }
      if (record.state != 'SINCRONIZADA' ||
          record.localCopyState == 'REMOTE_ONLY' ||
          await File(record.encryptedPath).exists()) {
        continue;
      }
      await _database.withSyncLock(() async {
        final current = await _database.evidenceRecord(
          requisitionId: record.requisitionId,
          evidenceId: record.id,
        );
        if (current != null &&
            current.state == 'SINCRONIZADA' &&
            current.localCopyState != 'REMOTE_ONLY' &&
            !await File(current.encryptedPath).exists()) {
          await _database.markLocalCopyEvicted(
            requisitionId: current.requisitionId,
            evidenceId: current.id,
          );
        }
      });
    }
    if (await _database.activeStorageReservationBytes() > 0) return;
    final samplePath = await _database.persistentEncryptedPath('reconcile');
    final directory = File(samplePath).parent;
    final knownEvidenceIds = records.map((record) => record.id).toSet();
    final staleBefore = DateTime.now().subtract(const Duration(days: 2));
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        final backupMatch = RegExp(
          r'^([A-Za-z0-9_-]+)\.fce\.backup$',
        ).firstMatch(name);
        if (backupMatch != null &&
            !knownEvidenceIds.contains(backupMatch.group(1))) {
          await entity.delete();
          continue;
        }
        if (!RegExp(r'^[A-Za-z0-9_-]+\.fce\.part$').hasMatch(name)) continue;
        try {
          if ((await entity.lastModified()).isBefore(staleBefore)) {
            await entity.delete();
          }
        } on FileSystemException {
          // Otro motor puede estar trabajando; se reintentará más tarde.
        }
      }
    } on FileSystemException {
      // El inventario sigue disponible aunque el directorio esté ocupado.
    }
  }

  Future<bool> _matchesRecordedFce(
    File file,
    LocalEvidenceRecord record,
  ) async {
    if (!await file.exists() ||
        await file.length() != record.ciphertextByteLength) {
      return false;
    }
    final digest = await crypto.sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase() ==
        record.ciphertextSha256.toLowerCase();
  }

  @override
  Future<List<EvidenceStorageCopy>> copies({String? requisitionId}) async {
    final records = requisitionId == null
        ? await _database.allEvidence()
        : await _database.forRequisition(requisitionId);
    final copies = <EvidenceStorageCopy>[];
    for (final record in records) {
      final file = File(record.encryptedPath);
      final present =
          record.localCopyState != 'REMOTE_ONLY' && await file.exists();
      if (!present) continue;
      copies.add(
        EvidenceStorageCopy(
          evidenceId: record.id,
          requisitionId: record.requisitionId,
          name: record.displayName ?? record.originalName,
          byteLength: await file.length(),
          pendingUpload: record.state != 'SINCRONIZADA',
          present: true,
        ),
      );
    }
    return copies;
  }

  @override
  Future<Map<String, EvidenceStorageThumbnailData>> thumbnailData({
    String? requisitionId,
  }) async {
    final records = requisitionId == null
        ? await _database.allEvidence()
        : await _database.forRequisition(requisitionId);
    return Map.unmodifiable({
      for (final record in records)
        record.id: EvidenceStorageThumbnailData(
          evidenceId: record.id,
          encryptedPath: record.encryptedPath,
          fileName: record.originalName,
          type: switch (record.type.toUpperCase()) {
            'IMAGE' => RequisitionEvidenceType.image,
            'VIDEO' => RequisitionEvidenceType.video,
            'AUDIO' => RequisitionEvidenceType.audio,
            'DOCUMENT' => RequisitionEvidenceType.document,
            _ => RequisitionEvidenceType.other,
          },
          wrappedKey: record.wrappedKey,
          plaintextSha256: record.plaintextSha256,
          plaintextByteLength: record.plaintextByteLength,
        ),
    });
  }

  @override
  Future<Map<String, String>> requisitionReferences({
    String? requisitionId,
  }) async {
    final cached = await _database.cachedRequisitions();
    final references = <String, String>{};
    for (final record in cached) {
      if (requisitionId != null && record.id != requisitionId) continue;
      references[record.id] = _referenceLabel(
        subjectName: record.subjectName,
        cud: record.cud,
        caseName: record.caseName,
      );
    }

    final evidence = requisitionId == null
        ? await _database.allEvidence()
        : await _database.forRequisition(requisitionId);
    for (final evidenceRecord in evidence) {
      final id = evidenceRecord.requisitionId;
      if (references.containsKey(id)) continue;
      String? snapshot;
      try {
        snapshot = await _database.requisitionDetailSnapshot(id);
      } on Object {
        continue;
      }
      if (snapshot == null || snapshot.isEmpty) continue;
      try {
        final requisition = _detailService
            .parseCachedSnapshot(snapshot)
            .requisition;
        references[id] = _referenceLabel(
          subjectName: requisition.subjectName,
          cud: requisition.cud,
          caseName: requisition.caseName,
        );
      } on Object {
        // La referencia es informativa y no debe ocultar el inventario.
      }
    }
    return Map.unmodifiable(references);
  }

  String _referenceLabel({
    required String? subjectName,
    required String? cud,
    required String caseName,
  }) {
    final person = subjectName?.trim();
    if (person != null && person.isNotEmpty) {
      return 'Persona · ${person.toUpperCase()}';
    }
    final caseNumber = cud?.trim();
    if (caseNumber != null && caseNumber.isNotEmpty) {
      return 'Caso · CUD ${caseNumber.toUpperCase()}';
    }
    final name = caseName.trim();
    return name.isEmpty ? 'Requisa por caso' : 'Caso · ${name.toUpperCase()}';
  }

  @override
  Future<Set<String>> locallyDiscardablePendingIds({
    String? requisitionId,
  }) async {
    final records = requisitionId == null
        ? await _database.allEvidence()
        : await _database.forRequisition(requisitionId);
    final eligible = <String>{};
    for (final record in records) {
      if (record.state == 'SINCRONIZADA') continue;
      if (await _database.canDiscardNeverSyncedEvidence(
        requisitionId: record.requisitionId,
        evidenceId: record.id,
      )) {
        eligible.add(record.id);
      }
    }
    return Set.unmodifiable(eligible);
  }

  @override
  Future<Set<String>> uploadedCopiesWithCachedReceipt({
    String? requisitionId,
  }) async {
    final records = requisitionId == null
        ? await _database.allEvidence()
        : await _database.forRequisition(requisitionId);
    final eligible = <String>{};
    for (final record in records) {
      if (record.state != 'SINCRONIZADA' ||
          record.localCopyState == 'REMOTE_ONLY') {
        continue;
      }
      final receipt = await _database.storageReceipt(
        requisitionId: record.requisitionId,
        evidenceId: record.id,
      );
      if (receipt != null && _receiptMatchesRecord(receipt, record)) {
        eligible.add(record.id);
      }
    }
    return Set.unmodifiable(eligible);
  }

  @override
  Future<EvidenceStorageReceipt> cacheUploadedReceipt({
    required String requisitionId,
    required String evidenceId,
  }) async {
    final record = await _database.evidenceRecord(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (record == null ||
        record.state != 'SINCRONIZADA' ||
        record.msFileId == null ||
        record.msFileId!.isEmpty) {
      throw StateError('La evidencia aún no está confirmada en el servidor.');
    }
    final receipt = await _detailService.getStorageReceipt(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (!_receiptMatchesRecord(receipt, record)) {
      throw StateError('El comprobante remoto no coincide con el FCE local.');
    }
    final envelope = await _keyExchange.getEnvelope(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (envelope == null) {
      throw StateError(
        'El servidor no confirmó la clave para volver a abrirla.',
      );
    }
    await _persistReceipt(receipt);
    return receipt;
  }

  @override
  Future<void> verifyUploadedCopy({
    required String requisitionId,
    required String evidenceId,
  }) async {
    final record = await _database.evidenceRecord(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (record?.copyOrigin == 'REMOTE_DOWNLOAD' && record?.msFileId == null) {
      final envelope = await _keyExchange.getEnvelope(
        requisitionId: requisitionId,
        evidenceId: evidenceId,
      );
      if (envelope == null) {
        throw StateError(
          'El servidor no confirmó la clave para volver a abrirla.',
        );
      }
      await _cacheDownloadedReceipt(requisitionId, evidenceId);
      return;
    }
    await cacheUploadedReceipt(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
  }

  @override
  Future<void> cacheDownloadedReceiptAfterKeyVerification({
    required String requisitionId,
    required String evidenceId,
  }) => _cacheDownloadedReceipt(requisitionId, evidenceId);

  Future<void> _cacheDownloadedReceipt(
    String requisitionId,
    String evidenceId,
  ) async {
    final record = await _database.evidenceRecord(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (record == null ||
        record.state != 'SINCRONIZADA' ||
        record.copyOrigin != 'REMOTE_DOWNLOAD') {
      throw StateError('La copia offline no quedó guardada localmente.');
    }
    final receipt = await _detailService.getStorageReceipt(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (receipt.evidenceId != record.id ||
        receipt.requisitionId != record.requisitionId ||
        receipt.ciphertextByteLength != record.ciphertextByteLength ||
        receipt.ciphertextSha256.toLowerCase() !=
            record.ciphertextSha256.toLowerCase() ||
        (record.msFileId != null && receipt.msFileId != record.msFileId)) {
      throw StateError('El comprobante remoto no coincide con el FCE local.');
    }
    if (!await _database.attachVerifiedRemoteFileIdToDownloadedEvidence(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
      msFileId: receipt.msFileId,
    )) {
      throw StateError('La referencia remota cambió durante la verificación.');
    }
    await _persistReceipt(receipt);
  }

  Future<void> _persistReceipt(EvidenceStorageReceipt receipt) =>
      _database.saveStorageReceipt(
        requisitionId: receipt.requisitionId,
        evidenceId: receipt.evidenceId,
        receiptId: receipt.receiptId,
        msFileId: receipt.msFileId,
        ciphertextSha256: receipt.ciphertextSha256,
        ciphertextByteLength: receipt.ciphertextByteLength,
        confirmedAt: receipt.confirmedAt,
        custodyEventHash: receipt.custodyEventHash,
      );

  bool _receiptMatchesRecord(
    EvidenceStorageReceipt receipt,
    LocalEvidenceRecord record,
  ) =>
      receipt.evidenceId == record.id &&
      receipt.requisitionId == record.requisitionId &&
      receipt.ciphertextByteLength == record.ciphertextByteLength &&
      receipt.ciphertextSha256.toLowerCase() ==
          record.ciphertextSha256.toLowerCase() &&
      receipt.msFileId == record.msFileId;

  @override
  Future<bool> releaseUploadedCopyUnderPressure({
    required String requisitionId,
    required String evidenceId,
  }) async {
    final record = await _database.evidenceRecord(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (record == null ||
        record.state != 'SINCRONIZADA' ||
        record.localCopyState == 'REMOTE_ONLY') {
      return false;
    }
    final available = (await _device.capacity()).availableBytes;
    if (available >=
        record.ciphertextByteLength + DeviceStorageService.safetyReserveBytes) {
      return false;
    }
    await releaseCopy(requisitionId: requisitionId, evidenceId: evidenceId);
    return true;
  }

  @override
  Future<int> releaseCopy({
    required String requisitionId,
    required String evidenceId,
  }) async {
    final record = await _database.evidenceRecord(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (record == null || record.state != 'SINCRONIZADA') {
      throw StateError('Una evidencia pendiente no puede liberarse.');
    }
    final ownedPath = await _database.persistentEncryptedPath(evidenceId);
    if (File(record.encryptedPath).absolute.path !=
        File(ownedPath).absolute.path) {
      throw StateError(
        'La ruta de la copia no pertenece al almacén de evidencias.',
      );
    }
    final receipt = await _database.storageReceipt(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (receipt == null || !_receiptMatchesRecord(receipt, record)) {
      throw StateError(
        'No hay un comprobante remoto guardado para esta copia. Conéctate para confirmar la subida antes de liberarla.',
      );
    }
    final file = File(record.encryptedPath);
    if (!await file.exists() ||
        await file.length() != record.ciphertextByteLength) {
      throw StateError('La copia local ya no está íntegra.');
    }
    final digest = await crypto.sha256.bind(file.openRead()).first;
    if (digest.toString().toLowerCase() !=
        record.ciphertextSha256.toLowerCase()) {
      throw StateError('El hash del FCE local no coincide.');
    }
    return _database.withSyncLock(() async {
      final current = await _database.evidenceRecord(
        requisitionId: requisitionId,
        evidenceId: evidenceId,
      );
      if (current == null ||
          current.state != 'SINCRONIZADA' ||
          current.localCopyState != 'PRESENT' ||
          current.encryptedPath != record.encryptedPath) {
        throw StateError('La evidencia cambió durante la limpieza.');
      }
      if (await _database.hasActiveEvidenceReservation(evidenceId)) {
        throw StateError(
          'La evidencia está en uso. Inténtalo al cerrar la vista previa o descarga.',
        );
      }
      if (!await file.exists()) return 0;
      final bytes = await file.length();
      if (bytes != record.ciphertextByteLength) {
        throw StateError('La copia cambió durante la limpieza.');
      }
      if (!await _database.markLocalCopyEvicting(
        requisitionId: requisitionId,
        evidenceId: evidenceId,
      )) {
        throw StateError('La copia cambió durante la limpieza.');
      }
      try {
        await file.delete();
        await _database.markLocalCopyEvicted(
          requisitionId: requisitionId,
          evidenceId: evidenceId,
        );
      } catch (_) {
        if (await file.exists()) {
          await _database.markLocalCopyPresent(
            requisitionId: requisitionId,
            evidenceId: evidenceId,
          );
        }
        rethrow;
      }
      return bytes;
    });
  }

  @override
  Future<void> discardPendingCopy({
    required String requisitionId,
    required String evidenceId,
  }) async {
    final deleted = await _database.discardNeverSyncedEvidence(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
    );
    if (!deleted) {
      throw StateError('La evidencia pendiente ya no está disponible.');
    }
  }
}
