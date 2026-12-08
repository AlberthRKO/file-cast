import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';

abstract interface class EvidenceStorageRepository {
  Future<EvidenceStorageSummary> summary({String? requisitionId});
  Future<List<EvidenceStorageCopy>> copies({String? requisitionId});
  Future<Map<String, RequisitionEvidenceType>> evidenceTypes({
    String? requisitionId,
  });
  Future<Map<String, String>> requisitionReferences({String? requisitionId});
  Future<Set<String>> locallyDiscardablePendingIds({String? requisitionId});
  Future<Set<String>> uploadedCopiesWithCachedReceipt({String? requisitionId});
  Future<EvidenceStorageReceipt> cacheUploadedReceipt({
    required String requisitionId,
    required String evidenceId,
  });
  Future<void> verifyUploadedCopy({
    required String requisitionId,
    required String evidenceId,
  });

  /// Persists the receipt after offline sync has already verified the key
  /// envelope and authenticated the downloaded FCE.
  Future<void> cacheDownloadedReceiptAfterKeyVerification({
    required String requisitionId,
    required String evidenceId,
  });
  Future<int> releaseCopy({
    required String requisitionId,
    required String evidenceId,
  });
  Future<void> discardPendingCopy({
    required String requisitionId,
    required String evidenceId,
  });
  Future<bool> releaseUploadedCopyUnderPressure({
    required String requisitionId,
    required String evidenceId,
  });
}
