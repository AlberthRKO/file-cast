import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/features/storage/widgets/automatic_offline_storage_card.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_capacity_meter.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_format.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_summary_metric.dart';
import 'package:flutter/material.dart';

class EvidenceStorageSummaryCard extends StatelessWidget {
  const EvidenceStorageSummaryCard({
    required this.summary,
    required this.isRequisitionScoped,
    this.isLoading = false,
    this.outlined = false,
    super.key,
  });

  final EvidenceStorageSummary? summary;
  final bool isRequisitionScoped;
  final bool isLoading;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = summary;
    if (value == null) {
      return Text(
        isLoading
            ? 'Consultando almacenamiento…'
            : 'No se pudo consultar el almacenamiento.',
        style: theme.textTheme.bodySmall,
      );
    }

    final appBytes =
        value.pendingBytes +
        value.offlineBytes +
        value.thumbnailBytes +
        value.temporaryBytes;
    final usage = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StorageCapacityMeter(capacity: value.capacity),
        const SizedBox(height: AppSpace.s),
        Wrap(
          spacing: AppSpace.m,
          runSpacing: AppSpace.s,
          children: [
            StorageSummaryMetric(
              asset: 'files.svg',
              label: 'App Inspector (evidencias):',
              value: formatStorageBytes(appBytes),
            ),
            if (isRequisitionScoped)
              StorageSummaryMetric(
                asset: 'contrato.svg',
                label: 'Copias de esta requisa:',
                value: formatStorageBytes(value.requisitionLocalBytes),
              ),
            if (value.pendingBytes > 0)
              StorageSummaryMetric(
                asset: 'upload.svg',
                label: 'Pendiente de subir (total):',
                value: formatStorageBytes(value.pendingBytes),
              ),
          ],
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (outlined)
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
            child: usage,
          )
        else
          usage,
        const SizedBox(height: AppSpace.s),
        AutomaticOfflineStorageCard(
          usedBytes: value.automaticOfflineBytes,
          limitBytes: value.automaticOfflineQuotaBytes,
        ),
      ],
    );
  }
}
