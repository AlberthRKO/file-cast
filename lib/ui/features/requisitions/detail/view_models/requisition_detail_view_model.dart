import 'dart:async';

import 'package:file_cast/domain/models/evidence_offline_sync.dart';
import 'package:file_cast/domain/models/evidence_upload_progress.dart';
import 'package:file_cast/domain/models/requisition.dart';
import 'package:file_cast/domain/models/requisition_creation.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/domain/entities/user_entity.dart';
import 'package:file_cast/domain/errors/requisition_access_revoked_exception.dart';
import 'package:file_cast/domain/policies/inspector_authorization_policy.dart';
import 'package:file_cast/domain/repositories/requisition_creation_repository.dart';
import 'package:file_cast/domain/repositories/connectivity_repository.dart';
import 'package:file_cast/domain/repositories/requisition_detail_repository.dart';
import 'package:file_cast/domain/repositories/requisition_repository.dart';
import 'package:file_cast/domain/repositories/evidence_storage_repository.dart';
import 'package:file_cast/domain/services/evidence_preview_service.dart';
import 'package:flutter/foundation.dart';

enum RequisitionDetailPhase { loading, content, error }

enum CaseLinkSearchPhase { initial, loading, content, empty, error }

enum ParticipantSearchPhase { initial, loading, content, empty, error }

enum EvidenceCategory { images, videos, files }

final class EvidenceCategorySummary {
  const EvidenceCategorySummary({
    required this.category,
    required this.items,
    required this.pendingCount,
    required this.totalSizeLabel,
  });

  final EvidenceCategory category;
  final List<RequisitionEvidence> items;
  final int pendingCount;
  final String totalSizeLabel;
}

class RequisitionDetailViewModel extends ChangeNotifier {
  RequisitionDetailViewModel({
    required RequisitionDetailRepository repository,
    required RequisitionRepository requisitionRepository,
    required RequisitionCreationRepository creationRepository,
    required EvidencePreviewService previewService,
    required EvidenceStorageRepository storageRepository,
    required ConnectivityRepository connectivity,
    required this.requisitionId,
    String? currentActorId,
    String? currentActorName,
    Set<String> permissions = const <String>{},
    Set<String> roles = const <String>{},
  }) : _repository = repository,
       _requisitionRepository = requisitionRepository,
       _creationRepository = creationRepository,
       _previewService = previewService,
       _storageRepository = storageRepository,
       _connectivity = connectivity,
       _currentActorId = currentActorId,
       _currentActorName = currentActorName,
       _authorization = InspectorAuthorizationPolicy(
         permissions: permissions,
         roles: roles,
       ),
       _connectivityStatus = connectivity.currentStatus;

  final RequisitionDetailRepository _repository;
  final RequisitionRepository _requisitionRepository;
  final RequisitionCreationRepository _creationRepository;
  final EvidencePreviewService _previewService;
  final EvidenceStorageRepository _storageRepository;
  EvidenceStorageSummary? _storageSummary;
  EvidenceStorageSummary? get storageSummary => _storageSummary;

  Future<void> refreshStorage() async {
    if (_disposed) return;
    try {
      _storageSummary = await _storageRepository.summary(
        requisitionId: requisitionId,
      );
      if (!_disposed) notifyListeners();
    } on Object {
      // El detalle conserva sus evidencias aunque la medición falle.
    }
  }

  Future<void> localCopyChanged() async {
    await _reloadSilently();
    await refreshStorage();
  }

  final ConnectivityRepository _connectivity;
  InspectorAuthorizationPolicy _authorization;
  String? _currentActorId;
  String? _currentActorName;

  Set<String> get permissions => _authorization.permissions;
  String? get currentActorId => _currentActorId;
  String? get currentActorName => _currentActorName;

  bool hasPermission(String code) => _authorization.hasPermission(code);
  bool get canManageAll => _authorization.canManageAll;
  bool get isSupervisor => _authorization.isSupervisor;
  bool get canViewEvidence => _authorization.canReadEvidence;
  bool get canReadEncryptedEvidence => _authorization.canReadEncryptedEvidence;
  bool get canCacheEvidenceOffline {
    final detail = _detail;
    return detail != null &&
        _authorization.canCacheEvidenceOffline(
          participants: detail.participants,
          actorId: currentActorId,
        );
  }

  bool get requiresAdministrativeEvidenceReason {
    final detail = _detail;
    final actorId = currentActorId;
    return canManageAll &&
        detail != null &&
        (actorId == null ||
            !detail.participants.any(
              (participant) => participant.actorId == actorId,
            ));
  }

  bool get canEditEvidence =>
      hasPermission('REQUISAS_EDITAR') && canModifyRequisition;
  bool get canModifyRequisition =>
      _detail != null &&
      _authorization.canEditRequisition(
        participants: _detail!.participants,
        actorId: currentActorId,
      );
  ConnectivityStatus _connectivityStatus;
  final String requisitionId;
  RequisitionDetailPhase _phase = RequisitionDetailPhase.loading;
  RequisitionDetailPhase get phase => _phase;
  RequisitionDetail? _detail;
  RequisitionDetail? get detail => _detail;
  String? _errorMessage;
  String? get errorMessage => _errorMessage;
  bool _isImporting = false;
  bool _isSelectingEvidence = false;
  bool _isSyncing = false;
  bool _isCancellingUpload = false;
  String? _uploadingEvidenceId;
  bool _isRefreshing = false;
  bool _isOfflineSyncing = false;
  bool _waitingForOfflineReload = false;
  bool _isCreatingSession = false;
  bool _isFinalizing = false;
  bool _isDeletingRequisition = false;
  bool _isLinkingCase = false;
  bool _isAddingParticipant = false;
  final Set<String> _changingParticipantRoleActorIds = <String>{};
  final Map<String, String> _participantRoleErrors = <String, String>{};
  int _caseLinkSearchToken = 0;
  String _caseLinkQuery = '';
  EcosystemCaseSummary? _selectedCaseLinkCandidate;
  CaseLinkSearchPhase _caseLinkSearchPhase = CaseLinkSearchPhase.initial;
  String? _caseLinkError;
  int _participantSearchToken = 0;
  String _participantQuery = '';
  RequisitionParticipantUser? _participantCandidate;
  ParticipantSearchPhase _participantSearchPhase =
      ParticipantSearchPhase.initial;
  String? _participantError;
  final Map<String, RequisitionParticipantUser> _knownParticipants = {};
  StreamSubscription<String>? _changesSubscription;
  StreamSubscription<ConnectivityStatus>? _connectivitySubscription;
  StreamSubscription<EvidenceUploadProgress>? _uploadProgressSubscription;
  StreamSubscription<EvidenceOfflineSyncProgress>?
  _offlineSyncProgressSubscription;
  List<ImportedEvidenceDraft> _selectedEvidence = const [];
  EvidenceUploadProgress? _uploadProgress;
  EvidenceOfflineSyncProgress? _offlineSyncProgress;
  String? _offlineSyncError;
  List<String> _offlineSyncErrors = const [];
  Future<void>? _silentReloadInFlight;
  Future<void>? _remoteUploadRefreshInFlight;
  bool _silentReloadQueued = false;
  bool _uploadRequestInFlight = false;
  Timer? _uploadStatusTimer;
  bool _disposed = false;
  bool get isImporting => _isImporting;
  bool get isSelectingEvidence => _isSelectingEvidence;
  bool get isSyncing => _isSyncing;
  bool get isCancellingUpload => _isCancellingUpload;
  bool get isRefreshing => _isRefreshing;
  List<ImportedEvidenceDraft> get selectedEvidence => _selectedEvidence;
  EvidenceUploadProgress? get uploadProgress => _uploadProgress;
  EvidenceOfflineSyncProgress? get offlineSyncProgress => _offlineSyncProgress;
  String? get offlineSyncError => _offlineSyncError;
  List<String> get offlineSyncErrors => _offlineSyncErrors;
  bool get isOfflineSyncing => _isOfflineSyncing;
  bool get isFinalizing => _isFinalizing;
  bool get isDeletingRequisition => _isDeletingRequisition;
  bool get isWorkingOffline =>
      _connectivityStatus == ConnectivityStatus.offline ||
      _connectivityStatus == ConnectivityStatus.limited;
  bool get canFinalize {
    if (!hasPermission('REQUISAS_FINALIZAR') || !canModifyRequisition) {
      return false;
    }
    if (isWorkingOffline) return false;
    final status = _detail?.requisition.status;
    return status == RequisitionStatus.draft ||
        status == RequisitionStatus.inProgress;
  }

