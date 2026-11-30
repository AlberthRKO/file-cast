import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/core/widgets/app_form_input_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Campo de búsqueda usado por los formularios de requisas.
class RequisitionSearchInput extends StatelessWidget {
  const RequisitionSearchInput({
    required this.controller,
    required this.focusNode,
    required this.labelText,
    required this.prefixIconAsset,
    required this.tooltip,
    required this.canSearch,
    required this.onChanged,
    required this.onSearch,
    this.errorText,
    this.keyboardType,
    this.enabled = true,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String labelText;
  final String prefixIconAsset;
  final String tooltip;
  final bool canSearch;
  final ValueChanged<String> onChanged;
  final VoidCallback onSearch;
  final String? errorText;
  final TextInputType? keyboardType;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final searchEnabled = enabled && canSearch;
    final searchIconColor = searchEnabled
        ? scheme.onPrimary
        : scheme.onSurface.withValues(alpha: .38);

    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType,
      enabled: enabled,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) {
        if (searchEnabled) onSearch();
      },
      style: theme.textTheme.bodyLarge,
      decoration: InputDecoration(
        labelText: labelText,
        labelStyle: theme.textTheme.bodyLarge?.copyWith(
          color: scheme.primary.withValues(alpha: .5),
          height: 1,
        ),
        prefixIcon: AppFormInputIcon(asset: prefixIconAsset),
        errorText: errorText,
        suffixIcon: IconButton.filled(
          tooltip: tooltip,
          onPressed: searchEnabled ? onSearch : null,
          style: IconButton.styleFrom(
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            disabledBackgroundColor: scheme.onSurface.withValues(alpha: .12),
            disabledForegroundColor: scheme.onSurface.withValues(alpha: .38),
            minimumSize: const Size.square(AppSize.minTouchTarget),
            maximumSize: const Size.square(AppSize.minTouchTarget),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.s),
            ),
          ),
          icon: SvgPicture.asset(
            'assets/images/icons/search.svg',
            width: AppSize.iconM,
            height: AppSize.iconM,
            colorFilter: ColorFilter.mode(searchIconColor, BlendMode.srcIn),
          ),
        ),
      ),
    );
  }
}
