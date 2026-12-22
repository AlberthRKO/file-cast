import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class StorageCapacityMeter extends StatelessWidget {
  const StorageCapacityMeter({required this.capacity, super.key});

  final EvidenceStorageCapacity? capacity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = capacity;
    if (value == null || value.totalBytes <= 0) {
      return Row(
        children: [
          SvgPicture.asset(
            'assets/images/icons/phone.svg',
            width: AppSize.iconM,
            height: AppSize.iconM,
            colorFilter: ColorFilter.mode(scheme.primary, BlendMode.srcIn),
          ),
          const SizedBox(width: AppSpace.s),
          Expanded(
            child: Text(
              'No se pudo consultar el espacio del teléfono.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      );
    }

    final availableBytes = value.availableBytes
        .clamp(0, value.totalBytes)
        .toInt();
    final usedBytes = value.totalBytes - availableBytes;
    final freeFraction = availableBytes / value.totalBytes;
    final occupiedFraction = (usedBytes / value.totalBytes)
        .clamp(0.0, 1.0)
        .toDouble();
    final statusColor = freeFraction <= .10
        ? scheme.error
        : freeFraction <= .25
        ? scheme.tertiary
        : scheme.primary;

    return Row(
      children: [
        SvgPicture.asset(
          'assets/images/icons/phone.svg',
          width: AppSize.iconM,
          height: AppSize.iconM,
          colorFilter: ColorFilter.mode(statusColor, BlendMode.srcIn),
        ),
        const SizedBox(width: AppSpace.s),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: AppSpace.s,
                runSpacing: AppSpace.xs,
                children: [
                  Text(
                    'Espacio del teléfono',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${formatStorageBytes(availableBytes)} libres · ${formatStorageBytes(value.totalBytes)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.xs),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: LinearProgressIndicator(
                  value: occupiedFraction,
                  minHeight: 7,
                  color: statusColor,
                  backgroundColor: scheme.onSurface.withValues(alpha: .12),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
