import 'dart:io';

import 'package:file_cast/core/errors/either.dart';
import 'package:file_cast/core/network/http.dart';
import 'package:file_cast/data/services/evidence_crypto_service.dart';
import 'package:file_cast/data/services/device_storage_service.dart';
import 'package:file_cast/data/services/evidence_key_exchange_service.dart';
import 'package:file_cast/data/services/remote_document_preview_service.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/models/evidence_offline_sync.dart';
import 'package:file_cast/domain/services/evidence_preview_service.dart';

class RemoteEvidencePreviewService implements EvidencePreviewService {
  static Future<void>? _startupCleanup;

  static Future<void> ensureStartupCleanup() =>
      _startupCleanup ??= purgeStaleTemporaryFiles();

  static final RegExp _temporaryPreviewName = RegExp(
    r'^file-cast-preview-[A-Za-z0-9_-]+-[0-9]{10,}\.[A-Za-z0-9]{1,12}$',
  );

  /// Se ejecuta una vez al iniciar, antes de abrir nuevas vistas previas.
  /// Solo retira archivos creados por este servicio en el directorio temporal.
  static Future<void> purgeStaleTemporaryFiles() async {
    try {
      await for (final entity in Directory.systemTemp.list(
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final name = entity.path.split(Platform.pathSeparator).last;
        if (!_temporaryPreviewName.hasMatch(name)) continue;
        try {
          await entity.delete();
        } on FileSystemException {
          // Una limpieza posterior puede recuperar el archivo.
        }
      }
    } on FileSystemException {
      // La falta de acceso al temporal no debe impedir el arranque.
    }
  }

  RemoteEvidencePreviewService({
    required Http http,
    required EvidenceCryptoService crypto,
    required EvidenceKeyExchangeService keyExchange,
    required RemoteDocumentPreviewService documentPreview,
    DeviceStorageService storage = const DeviceStorageService(),
  }) : _http = http,
       _crypto = crypto,
       _keyExchange = keyExchange,
       _documentPreview = documentPreview,
       _storage = storage;

  final Http _http;
  final EvidenceCryptoService _crypto;
  final EvidenceKeyExchangeService _keyExchange;
  final RemoteDocumentPreviewService _documentPreview;
  final DeviceStorageService _storage;

  @override
  Future<PreparedEvidencePreview> prepare(
    RequisitionEvidence evidence, {
    String? administrativeReason,
    void Function(EvidenceOfflineSyncStage stage, double? downloadFraction)?
    onProgress,
  }) async {
    await ensureStartupCleanup();
    var path = evidence.localPath;
    if (path != null && !await File(path).exists()) path = null;
    var isTemporary = false;
    String? resolvedWrappedKey;
    var resolvedWrapAlgorithm = EvidenceCryptoService.localKeyWrapAlgorithm;

    if (evidence.encrypted) {
      if (administrativeReason != null) {
        final requisitionId = evidence.requisitionId;
        if (requisitionId == null || requisitionId.isEmpty) {
          throw StateError('La evidencia no está vinculada a una requisa.');
        }
        await _keyExchange.setPersistentKeyCacheAllowed(requisitionId, false);
        resolvedWrappedKey = await _localWrappedKey(
          requisitionId: requisitionId,
          evidenceId: evidence.id,
          administrativeReason: administrativeReason,
        );
        resolvedWrapAlgorithm = EvidenceCryptoService.localKeyWrapAlgorithm;
      } else {
        resolvedWrappedKey = evidence.wrappedKey;
        if (resolvedWrappedKey == null || resolvedWrappedKey.isEmpty) {
          resolvedWrappedKey = evidence.remoteWrappedKey;
          resolvedWrapAlgorithm =
              evidence.remoteWrapAlgorithm ??
              EvidenceCryptoService.deviceKeyAlgorithm;
        }
        if (resolvedWrappedKey == null || resolvedWrappedKey.isEmpty) {
          final requisitionId = evidence.requisitionId;
          if (requisitionId != null && requisitionId.isNotEmpty) {
            resolvedWrappedKey = await _localWrappedKey(
              requisitionId: requisitionId,
              evidenceId: evidence.id,
            );
            if (resolvedWrappedKey != null && resolvedWrappedKey.isNotEmpty) {
              resolvedWrapAlgorithm =
                  EvidenceCryptoService.localKeyWrapAlgorithm;
            }
          }
        }
      }
      if (resolvedWrappedKey == null || resolvedWrappedKey.isEmpty) {
        throw StateError(
          'Esta evidencia cifrada no tiene una clave disponible para verla.',
        );
      }
      if (path != null && path.isNotEmpty) {
        final reservation = await _storage.reserveAdditionalBytes(
          evidence.plaintextByteLength ?? evidence.byteLength,
          evidenceId: evidence.id,
        );
        try {
          path = await _crypto.decryptToTemporaryFile(
            evidenceId: evidence.id,
            encryptedPath: path,
            wrappedKey: resolvedWrappedKey!,
            wrapAlgorithm: resolvedWrapAlgorithm,
            outputPath: _temporaryPathFor(evidence),
            expectedPlaintextSha256: evidence.plaintextSha256,
            expectedPlaintextByteLength: evidence.plaintextByteLength,
          );
        } finally {
          await reservation.release();
        }
        isTemporary = true;
      }
    }

    if (path == null || path.isEmpty) {
      final url = evidence.contentUrl;
      if (url == null || url.isEmpty) {
        throw StateError('La evidencia todavía no tiene contenido disponible.');
      }
      if (evidence.byteLength <= 0) {
        throw StateError(
          'No se conoce el tamaño de esta evidencia; no se puede reservar espacio para abrirla.',
        );
      }
      onProgress?.call(EvidenceOfflineSyncStage.downloading, null);
      final reservation = await _storage.reserveAdditionalBytes(
        evidence.byteLength +
            (evidence.encrypted
                ? evidence.plaintextByteLength ?? evidence.byteLength
                : 0),
      );
      String? downloadedPath;
      try {
        final encryptedPath = await _downloadToTemporaryFile(
          evidence,
          url,
          onProgress: (fraction) =>
              onProgress?.call(EvidenceOfflineSyncStage.downloading, fraction),
        );
        downloadedPath = encryptedPath;
        if (evidence.encrypted) {
          onProgress?.call(EvidenceOfflineSyncStage.securing, null);
        }
        if (evidence.encrypted) {
          if (resolvedWrappedKey == null || resolvedWrappedKey.isEmpty) {
            final requisitionId = evidence.requisitionId;
            if (requisitionId != null && requisitionId.isNotEmpty) {
              resolvedWrappedKey = await _localWrappedKey(
                requisitionId: requisitionId,
                evidenceId: evidence.id,
              );
              if (resolvedWrappedKey != null && resolvedWrappedKey.isNotEmpty) {
                resolvedWrapAlgorithm =
                    EvidenceCryptoService.localKeyWrapAlgorithm;
              }
            }
          }
          if (resolvedWrappedKey == null || resolvedWrappedKey.isEmpty) {
            await _deleteTemporary(encryptedPath);
            throw StateError(
              'Esta evidencia cifrada no tiene una clave disponible para verla.',
            );
          }
          try {
            path = await _crypto.decryptToTemporaryFile(
              evidenceId: evidence.id,
              encryptedPath: encryptedPath,
              wrappedKey: resolvedWrappedKey!,
              wrapAlgorithm: resolvedWrapAlgorithm,
              outputPath: _temporaryPathFor(evidence),
              expectedPlaintextSha256: evidence.plaintextSha256,
              expectedPlaintextByteLength: evidence.plaintextByteLength,
            );
          } finally {
            await _deleteTemporary(encryptedPath);
          }
        } else {
          path = encryptedPath;
        }
        isTemporary = true;
      } catch (_) {
        if (downloadedPath != null) await _deleteTemporary(downloadedPath);
        rethrow;
      } finally {
        await reservation.release();
      }
    }

    try {
      onProgress?.call(EvidenceOfflineSyncStage.preparing, null);
      String? documentText;
      final extension = evidence.name.toLowerCase().split('.').last;
      if (evidence.type == RequisitionEvidenceType.document ||
          const {
            'doc',
            'docx',
            'docm',
            'xls',
            'xlsx',
            'xlsm',
            'ppt',
            'pptx',
            'pptm',
            'rtf',
            'csv',
            'tsv',
          }.contains(extension)) {
        documentText = await _documentPreview.extractReadableText(path!);
      }
      return PreparedEvidencePreview(
        path: path!,
        isTemporary: isTemporary,
        documentText: documentText,
      );
    } catch (_) {
      if (isTemporary) await _deleteTemporary(path!);
      rethrow;
    }
  }

  Future<String?> _localWrappedKey({
    required String requisitionId,
    required String evidenceId,
    String? administrativeReason,
  }) async {
    final envelope = await _keyExchange.getEnvelope(
      requisitionId: requisitionId,
      evidenceId: evidenceId,
      administrativeReason: administrativeReason,
    );
    if (envelope == null) return null;
    return _crypto.rewrapRequisitionDataKeyForLocalVault(
      wrappedKey: envelope.wrappedKey,
      evidenceId: evidenceId,
      requisitionId: requisitionId,
      requisitionKeyId: envelope.requisitionKeyId,
      requisitionKeyVersion: envelope.requisitionKeyVersion,
      wrappedRequisitionKey: envelope.wrappedRequisitionKey,
    );
  }

  @override
  Future<void> disposePreview(PreparedEvidencePreview preview) async {
    try {
      await _documentPreview.purgeOfficeViewerCache();
    } finally {
      if (preview.isTemporary) await _deleteTemporary(preview.path);
    }
  }

  Future<String> _downloadToTemporaryFile(
    RequisitionEvidence evidence,
    String url, {
    void Function(double fraction)? onProgress,
  }) async {
    final extension = _extensionFor(evidence);
    final file = File(_temporaryPathFor(evidence, extension: extension));
    try {
      final headers = {
        if (evidence.contentSessionToken != null &&
            evidence.contentSessionToken!.isNotEmpty)
          'x-session-token': evidence.contentSessionToken!,
      };
      if (evidence.byteLength > 0) {
        await _http.downloadToFile(
          url,
          file.path,
          expectedBytes: evidence.byteLength,
          headers: headers,
          onProgress: (received, total) =>
              onProgress?.call((received / total).clamp(0.0, 1.0).toDouble()),
        );
        return file.path;
      }
      final result = await _http.request<List<int>>(
        url,
        headers: headers,
        isFileV2: true,
        timeOut: const Duration(seconds: 60),
        onSucces: (body) => body is List<int>
            ? body
            : throw StateError(
                'La respuesta de la evidencia no es un archivo.',
              ),
      );
      final bytes = switch (result) {
        Left(leftValue: final error) => throw StateError(
          error.message ?? 'No se pudo descargar la evidencia.',
        ),
        Right(rightValue: final body) => body,
        Either() => throw StateError(
          'Respuesta inesperada al descargar la evidencia.',
        ),
      };
      await file.writeAsBytes(bytes, flush: true);
      final downloadedLength = await file.length();
      if (evidence.byteLength > 0 && downloadedLength != evidence.byteLength) {
        await _deleteTemporary(file.path);
        throw StateError(
          'La evidencia descargada está incompleta '
          '(recibido: $downloadedLength, esperado: ${evidence.byteLength}).',
        );
      }
      return file.path;
    } catch (_) {
      await _deleteTemporary(file.path);
      rethrow;
    }
  }

  String _temporaryPathFor(
    RequisitionEvidence evidence, {
    String? extension,
  }) {
    final safeId = evidence.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return '${Directory.systemTemp.path}/file-cast-preview-${safeId.isEmpty ? 'unknown' : safeId}-'
        '${DateTime.now().microsecondsSinceEpoch}.${extension ?? _extensionFor(evidence)}';
  }

  Future<void> _deleteTemporary(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // El temporal puede ser retirado por el sistema operativo más tarde.
    }
  }

  String _extensionFor(RequisitionEvidence evidence) {
    final name = evidence.name.trim();
    final dot = name.lastIndexOf('.');
    if (dot >= 0 && dot < name.length - 1) {
      final extension = name.substring(dot + 1).toLowerCase();
      if (RegExp(r'^[a-z0-9]{1,12}$').hasMatch(extension)) return extension;
    }
    final mime = evidence.mimeType ?? '';
    if (mime == 'application/pdf') return 'pdf';
    for (final prefix in const ['image/', 'video/', 'audio/']) {
      if (mime.startsWith(prefix)) {
        final extension = mime.substring(prefix.length).toLowerCase();
        return RegExp(r'^[a-z0-9]{1,12}$').hasMatch(extension)
            ? extension
            : 'bin';
      }
    }
    return 'bin';
  }
}
