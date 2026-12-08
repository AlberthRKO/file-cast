import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'evidence_storage_state.freezed.dart';

@freezed
abstract class EvidenceStorageState with _$EvidenceStorageState {
  const factory EvidenceStorageState({
    @Default(true) bool isLoading,
    @Default(false) bool isReleasing,
    EvidenceStorageSummary? summary,
    @Default(<EvidenceStorageCopy>[]) List<EvidenceStorageCopy> copies,
    @Default(<String>{}) Set<String> selectedIds,
    @Default(0) int releaseProgress,
    String? errorMessage,
    String? successMessage,
  }) = _EvidenceStorageState;
}
