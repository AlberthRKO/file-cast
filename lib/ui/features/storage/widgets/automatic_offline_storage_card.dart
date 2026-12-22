import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/features/storage/widgets/storage_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class AutomaticOfflineStorageCard extends StatefulWidget {
  const AutomaticOfflineStorageCard({
    required this.usedBytes,
    required this.limitBytes,
    super.key,
  });

  final int usedBytes;
  final int limitBytes;

  @override
  State<AutomaticOfflineStorageCard> createState() =>
      _AutomaticOfflineStorageCardState();
}

class _AutomaticOfflineStorageCardState
    extends State<AutomaticOfflineStorageCard> {
  bool _showExplanation = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasLimit = widget.limitBytes > 0;
    final progress = !hasLimit
        ? 0.0
        : (widget.usedBytes / widget.limitBytes).clamp(0.0, 1.0).toDouble();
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Copias descargadas del servidor',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Sin conexión · todas las requisas',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: _showExplanation
                  ? 'Ocultar información de las descargas'
                  : 'Cómo funciona el límite de descargas del servidor',
              isSelected: _showExplanation,
              onPressed: () => setState(() {
                _showExplanation = !_showExplanation;
              }),
              constraints: const BoxConstraints.tightFor(
                width: AppSize.minTouchTarget,
                height: AppSize.minTouchTarget,
              ),
              icon: SvgPicture.asset(
                'assets/images/icons/info.svg',
                width: AppSize.iconM,
                height: AppSize.iconM,
                colorFilter: ColorFilter.mode(
                  _showExplanation ? scheme.primary : scheme.onSurfaceVariant,
                  BlendMode.srcIn,
                ),
              ),
            ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Text(
            hasLimit
                ? '${formatStorageBytes(widget.usedBytes)} de ${formatStorageBytes(widget.limitBytes)} · límite automático'
                : '${formatStorageBytes(widget.usedBytes)} · límite automático no disponible',
            textAlign: TextAlign.end,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (hasLimit) ...[
          const SizedBox(height: AppSpace.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.pill),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: scheme.onSurface.withValues(alpha: .12),
              color: progressColor,
              semanticsLabel: 'Copias descargadas del servidor',
              semanticsValue:
                  '${formatStorageBytes(widget.usedBytes)} de ${formatStorageBytes(widget.limitBytes)} de límite automático',
            ),
          ),
        ],
        if (_showExplanation) ...[
          const SizedBox(height: AppSpace.s),
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(AppRadius.s),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.s),
              child: Text(
                'Límite automático: 20 % de la capacidad total (2–20 GB). '
                'La descarga manual puede superarlo.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