  bool get canSeal =>
      canFinalize && (_detail?.requisition.isSynchronized ?? false);

  bool get isCurrentActorOwner =>
      currentActorId != null &&
      (_detail?.participants.any(
            (participant) =>
                participant.actorId == currentActorId &&
                participant.role.toUpperCase() == 'OWNER',
          ) ??
          false);

  bool get canDeleteRequisition =>
      !isWorkingOffline &&
      hasPermission('REQUISAS_ELIMINAR') &&
      (isCurrentActorOwner || canManageAll) &&
      !_isDeletingRequisition;

  bool canRevokeParticipant(RequisitionParticipantSummary participant) {
    final role = participant.role.toUpperCase();
    return !isWorkingOffline &&
        (isCurrentActorOwner || canManageAll) &&
        hasPermission('REQUISAS_GESTIONAR_ACCESOS') &&
        participant.actorId != currentActorId &&
        (role == 'EDITOR' || role == 'VIEWER');
  }

  bool get canAcquire {
    final detail = _detail;
    if (detail == null || isWorkingOffline) return false;
    return _authorization.canAcquire(
      participants: detail.participants,
      actorId: currentActorId,
      status: detail.requisition.status,
    );
  }

  bool get supportsAndroidUsbAcquisition =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get supportsPhotoLibraryImport =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  List<RequisitionEvidence> get pendingEvidence {
    final items = (_detail?.evidence ?? const <RequisitionEvidence>[])
        .where(_isPendingEvidence)
        .toList();
    items.sort((left, right) => right.createdAt.compareTo(left.createdAt));
    return List.unmodifiable(items);
  }

  int get pendingEvidenceCount =>
      _detail?.evidence.where(_isPendingEvidence).length ?? 0;

  bool _isPendingEvidence(RequisitionEvidence evidence) => const {
    'PENDING_UPLOAD',
    'UPLOADING',
    'ERROR',
  }.contains(evidence.uploadStatus?.toUpperCase());

  int get failedEvidenceCount =>
      _detail?.evidence
          .where((item) => item.uploadStatus?.toUpperCase() == 'ERROR')
          .length ??
      0;

  bool get hasPendingEvidence => pendingEvidenceCount > 0;

  bool canDeleteEvidence(RequisitionEvidence evidence) {
    if (!hasPermission('REQUISAS_ELIMINAR_EVIDENCIA') ||
        !canModifyRequisition) {
      return false;
    }
    final requisitionStatus = _detail?.requisition.status;
    if (requisitionStatus != RequisitionStatus.draft &&
        requisitionStatus != RequisitionStatus.inProgress) {
      return false;
    }
    if (_uploadingEvidenceId == evidence.id) return false;
    final status = evidence.uploadStatus?.toUpperCase();
    if (evidence.isBackendRecord) {
      if (status != 'PENDING_UPLOAD' && status != 'AVAILABLE') return false;
    } else if (status != 'PENDING_UPLOAD' && status != 'ERROR') {
      return false;
    }
    if (isWorkingOffline && evidence.isBackendRecord) return false;
    // Una fila local cuyo FCE desapareció también debe poder retirarse; la
    // eliminación del repositorio tolera que el archivo ya no exista.
    return true;
  }

  String? _deletingEvidenceId;

  bool isDeletingEvidence(RequisitionEvidence evidence) =>
      _deletingEvidenceId == evidence.id;

  bool canUploadEvidence(RequisitionEvidence evidence) {
    if (!_authorization.canUploadEvidence || !canModifyRequisition) {
      return false;
    }
    if (isWorkingOffline ||
        _uploadingEvidenceId != null ||
        _isCancellingUpload) {
      return false;
    }
    final status = evidence.uploadStatus?.toUpperCase();
    return (status == 'PENDING_UPLOAD' || status == 'ERROR') &&
        evidence.localPath?.trim().isNotEmpty == true;
  }

  bool isUploadingEvidence(RequisitionEvidence evidence) =>
      _uploadingEvidenceId == evidence.id;

  int get offlineEvidenceTotalCount =>
      _detail?.evidence
          .where(
            (item) =>
                item.encrypted &&
                item.uploadStatus?.toUpperCase() == 'AVAILABLE' &&
                (item.contentUrl?.isNotEmpty ?? false),
          )
          .length ??
      0;

  int get offlineEvidenceAvailableCount =>
      _detail?.evidence
          .where(
            (item) =>
                item.encrypted &&
                item.uploadStatus?.toUpperCase() == 'AVAILABLE' &&
                (item.contentUrl?.isNotEmpty ?? false) &&
                (item.localPath?.isNotEmpty ?? false),
          )
          .length ??
      0;

  String get caseLinkQuery => _caseLinkQuery;
  EcosystemCaseSummary? get selectedCaseLinkCandidate =>
      _selectedCaseLinkCandidate;
  CaseLinkSearchPhase get caseLinkSearchPhase => _caseLinkSearchPhase;
  String? get caseLinkError => _caseLinkError;
  bool get isLinkingCase => _isLinkingCase;
  bool get isAddingParticipant => _isAddingParticipant;
  Set<String> get changingParticipantRoleActorIds =>
      Set.unmodifiable(_changingParticipantRoleActorIds);
  Map<String, String> get participantRoleErrors =>
      Map.unmodifiable(_participantRoleErrors);
  String get participantQuery => _participantQuery;
  RequisitionParticipantUser? get participantCandidate => _participantCandidate;
  ParticipantSearchPhase get participantSearchPhase => _participantSearchPhase;
  String? get participantError => _participantError;
  bool get canManageParticipants {
    if (!hasPermission('REQUISAS_GESTIONAR_ACCESOS')) return false;
    if (isWorkingOffline) return false;
    final status = _detail?.requisition.status;
    if (currentActorId == null ||
        (status != RequisitionStatus.draft &&
            status != RequisitionStatus.inProgress)) {
      return false;
    }
    return canManageAll ||
        (_detail?.participants.any(
              (participant) =>
                  participant.actorId == currentActorId &&
                  participant.role.toUpperCase() == 'OWNER',
            ) ??
            false);
  }

