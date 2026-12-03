import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/models/evidence_offline_sync.dart';
import 'package:file_cast/domain/models/evidence_upload_progress.dart';

abstract interface class RequisitionDetailRepository {
  Stream<String> get changes;
  Stream<EvidenceUploadProgress> get uploadProgress;
  Stream<EvidenceOfflineSyncProgress> get offlineSyncProgress;
  Future<RequisitionDetail> getDetail(String requisitionId);
  Future<RequisitionDetail> refreshDetail(String requisitionId);
  Future<RequisitionDetail> getCachedDetail(String requisitionId);
  void forgetRequisition(String requisitionId);
  Future<RequisitionDetail> deletePendingEvidence({
    required String requisitionId,
    required RequisitionEvidence evidence,
  });
  Future<int> syncPendingEvidence({required String requisitionId});
  Future<bool> syncEvidence({
    required String requisitionId,
    required String evidenceId,
  });
  Future<void> cancelPendingEvidenceSync({required String requisitionId});
  Future<RequisitionDetail> renameEvidence({
    required String requisitionId,
    required RequisitionEvidence evidence,
    required String displayName,
  });
  Future<RequisitionDetail> setEvidenceSubjects({
    required String requisitionId,
    required RequisitionEvidence evidence,
    required List<int> personIds,
  });
  Future<EvidenceOfflineSyncResult> syncEvidenceForOffline({
    required String requisitionId,
    required List<RequisitionEvidence> evidence,
    EvidenceOfflineSyncScope scope = EvidenceOfflineSyncScope.requisition,
  });
  Future<List<ImportedEvidenceDraft>?> pickEvidence({
    required bool imagesOnly,
    EvidencePickerSource source = EvidencePickerSource.files,
  });
  Future<void> releasePickedEvidence(List<ImportedEvidenceDraft> evidence);
  Future<RequisitionDetail> addImportedEvidence({
    required String requisitionId,
    required String name,
    required RequisitionEvidenceType type,
    required String sizeLabel,
    required int byteLength,
    String? localPath,
    String? sha256,
    String? sourcePath,
    DateTime? sourceCreatedAt,
    Map<String, dynamic>? metadata,
    DateTime? capturedAt,
    String? sessionId,
    String? mimeType,
    String? acquisitionMethod,
    bool encrypted = false,
    String? encryptionAlgorithm,
    int? encryptionVersion,
    int? plaintextByteLength,
    String? plaintextSha256,
    String? aadHash,
    String? wrappedKey,
    int? keyVersion,
    List<int> subjectPersonIds = const [],
    bool preserveSource = false,
  });
  Future<RequisitionDetail> addImportedEvidenceBatch({
    required String requisitionId,
    required List<ImportedEvidenceDraft> evidence,
  });
  Future<RequisitionDetail?> importFromDevice({
    required String requisitionId,
    required bool imagesOnly,
    String? sessionId,
  });
}
