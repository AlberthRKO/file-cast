import 'package:file_cast/domain/repositories/evidence_storage_repository.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/ui/features/storage/view_models/evidence_storage_state.dart';
import 'package:flutter/foundation.dart';

class EvidenceStorageViewModel extends ChangeNotifier {
  EvidenceStorageViewModel({
    required EvidenceStorageRepository repository,
    this.requisitionId,
  }) : _repository = repository;

  final EvidenceStorageRepository _repository;
  final String? requisitionId;
  EvidenceStorageState _state = const EvidenceStorageState();
  EvidenceStorageState get state => _state;
  Map<String, String> _requisitionReferences = const {};
  Set<String> _discardablePendingIds = const {};
  Set<String> _uploadedCopiesWithCachedReceipt = const {};
  Map<String, RequisitionEvidenceType> _evidenceTypes = const {};

  String requisitionReferenceFor(String id) =>
      _requisitionReferences[id] ??
      'Requisa ${id.length <= 8 ? id : id.substring(0, 8)}';

  bool canDiscardPending(String evidenceId) =>
      _discardablePendingIds.contains(evidenceId);

  bool canReleaseUploadedCopy(String evidenceId) =>
      _uploadedCopiesWithCachedReceipt.contains(evidenceId);

  RequisitionEvidenceType evidenceTypeFor(String evidenceId) =>
      _evidenceTypes[evidenceId] ?? RequisitionEvidenceType.other;

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> load() async {
    if (_disposed) return;
    _state = _state.copyWith(isLoading: true, errorMessage: null);
    notifyListeners();
    try {
      final summaryFuture = _repository.summary(requisitionId: requisitionId);
      final copiesFuture = _repository.copies(requisitionId: requisitionId);
      final evidenceTypesFuture = _repository.evidenceTypes(
        requisitionId: requisitionId,
      );
      final referencesFuture = _repository.requisitionReferences(
        requisitionId: requisitionId,
      );
      final discardableFuture = _repository.locallyDiscardablePendingIds(
        requisitionId: requisitionId,
      );
      final releasableFuture = _repository.uploadedCopiesWithCachedReceipt(
        requisitionId: requisitionId,
      );
      final summary = await summaryFuture;
      final copies = await copiesFuture;
      _evidenceTypes = await evidenceTypesFuture;
      _requisitionReferences = await referencesFuture;
      _discardablePendingIds = await discardableFuture;
      _uploadedCopiesWithCachedReceipt = await releasableFuture;
      if (_disposed) return;
      _state = _state.copyWith(
        isLoading: false,
        summary: summary,
        copies: copies,
        selectedIds: {
          for (final copy in copies)
            if (!copy.pendingUpload &&
                _uploadedCopiesWithCachedReceipt.contains(copy.evidenceId) &&
                _state.selectedIds.contains(copy.evidenceId))
              copy.evidenceId,
        },
      );
    } catch (error) {
      if (_disposed) return;
      _state = _state.copyWith(
        isLoading: false,
        errorMessage: error.toString(),
      );
    }
    notifyListeners();
  }

  void toggleSelection(String evidenceId) {
    if (_disposed || _state.isReleasing) return;
    final copy = _state.copies
        .where((item) => item.evidenceId == evidenceId)
        .firstOrNull;
    if (copy == null ||
        copy.pendingUpload ||
        !canReleaseUploadedCopy(evidenceId)) {
      return;
    }
    final selected = {..._state.selectedIds};
    if (!selected.add(evidenceId)) selected.remove(evidenceId);
    _state = _state.copyWith(selectedIds: selected);
    notifyListeners();
  }

  void selectAllReleasable() {
    if (_disposed || _state.isReleasing) return;
    final ids = {
      for (final copy in _state.copies)
        if (!copy.pendingUpload && canReleaseUploadedCopy(copy.evidenceId))
          copy.evidenceId,
    };
    _state = _state.copyWith(
      selectedIds: _state.selectedIds.length == ids.length ? <String>{} : ids,
    );
    notifyListeners();
  }