  void updateAuthorization(UserEntity? user) {
    final nextActorId = user?.id?.toString();
    final accountChanged = _currentActorId != nextActorId;
    final nextAuthorization = InspectorAuthorizationPolicy.fromUser(user);
    final authorizationChanged =
        !_sameSet(_authorization.permissions, nextAuthorization.permissions) ||
        !_sameSet(_authorization.roles, nextAuthorization.roles);
    final nameChanged = _currentActorName != user?.nombreCompleto;
    if (!accountChanged && !authorizationChanged && !nameChanged) return;
    _currentActorId = nextActorId;
    _currentActorName = user?.nombreCompleto;
    _authorization = nextAuthorization;
    final canReadDetail = nextAuthorization.hasPermission('REQUISAS_VER');
    final accessScopeChanged = accountChanged || authorizationChanged;
    if (accessScopeChanged) {
      _detail = null;
      _phase = canReadDetail
          ? RequisitionDetailPhase.loading
          : RequisitionDetailPhase.error;
      _errorMessage = canReadDetail
          ? null
          : 'Tu cuenta ya no tiene permiso para consultar requisas.';
      _uploadStatusTimer?.cancel();
      _uploadStatusTimer = null;
      final selected = _selectedEvidence;
      _selectedEvidence = const [];
      if (selected.isNotEmpty) {
        unawaited(_repository.releasePickedEvidence(selected));
      }
    }
    Timer.run(() {
      if (_disposed) return;
      if (accessScopeChanged && canReadDetail) unawaited(load());
      notifyListeners();
    });
  }

  bool _sameSet(Set<String> left, Set<String> right) =>
      left.length == right.length && left.containsAll(right);

  bool canChangeParticipantRole(RequisitionParticipantSummary participant) {
    final role = participant.role.toUpperCase();
    return canManageParticipants &&
        participant.actorId != currentActorId &&
        (role == 'EDITOR' || role == 'VIEWER');
  }

  bool get canLinkCase =>
      hasPermission('REQUISAS_VINCULAR_CASO') &&
      canModifyRequisition &&
      !isWorkingOffline &&
      _detail?.requisition.cud == null &&
      (_detail?.requisition.status == RequisitionStatus.draft ||
          _detail?.requisition.status == RequisitionStatus.inProgress);

  String participantName(RequisitionParticipantSummary participant) {
    if (participant.fullName?.trim().isNotEmpty ?? false) {
      return participant.fullName!.trim();
    }
    if (currentActorId == participant.actorId &&
        (currentActorName?.trim().isNotEmpty ?? false)) {
      return currentActorName!.trim();
    }
    return _knownParticipants[participant.actorId]?.fullName ??
        'Fiscal investigador asignado';
  }

  bool isParticipantAlreadyAdded(RequisitionParticipantUser user) {
    return _detail?.participants.any(
          (participant) => participant.actorId == user.id.toString(),
        ) ??
        false;
  }

  List<EvidenceCategorySummary> get evidenceCategories {
    final evidence = _detail?.evidence ?? const <RequisitionEvidence>[];
    return EvidenceCategory.values
        .map((category) {
          final items = evidence
              .where(
                (item) => switch (category) {
                  EvidenceCategory.images =>
                    item.type == RequisitionEvidenceType.image,
                  EvidenceCategory.videos =>
                    item.type == RequisitionEvidenceType.video,
                  EvidenceCategory.files =>
                    item.type != RequisitionEvidenceType.image &&
                        item.type != RequisitionEvidenceType.video,
                },
              )
              .toList();
          items.sort((left, right) {
            final leftPending = _isPendingEvidence(left);
            final rightPending = _isPendingEvidence(right);
            if (leftPending != rightPending) {
              return leftPending ? -1 : 1;
            }
            return right.createdAt.compareTo(left.createdAt);
          });
          final bytes = items.fold<int>(
            0,
            (total, item) => total + item.byteLength,
          );
          return EvidenceCategorySummary(
            category: category,
            items: List.unmodifiable(items),
            pendingCount: items.where(_isPendingEvidence).length,
            totalSizeLabel: _formatSize(bytes),
          );
        })
        .toList(growable: false);
  }

