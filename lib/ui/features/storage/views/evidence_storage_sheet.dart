import 'dart:math' as math;

import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/repositories/evidence_storage_repository.dart';
import 'package:file_cast/domain/services/evidence_decryption_service.dart';
import 'package:file_cast/domain/services/evidence_image_thumbnail_service.dart';
import 'package:file_cast/domain/services/evidence_video_thumbnail_service.dart';
import 'package:file_cast/ui/core/feedback/app_feedback.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/core/widgets/app_modal_bottom_sheet.dart';
import 'package:file_cast/ui/core/widgets/evidence_thumbnail.dart';
import 'package:file_cast/ui/core/widgets/evidence_video_thumbnail.dart';
import 'package:file_cast/ui/features/storage/view_models/evidence_storage_view_model.dart';
import 'package:file_cast/ui/features/storage/widgets/automatic_offline_storage_card.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_capacity_meter.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_format.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_summary_metric.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

class EvidenceStorageSheet extends StatelessWidget {
  const EvidenceStorageSheet({
    this.requisitionId,
    this.requisitionReference,
    this.onReleased,
    super.key,
  });

  final String? requisitionId;
  final String? requisitionReference;
  final VoidCallback? onReleased;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (context) => EvidenceStorageViewModel(
      repository: context.read<EvidenceStorageRepository>(),
      requisitionId: requisitionId,
    )..load(),
    child: _StorageSheetContent(
      requisitionId: requisitionId,
      requisitionReference: requisitionReference,
      onReleased: onReleased,
      imageThumbnailService: context.read<EvidenceImageThumbnailService>(),
      videoThumbnailService: context.read<EvidenceVideoThumbnailService>(),
      decryptionService: context.read<EvidenceDecryptionService>(),
    ),
  );
}

class _StorageSheetContent extends StatelessWidget {
  const _StorageSheetContent({
    required this.imageThumbnailService,
    required this.videoThumbnailService,
    required this.decryptionService,
    this.requisitionId,
    this.requisitionReference,
    this.onReleased,
  });

  final String? requisitionId;
  final String? requisitionReference;
  final VoidCallback? onReleased;
  final EvidenceImageThumbnailService imageThumbnailService;
  final EvidenceVideoThumbnailService videoThumbnailService;
  final EvidenceDecryptionService decryptionService;

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<EvidenceStorageViewModel>();
    final state = viewModel.state;
    final theme = Theme.of(context);
    final summary = state.summary;
    final releasableCopies = state.copies
        .where(
          (copy) =>
              !copy.pendingUpload &&
              viewModel.canReleaseUploadedCopy(copy.evidenceId),
        )
        .toList(growable: false);
    final selectedBytes = releasableCopies
        .where((copy) => state.selectedIds.contains(copy.evidenceId))
        .fold<int>(0, (sum, copy) => sum + copy.byteLength);
    final viewportHeight = MediaQuery.sizeOf(context).height;

