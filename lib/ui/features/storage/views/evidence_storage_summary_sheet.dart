import 'package:file_cast/domain/models/evidence_storage.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/features/storage/widgets/evidence_storage_summary_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class EvidenceStorageSummarySheet extends StatelessWidget {
  const EvidenceStorageSummarySheet({
    required this.summary,
    required this.onClose,
    required this.onManage,
    this.isLoading = false,
    super.key,
  });

  final EvidenceStorageSummary? summary;
  final VoidCallback onClose;
  final VoidCallback onManage;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: theme.cardColor,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.l),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.m,
            AppSpace.s,
            AppSpace.m,
            AppSpace.m,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SvgPicture.asset(
                    'assets/images/icons/phone.svg',
                    width: AppSize.iconM,
                    height: AppSize.iconM,
                    colorFilter: ColorFilter.mode(
                      scheme.primary,
                      BlendMode.srcIn,
                    ),
                  ),
                  const SizedBox(width: AppSpace.s),
                  Expanded(
                    child: Text(
                      'Almacenamiento',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.s),
              Flexible(
                child: SingleChildScrollView(
                  child: EvidenceStorageSummaryCard(
                    summary: summary,
                    isRequisitionScoped: true,
                    isLoading: isLoading,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.s),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onManage,
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.primary,
                    foregroundColor: scheme.onPrimary,
                  ),
                  icon: SvgPicture.asset(
                    'assets/images/icons/files.svg',
                    width: AppSize.iconS,
                    height: AppSize.iconS,
                    colorFilter: ColorFilter.mode(
                      scheme.onPrimary,
                      BlendMode.srcIn,
                    ),
                  ),
                  label: const Text('Gestionar copias locales'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
