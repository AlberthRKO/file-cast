import 'dart:async';

import 'package:file_cast/core/theme/theme_dark.dart' show dark;
import 'package:file_cast/core/theme/theme_light.dart' show light;
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/core/theme/theme_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class SettingsActionsSheet extends StatelessWidget {
  const SettingsActionsSheet({
    required this.themeController,
    required this.onClose,
    required this.onLogout,
    required this.onOpenStorage,
    super.key,
  });

  final ThemeController themeController;
  final VoidCallback onClose;
  final Future<void> Function() onLogout;
  final VoidCallback onOpenStorage;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) => AnimatedTheme(
        data: themeController.darkMode ? dark : light,
        child: Builder(
          builder: (context) {
            final theme = Theme.of(context);
            final scheme = theme.colorScheme;
            return Material(
              color: theme.cardColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.l),
              ),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final horizontalPadding = constraints.maxWidth >= 600
                      ? AppSpace.xl
                      : AppSpace.l;
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      AppSpace.m,
                      horizontalPadding,
                      AppSpace.l + MediaQuery.viewPaddingOf(context).bottom,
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
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(
                                  AppRadius.m,
                                ),
                              ),
                              child: SvgPicture.asset(
                                'assets/images/icons/settings.svg',
                                width: AppSize.iconL,
                                colorFilter: ColorFilter.mode(
                                  scheme.primary,
                                  BlendMode.srcIn,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpace.s),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Configuración',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    'Ajusta la apariencia, el almacenamiento y tu sesión.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: onClose,
                              tooltip: 'Cerrar',
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.l),
                        Text(
                          'APARIENCIA',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: AppSpace.s),
                        Material(
                          color: theme.scaffoldBackgroundColor,
                          borderRadius: BorderRadius.circular(AppRadius.m),
                          clipBehavior: Clip.antiAlias,
                          child: SwitchListTile.adaptive(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.m,
                              vertical: AppSpace.xs,
                            ),
                            secondary: SvgPicture.asset(
                              themeController.darkMode
                                  ? 'assets/images/icons/dark.svg'
                                  : 'assets/images/icons/light.svg',
                              width: AppSize.iconM,
                              colorFilter: ColorFilter.mode(
                                scheme.primary,
                                BlendMode.srcIn,
                              ),
                            ),
                            title: const Text('Tema oscuro'),
                            subtitle: const Text(
                              'Usar la apariencia oscura en la aplicación.',
                            ),
                            value: themeController.darkMode,
                            onChanged: themeController.onChange,
                          ),
                        ),
                        const SizedBox(height: AppSpace.l),
                        Text(
                          'ALMACENAMIENTO',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: AppSpace.s),
                        ListTile(
                          tileColor: theme.scaffoldBackgroundColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppRadius.m),
                          ),
                          leading: SvgPicture.asset(
                            'assets/images/icons/files.svg',
                            width: AppSize.iconM,
                            colorFilter: ColorFilter.mode(
                              scheme.primary,
                              BlendMode.srcIn,
                            ),
                          ),
                          title: const Text('Gestionar copias locales'),
                          subtitle: const Text(
                            'Consulta el espacio y libera copias confirmadas.',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: onOpenStorage,
                        ),
                        const SizedBox(height: AppSpace.l),
                        OutlinedButton.icon(
                          onPressed: () {
                            onClose();
                            unawaited(onLogout());
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: scheme.error,
                            side: BorderSide(
                              color: scheme.error.withValues(alpha: .5),
                            ),
                            minimumSize: const Size.fromHeight(
                              AppSize.minTouchTarget,
                            ),
                          ),
                          icon: SvgPicture.asset(
                            'assets/images/icons/logout.svg',
                            width: AppSize.iconM,
                            colorFilter: ColorFilter.mode(
                              scheme.error,
                              BlendMode.srcIn,
                            ),
                          ),
                          label: const Text('Cerrar sesión'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
