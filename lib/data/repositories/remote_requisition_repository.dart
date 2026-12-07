import 'package:file_cast/data/services/requisition_service.dart';
import 'package:file_cast/domain/models/requisition.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/repositories/requisition_repository.dart';

class RemoteRequisitionRepository implements RequisitionRepository {
  const RemoteRequisitionRepository({required RequisitionService service})
    : _service = service;

  final RequisitionService _service;

  @override
  Future<RequisitionPage> getRequisitions({
    required int page,
    required int limit,
    String? search,
    RequisitionStatus? status,
    bool mineOnly = false,
    DateTime? startAt,
    DateTime? endBefore,
  }) {
    return _service.list(
      page: page,
      limit: limit,
      search: search,
      status: status,
      mineOnly: mineOnly,
      startAt: startAt,
      endBefore: endBefore,
    );
  }

  @override
  Future<String> createAcquisitionSession({
    required String requisitionId,
    required String sourcePlatform,
    required String transport,
  }) {
    return _service.createAcquisitionSession(
      requisitionId: requisitionId,
      sourcePlatform: sourcePlatform,
      transport: transport,
    );
  }

  @override
  Future<RequisitionParticipantUser> searchParticipantUserByCi(String ci) {
    return _service.searchParticipantUserByCi(ci);
  }

  @override
  Future<void> addParticipant({
    required String requisitionId,
    required String ci,
    required RequisitionParticipantRole role,
  }) {
    return _service.addParticipant(
      requisitionId: requisitionId,
      ci: ci,
      role: role,
    );
  }

  @override
  Future<void> changeParticipantRole({
    required String requisitionId,
    required String actorId,
    required RequisitionParticipantRole role,
  }) {
    return _service.changeParticipantRole(
      requisitionId: requisitionId,
      actorId: actorId,
      role: role,
    );
  }

  @override
  Future<void> revokeParticipantAccess({
    required String requisitionId,
    required String actorId,
  }) => _service.revokeParticipantAccess(
    requisitionId: requisitionId,
    actorId: actorId,
  );

  @override
  Future<void> deleteRequisition(String requisitionId) =>
      _service.deleteRequisition(requisitionId);

  @override
  Future<void> linkCase({
    required String requisitionId,
    required int? externalCaseId,
    required String cud,
    required String type,
    required String division,
    required List<String> subjects,
    required List<String> participants,
  }) {
    return _service.linkCase(
      requisitionId: requisitionId,
      externalCaseId: externalCaseId,
      cud: cud,
      type: type,
      division: division,
      subjects: subjects,
      participants: participants,
    );
  }

  @override
  Future<void> finalizeRequisition(String requisitionId) {
    return _service.finalizeRequisition(requisitionId);
  }
}
