import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class AutomaticOfflineStorageCard extends StatelessWidget {
  const AutomaticOfflineStorageCard({
    required this.usedBytes,
    required this.limitBytes,
    super.key,
  });

  final int usedBytes;
  final int limitBytes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final progress = limitBytes <= 0
        ? 0.0
        : (usedBytes / limitBytes).clamp(0.0, 1.0);
    final progressColor = progress >= .95
        ? scheme.error
        : progress >= .8
        ? scheme.tertiary
        : scheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SvgPicture.asset(
              'assets/images/icons/download.svg',
              width: AppSize.iconM,
              height: AppSize.iconM,
              colorFilter: ColorFilter.mode(progressColor, BlendMode.srcIn),
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Text(
                'Descargas sin conexión',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            SizedBox.square(
              dimension: AppSize.minTouchTarget,
              child: Center(
                child: Tooltip(
                  message:
                      'Límite: 20% de la capacidad del teléfono, mínimo 2 GB y máximo 20 GB.',
                  child: SvgPicture.asset(
                    'assets/images/icons/info.svg',
                    width: AppSize.iconM,
                    height: AppSize.iconM,
                    colorFilter: ColorFilter.mode(
                      scheme.onSurfaceVariant,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text(
            limitBytes <= 0
                ? 'Límite no disponible'
                : '${formatStorageBytes(usedBytes)} de ${formatStorageBytes(limitBytes)}',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            backgroundColor: scheme.onSurface.withValues(alpha: .12),
            color: progressColor,
          ),
        ),
      ],
    );
  }
}