  Future<int> releaseSelected() async {
    if (_disposed || _state.isReleasing) return 0;
    final selected = _state.copies
        .where(
          (copy) =>
              !copy.pendingUpload &&
              canReleaseUploadedCopy(copy.evidenceId) &&
              _state.selectedIds.contains(copy.evidenceId),
        )
        .toList(growable: false);
    if (selected.isEmpty) return 0;
    _state = _state.copyWith(
      isReleasing: true,
      releaseProgress: 0,
      errorMessage: null,
      successMessage: null,
    );
    notifyListeners();
    var released = 0;
    final errors = <String>[];
    for (final copy in selected) {
      try {
        await _repository.releaseCopy(
          requisitionId: copy.requisitionId,
          evidenceId: copy.evidenceId,
        );
        released++;
      } catch (error) {
        errors.add(
          '${copy.name}: ${error.toString().replaceFirst('Bad state: ', '')}',
        );
      }
      if (_disposed) return released;
      _state = _state.copyWith(releaseProgress: released + errors.length);
      notifyListeners();
    }
    if (_disposed) return released;
    _state = _state.copyWith(
      isReleasing: false,
      selectedIds: <String>{},
      successMessage: released == 0
          ? null
          : 'Se liberaron $released copias locales.',
      errorMessage: errors.isEmpty ? null : errors.first,
    );
    await load();
    if (!_disposed && errors.isNotEmpty) {
      _state = _state.copyWith(errorMessage: errors.first);
      notifyListeners();
    }
    return released;
  }

  Future<bool> releaseCopy(String requisitionId, String evidenceId) async {
    if (_disposed || _state.isReleasing) return false;
    _state = _state.copyWith(
      isReleasing: true,
      releaseProgress: 0,
      errorMessage: null,
      successMessage: null,
    );
    notifyListeners();
    try {
      await _repository.releaseCopy(
        requisitionId: requisitionId,
        evidenceId: evidenceId,
      );
      if (_disposed) return false;
      _state = _state.copyWith(
        isReleasing: false,
        successMessage: 'La copia se liberó de este dispositivo.',
      );
      await load();
      return true;
    } catch (error) {
      if (_disposed) return false;
      _state = _state.copyWith(
        isReleasing: false,
        errorMessage: error.toString().replaceFirst('Bad state: ', ''),
      );
      notifyListeners();
      return false;
    }
  }

  Future<bool> discardPendingCopy(
    String requisitionId,
    String evidenceId,
  ) async {
    if (_disposed || _state.isReleasing || !canDiscardPending(evidenceId)) {
      return false;
    }
    _state = _state.copyWith(
      isReleasing: true,
      errorMessage: null,
      successMessage: null,
    );
    notifyListeners();
    try {
      await _repository.discardPendingCopy(
        requisitionId: requisitionId,
        evidenceId: evidenceId,
      );
      if (_disposed) return false;
      _state = _state.copyWith(isReleasing: false);
      await load();
      return true;
    } catch (error) {
      if (_disposed) return false;
      _state = _state.copyWith(
        isReleasing: false,
        errorMessage: error.toString().replaceFirst('Bad state: ', ''),
      );
      notifyListeners();
      return false;
    }
  }

  Future<bool> verifyUploadedCopy(
    String requisitionId,
    String evidenceId,
  ) async {
    if (_disposed || _state.isReleasing) return false;
    _state = _state.copyWith(
      isReleasing: true,
      errorMessage: null,
      successMessage: null,
    );
    notifyListeners();
    try {
      await _repository.verifyUploadedCopy(
        requisitionId: requisitionId,
        evidenceId: evidenceId,
      );
      if (_disposed) return false;
      _state = _state.copyWith(isReleasing: false);
      await load();
      return true;
    } catch (error) {
      if (_disposed) return false;
      _state = _state.copyWith(
        isReleasing: false,
        errorMessage: error.toString().replaceFirst('Bad state: ', ''),
      );
      notifyListeners();
      return false;
    }
  }
}
