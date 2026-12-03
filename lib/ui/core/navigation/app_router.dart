import 'package:file_cast/domain/models/acquisition.dart';
import 'package:file_cast/domain/models/requisition_creation.dart';
import 'package:file_cast/domain/policies/inspector_authorization_policy.dart';
import 'package:file_cast/ui/core/navigation/app_route.dart';
import 'package:file_cast/ui/core/navigation/app_route_error_view.dart';
import 'package:file_cast/ui/core/navigation/route_args/mirror_route_args.dart';
import 'package:file_cast/ui/core/navigation/route_args/multi_mirror_route_args.dart';
import 'package:file_cast/ui/features/acquisition/connect/views/usb_device_list_view.dart';
import 'package:file_cast/ui/features/acquisition/mirror/views/mirror_view.dart';
import 'package:file_cast/ui/features/acquisition/mirror/views/multi_mirror_view.dart';
import 'package:file_cast/ui/features/acquisition/transfer/views/file_transfer_view.dart';
import 'package:file_cast/ui/features/auth/login/views/login_view.dart';
import 'package:file_cast/ui/features/auth/session/auth_session_controller.dart';
import 'package:file_cast/ui/features/connectivity/offline/views/offline_view.dart';
import 'package:file_cast/ui/features/onboarding/started/views/started_view.dart';
import 'package:file_cast/ui/features/requisitions/create/views/create_requisition_view.dart';
import 'package:file_cast/ui/features/requisitions/detail/views/requisition_detail_view.dart';
import 'package:file_cast/ui/features/requisitions/list/views/requisition_list_view.dart';
import 'package:go_router/go_router.dart';