    return Material(
      color: theme.cardColor,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.l),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxHeight = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : viewportHeight;
          return SizedBox(
            height: math.min(maxHeight, 720),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.m,
                  AppSpace.s,
                  AppSpace.m,
                  AppSpace.s,
                ),
                child: Column(
                  children: [
                    _StorageSheetHeader(
                      requisitionReference: requisitionId == null
                          ? null
                          : requisitionReference,
                    ),
                    const SizedBox(height: AppSpace.s),
                    Expanded(
                      child: CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: _StorageOverview(
                              summary: summary,
                              isRequisitionScoped: requisitionId != null,
                            ),
                          ),
                          if (state.errorMessage != null)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpace.s,
                                ),
                                child: _StorageMessage(
                                  message: state.errorMessage!,
                                  isError: true,
                                ),
                              ),
                            ),
                          if (releasableCopies.isNotEmpty)
                            SliverToBoxAdapter(
                              child: _SelectionActions(
                                selectedCount: state.selectedIds.length,
                                releasableCount: releasableCopies.length,
                                selectedBytes: selectedBytes,
                                isBusy: state.isReleasing,
                                releaseProgress: state.releaseProgress,
                                onSelectAll: viewModel.selectAllReleasable,
                                onReleaseSelected: () =>
                                    _confirmReleaseSelected(
                                      context,
                                      viewModel,
                                      selectedBytes,
                                    ),
                              ),
                            ),
                          if (state.isLoading)
                            const SliverFillRemaining(
                              hasScrollBody: false,
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            )
                          else if (state.copies.isEmpty)
                            const SliverFillRemaining(
                              hasScrollBody: false,
                              child: Center(
                                child: Text(
                                  'No hay copias locales que gestionar.',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            )
                          else
                            SliverPadding(
                              padding: const EdgeInsets.only(
                                top: AppSpace.s,
                                bottom: AppSpace.m,
                              ),
                              sliver: SliverList.builder(
                                itemCount: state.copies.length,
                                itemBuilder: (context, index) {
                                  final copy = state.copies[index];
                                  return Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: AppSpace.s,
                                    ),
                                    child: _LocalCopyCard(
                                      copy: copy,
                                      requisitionReference:
                                          requisitionId == null
                                          ? viewModel.requisitionReferenceFor(
                                              copy.requisitionId,
                                            )
                                          : null,
                                      thumbnailData: viewModel.thumbnailDataFor(
                                        copy.evidenceId,
                                      ),
                                      imageThumbnailService:
                                          imageThumbnailService,
                                      videoThumbnailService:
                                          videoThumbnailService,
                                      decryptionService: decryptionService,
                                      isSelected: state.selectedIds.contains(
                                        copy.evidenceId,
                                      ),
                                      isReleasable: viewModel
                                          .canReleaseUploadedCopy(
                                            copy.evidenceId,
                                          ),
                                      canDiscardPending: viewModel
                                          .canDiscardPending(copy.evidenceId),
                                      isBusy: state.isReleasing,
                                      onSelectionChanged: () =>
                                          viewModel.toggleSelection(
                                            copy.evidenceId,
                                          ),
                                      onRelease: () => _confirmRelease(
                                        context,
                                        viewModel,
                                        copy,
                                      ),
                                      onVerify: () => _verifyUploadedCopy(
                                        context,
                                        viewModel,
                                        copy,
                                      ),
                                      onDiscard: () => _confirmDiscardPending(
                                        context,
                                        viewModel,
                                        copy,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmRelease(
    BuildContext context,
    EvidenceStorageViewModel viewModel,
    EvidenceStorageCopy copy,
  ) async {
    final confirmed = await showAppModalBottomSheet<bool>(
      context: context,
      maxWidth: 520,
      builder: (sheetContext) => _ConfirmStorageActionSheet(
        title: 'Liberar copia de este teléfono',
        message:
            'Se borrarán ${formatStorageBytes(copy.byteLength)} del almacenamiento local. Esta acción no elimina el registro del servidor. Para volver a abrirla necesitarás conexión y conservar acceso a la requisa. La subida y la clave remota se verificaron previamente; este borrado no consulta el servidor.',
        confirmLabel: 'Liberar copia',
        asset: 'delete.svg',
        isDestructive: false,
        onCancel: () => Navigator.of(sheetContext).pop(false),
        onConfirm: () => Navigator.of(sheetContext).pop(true),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    if (await viewModel.releaseCopy(copy.requisitionId, copy.evidenceId)) {
      if (!context.mounted) return;
      onReleased?.call();
      await showAppSuccessBottomSheet(
        context,
        'La copia local se liberó. No se modificó el registro del servidor.',
      );
    }
  }

  Future<void> _confirmReleaseSelected(
    BuildContext context,
    EvidenceStorageViewModel viewModel,
    int selectedBytes,
  ) async {
    final confirmed = await showAppModalBottomSheet<bool>(
      context: context,
      maxWidth: 520,
      builder: (sheetContext) => _ConfirmStorageActionSheet(
        title: 'Liberar copias seleccionadas',
        message:
            'Se borrarán aproximadamente ${formatStorageBytes(selectedBytes)} del teléfono. Esta acción no elimina los registros del servidor. Cada copia tiene guardado localmente su comprobante de subida y validación de clave, así que puede completarse sin conexión.',
        confirmLabel: 'Liberar seleccionadas',
        asset: 'delete.svg',
        isDestructive: false,
        onCancel: () => Navigator.of(sheetContext).pop(false),
        onConfirm: () => Navigator.of(sheetContext).pop(true),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final released = await viewModel.releaseSelected();
    if (released > 0 && context.mounted) {
      onReleased?.call();
      await showAppSuccessBottomSheet(
        context,
        'Se liberaron $released ${released == 1 ? 'copia local' : 'copias locales'}. No se modificaron los registros del servidor.',
      );
    }
  }

  Future<void> _verifyUploadedCopy(
    BuildContext context,
    EvidenceStorageViewModel viewModel,
    EvidenceStorageCopy copy,
  ) async {
    if (await viewModel.verifyUploadedCopy(
      copy.requisitionId,
      copy.evidenceId,
    )) {
      if (!context.mounted) return;
      await showAppSuccessBottomSheet(
        context,
        'La subida quedó verificada en este teléfono. Ya puedes liberar la copia incluso sin conexión.',
      );
    }
  }

  Future<void> _confirmDiscardPending(
    BuildContext context,
    EvidenceStorageViewModel viewModel,
    EvidenceStorageCopy copy,
  ) async {
    final confirmed = await showAppModalBottomSheet<bool>(
      context: context,
      maxWidth: 520,
      builder: (sheetContext) => _ConfirmStorageActionSheet(
        title: 'Eliminar evidencia pendiente',
        message:
            'Se borrará “${copy.name}” del teléfono y de la cola local. Esta evidencia nunca se subirá y la acción no se puede deshacer. Solo está disponible si aún no se ha intentado sincronizar.',
        confirmLabel: 'Eliminar evidencia',
        asset: 'delete.svg',
        isDestructive: true,
        onCancel: () => Navigator.of(sheetContext).pop(false),
        onConfirm: () => Navigator.of(sheetContext).pop(true),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    if (await viewModel.discardPendingCopy(
      copy.requisitionId,
      copy.evidenceId,
    )) {
      if (!context.mounted) return;
      onReleased?.call();
      await showAppSuccessBottomSheet(
        context,
        'La evidencia pendiente se eliminó del teléfono y de la cola local.',
        title: 'Evidencia eliminada',
      );
    }
  }
}

class _StorageSheetHeader extends StatelessWidget {
  const _StorageSheetHeader({this.requisitionReference});

  final String? requisitionReference;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Container(
          width: AppSize.minTouchTarget,
          height: AppSize.minTouchTarget,
          padding: const EdgeInsets.all(AppSpace.s),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(AppRadius.m),
          ),
          child: SvgPicture.asset(
            'assets/images/icons/files.svg',
            colorFilter: ColorFilter.mode(scheme.primary, BlendMode.srcIn),
          ),
        ),
        const SizedBox(width: AppSpace.s),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Gestionar copias locales',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                requisitionReference ??
                    'Libera espacio sin afectar evidencias ya subidas.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Cerrar',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

class _StorageOverview extends StatelessWidget {
  const _StorageOverview({
    required this.summary,
    required this.isRequisitionScoped,
  });

  final EvidenceStorageSummary? summary;
  final bool isRequisitionScoped;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = summary;
    final appBytes = value == null
        ? 0
        : value.pendingBytes +
              value.offlineBytes +
              value.thumbnailBytes +
              value.temporaryBytes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: theme.cardColor,
            borderRadius: BorderRadius.circular(AppRadius.m),
            border: Border.all(
              color: theme.colorScheme.outline.withValues(alpha: .16),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .04),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          padding: const EdgeInsets.all(AppSpace.s),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StorageCapacityMeter(capacity: value?.capacity),
              if (value != null) ...[
                const SizedBox(height: AppSpace.s),
                Wrap(
                  spacing: AppSpace.m,
                  runSpacing: AppSpace.m,
                  children: [
                    StorageSummaryMetric(
                      asset: 'files.svg',
                      label: 'App Inspector:',
                      value: formatStorageBytes(appBytes),
                    ),
                    if (value.requisitionOfflineBytes > 0)
                      StorageSummaryMetric(
                        asset: 'contrato.svg',
                        label: 'Esta requisa:',
                        value: formatStorageBytes(
                          value.requisitionOfflineBytes,
                        ),
                      ),
                    if (value.pendingBytes > 0)
                      StorageSummaryMetric(
                        asset: 'upload.svg',
                        label: isRequisitionScoped
                            ? 'Pendiente total'
                            : 'Pendiente',
                        value: formatStorageBytes(value.pendingBytes),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (value != null && value.automaticOfflineQuotaBytes > 0) ...[
          const SizedBox(height: AppSpace.s),
          AutomaticOfflineStorageCard(
            usedBytes: value.automaticOfflineBytes,
            limitBytes: value.automaticOfflineQuotaBytes,
          ),
        ],
      ],
    );
  }
}

class _SelectionActions extends StatelessWidget {
  const _SelectionActions({
    required this.selectedCount,
    required this.releasableCount,
    required this.selectedBytes,
    required this.isBusy,
    required this.releaseProgress,
    required this.onSelectAll,
    required this.onReleaseSelected,
  });

  final int selectedCount;
  final int releasableCount;
  final int selectedBytes;
  final bool isBusy;
  final int releaseProgress;
  final VoidCallback onSelectAll;
  final VoidCallback onReleaseSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpace.s,
            runSpacing: AppSpace.xs,
            children: [
              TextButton(
                onPressed: isBusy ? null : onSelectAll,
                child: Text(
                  selectedCount == releasableCount
                      ? 'Quitar selección'
                      : 'Seleccionar todas',
                ),
              ),
              if (selectedCount > 0)
                FilledButton.icon(
                  onPressed: isBusy ? null : onReleaseSelected,
                  icon: SvgPicture.asset(
                    'assets/images/icons/delete.svg',
                    width: AppSize.iconS,
                    height: AppSize.iconS,
                    colorFilter: ColorFilter.mode(
                      theme.colorScheme.onPrimary,
                      BlendMode.srcIn,
                    ),
                  ),
                  label: Text('Liberar ${formatStorageBytes(selectedBytes)}'),
                ),
            ],
          ),
          if (isBusy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: AppSpace.xs),
            Text(
              'Copias procesadas: $releaseProgress',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _LocalCopyCard extends StatelessWidget {
  const _LocalCopyCard({
    required this.copy,
    required this.requisitionReference,
    required this.thumbnailData,
    required this.imageThumbnailService,
    required this.videoThumbnailService,
    required this.decryptionService,
    required this.isSelected,
    required this.isReleasable,
    required this.canDiscardPending,
    required this.isBusy,
    required this.onSelectionChanged,
    required this.onRelease,
    required this.onVerify,
    required this.onDiscard,
  });

  final EvidenceStorageCopy copy;
  final String? requisitionReference;
  final EvidenceStorageThumbnailData? thumbnailData;
  final EvidenceImageThumbnailService imageThumbnailService;
  final EvidenceVideoThumbnailService videoThumbnailService;
  final EvidenceDecryptionService decryptionService;
  final bool isSelected;
  final bool isReleasable;
  final bool canDiscardPending;
  final bool isBusy;
  final VoidCallback onSelectionChanged;
  final VoidCallback onRelease;
  final VoidCallback onVerify;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final canSelect = !copy.pendingUpload && isReleasable && !isBusy;
    final status = copy.pendingUpload
        ? canDiscardPending
              ? 'Pendiente local · sin intento de subida'
              : 'Pendiente de subir · sincronización iniciada'
        : isReleasable
        ? null
        : 'Subida sin verificar';
    final evidenceType = thumbnailData?.type ?? RequisitionEvidenceType.other;
    final iconAsset = switch (evidenceType) {
      RequisitionEvidenceType.image => 'gallery.svg',
      RequisitionEvidenceType.video => 'video.svg',
      RequisitionEvidenceType.audio => 'microphone.svg',
      RequisitionEvidenceType.document => 'file.svg',
      RequisitionEvidenceType.other => 'paper.svg',
    };

    return Container(
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(AppRadius.m),
        border: Border.all(
          color: isSelected
              ? scheme.primary.withValues(alpha: .65)
              : scheme.outline.withValues(alpha: .16),
          width: isSelected ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .04),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: canSelect ? onSelectionChanged : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.s,
              AppSpace.s,
              AppSpace.s,
              AppSpace.s,
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.s),
                  child: ColoredBox(
                    color: scheme.primary.withValues(alpha: .14),
                    child: SizedBox.square(
                      dimension: AppSize.minTouchTarget,
                      child: _thumbnail(context, iconAsset),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.s),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        copy.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (requisitionReference != null) ...[
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          requisitionReference!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        status == null
                            ? formatStorageBytes(copy.byteLength)
                            : '${formatStorageBytes(copy.byteLength)} · $status',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: copy.pendingUpload
                              ? scheme.tertiary
                              : isReleasable
                              ? null
                              : scheme.error,
                        ),
                      ),
                      if (!copy.pendingUpload && !isReleasable)
                        Text(
                          'Conéctate y verifica la subida una vez para habilitar la limpieza offline.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (copy.pendingUpload)
                  canDiscardPending
                      ? IconButton(
                          tooltip: 'Eliminar evidencia pendiente del teléfono',
                          onPressed: isBusy ? null : onDiscard,
                          style: IconButton.styleFrom(
                            foregroundColor: scheme.error,
                            backgroundColor: Colors.transparent,
                            shape: CircleBorder(
                              side: BorderSide(color: scheme.error, width: 1.2),
                            ),
                            minimumSize: const Size.square(
                              AppSize.minTouchTarget,
                            ),
                          ),
                          icon: SvgPicture.asset(
                            'assets/images/icons/delete.svg',
                            width: AppSize.iconM,
                            height: AppSize.iconM,
                            colorFilter: ColorFilter.mode(
                              scheme.error,
                              BlendMode.srcIn,
                            ),
                          ),
                        )
                      : IconButton(
                          tooltip:
                              'No se puede borrar porque la sincronización ya pudo comenzar',
                          onPressed: null,
                          icon: SvgPicture.asset(
                            'assets/images/icons/lock.svg',
                            width: AppSize.iconM,
                            height: AppSize.iconM,
                            colorFilter: ColorFilter.mode(
                              scheme.onSurfaceVariant.withValues(alpha: .55),
                              BlendMode.srcIn,
                            ),
                          ),
                        )
                else ...[
                  Checkbox(
                    value: isSelected,
                    onChanged: canSelect ? (_) => onSelectionChanged() : null,
                  ),
                  IconButton(
                    tooltip: isReleasable
                        ? 'Liberar copia local'
                        : 'Verificar subida cuando tengas conexión',
                    onPressed: isBusy
                        ? null
                        : isReleasable
                        ? onRelease
                        : onVerify,
                    style: isReleasable
                        ? IconButton.styleFrom(
                            foregroundColor: scheme.primary,
                            backgroundColor: Colors.transparent,
                            shape: CircleBorder(
                              side: BorderSide(
                                color: isReleasable
                                    ? theme.colorScheme.error
                                    : scheme.primary,
                                width: 1.2,
                              ),
                            ),
                            minimumSize: const Size.square(
                              AppSize.minTouchTarget,
                            ),
                          )
                        : null,
                    icon: isReleasable
                        ? SvgPicture.asset(
                            'assets/images/icons/delete.svg',
                            width: AppSize.iconM,
                            height: AppSize.iconM,
                            colorFilter: ColorFilter.mode(
                              theme.colorScheme.error,
                              BlendMode.srcIn,
                            ),
                          )
                        : SvgPicture.asset(
                            'assets/images/icons/sync.svg',
                            width: AppSize.iconM,
                            height: AppSize.iconM,
                            colorFilter: ColorFilter.mode(
                              scheme.tertiary,
                              BlendMode.srcIn,
                            ),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumbnail(BuildContext context, String iconAsset) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Padding(
      padding: const EdgeInsets.all(AppSpace.m - AppSpace.s),
      child: SvgPicture.asset(
        'assets/images/icons/$iconAsset',
        colorFilter: ColorFilter.mode(scheme.primary, BlendMode.srcIn),
      ),
    );
    final data = thumbnailData;
    if (data == null || data.wrappedKey.trim().isEmpty) return fallback;

    return switch (data.type) {
      RequisitionEvidenceType.image => EvidenceThumbnail(
        localPath: data.encryptedPath,
        evidenceId: data.evidenceId,
        wrappedKey: data.wrappedKey,
        plaintextSha256: data.plaintextSha256,
        plaintextByteLength: data.plaintextByteLength,
        thumbnailService: imageThumbnailService,
        fallback: fallback,
      ),
      RequisitionEvidenceType.video => EvidenceVideoThumbnail(
        localPath: data.encryptedPath,
        evidenceId: data.evidenceId,
        fileName: data.fileName,
        wrappedKey: data.wrappedKey,
        plaintextSha256: data.plaintextSha256,
        plaintextByteLength: data.plaintextByteLength,
        decryptionService: decryptionService,
        thumbnailService: videoThumbnailService,
        fallback: fallback,
      ),
      _ => fallback,
    };
  }
}

class _StorageMessage extends StatelessWidget {
  const _StorageMessage({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpace.s),
      decoration: BoxDecoration(
        color: isError ? scheme.errorContainer : theme.scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(AppRadius.s),
      ),
      child: Text(
        message,
        style: TextStyle(
          color: isError ? scheme.onErrorContainer : null,
        ),
      ),
    );
  }
}

class _ConfirmStorageActionSheet extends StatelessWidget {
  const _ConfirmStorageActionSheet({
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.asset,
    required this.isDestructive,
    required this.onCancel,
    required this.onConfirm,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String asset;
  final bool isDestructive;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = isDestructive ? scheme.error : scheme.primary;
    return Material(
      color: theme.cardColor,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.l),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.l,
            AppSpace.l,
            AppSpace.l,
            AppSpace.m,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: AppSize.minTouchTarget,
                  height: AppSize.minTouchTarget,
                  padding: const EdgeInsets.all(AppSpace.s),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(AppRadius.m),
                  ),
                  child: SvgPicture.asset(
                    'assets/images/icons/$asset',
                    colorFilter: ColorFilter.mode(accent, BlendMode.srcIn),
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.m),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpace.s),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: AppSpace.l),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onCancel,
                      child: const Text('Cancelar'),
                    ),
                  ),
                  const SizedBox(width: AppSpace.s),
                  Expanded(
                    child: FilledButton(
                      onPressed: onConfirm,
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: isDestructive
                            ? scheme.onError
                            : scheme.onPrimary,
                      ),
                      child: Text(confirmLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
