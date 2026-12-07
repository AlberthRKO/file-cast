import 'package:file_cast/domain/models/requisition.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';

typedef RequisitionPage = ({
  List<Requisition> items,
  int page,
  int pageCount,
  Map<String, RequisitionLocation> locations,
  Map<String, int> documentEvidenceCounts,
});

abstract interface class RequisitionRepository {
  Future<RequisitionPage> getRequisitions({
    required int page,
    required int limit,
    String? search,
    RequisitionStatus? status,
    bool mineOnly = false,
    DateTime? startAt,
    DateTime? endBefore,
  });

  Future<String> createAcquisitionSession({
    required String requisitionId,
    required String sourcePlatform,
    required String transport,
  });

  Future<RequisitionParticipantUser> searchParticipantUserByCi(String ci);

  Future<void> addParticipant({
    required String requisitionId,
    required String ci,
    required RequisitionParticipantRole role,
  });

  Future<void> changeParticipantRole({
    required String requisitionId,
    required String actorId,
    required RequisitionParticipantRole role,
  });

  Future<void> revokeParticipantAccess({
    required String requisitionId,
    required String actorId,
  });

  Future<void> deleteRequisition(String requisitionId);

  Future<void> linkCase({
    required String requisitionId,
    required int? externalCaseId,
    required String cud,
    required String type,
    required String division,
    required List<String> subjects,
    required List<String> participants,
  });

  Future<void> finalizeRequisition(String requisitionId);
}