  Future<void> load() async {
    if (_disposed) return;
    if (!hasPermission('REQUISAS_VER')) {
      _detail = null;
      _phase = RequisitionDetailPhase.error;
      _errorMessage = 'Tu cuenta no tiene permiso para consultar esta requisa.';
      _safeNotify();
      return;
    }
    _connectivitySubscription ??= _connectivity.changes.listen((status) {
      final wasWorkingOffline = isWorkingOffline;
      _connectivityStatus = status;
      if (!_disposed) notifyListeners();
      if (!_disposed &&
          wasWorkingOffline &&
          status == ConnectivityStatus.online) {
        unawaited(_refreshRemoteAfterUpload());
      }
    });
    _changesSubscription ??= _repository.changes.listen((changedId) {
      if (changedId == requisitionId) unawaited(_reloadSilently());
    });
    _uploadProgressSubscription ??= _repository.uploadProgress.listen((
      progress,
    ) {
      if (progress.requisitionId != requisitionId || _disposed) return;
      _uploadProgress = progress;
      if (progress.isActive) {
        _isSyncing = true;
      } else if (_isSyncing && !_uploadRequestInFlight) {
        _isSyncing = false;
      }
      notifyListeners();
    });
    _offlineSyncProgressSubscription ??= _repository.offlineSyncProgress.listen(
      (progress) {
        if (progress.requisitionId != requisitionId || _disposed) return;
        if (progress.scope == EvidenceOfflineSyncScope.selectedEvidence) {
          if (!progress.isActive) unawaited(_reloadSilently());
          return;
        }
        final newlyAvailable =
            progress.completed > (_offlineSyncProgress?.completed ?? 0);
        _offlineSyncProgress = progress;
        _offlineSyncError = progress.errorMessage;
        _offlineSyncErrors = progress.errors;
        if (progress.isActive) {
          _isOfflineSyncing = true;
        } else if (!_waitingForOfflineReload) {
          _isOfflineSyncing = false;
        }
        notifyListeners();
        if (newlyAvailable && progress.isActive) {
          unawaited(_reloadSilently());
        }
      },
    );
    _phase = RequisitionDetailPhase.loading;
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      _detail = await _repository.getDetail(requisitionId);
      unawaited(refreshStorage());
      _updateUploadStatusPolling();
      _phase = RequisitionDetailPhase.content;
      _clearUploadStateWhenNoPendingEvidence();
    } catch (error) {
      if (error is RequisitionAccessRevokedException) {
        _detail = null;
      }
      _phase = RequisitionDetailPhase.error;
      _errorMessage = _messageFromError(
        error,
        fallback: 'No se pudo recuperar la requisa.',
      );
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _reloadSilently() {
    final inFlight = _silentReloadInFlight;
    if (inFlight != null) {
      _silentReloadQueued = true;
      return inFlight;
    }

    final future = () async {
      do {
        _silentReloadQueued = false;
        await _performSilentReload();
      } while (_silentReloadQueued && !_disposed);
    }();
    _silentReloadInFlight = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_silentReloadInFlight, future)) {
          _silentReloadInFlight = null;
        }
      }),
    );
    return future;
  }

  Future<void> _performSilentReload() async {
    try {
      final hadPendingEvidence = pendingEvidenceCount > 0;
      _detail = await _repository.getCachedDetail(requisitionId);
      _updateUploadStatusPolling();
      _phase = RequisitionDetailPhase.content;
      _clearUploadStateWhenNoPendingEvidence();
      if (!_disposed) notifyListeners();
      if (hadPendingEvidence && pendingEvidenceCount == 0) {
        unawaited(_refreshRemoteAfterUpload());
      }
    } on RequisitionAccessRevokedException {
      _detail = null;
      _phase = RequisitionDetailPhase.error;
      _errorMessage = 'Ya no tienes acceso a esta requisa.';
      if (!_disposed) notifyListeners();
    } catch (_) {
      // The existing detail remains visible until a deliberate retry.
    }
  }

  Future<void> _refreshRemoteAfterUpload() {
    final inFlight = _remoteUploadRefreshInFlight;
    if (inFlight != null) return inFlight;
    final refresh = _performRemoteRefreshAfterUpload();
    _remoteUploadRefreshInFlight = refresh;
    unawaited(
      refresh.whenComplete(() {
        if (identical(_remoteUploadRefreshInFlight, refresh)) {
          _remoteUploadRefreshInFlight = null;
        }
      }),
    );
    return refresh;
  }

  Future<void> _performRemoteRefreshAfterUpload() async {
    if (isWorkingOffline) return;
    try {
      final refreshed = await _repository.refreshDetail(requisitionId);
      if (_disposed) return;
      _detail = refreshed;
      _updateUploadStatusPolling();
      _phase = RequisitionDetailPhase.content;
      _clearUploadStateWhenNoPendingEvidence();
      notifyListeners();
    } on RequisitionAccessRevokedException {
      if (_disposed) return;
      _detail = null;
      _phase = RequisitionDetailPhase.error;
      _errorMessage = 'Ya no tienes acceso a esta requisa.';
      notifyListeners();
    } catch (_) {
      // La confirmación local de la outbox ya está visible. Una caída de la
      // lectura remota posterior no debe convertir una carga exitosa en error.
    }
  }

  Future<void> refresh() async {
    if (_disposed || _isRefreshing) return;
    if (_detail == null) {
      await load();
      return;
    }

    _isRefreshing = true;
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      _detail = await _repository.refreshDetail(requisitionId);
      _updateUploadStatusPolling();
      _phase = RequisitionDetailPhase.content;
      _clearUploadStateWhenNoPendingEvidence();
    } catch (error) {
      if (error is RequisitionAccessRevokedException) {
        _detail = null;
        _phase = RequisitionDetailPhase.error;
      }
      _errorMessage = _messageFromError(
        error,
        fallback: 'No se pudo actualizar el detalle de la requisa.',
      );
    } finally {
      _isRefreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> importEvidence({required bool imagesOnly}) async {
    final selected = await selectEvidence(imagesOnly: imagesOnly);
    if (selected.isEmpty) return false;
    return confirmSelectedEvidence();
  }

  List<RequisitionSubjectSummary> get importableSubjects =>
      _detail?.importableSubjects ?? const [];

  Future<List<ImportedEvidenceDraft>> selectEvidence({
    required bool imagesOnly,
    EvidencePickerSource source = EvidencePickerSource.files,
  }) async {
    if (_isSelectingEvidence || _isImporting || _disposed) {
      return const [];
    }
    if (!hasPermission('REQUISAS_CREAR_EVIDENCIA') || !canModifyRequisition) {
      _errorMessage =
          'No tienes permiso para agregar evidencias a esta requisa.';
      _safeNotify();
      return const [];
    }
    _isSelectingEvidence = true;
    _selectedEvidence = const [];
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final picked = await _repository.pickEvidence(
        imagesOnly: imagesOnly,
        source: source,
      );
      if (_disposed) {
        await _repository.releasePickedEvidence(picked ?? const []);
        return const [];
      }
      _selectedEvidence = picked ?? const [];
      return _selectedEvidence;
    } catch (error) {
      _errorMessage = _messageFromError(
        error,
        fallback: 'No se pudieron seleccionar los archivos.',
      );
      return const [];
    } finally {
      _isSelectingEvidence = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> clearSelectedEvidence() async {
    if (_selectedEvidence.isEmpty) return;
    final selected = _selectedEvidence;
    _selectedEvidence = const [];
    if (!_disposed) notifyListeners();
    await _repository.releasePickedEvidence(selected);
  }

  Future<bool> confirmSelectedEvidence({int? personId}) async {
    if (_isImporting || _disposed || _selectedEvidence.isEmpty) return false;
    if (!hasPermission('REQUISAS_CREAR_EVIDENCIA') || !canModifyRequisition) {
      _errorMessage =
          'No tienes permiso para agregar evidencias a esta requisa.';
      _safeNotify();
      await clearSelectedEvidence();
      return false;
    }
    if (personId != null &&
        !importableSubjects.any((subject) => subject.personId == personId)) {
      _errorMessage = 'Selecciona una persona de la requisa.';
      _safeNotify();
      return false;
    }
    _isImporting = true;
    _errorMessage = null;
    final selected = _selectedEvidence;
    var imported = false;
    if (!_disposed) notifyListeners();
    try {
      final sessionId = await ensureAcquisitionSession(
        sourcePlatform: 'FILE_CAST',
        transport: 'SYSTEM_PICKER',
      );
      if (sessionId != null) {
        final drafts = selected
            .map(
              (draft) => draft.copyWith(
                sessionId: sessionId,
                subjectPersonIds: [if (personId != null) personId],
              ),
            )
            .toList(growable: false);
        final result = await _repository.addImportedEvidenceBatch(
          requisitionId: requisitionId,
          evidence: drafts,
        );
        if (result != null) {
          _detail = result;
          _updateUploadStatusPolling();
          imported = true;
          _selectedEvidence = const [];
          _isSyncing = true;
          if (!_disposed) notifyListeners();
          unawaited(_syncImportedEvidence());
        }
      }
    } catch (error) {
      _errorMessage = _messageFromError(
        error,
        fallback: 'No se pudo registrar la evidencia localmente.',
      );
    }
    await _repository.releasePickedEvidence(selected);
    _selectedEvidence = const [];
    _isImporting = false;
    if (!_disposed) notifyListeners();
    return imported;
  }

  Future<void> _syncImportedEvidence() async {
    if (isWorkingOffline ||
        !_authorization.canUploadEvidence ||
        !canModifyRequisition) {
      _isSyncing = false;
      _uploadRequestInFlight = false;
      if (!_disposed) notifyListeners();
      return;
    }
    _uploadRequestInFlight = true;
    try {
      final synchronized = await _repository.syncPendingEvidence(
        requisitionId: requisitionId,
      );
      // Primero se refleja la confirmación local para que el badge y el total
      // cambien sin esperar otra petición. Luego se reconcilia en segundo
      // plano todo el detalle con la fuente remota.
      await _reloadSilently();
      await refreshStorage();
      if (synchronized > 0) {
        unawaited(_refreshRemoteAfterUpload());
      }
    } catch (error) {
      _errorMessage = _messageFromError(
        error,
        fallback: 'La evidencia quedó guardada y se reintentará más tarde.',
      );
    } finally {
      _uploadRequestInFlight = false;
      _isSyncing = false;
      if (!_disposed) notifyListeners();
    }
  }

  void retryPendingEvidence() {
    if (_isSyncing || _isCancellingUpload || _disposed || !hasPendingEvidence) {
      return;
    }
    if (!_authorization.canUploadEvidence || !canModifyRequisition) {
      _errorMessage =
          'No tienes permiso para cargar evidencias en esta requisa.';
      notifyListeners();
      return;
    }
    if (isWorkingOffline) {
      _errorMessage =
          'Las evidencias están guardadas localmente y se cargarán al recuperar conexión.';
      notifyListeners();
      return;
    }
    _isSyncing = true;
    _uploadProgress = null;
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    unawaited(_syncImportedEvidence());
  }

  Future<void> cancelPendingEvidenceSync() async {
    if (_disposed || _isCancellingUpload || !hasPendingEvidence) return;
    _isCancellingUpload = true;
    _isSyncing = false;
    if (!_disposed) notifyListeners();
    try {
      await _repository.cancelPendingEvidenceSync(requisitionId: requisitionId);
      _uploadProgress = null;
      await _reloadSilently();
    } catch (error) {
      _errorMessage = _messageFromError(
        error,
        fallback: 'No se pudo detener la sincronización. Intenta nuevamente.',
      );
    } finally {
      _isCancellingUpload = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> uploadPendingEvidence(RequisitionEvidence evidence) async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (isWorkingOffline) {
      return 'La evidencia está guardada localmente y se cargará al recuperar conexión.';
    }
    if (!canUploadEvidence(evidence)) {
      return 'La evidencia ya se está subiendo o no tiene una copia local disponible.';
    }

    _uploadingEvidenceId = evidence.id;
    _uploadRequestInFlight = true;
    _isSyncing = true;
    _uploadProgress = null;
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final synchronized = await _repository.syncEvidence(
        requisitionId: requisitionId,
        evidenceId: evidence.id,
      );
      await _reloadSilently();
      _clearUploadStateWhenNoPendingEvidence();
      if (!synchronized) {
        return 'No se pudo cargar la evidencia. Quedó guardada para volver a intentarlo.';
      }
      unawaited(_refreshRemoteAfterUpload());
      return null;
    } catch (error) {
      final message = _messageFromError(
        error,
        fallback:
            'No se pudo cargar la evidencia. Quedó guardada para volver a intentarlo.',
      );
      _errorMessage = message;
      await _reloadSilently();
      return message;
    } finally {
      _uploadingEvidenceId = null;
      _uploadRequestInFlight = false;
      _isSyncing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> deletePendingEvidence(RequisitionEvidence evidence) async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (!canDeleteEvidence(evidence)) {
      if (isWorkingOffline && evidence.isBackendRecord) {
        return 'Esta evidencia del servidor no puede eliminarse sin conexión.';
      }
      return 'La evidencia no se puede eliminar en su estado actual.';
    }
    if (_deletingEvidenceId != null) return 'Ya hay una eliminación en curso.';

    _deletingEvidenceId = evidence.id;
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      _detail = await _repository.deletePendingEvidence(
        requisitionId: requisitionId,
        evidence: evidence,
      );
      _updateUploadStatusPolling();
      await _reloadSilently();
      _clearUploadStateWhenNoPendingEvidence();
      _phase = RequisitionDetailPhase.content;
      return null;
    } catch (error) {
      final message = _messageFromError(
        error,
        fallback: 'No se pudo eliminar la evidencia.',
      );
      _errorMessage = message;
      return message;
    } finally {
      _deletingEvidenceId = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> renameEvidence(
    RequisitionEvidence evidence,
    String displayName,
  ) async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (!canEditEvidence) return 'No tienes permiso para editar evidencias.';
    final value = displayName.trim();
    if (value.isEmpty || value.length > 255) return 'El nombre no es válido.';
    if (isWorkingOffline && evidence.isBackendRecord) {
      return 'El nombre de una evidencia remota sólo puede cambiarse con conexión.';
    }
    try {
      _detail = await _repository.renameEvidence(
        requisitionId: requisitionId,
        evidence: evidence,
        displayName: value,
      );
      _safeNotify();
      return null;
    } catch (error) {
      return _messageFromError(
        error,
        fallback: 'No se pudo cambiar el nombre de la evidencia.',
      );
    }
  }

  Future<String?> setEvidenceSubject(
    RequisitionEvidence evidence,
    int personId,
  ) async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (!canEditEvidence) return 'No tienes permiso para editar evidencias.';
    if (isWorkingOffline) {
      return 'Los sujetos de una evidencia remota sólo pueden actualizarse con conexión.';
    }
    try {
      _detail = await _repository.setEvidenceSubjects(
        requisitionId: requisitionId,
        evidence: evidence,
        personIds: [personId],
      );
      _safeNotify();
      return null;
    } catch (error) {
      return _messageFromError(
        error,
        fallback: 'No se pudo actualizar el sujeto de la evidencia.',
      );
    }
  }

  void syncEvidenceForOffline() {
    if (_isOfflineSyncing || _disposed) return;
    if (!canCacheEvidenceOffline) {
      _offlineSyncError =
          'Solo puedes guardar evidencias offline de requisas en las que tienes acceso como participante.';
      _errorMessage = _offlineSyncError;
      notifyListeners();
      return;
    }
    if (isWorkingOffline) {
      _offlineSyncError =
          'Conéctate para descargar las evidencias que todavía están sólo en el servidor.';
      _errorMessage = _offlineSyncError;
      notifyListeners();
      return;
    }
    final evidence = _detail?.evidence;
    if (evidence == null || evidence.isEmpty) return;
    _isOfflineSyncing = true;
    _waitingForOfflineReload = true;
    _offlineSyncProgress = null;
    _offlineSyncError = null;
    _offlineSyncErrors = const [];
    _errorMessage = null;
    notifyListeners();
    unawaited(_syncEvidenceForOffline(evidence));
  }

  Future<void> _syncEvidenceForOffline(
    List<RequisitionEvidence> evidence,
  ) async {
    try {
      final result = await _repository.syncEvidenceForOffline(
        requisitionId: requisitionId,
        evidence: evidence,
      );
      if (result.hasFailures) {
        _offlineSyncErrors = result.errors;
        _offlineSyncError = result.errors.isEmpty
            ? 'Algunas evidencias no pudieron quedar disponibles offline.'
            : result.errors.first;
        _errorMessage = _offlineSyncError;
      } else if (result.total == 0) {
        _offlineSyncError =
            'No se encontraron evidencias disponibles para sincronizar offline.';
        _errorMessage = _offlineSyncError;
      }
      await _reloadSilently();
      await refreshStorage();
    } catch (error) {
      _offlineSyncError = _messageFromError(
        error,
        fallback: 'No se pudieron sincronizar las evidencias para uso offline.',
      );
      _offlineSyncErrors = [_offlineSyncError!];
      _errorMessage = _offlineSyncError;
    } finally {
      _waitingForOfflineReload = false;
      _isOfflineSyncing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<PreparedEvidencePreview> prepareEvidencePreview(
    RequisitionEvidence evidence, {
    String? administrativeReason,
    void Function(EvidenceOfflineSyncStage stage, double? downloadFraction)?
    onProgress,
  }) async {
    if (!canViewEvidence) {
      throw StateError('No tienes permiso para consultar evidencias.');
    }
    if (evidence.encrypted && !canReadEncryptedEvidence) {
      throw StateError(
        'Tu perfil puede consultar los metadatos, pero no tiene permiso para abrir el contenido cifrado.',
      );
    }
    final normalizedAdministrativeReason = administrativeReason?.trim();
    if (evidence.encrypted &&
        evidence.isBackendRecord &&
        requiresAdministrativeEvidenceReason &&
        (normalizedAdministrativeReason == null ||
            normalizedAdministrativeReason.length < 10 ||
            normalizedAdministrativeReason.length > 500)) {
      throw StateError(
        'Ingresa un motivo de al menos 10 caracteres para consultar esta evidencia como Superadmin.',
      );
    }
    var evidenceForPreview = evidence;
    // Una tarjeta puede conservar un snapshot anterior a la descarga offline.
    // Reconciliar la fila local antes de intentar acceder a la red evita
    // depender del cable de depuración para abrir una copia ya guardada.
    try {
      final cached = await _repository.getCachedDetail(requisitionId);
      for (final item in cached.evidence) {
        if (item.id == evidence.id) {
          evidenceForPreview = item;
          break;
        }
      }
    } on Object {
      // El snapshot visible sigue siendo válido para el flujo remoto.
    }
    if (!canViewEvidence ||
        (evidenceForPreview.encrypted && !canReadEncryptedEvidence)) {
      throw StateError('El acceso a esta evidencia ya no está autorizado.');
    }
    if (_needsOfflineRecovery(evidenceForPreview)) {
      if (!canCacheEvidenceOffline) {
        if (isWorkingOffline) {
          throw StateError(
            'La copia offline solo está disponible para requisas en las que participas.',
          );
        }
        return _previewService.prepare(
          evidenceForPreview,
          administrativeReason: normalizedAdministrativeReason,
          onProgress: onProgress,
        );
      }
      if (isWorkingOffline) {
        throw StateError(
          'Esta evidencia todavía no tiene una copia local disponible. '
          'Conéctate y usa “Sincronizar para uso offline”.',
        );
      }
      // EvidencePreviewSheet starts this future from initState. That happens
      // while Flutter is building the dialog, so notifying synchronously here
      // causes markNeedsBuild/setState during build. Yield to the event loop
      // before changing ViewModel state; this also keeps the preview usable
      // when the detail is rebuilt at the same time.
      await Future<void>.delayed(Duration.zero);
      if (_disposed) return _previewService.prepare(evidenceForPreview);

      EvidenceOfflineSyncResult result;
      final progressSubscription = onProgress == null
          ? null
          : _repository.offlineSyncProgress.listen((progress) {
              if (progress.requisitionId != requisitionId ||
                  progress.scope != EvidenceOfflineSyncScope.selectedEvidence ||
                  progress.currentEvidenceId != evidence.id) {
                return;
              }
              switch (progress.stage) {
                case EvidenceOfflineSyncStage.downloading:
                  onProgress(
                    EvidenceOfflineSyncStage.downloading,
                    progress.downloadFraction,
                  );
                  break;
                case EvidenceOfflineSyncStage.securing:
                  onProgress(EvidenceOfflineSyncStage.securing, null);
                  break;
                case EvidenceOfflineSyncStage.preparing ||
                    EvidenceOfflineSyncStage.completed ||
                    EvidenceOfflineSyncStage.error:
                  break;
              }
            });
      try {
        result = await _repository.syncEvidenceForOffline(
          requisitionId: requisitionId,
          evidence: [evidenceForPreview],
          scope: EvidenceOfflineSyncScope.selectedEvidence,
        );
        await _reloadSilently();
        await refreshStorage();
      } catch (error) {
        throw StateError(
          _messageFromError(
            error,
            fallback:
                'No se pudo descargar la evidencia. Puedes intentarlo nuevamente.',
          ),
        );
      } finally {
        await progressSubscription?.cancel();
      }
      if (result.hasFailures) {
        if (result.quotaExceeded) {
          return _previewService.prepare(
            evidenceForPreview,
            administrativeReason: normalizedAdministrativeReason,
            onProgress: onProgress,
          );
        }
        final reason = result.errors.isEmpty
            ? 'No se pudo descargar la evidencia.'
            : result.errors.first;
        final backgroundMessage = result.backgroundRetryScheduled
            ? ' La descarga continuará en segundo plano y recibirás un aviso cuando termine.'
            : ' Puedes intentarlo nuevamente.';
        throw StateError('$reason$backgroundMessage');
      }

      if (_disposed) {
        throw StateError(
          'La vista previa se cerró antes de completar la descarga.',
        );
      }
      if (!canViewEvidence || !canReadEncryptedEvidence) {
        throw StateError(
          'El acceso al contenido cifrado ya no está autorizado.',
        );
      }

      for (final item in _detail?.evidence ?? const <RequisitionEvidence>[]) {
        if (item.id == evidence.id) {
          evidenceForPreview = item;
          break;
        }
      }
      if (_needsOfflineRecovery(evidenceForPreview)) {
        throw StateError(
          'La copia local todavía no está disponible. '
          'Puedes intentarlo nuevamente.',
        );
      }
      onProgress?.call(EvidenceOfflineSyncStage.preparing, null);
    }
    return _previewService.prepare(
      evidenceForPreview,
      administrativeReason: normalizedAdministrativeReason,
      onProgress: onProgress,
    );
  }

  bool _needsOfflineRecovery(RequisitionEvidence evidence) {
    return evidence.encrypted &&
        evidence.uploadStatus?.toUpperCase() == 'AVAILABLE' &&
        (evidence.contentUrl?.isNotEmpty ?? false) &&
        (evidence.localPath == null || evidence.localPath!.isEmpty);
  }

  void _clearUploadStateWhenNoPendingEvidence() {
    if (pendingEvidenceCount != 0) return;
    _isSyncing = false;
    _uploadProgress = null;
  }

  void _updateUploadStatusPolling() {
    if (pendingEvidenceCount == 0) {
      _uploadStatusTimer?.cancel();
      _uploadStatusTimer = null;
      return;
    }
    // WorkManager actualiza SQLite desde otro isolate y no puede publicar en
    // el StreamController de esta pantalla. Esta reconciliación consulta solo
    // el snapshot local cacheado y permite observar el estado terminal sin
    // recargar el detalle remoto ni las miniaturas.
    _uploadStatusTimer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_reloadSilently()),
    );
  }

  Future<void> disposeEvidencePreview(PreparedEvidencePreview preview) =>
      _previewService.disposePreview(preview);

  Future<String?> ensureAcquisitionSession({
    required String sourcePlatform,
    required String transport,
  }) async {
    if (!_authorization.canStartAcquisition || !canModifyRequisition) {
      _errorMessage =
          'No tienes permiso para iniciar una adquisición en esta requisa.';
      _safeNotify();
      return null;
    }
    final existing = _detail?.sessionId.trim();
    if (existing != null && existing.isNotEmpty) return existing;
    if (_isCreatingSession || _disposed) return null;

    _isCreatingSession = true;
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      final sessionId = await _requisitionRepository.createAcquisitionSession(
        requisitionId: requisitionId,
        sourcePlatform: sourcePlatform,
        transport: transport,
      );
      await _reloadSilently();
      return sessionId;
    } catch (error) {
      _errorMessage = _messageFromError(
        error,
        fallback: 'No se pudo abrir la sesión de adquisición.',
      );
      return null;
    } finally {
      _isCreatingSession = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> finalizeRequisition() async {
    if (isWorkingOffline) {
      return 'La requisa sólo puede finalizarse cuando exista conexión con el servidor.';
    }
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (_isFinalizing) return 'Ya se está finalizando la requisa.';
    if (!canFinalize) {
      return 'La requisa no se puede finalizar en su estado actual.';
    }
    if (!canSeal) {
      const message =
          'No se puede sellar mientras existan evidencias pendientes de sincronización.';
      _errorMessage = message;
      if (!_disposed) notifyListeners();
      return message;
    }
    _isFinalizing = true;
    _errorMessage = null;
    if (!_disposed) notifyListeners();
    try {
      await _requisitionRepository.finalizeRequisition(requisitionId);
      try {
        _detail = await _repository.refreshDetail(requisitionId);
        _updateUploadStatusPolling();
        _phase = RequisitionDetailPhase.content;
        _clearUploadStateWhenNoPendingEvidence();
      } catch (_) {
        // La finalización fue confirmada. La lectura posterior se reintenta
        // sin presentar la mutación como fallida ni pedir repetirla.
        unawaited(refresh());
      }
      return null;
    } catch (error) {
      try {
        final refreshed = await _repository.refreshDetail(requisitionId);
        if (!_disposed &&
            refreshed.requisition.status == RequisitionStatus.finalized) {
          _detail = refreshed;
          _phase = RequisitionDetailPhase.content;
          return null;
        }
      } on Object {
        // Se conserva la clave de idempotencia para el siguiente intento.
      }
      final message = _messageFromError(
        error,
        fallback: 'No se pudo finalizar la requisa.',
      );
      _errorMessage = message;
      return message;
    } finally {
      _isFinalizing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> deleteRequisition() async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (!canDeleteRequisition) {
      return 'Solo el propietario puede eliminar la requisa con conexión.';
    }
    if (hasPendingEvidence || _isSyncing || _uploadingEvidenceId != null) {
      return 'Sincroniza o retira las evidencias pendientes antes de eliminar la requisa.';
    }
    _isDeletingRequisition = true;
    notifyListeners();
    try {
      await _requisitionRepository.deleteRequisition(requisitionId);
      _repository.forgetRequisition(requisitionId);
      return null;
    } catch (error) {
      return _messageFromError(
        error,
        fallback: 'No se pudo eliminar la requisa.',
      );
    } finally {
      _isDeletingRequisition = false;
      if (!_disposed) notifyListeners();
    }
  }

  void updateCaseLinkQuery(String value) {
    // La consulta se dispara únicamente al pulsar Buscar. El incremento del
    // token invalida una petición anterior si el texto cambia mientras llega
    // su respuesta.
    _caseLinkSearchToken++;
    _caseLinkQuery = value;
    _selectedCaseLinkCandidate = null;
    _caseLinkError = null;
    _caseLinkSearchPhase = CaseLinkSearchPhase.initial;
    if (!_disposed) notifyListeners();
  }

  Future<void> searchCaseLinkByCud() async {
    final query = _caseLinkQuery.trim();
    if (query.length < 4 || _disposed) return;
    if (!canLinkCase) {
      _caseLinkSearchPhase = CaseLinkSearchPhase.error;
      _caseLinkError = 'No tienes permiso para vincular casos a esta requisa.';
      notifyListeners();
      return;
    }
    if (isWorkingOffline) {
      _caseLinkSearchPhase = CaseLinkSearchPhase.error;
      _caseLinkError = 'La búsqueda de CUD requiere conexión.';
      notifyListeners();
      return;
    }
    final token = ++_caseLinkSearchToken;
    _caseLinkSearchPhase = CaseLinkSearchPhase.loading;
    _caseLinkError = null;
    if (!_disposed) notifyListeners();
    try {
      final caseSummary = await _creationRepository.searchCaseByCud(query);
      if (token != _caseLinkSearchToken || _disposed) return;
      _selectedCaseLinkCandidate = caseSummary;
      _caseLinkSearchPhase = caseSummary == null
          ? CaseLinkSearchPhase.empty
          : CaseLinkSearchPhase.content;
    } catch (error) {
      if (token != _caseLinkSearchToken || _disposed) return;
      _caseLinkSearchPhase = CaseLinkSearchPhase.error;
      _caseLinkError = _messageFromError(
        error,
        fallback: 'No se pudo buscar el CUD.',
      );
    }
    if (!_disposed) notifyListeners();
  }

  Future<String?> linkCase(EcosystemCaseSummary caseSummary) async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (_isLinkingCase) return 'Ya hay una vinculación en curso.';
    if (!canLinkCase) {
      return 'La requisa no admite vincular un caso en su estado actual.';
    }
    _isLinkingCase = true;
    _caseLinkError = null;
    if (!_disposed) notifyListeners();
    try {
      await _requisitionRepository.linkCase(
        requisitionId: requisitionId,
        externalCaseId: caseSummary.id > 0 ? caseSummary.id : null,
        cud: caseSummary.cud,
        type: caseSummary.type,
        division: caseSummary.division,
        subjects: caseSummary.subjects,
        participants: caseSummary.officials,
      );
      try {
        _detail = await _repository.refreshDetail(requisitionId);
        _updateUploadStatusPolling();
        _phase = RequisitionDetailPhase.content;
        _clearUploadStateWhenNoPendingEvidence();
      } catch (_) {
        // El vínculo ya fue confirmado por el backend. Si la lectura remota
        // posterior falla, reintentamos la lectura sin repetir el vínculo.
        unawaited(refresh());
      }
      _caseLinkQuery = '';
      _selectedCaseLinkCandidate = null;
      _caseLinkSearchPhase = CaseLinkSearchPhase.initial;
      return null;
    } catch (error) {
      final message = _messageFromError(
        error,
        fallback: 'No se pudo vincular el CUD.',
      );
      _caseLinkError = message;
      return message;
    } finally {
      _isLinkingCase = false;
      if (!_disposed) notifyListeners();
    }
  }

  void updateParticipantQuery(String value) {
    _participantSearchToken++;
    _participantQuery = value;
    _participantCandidate = null;
    _participantSearchPhase = ParticipantSearchPhase.initial;
    _participantError = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> searchParticipantUser() async {
    final query = _participantQuery.trim();
    if (query.length < 3 || _disposed) return;
    if (!canManageParticipants) {
      _participantSearchPhase = ParticipantSearchPhase.error;
      _participantError = 'No tienes permiso para gestionar participantes.';
      notifyListeners();
      return;
    }
    if (isWorkingOffline) {
      _participantSearchPhase = ParticipantSearchPhase.error;
      _participantError = 'La búsqueda de usuarios requiere conexión.';
      notifyListeners();
      return;
    }
    final token = ++_participantSearchToken;
    _participantCandidate = null;
    _participantSearchPhase = ParticipantSearchPhase.loading;
    _participantError = null;
    if (!_disposed) notifyListeners();
    try {
      final user = await _requisitionRepository.searchParticipantUserByCi(
        query,
      );
      if (token != _participantSearchToken || _disposed) return;
      _participantCandidate = user;
      _knownParticipants[user.id.toString()] = user;
      _participantSearchPhase = ParticipantSearchPhase.content;
    } catch (error) {
      if (token != _participantSearchToken || _disposed) return;
      _participantSearchPhase = ParticipantSearchPhase.error;
      _participantError = _messageFromError(
        error,
        fallback: 'No se encontró un usuario con ese CI.',
      );
    }
    if (!_disposed) notifyListeners();
  }

  Future<String?> addParticipant({
    required RequisitionParticipantRole role,
  }) async {
    final candidate = _participantCandidate;
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (_isAddingParticipant) {
      return 'Ya hay un fiscal investigador en proceso.';
    }
    if (!canManageParticipants) {
      return 'Solo el propietario puede agregar fiscales investigadores.';
    }
    if (candidate == null) {
      return 'Busca un usuario por CI antes de agregarlo.';
    }
    if (candidate.ci.trim() != _participantQuery.trim()) {
      return 'El CI cambió. Busca nuevamente al usuario antes de agregarlo.';
    }
    if (isParticipantAlreadyAdded(candidate)) {
      return 'Este usuario ya tiene acceso a la requisa.';
    }

    _isAddingParticipant = true;
    _participantError = null;
    if (!_disposed) notifyListeners();
    try {
      await _requisitionRepository.addParticipant(
        requisitionId: requisitionId,
        ci: candidate.ci,
        role: role,
      );
      try {
        _detail = await _repository.refreshDetail(requisitionId);
        _updateUploadStatusPolling();
        _phase = RequisitionDetailPhase.content;
        _clearUploadStateWhenNoPendingEvidence();
      } catch (_) {
        // El alta ya se confirmó; se conserva el resultado y se vuelve a
        // consultar el detalle sin duplicar la solicitud de escritura.
        unawaited(refresh());
      }
      _participantQuery = '';
      _participantCandidate = null;
      _participantSearchPhase = ParticipantSearchPhase.initial;
      return null;
    } catch (error) {
      try {
        final refreshed = await _repository.refreshDetail(requisitionId);
        if (!_disposed &&
            refreshed.participants.any(
              (participant) =>
                  participant.actorId == candidate.id.toString() &&
                  participant.role.toUpperCase() == role.apiValue,
            )) {
          _detail = refreshed;
          _participantQuery = '';
          _participantCandidate = null;
          _participantSearchPhase = ParticipantSearchPhase.initial;
          return null;
        }
      } on Object {
        // El siguiente intento conserva su Idempotency-Key.
      }
      final message = _messageFromError(
        error,
        fallback: 'No se pudo agregar al fiscal investigador.',
      );
      _participantError = message;
      return message;
    } finally {
      _isAddingParticipant = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> changeParticipantRole({
    required RequisitionParticipantSummary participant,
    required RequisitionParticipantRole role,
  }) async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (!canManageParticipants) {
      return 'Solo el propietario puede cambiar roles de fiscales investigadores.';
    }
    if (_changingParticipantRoleActorIds.isNotEmpty) {
      return 'Espera a que termine el cambio de rol en curso.';
    }
    RequisitionParticipantSummary? currentParticipant;
    for (final item
        in _detail?.participants ?? const <RequisitionParticipantSummary>[]) {
      if (item.actorId == participant.actorId) {
        currentParticipant = item;
        break;
      }
    }
    if (currentParticipant == null) {
      return 'No se puede cambiar el rol de este fiscal investigador.';
    }
    final target = currentParticipant;
    if (!canChangeParticipantRole(target)) {
      return 'No se puede cambiar el rol de este fiscal investigador.';
    }
    if (target.role.toUpperCase() == role.apiValue) return null;

    _changingParticipantRoleActorIds.add(target.actorId);
    _participantRoleErrors.remove(target.actorId);
    if (!_disposed) notifyListeners();
    try {
      await _requisitionRepository.changeParticipantRole(
        requisitionId: requisitionId,
        actorId: target.actorId,
        role: role,
      );
      if (_disposed) return null;

      final currentDetail = _detail;
      if (currentDetail != null) {
        _detail = currentDetail.withParticipantRole(
          actorId: target.actorId,
          role: role.apiValue,
        );
      }
      notifyListeners();

      try {
        final refreshed = await _repository.refreshDetail(requisitionId);
        if (_disposed) return null;
        _detail = refreshed;
        _updateUploadStatusPolling();
        _phase = RequisitionDetailPhase.content;
      } catch (_) {
        // El PATCH confirmó el cambio; conserva ese rol y reintenta la lectura.
        unawaited(refresh());
      }
      return null;
    } catch (error) {
      final message = _participantRoleErrorMessage(
        error,
      );
      var roleWasApplied = false;
      if (!_disposed) {
        try {
          final refreshed = await _repository.refreshDetail(requisitionId);
          if (!_disposed) {
            _detail = refreshed;
            _updateUploadStatusPolling();
            _phase = RequisitionDetailPhase.content;
            roleWasApplied = refreshed.participants.any(
              (item) =>
                  item.actorId == target.actorId &&
                  item.role.toUpperCase() == role.apiValue,
            );
          }
        } catch (_) {
          // Conserva el snapshot local si también falla la lectura remota.
        }
      }
      if (roleWasApplied) {
        _participantRoleErrors.remove(target.actorId);
        return null;
      }
      _participantRoleErrors[target.actorId] = message;
      return message;
    } finally {
      _changingParticipantRoleActorIds.remove(target.actorId);
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> revokeParticipantAccess(
    RequisitionParticipantSummary participant,
  ) async {
    if (_disposed) return 'El detalle de la requisa ya no está disponible.';
    if (!canRevokeParticipant(participant)) {
      return 'Solo el propietario puede retirar a un fiscal investigador.';
    }
    if (_changingParticipantRoleActorIds.isNotEmpty) {
      return 'Espera a que termine el cambio de participantes en curso.';
    }
    final exists =
        _detail?.participants.any(
          (item) => item.actorId == participant.actorId,
        ) ??
        false;
    if (!exists) return 'El fiscal investigador ya no tiene acceso.';

    _changingParticipantRoleActorIds.add(participant.actorId);
    _participantRoleErrors.remove(participant.actorId);
    notifyListeners();
    try {
      await _requisitionRepository.revokeParticipantAccess(
        requisitionId: requisitionId,
        actorId: participant.actorId,
      );
      if (_disposed) return null;
      _detail = _detail?.withoutParticipant(participant.actorId);
      notifyListeners();
      try {
        _detail = await _repository.refreshDetail(requisitionId);
      } on Object {
        // La baja fue confirmada; se conserva la lista y se reintenta la lectura.
        unawaited(refresh());
      }
      return null;
    } catch (error) {
      final message = _messageFromError(
        error,
        fallback: 'No se pudo retirar al fiscal investigador.',
      );
      _participantRoleErrors[participant.actorId] = message;
      return message;
    } finally {
      _changingParticipantRoleActorIds.remove(participant.actorId);
      if (!_disposed) notifyListeners();
    }
  }

  String _messageFromError(Object error, {required String fallback}) {
    final message = error.toString().replaceFirst('Bad state: ', '').trim();
    final normalized = message.toLowerCase();
    if (normalized.contains('timeout') ||
        normalized.contains('bloqueo de sincronización local')) {
      return 'La sincronización local está ocupada. Se reintentará automáticamente.';
    }
    if (message.contains('SqfliteSqlCipherOpenDatabaseOptions') ||
        message.contains('SqfliteOpenDatabaseOptions')) {
      return 'La base local cifrada no pudo abrirse. Actualiza la aplicación '
          'y vuelve a intentar; la evidencia remota no se eliminó.';
    }
    return message.isEmpty ? fallback : message;
  }

  String _participantRoleErrorMessage(Object error) {
    final message = error.toString().replaceFirst('Bad state: ', '').trim();
    final normalized = message.toLowerCase();
    if (normalized.contains('timeout') ||
        normalized.contains('socket') ||
        normalized.contains('network') ||
        normalized.contains('connection') ||
        normalized.contains('conexión')) {
      return 'No se pudo confirmar el cambio de rol. Revisa la conexión; '
          'vuelve a cargar los fiscales investigadores y revisa el rol vigente.';
    }
    return message.isEmpty
        ? 'No se pudo cambiar el rol del fiscal investigador.'
        : message;
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / 1024).ceil()} KB';
  }

  @override
  void dispose() {
    if (!_isImporting && _selectedEvidence.isNotEmpty) {
      unawaited(_repository.releasePickedEvidence(_selectedEvidence));
      _selectedEvidence = const [];
    }
    _disposed = true;
    _changesSubscription?.cancel();
    _connectivitySubscription?.cancel();
    _uploadProgressSubscription?.cancel();
    _offlineSyncProgressSubscription?.cancel();
    _uploadStatusTimer?.cancel();
    _knownParticipants.clear();
    super.dispose();
  }
}
