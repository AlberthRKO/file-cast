import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/features/storage/widgets/automatic_offline_storage_card.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_capacity_meter.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_format.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_summary_metric.dart';
import 'package:flutter/material.dart';

class EvidenceStorageSummaryCard extends StatelessWidget {
  const EvidenceStorageSummaryCard({required this.summary, super.key});

  final EvidenceStorageSummary? summary;

  @override
  Widget build(BuildContext context) {
    final value = summary;
    final localBytes = value == null
        ? 0
        : value.pendingBytes +
              value.offlineBytes +
              value.thumbnailBytes +
              value.temporaryBytes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                value: formatStorageBytes(localBytes),
              ),
              if (value.requisitionOfflineBytes > 0)
                StorageSummaryMetric(
                  asset: 'contrato.svg',
                  label: 'Esta requisa:',
                  value: formatStorageBytes(value.requisitionOfflineBytes),
                ),
              if (value.pendingBytes > 0)
                StorageSummaryMetric(
                  asset: 'upload.svg',
                  label: 'Pendiente total',
                  value: formatStorageBytes(value.pendingBytes),
                ),
            ],
          ),
          if (value.automaticOfflineQuotaBytes > 0) ...[
            const SizedBox(height: AppSpace.s),
            AutomaticOfflineStorageCard(
              usedBytes: value.automaticOfflineBytes,
              limitBytes: value.automaticOfflineQuotaBytes,
            ),
          ],
        ],
      ],
    );
  }
}
