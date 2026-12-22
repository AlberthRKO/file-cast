import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'evidence_storage.freezed.dart';

@freezed
abstract class EvidenceStorageCapacity with _$EvidenceStorageCapacity {
  const factory EvidenceStorageCapacity({
    required int totalBytes,
    required int availableBytes,
    required DateTime measuredAt,
  }) = _EvidenceStorageCapacity;
}

@freezed
abstract class EvidenceStorageSummary with _$EvidenceStorageSummary {
  const factory EvidenceStorageSummary({
    EvidenceStorageCapacity? capacity,
    @Default(0) int pendingBytes,
    @Default(0) int offlineBytes,
    @Default(0) int requisitionLocalBytes,
    @Default(0) int requisitionOfflineBytes,
    @Default(0) int thumbnailBytes,
    @Default(0) int temporaryBytes,
    @Default(0) int automaticOfflineBytes,
    @Default(0) int automaticOfflineQuotaBytes,
    @Default(0) int reservedBytes,
    @Default(0) int offlineCount,
    @Default(0) int requisitionOfflineCount,
    String? errorMessage,
  }) = _EvidenceStorageSummary;
}

@freezed
abstract class EvidenceStorageCopy with _$EvidenceStorageCopy {
  const factory EvidenceStorageCopy({
    required String evidenceId,
    required String requisitionId,
    required String name,
    required int byteLength,
    required bool pendingUpload,
    required bool present,
  }) = _EvidenceStorageCopy;
}

@freezed
abstract class EvidenceStorageReceipt with _$EvidenceStorageReceipt {
  const factory EvidenceStorageReceipt({
    required String receiptId,
    required String requisitionId,
    required String evidenceId,
    required String msFileId,
    required String ciphertextSha256,
    required int ciphertextByteLength,
    required DateTime confirmedAt,
    required String custodyEventHash,
  }) = _EvidenceStorageReceipt;
}

/// Metadata used by the shared encrypted media preview widgets.
final class EvidenceStorageThumbnailData {
  const EvidenceStorageThumbnailData({
    required this.evidenceId,
    required this.encryptedPath,
    required this.fileName,
    required this.type,
    required this.wrappedKey,
    required this.plaintextSha256,
    required this.plaintextByteLength,
  });

  final String evidenceId;
  final String encryptedPath;
  final String fileName;
  final RequisitionEvidenceType type;
  final String wrappedKey;
  final String plaintextSha256;
  final int plaintextByteLength;
}
