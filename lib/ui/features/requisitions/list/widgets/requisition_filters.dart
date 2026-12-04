import 'package:file_cast/core/constants/complemento.dart';
import 'package:file_cast/domain/models/requisition.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';

class RequisitionFilters extends StatelessWidget {
  const RequisitionFilters({
    required this.status,
    required this.startDate,
    required this.endDate,
    required this.onStatusChanged,
    required this.onDatePressed,
    required this.onClear,
    this.showMineOnly = false,
    this.mineOnly = false,
    this.onMineOnlyChanged,
    this.queryActive = false,
    this.vertical = false,
    super.key,
  });

  final RequisitionStatus? status;
  final DateTime? startDate;
  final DateTime? endDate;
  final ValueChanged<RequisitionStatus?> onStatusChanged;
  final VoidCallback onDatePressed;
  final VoidCallback onClear;
  final bool showMineOnly;
  final bool mineOnly;
  final ValueChanged<bool>? onMineOnlyChanged;
  final bool queryActive;
  final bool vertical;

  bool get _hasFilters =>
      queryActive ||
      status != null ||
      startDate != null ||
      endDate != null ||
      mineOnly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statusField = DropdownButtonFormField<RequisitionStatus?>(
      key: ValueKey(status),
      initialValue: status,
      isExpanded: true,
      style: theme.textTheme.bodyMedium,
      dropdownColor: theme.cardColor,
      iconEnabledColor: theme.primaryColor,
      decoration: InputDecoration(
        labelText: 'Estado',
        labelStyle: theme.textTheme.bodyMedium?.copyWith(
          color: theme.primaryColor.withValues(alpha: 0.55),
        ),
        prefixIcon: const _ThemedSvgIcon(assetName: 'estado.svg'),
      ),
      items: const [
        DropdownMenuItem(child: Text('Todos los estados')),
        DropdownMenuItem(
          value: RequisitionStatus.draft,
          child: Text('Borrador'),
        ),
        DropdownMenuItem(
          value: RequisitionStatus.inProgress,
          child: Text('En curso'),
        ),
        DropdownMenuItem(
          value: RequisitionStatus.finalizing,
          child: Text('Finalizando'),
        ),
        DropdownMenuItem(
          value: RequisitionStatus.finalized,
          child: Text('Finalizada'),
        ),
        DropdownMenuItem(
          value: RequisitionStatus.cancelled,
          child: Text('Cancelada'),
        ),
      ],
      selectedItemBuilder: (context) => const [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('Todos los estados', overflow: TextOverflow.ellipsis),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('Borrador', overflow: TextOverflow.ellipsis),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('En curso', overflow: TextOverflow.ellipsis),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('Finalizando', overflow: TextOverflow.ellipsis),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('Finalizada', overflow: TextOverflow.ellipsis),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('Cancelada', overflow: TextOverflow.ellipsis),
        ),
      ],
      onChanged: onStatusChanged,
    );

    final dateField = InkWell(
      onTap: onDatePressed,
      borderRadius: BorderRadius.circular(AppRadius.m),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Fecha inicio - Fecha fin',
          labelStyle: theme.textTheme.bodyMedium?.copyWith(
            color: theme.primaryColor.withValues(alpha: 0.55),
          ),
          prefixIcon: const _ThemedSvgIcon(assetName: 'calendar.svg'),
        ),
        child: Text(_dateLabel, style: theme.textTheme.bodyMedium),
      ),
    );

    final clearButton = TextButton.icon(
      onPressed: onClear,
      icon: const Icon(Icons.filter_alt_off_outlined),
      label: const Text('Limpiar'),
    );

    final mineField = Align(
      alignment: AlignmentDirectional.centerStart,
      child: MergeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.s),
            onTap: onMineOnlyChanged == null
                ? null
                : () => onMineOnlyChanged?.call(!mineOnly),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSize.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 30,
                      height: 30,
                      child: Checkbox(
                        value: mineOnly,
                        onChanged: (value) =>
                            onMineOnlyChanged?.call(value ?? false),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: AppSpace.xs),
                    Text('Mis Requisas', style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (vertical) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          statusField,
          const SizedBox(height: AppSpace.m),
          dateField,
          if (showMineOnly) mineField,
          if (_hasFilters) ...[
            const SizedBox(height: AppSpace.s),
            SizedBox(height: AppSize.minTouchTarget, child: clearButton),
          ],
        ],
      );
    }

    return Wrap(
      spacing: AppSpace.s,
      runSpacing: AppSpace.s,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 230, child: statusField),
        SizedBox(width: 240, child: dateField),
        if (showMineOnly) SizedBox(width: 180, child: mineField),
        if (_hasFilters)
          SizedBox(height: AppSize.minTouchTarget, child: clearButton),
      ],
    );
  }

  String get _dateLabel {
    if (startDate == null || endDate == null) return 'Seleccionar rango';
    final formatter = DateFormat('dd/MM/yy');
    return '${formatter.format(startDate!)} – ${formatter.format(endDate!)}';
  }
}

class _ThemedSvgIcon extends StatelessWidget {
  const _ThemedSvgIcon({required this.assetName});

  final String assetName;

  @override
  Widget build(BuildContext context) {
    return Center(
      widthFactor: 1,
      child: SvgPicture.asset(
        '$assetImgIcon$assetName',
        width: AppSize.iconM,
        colorFilter: ColorFilter.mode(
          Theme.of(context).primaryColor,
          BlendMode.srcIn,
        ),
      ),
    );
  }
}