/// Central router for the application.
///
GoRouter createAppRouter({
  required AuthSessionController authSessionController,
}) {
  return GoRouter(
    initialLocation: AppRoutePath.started,
    refreshListenable: authSessionController,
    redirect: (context, state) {
      final location = state.uri.path;
      final isAuthRoute =
          location == AppRoutePath.started || location == AppRoutePath.login;
      final isPublicRoute = isAuthRoute || location == AppRoutePath.offline;
      final authorization = InspectorAuthorizationPolicy.fromUser(
        authSessionController.user,
      );

      if (authSessionController.status == AuthSessionStatus.unknown) {
        return location == AppRoutePath.started ? null : AppRoutePath.started;
      }

      if (authSessionController.isAuthenticated && isAuthRoute) {
        return AppRoutePath.requisitions;
      }

      if (!authSessionController.isAuthenticated &&
          location == AppRoutePath.root) {
        return AppRoutePath.started;
      }

      if (!authSessionController.isAuthenticated && !isPublicRoute) {
        return AppRoutePath.login;
      }

      if (authSessionController.isAuthenticated &&
          location == AppRoutePath.accessDenied) {
        return null;
      }

      if (authSessionController.isAuthenticated &&
          location == AppRoutePath.requisitions &&
          !authorization.canListRequisitions) {
        return AppRoutePath.accessDenied;
      }

      if (authSessionController.isAuthenticated &&
          location == AppRoutePath.createRequisition &&
          !authorization.canCreateRequisition) {
        return authorization.canListRequisitions
            ? AppRoutePath.requisitions
            : AppRoutePath.accessDenied;
      }

      final acquisitionMatch = RegExp(
        r'^/requisitions/([^/]+)/acquisitions/[^/]+/',
      ).firstMatch(location);
      if (authSessionController.isAuthenticated &&
          acquisitionMatch != null &&
          !authorization.canStartAcquisition) {
        final requisitionId = acquisitionMatch.group(1)!;
        return authorization.hasPermission('REQUISAS_VER')
            ? '/requisitions/${Uri.encodeComponent(requisitionId)}'
            : AppRoutePath.accessDenied;
      }

      if (authSessionController.isAuthenticated &&
          RegExp(r'^/requisitions/[^/]+$').hasMatch(location) &&
          location != AppRoutePath.createRequisition &&
          !authorization.hasPermission('REQUISAS_VER')) {
        return authorization.canListRequisitions
            ? AppRoutePath.requisitions
            : AppRoutePath.accessDenied;
      }

      return null;
    },
    errorBuilder: (context, state) => AppRouteErrorView(
      message: state.error?.toString() ?? 'La ruta solicitada no existe.',
    ),
    routes: [
      GoRoute(
        path: AppRoutePath.root,
        redirect: (context, state) => authSessionController.isAuthenticated
            ? AppRoutePath.requisitions
            : AppRoutePath.started,
      ),
      GoRoute(
        name: AppRouteName.started,
        path: AppRoutePath.started,
        builder: (context, state) => const StartedRoute(),
      ),
      GoRoute(
        name: AppRouteName.login,
        path: AppRoutePath.login,
        builder: (context, state) => const LoginRoute(),
      ),
      GoRoute(
        name: AppRouteName.requisitions,
        path: AppRoutePath.requisitions,
        builder: (context, state) => const RequisitionListRoute(),
      ),
      GoRoute(
        name: AppRouteName.createRequisition,
        path: AppRoutePath.createRequisition,
        builder: (context, state) {
          final mode = state.uri.queryParameters['mode'];
          return CreateRequisitionRoute(
            initialMode: mode == 'person'
                ? RequisitionRegistrationMode.withoutCud
                : RequisitionRegistrationMode.existingCud,
          );
        },
      ),
      GoRoute(
        name: AppRouteName.requisitionDetail,
        path: AppRoutePath.requisitionDetail,
        builder: (context, state) {
          final requisitionId = state.pathParameters['requisitionId'];
          if (requisitionId == null || requisitionId.trim().isEmpty) {
            return const AppRouteErrorView(
              message:
                  'La requisa solicitada no tiene un identificador válido.',
            );
          }
          return RequisitionDetailRoute(requisitionId: requisitionId);
        },
      ),
      GoRoute(
        name: AppRouteName.fileTransfer,
        path: AppRoutePath.fileTransfer,
        builder: (context, state) => FileTransferRoute(
          requisitionId: state.pathParameters['requisitionId']!,
          sessionId: state.pathParameters['sessionId']!,
        ),
      ),
      GoRoute(
        name: AppRouteName.offline,
        path: AppRoutePath.offline,
        builder: (context, state) => const OfflineView(),
      ),
      GoRoute(
        path: AppRoutePath.accessDenied,
        builder: (context, state) => const AppRouteErrorView(
          message:
              'Tu cuenta no tiene permiso para abrir esta sección. Solicita la asignación correspondiente en ms-auth.',
          showRequisitionsAction: false,
        ),
      ),
      GoRoute(
        name: AppRouteName.acquisitionConnect,
        path: AppRoutePath.acquisitionConnect,
        builder: (context, state) {
          final destination = state.uri.queryParameters['destination'];
          return UsbDeviceListRoute(
            requisitionId: state.pathParameters['requisitionId']!,
            sessionId: state.pathParameters['sessionId']!,
            destination: destination == 'transfer'
                ? AcquisitionDestination.transfer
                : destination == 'multiMirror'
                ? AcquisitionDestination.multiMirror
                : AcquisitionDestination.mirror,
          );
        },
      ),
      GoRoute(
        name: AppRouteName.mirror,
        path: AppRoutePath.mirror,
        builder: (context, state) {
          final args = state.extra;
          if (args is! MirrorRouteArgs) {
            return const AppRouteErrorView(
              message: 'La sesión de espejo no está disponible.',
            );
          }

          return MirrorRoute(
            args: args,
            requisitionId: state.pathParameters['requisitionId']!,
            sessionId: state.pathParameters['sessionId']!,
          );
        },
      ),
      GoRoute(
        name: AppRouteName.multiMirrorConnect,
        path: AppRoutePath.multiMirrorConnect,
        builder: (context, state) => UsbDeviceListRoute(
          requisitionId: state.pathParameters['requisitionId']!,
          sessionId: state.pathParameters['sessionId']!,
          destination: AcquisitionDestination.multiMirror,
        ),
      ),
      GoRoute(
        name: AppRouteName.multiMirror,
        path: AppRoutePath.multiMirror,
        builder: (context, state) {
          final args = state.extra;
          if (args is! MultiMirrorRouteArgs) {
            return const AppRouteErrorView(
              message: 'La sesión de mirrors no está disponible.',
            );
          }
          return MultiMirrorRoute(
            args: args,
            requisitionId: state.pathParameters['requisitionId']!,
            sessionId: state.pathParameters['sessionId']!,
          );
        },
      ),
    ],
  );
}
