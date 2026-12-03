import 'package:file_cast/core/constants/complemento.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class AdministrativeEvidenceAccessReasonSheet extends StatefulWidget {
  const AdministrativeEvidenceAccessReasonSheet({super.key});

  @override
  State<AdministrativeEvidenceAccessReasonSheet> createState() =>
      _AdministrativeEvidenceAccessReasonSheetState();
}

class _AdministrativeEvidenceAccessReasonSheetState
    extends State<AdministrativeEvidenceAccessReasonSheet> {
  late final TextEditingController _controller = TextEditingController()
    ..addListener(_refresh);

  bool get _canContinue => _controller.text.trim().length >= 10;

  @override
  void dispose() {
    _controller
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.cardColor,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.l),
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: AppSize.formMaxWidth,
              maxHeight: MediaQuery.sizeOf(context).height * .9,
            ),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                AppSpace.m,
                AppSpace.s,
                AppSpace.m,
                AppSpace.m + MediaQuery.viewPaddingOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: AppSize.minTouchTarget,
                        height: AppSize.minTouchTarget,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(AppRadius.m),
                        ),
                        child: Icon(
                          Icons.admin_panel_settings_outlined,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: AppSpace.s),
                      Expanded(
                        child: Text(
                          'Acceso administrativo',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cerrar',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.s),
                  Text(
                    'El contenido cifrado se abrirá en este dispositivo. El motivo, la requisa, la evidencia y tu usuario quedarán registrados en la auditoría.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpace.m),
                  TextField(
                    controller: _controller,
                    autofocus: true,
                    maxLength: 500,
                    minLines: 3,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    style: theme.textTheme.bodyLarge,
                    cursorColor: theme.colorScheme.primary,
                    decoration: InputDecoration(
                      labelText: 'Motivo de consulta',
                      hintText:
                          'Describe brevemente la necesidad institucional',
                      prefixIcon: SizedBox.square(
                        dimension: AppSize.minTouchTarget,
                        child: Center(
                          child: SvgPicture.asset(
                            '${assetImgIcon}message.svg',
                            width: AppSize.iconM,
                            height: AppSize.iconM,
                            colorFilter: ColorFilter.mode(
                              theme.colorScheme.primary,
                              BlendMode.srcIn,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.s),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancelar'),
                      ),
                      const SizedBox(width: AppSpace.s),
                      FilledButton.icon(
                        onPressed: _canContinue
                            ? () => Navigator.of(context).pop(
                                _controller.text.trim(),
                              )
                            : null,
                        icon: const Icon(Icons.lock_open_rounded),
                        label: const Text('Continuar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
