import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Adaptación responsive del CardCasoPenal usado por el ecosistema Justicia Libre.
class RequisitionCaseCard extends StatelessWidget {
  const RequisitionCaseCard({
    required this.cud,
    required this.caseType,
    required this.division,
    required this.statusLabel,
    this.identifierLabel = 'CUD',
    this.selectionStyle = false,
    this.flatStyle = false,
    this.stageLabel,
    this.locationLabel,
    this.crimes = const [],
    this.timerTag,
    this.timerLabel,
    this.timerEndsAt,
    this.timerPaused = false,
    this.onViewSubjects,
    this.onRemove,
    super.key,
  });

  final String cud;
  final String caseType;
  final String division;
  final String statusLabel;
  final String identifierLabel;
  final bool selectionStyle;
  final bool flatStyle;
  final String? stageLabel;
  final String? locationLabel;
  final List<String> crimes;
  final String? timerTag;
  final String? timerLabel;
  final DateTime? timerEndsAt;
  final bool timerPaused;
  final VoidCallback? onViewSubjects;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpace.m),
      decoration: BoxDecoration(
        color: selectionStyle ? theme.scaffoldBackgroundColor : theme.cardColor,
        borderRadius: BorderRadius.circular(AppRadius.s),
        border: selectionStyle
            ? null
            : flatStyle
            ? null
            : Border.all(
                color: theme.colorScheme.outline.withValues(alpha: .14),
              ),
        boxShadow: flatStyle || selectionStyle
            ? const []
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .05),
                  blurRadius: 15,
                  offset: const Offset(0, 7),
                ),
              ],
      ),
      child: Padding(
        padding: EdgeInsets.only(right: onRemove == null ? 0 : AppSpace.m),
        child: flatStyle
            ? _FlatCaseDetails(
                identifierLabel: identifierLabel,
                cud: cud,
                statusLabel: statusLabel,
                caseType: caseType,
                division: division,
                stageLabel: stageLabel,
                locationLabel: locationLabel,
                crimes: crimes,
                timerTag: timerTag,
                timerLabel: timerLabel,
                timerEndsAt: timerEndsAt,
                timerPaused: timerPaused,
                onViewSubjects: onViewSubjects,
              )
            : _StandardCaseDetails(
                identifierLabel: identifierLabel,
                cud: cud,
                statusLabel: statusLabel,
                caseType: caseType,
                division: division,
                stageLabel: stageLabel,
                locationLabel: locationLabel,
                crimes: crimes,
                onViewSubjects: onViewSubjects,
              ),
      ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        content,
        if (onRemove != null)
          Positioned(
            right: -AppSpace.xs,
            top: -AppSpace.xs,
            child: InkWell(
              onTap: onRemove,
              customBorder: const CircleBorder(),
              child: Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.colorScheme.error.withValues(alpha: .9),
                  shape: BoxShape.circle,
                ),
                child: SvgPicture.asset(
                  'assets/images/icons/x.svg',
                  width: 14,
                  colorFilter: ColorFilter.mode(
                    theme.colorScheme.onError,
                    BlendMode.srcIn,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _FlatCaseDetails extends StatelessWidget {
  const _FlatCaseDetails({
    required this.identifierLabel,
    required this.cud,
    required this.statusLabel,
    required this.caseType,
    required this.division,
    required this.crimes,
    this.stageLabel,
    this.locationLabel,
    this.timerTag,
    this.timerLabel,
    this.timerEndsAt,
    this.timerPaused = false,
    this.onViewSubjects,
  });

  final String identifierLabel;
  final String cud;
  final String statusLabel;
  final String caseType;
  final String division;
  final String? stageLabel;
  final String? locationLabel;
  final List<String> crimes;
  final String? timerTag;
  final String? timerLabel;
  final DateTime? timerEndsAt;
  final bool timerPaused;
  final VoidCallback? onViewSubjects;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final timerText = _timerText(timerEndsAt, timerLabel, timerPaused);
    final timerValue = [timerTag, timerText]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join(' · ');
    final metadata = <_CaseMetadata>[
      _CaseMetadata(Icons.category_outlined, 'Tipo', caseType),
      _CaseMetadata(Icons.info_outline_rounded, 'Estado', statusLabel),
      if (stageLabel?.trim().isNotEmpty == true)
        _CaseMetadata(Icons.account_tree_outlined, 'Etapa', stageLabel!),
      _CaseMetadata(Icons.apartment_rounded, 'División', division),
      if (locationLabel?.trim().isNotEmpty == true)
        _CaseMetadata(
          Icons.place_outlined,
          'Ubicación',
          locationLabel!,
          fullWidth: locationLabel!.length > 24,
        ),
      if (timerValue.isNotEmpty)
        _CaseMetadata(
          Icons.timer_outlined,
          'Tiempo',
          timerValue,
          fullWidth: timerValue.length > 24,
        ),
      _CaseMetadata(
        Icons.gavel_rounded,
        'Delito',
        crimes.isEmpty ? 'Sin registro' : crimes.join(', '),
        fullWidth: true,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$identifierLabel $cud',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (onViewSubjects != null) ...[
              const SizedBox(width: AppSpace.xs),
              _CaseSubjectsButton(onPressed: onViewSubjects!),
            ],
          ],
        ),
        const SizedBox(height: AppSpace.s),
        LayoutBuilder(
          builder: (context, constraints) {
            final gap = AppSpace.xs;
            final itemWidth = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: metadata
                  .map(
                    (item) => SizedBox(
                      width: item.fullWidth ? constraints.maxWidth : itemWidth,
                      child: _CaseDetailRow(metadata: item),
                    ),
                  )
                  .toList(growable: false),
            );
          },
        ),
      ],
    );
  }
}

