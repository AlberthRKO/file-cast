import 'package:file_cast/domain/models/requisition_creation.dart';

abstract interface class RequisitionCreationRepository {
  Future<EcosystemCaseSummary?> searchCaseByCud(String cud);

  Future<PersonSummary?> searchPersonByCi(String ci);

  Future<CreateRequisitionResult> createDraft(CreateRequisitionDraft draft);
}
