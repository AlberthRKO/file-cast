import 'package:file_cast/domain/entities/user_entity.dart';
import 'package:file_cast/domain/models/requisition.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';

/// Capacidades efectivas recibidas desde `/me` para la aplicación Inspector.
///
/// Los roles globales solo amplían el alcance. Las acciones siguen requiriendo
/// el permiso de operación y, salvo Superadmin, el acceso por requisa.
final class InspectorAuthorizationPolicy {
  InspectorAuthorizationPolicy({
    Iterable<String?> permissions = const [],
    Iterable<String?> roles = const [],
  }) : roles = Set.unmodifiable(
         roles
             .whereType<String>()
             .map((role) => role.trim().toUpperCase())
             .where((role) => role.isNotEmpty),
       ),
       _permissions = Set.unmodifiable(
         permissions
             .whereType<String>()
             .map((permission) => permission.trim().toUpperCase())
             .where((permission) => permission.isNotEmpty),
       );

  factory InspectorAuthorizationPolicy.fromUser(UserEntity? user) =>
      InspectorAuthorizationPolicy(
        permissions: user?.permisos ?? const [],
        roles: user?.roles ?? const [],
      );

  final Set<String> roles;
  final Set<String> _permissions;

  Set<String> get permissions => _permissions;

  bool get isSupervisor =>
      roles.contains('SUPERVISOR_INSPECTOR') || roles.contains('SUPERVISOR');

  bool hasPermission(String code) {
    final normalized = code.trim().toUpperCase();
    if (isSupervisor && _isWritePermission(normalized)) return false;
    return _permissions.contains(normalized);
  }

  bool get canReadAll =>
      hasPermission('REQUISAS_VER_TODAS') ||
      hasPermission('REQUISAS_ADMINISTRAR_TODAS');

  bool get canManageAll =>
      !isSupervisor && hasPermission('REQUISAS_ADMINISTRAR_TODAS');

  bool get canListRequisitions => hasPermission('REQUISAS_LISTAR');
  bool get canCreateRequisition => hasPermission('REQUISAS_CREAR');
  bool get canReadEvidence =>
      hasPermission('REQUISAS_VER') && hasPermission('REQUISAS_VER_EVIDENCIA');
  bool get canReadEncryptedEvidence =>
      canReadEvidence && hasPermission('REQUISAS_CREAR_EVIDENCIA');
  bool get canUploadEvidence =>
      !isSupervisor &&
      hasPermission('REQUISAS_CREAR_EVIDENCIA') &&
      hasPermission('REQUISAS_SINCRONIZAR');
  bool get canStartAcquisition =>
      !isSupervisor &&
      hasPermission('REQUISAS_VER') &&
      hasPermission('REQUISAS_CREAR_SESION') &&
      hasPermission('REQUISAS_CREAR_EVIDENCIA');

  bool canReadRequisition({
    required Iterable<RequisitionParticipantSummary> participants,
    required String? actorId,
  }) =>
      hasPermission('REQUISAS_VER') &&
      (canReadAll ||
          (actorId != null &&
              participants.any(
                (participant) => participant.actorId == actorId,
              )));

  bool canCacheEvidenceOffline({
    required Iterable<RequisitionParticipantSummary> participants,
    required String? actorId,
  }) =>
      canReadEncryptedEvidence &&
      actorId != null &&
      participants.any((participant) => participant.actorId == actorId);

  bool canEditRequisition({
    required Iterable<RequisitionParticipantSummary> participants,
    required String? actorId,
  }) =>
      canManageAll ||
      (actorId != null &&
          participants.any(
            (participant) =>
                participant.actorId == actorId &&
                const {'OWNER', 'EDITOR'}.contains(
                  participant.role.trim().toUpperCase(),
                ),
          ));

  bool canAcquire({
    required Iterable<RequisitionParticipantSummary> participants,
    required String? actorId,
    required RequisitionStatus status,
  }) =>
      canStartAcquisition &&
      canEditRequisition(participants: participants, actorId: actorId) &&
      (status == RequisitionStatus.draft ||
          status == RequisitionStatus.inProgress);

  bool _isWritePermission(String permission) =>
      permission == 'MS_FILES_SUBIR' ||
      permission == 'REQUISAS_CREAR' ||
      permission == 'REQUISAS_EDITAR' ||
      permission == 'REQUISAS_ELIMINAR' ||
      permission == 'REQUISAS_GESTIONAR_ACCESOS' ||
      permission == 'REQUISAS_VINCULAR_CASO' ||
      permission == 'REQUISAS_CREAR_SESION' ||
      permission == 'REQUISAS_CREAR_EVIDENCIA' ||
      permission == 'REQUISAS_ELIMINAR_EVIDENCIA' ||
      permission == 'REQUISAS_SINCRONIZAR' ||
      permission == 'REQUISAS_FINALIZAR' ||
      permission == 'REQUISAS_ADMINISTRAR_TODAS';
}