class _CaseMetadata {
  const _CaseMetadata(
    this.icon,
    this.label,
    this.value, {
    this.fullWidth = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool fullWidth;
}

class _CaseDetailRow extends StatelessWidget {
  const _CaseDetailRow({required this.metadata});

  final _CaseMetadata metadata;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(metadata.icon, size: AppSize.iconS, color: primary),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: theme.textTheme.bodySmall,
              children: [
                TextSpan(
                  text: '${metadata.label}: ',
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(text: metadata.value),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s,
          vertical: AppSpace.xxs,
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

String? _timerText(DateTime? endsAt, String? fallback, bool paused) {
  if (paused) return 'Suspendido';
  if (endsAt == null) return fallback;

  final now = DateTime.now();
  final end = endsAt.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final endDate = DateTime(end.year, end.month, end.day);
  final days = endDate.difference(today).inDays;
  if (days < 0) {
    final elapsedDays = days.abs();
    return 'Expirado hace $elapsedDays ${elapsedDays == 1 ? 'día' : 'días'}';
  }
  if (days == 0) return end.isBefore(now) ? 'Expirado hoy' : 'Vence hoy';
  return 'Vence en $days ${days == 1 ? 'día' : 'días'}';
}

class _StandardCaseDetails extends StatelessWidget {
  const _StandardCaseDetails({
    required this.identifierLabel,
    required this.cud,
    required this.statusLabel,
    required this.caseType,
    required this.division,
    required this.crimes,
    this.stageLabel,
    this.locationLabel,
    this.onViewSubjects,
  });

  final String identifierLabel;
  final String cud;
  final String statusLabel;
  final String caseType;
  final String division;
  final String? stageLabel;
  final String? locationLabel;
  final List<String> crimes;
  final VoidCallback? onViewSubjects;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '$identifierLabel: $cud',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.s),
            _StatusBadge(label: statusLabel),
            if (onViewSubjects != null) ...[
              const SizedBox(width: AppSpace.xs),
              _CaseSubjectsButton(onPressed: onViewSubjects!),
            ],
          ],
        ),
        const SizedBox(height: AppSpace.s),
        _DetailLine(
          asset: 'assets/images/icons/contrato.svg',
          label: 'Tipo:',
          value: caseType,
        ),
        const SizedBox(height: AppSpace.xs),
        _DetailLine(
          asset: 'assets/images/icons/marca.svg',
          label: 'División:',
          value: division,
        ),
        if (stageLabel?.trim().isNotEmpty == true) ...[
          const SizedBox(height: AppSpace.xs),
          _DetailLine(
            asset: 'assets/images/icons/sync.svg',
            label: 'Etapa:',
            value: stageLabel!,
          ),
        ],
        if (locationLabel?.trim().isNotEmpty == true) ...[
          const SizedBox(height: AppSpace.xs),
          _DetailLine(
            asset: 'assets/images/icons/punto.svg',
            label: 'Ubicación:',
            value: locationLabel!,
          ),
        ],
        if (crimes.isNotEmpty) ...[
          const SizedBox(height: AppSpace.xs),
          _DetailLine(
            asset: 'assets/images/icons/contrato.svg',
            label: 'Delito:',
            value: crimes.join(', '),
          ),
        ],
      ],
    );
  }
}

class _CaseSubjectsButton extends StatelessWidget {
  const _CaseSubjectsButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return IconButton(
      tooltip: 'Ver sujetos del caso',
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSize.minTouchTarget),
        maximumSize: const Size.square(AppSize.minTouchTarget),
        padding: EdgeInsets.zero,
        shape: const CircleBorder(),
        side: BorderSide.none,
      ),
      constraints: const BoxConstraints(
        minWidth: AppSize.minTouchTarget,
        minHeight: AppSize.minTouchTarget,
      ),
      icon: Container(
        width: AppSize.iconL + AppSpace.s,
        height: AppSize.iconL + AppSpace.s,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: primary.withValues(alpha: .1),
        ),
        alignment: Alignment.center,
        child: SvgPicture.asset(
          'assets/images/icons/users.svg',
          width: AppSize.iconS,
          height: AppSize.iconS,
          colorFilter: ColorFilter.mode(primary, BlendMode.srcIn),
        ),
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.asset,
    required this.label,
    required this.value,
  });

  final String asset;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SvgPicture.asset(
          asset,
          width: AppSize.iconS,
          height: AppSize.iconS,
          colorFilter: ColorFilter.mode(
            theme.colorScheme.primary,
            BlendMode.srcIn,
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: RichText(
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              style: theme.textTheme.bodySmall,
              children: [
                TextSpan(
                  text: '$label ',
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(text: value),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
