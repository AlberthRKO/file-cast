import 'dart:async';

import 'package:file_cast/core/adb/adb_client.dart';
import 'package:file_cast/core/config/config.dart';
import 'package:file_cast/core/network/http.dart';
import 'package:file_cast/core/notifications/local_notification_service.dart';
import 'package:file_cast/core/storage/secure_storage_service.dart';
import 'package:file_cast/data/datasources/remote/internet_checker.dart';
import 'package:file_cast/data/repositories/remote_auth_repository.dart';
import 'package:file_cast/data/repositories/acquisition_repository_impl.dart';
import 'package:file_cast/data/repositories/connectivity_repository_impl.dart';
import 'package:file_cast/data/repositories/offline_first_requisition_repository.dart';
import 'package:file_cast/data/repositories/remote_requisition_detail_repository.dart';
import 'package:file_cast/data/repositories/evidence_storage_repository_impl.dart';
import 'package:file_cast/data/services/device_storage_service.dart';
import 'package:file_cast/data/repositories/requisition_creation_repository_impl.dart';
import 'package:file_cast/data/services/requisition_creation_service.dart';
import 'package:file_cast/data/services/android_acquisition_platform_service.dart';
import 'package:file_cast/data/services/android_evidence_video_thumbnail_service.dart';
import 'package:file_cast/data/services/ios_evidence_video_thumbnail_service.dart';
import 'package:file_cast/data/services/just_audio_playback_service.dart';
import 'package:file_cast/data/services/evidence_picker_service.dart';
import 'package:file_cast/data/services/inspector_device_metadata_service.dart';
import 'package:file_cast/data/services/evidence_crypto_service.dart';
import 'package:file_cast/data/services/evidence_background_sync_service.dart';
import 'package:file_cast/data/services/evidence_key_exchange_service.dart';
import 'package:file_cast/data/services/evidence_image_thumbnail_service.dart';
import 'package:file_cast/data/services/evidence_offline_sync_service.dart';
import 'package:file_cast/data/services/evidence_preview_service.dart';
import 'package:file_cast/data/services/evidence_sync_service.dart';
import 'package:file_cast/data/services/auth_external_link_service.dart';
import 'package:file_cast/data/services/auth_session_service.dart';
import 'package:file_cast/data/services/auth_sms_code_service.dart';
import 'package:file_cast/data/services/local_evidence_database_service.dart';
import 'package:file_cast/data/services/location_service.dart';
import 'package:file_cast/data/services/persisted_evidence_video_thumbnail_service.dart';
import 'package:file_cast/data/services/remote_document_preview_service.dart';
import 'package:file_cast/data/services/requisition_service.dart';
import 'package:file_cast/data/services/requisition_detail_service.dart';
import 'package:file_cast/domain/repositories/auth_repository.dart';
import 'package:file_cast/domain/repositories/acquisition_repository.dart';
import 'package:file_cast/domain/repositories/connectivity_repository.dart';
import 'package:file_cast/domain/repositories/requisition_creation_repository.dart';
import 'package:file_cast/domain/repositories/requisition_detail_repository.dart';
import 'package:file_cast/domain/repositories/evidence_storage_repository.dart';
import 'package:file_cast/domain/repositories/requisition_repository.dart';
import 'package:file_cast/domain/policies/inspector_authorization_policy.dart';
import 'package:file_cast/domain/services/evidence_decryption_service.dart';
import 'package:file_cast/domain/services/evidence_image_thumbnail_service.dart';
import 'package:file_cast/domain/services/audio_playback_service.dart';
import 'package:file_cast/domain/services/evidence_preview_service.dart';
import 'package:file_cast/domain/services/evidence_video_thumbnail_service.dart';
import 'package:file_cast/ui/core/navigation/app_router.dart';
import 'package:file_cast/ui/core/theme/theme_controller.dart';
import 'package:file_cast/ui/features/auth/session/auth_session_controller.dart';
import 'package:file_cast/ui/features/connectivity/view_models/connectivity_view_model.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

class DependencyInjection {
  static List<SingleChildWidget> providers({required bool initialDarkMode}) {
    // Los repositorios y workers conservan estas dependencias durante el
    // proceso; ProxyProvider debe conservar también sus instancias compartidas.
    return [
      Provider<FlutterSecureStorage>(
        create: (_) => const FlutterSecureStorage(),
      ),
      ProxyProvider<FlutterSecureStorage, SecureStorageService>(
        update: (_, storage, previous) =>
            previous ?? SecureStorageService(storage),
      ),
      ProxyProvider<SecureStorageService, EvidenceCryptoService>(
        update: (_, storage, previous) =>
            previous ?? EvidenceCryptoService(storage: storage),
      ),
      ProxyProvider<SecureStorageService, LocalEvidenceDatabaseService>(
        update: (_, storage, previous) =>
            previous ?? LocalEvidenceDatabaseService(storage: storage),
      ),
      ProxyProvider<LocalEvidenceDatabaseService, DeviceStorageService>(
        update: (_, database, previous) =>
            previous ?? DeviceStorageService(database: database),
      ),
      Provider<Connectivity>(create: (_) => Connectivity()),
      Provider<InternetChecker>(
        create: (_) => InternetChecker(
          client: http.Client(),
          baseUrl: Config.baseUrl,
        ),
      ),
      ProxyProvider2<Connectivity, InternetChecker, ConnectivityRepository>(
        update: (_, connectivity, checker, previous) =>
            previous ??
            ConnectivityRepositoryImpl(
              connectivity: connectivity,
              internetChecker: checker,
            ),
      ),
      ChangeNotifierProxyProvider<
        ConnectivityRepository,
        ConnectivityViewModel
      >(
        create: (context) => ConnectivityViewModel(
          repository: context.read<ConnectivityRepository>(),
        )..initialize(),
        update: (_, repository, previous) =>
            previous ??
            (ConnectivityViewModel(repository: repository)..initialize()),
      ),
      Provider<LocalNotificationService>(
        create: (_) => LocalNotificationService(),
      ),
      Provider<EvidenceBackgroundSyncService>(
        create: (_) => EvidenceBackgroundSyncService(
          baseUrl: Config.baseUrl,
          authBaseUrl: Config.baseUrlAuth,
        ),
      ),
      ProxyProvider<EvidenceCryptoService, EvidenceDecryptionService>(
        update: (_, crypto, previous) => crypto,
      ),
      ProxyProvider<SecureStorageService, AuthSessionService>(
        update: (_, storage, previous) =>
            previous ??
            AuthSessionService(
              client: http.Client(),
              storage: storage,
              baseUrl: Config.baseUrlAuth,
            ),
      ),
      Provider<AuthExternalLinkService>(
        create: (_) => AuthExternalLinkService(),
      ),
      Provider<AuthSmsCodeService>(create: (_) => AuthSmsCodeService()),
      ProxyProvider4<
        AuthSessionService,
        ConnectivityRepository,
        AuthExternalLinkService,
        AuthSmsCodeService,
        AuthRepository
      >(
        update:
            (
              _,
              sessionService,
              connectivity,
              externalLinkService,
              smsCodeService,
              previous,
            ) =>
                previous ??
                RemoteAuthRepository(
                  sessionService: sessionService,
                  connectivity: connectivity,
                  externalLinkService: externalLinkService,
                  smsCodeService: smsCodeService,
                ),
      ),
      ChangeNotifierProvider<AuthSessionController>(
        create: (context) => AuthSessionController(
          authRepository: context.read<AuthRepository>(),
        )..restore(),
      ),
      ProxyProvider3<
        EvidenceDecryptionService,
        LocalEvidenceDatabaseService,
        AuthSessionController,
        EvidenceImageThumbnailService
      >(
        update: (_, decryptionService, database, session, previous) {
          final service = previous is EvidenceImageThumbnailServiceImpl
              ? previous
              : EvidenceImageThumbnailServiceImpl(
                  decryptionService: decryptionService,
                  database: database,
                );
          service.setOwnerId(
            session.isAuthenticated
                ? 'authenticated:${session.user?.id ?? session.user?.numeroDocumento ?? session.user?.usuario ?? ''}'
                : null,
          );
          return service;
        },
      ),
      ProxyProvider2<AuthSessionService, AuthSessionController, Http>(
        update: (_, sessionService, sessionController, previous) =>
            previous ??
            Http(
              client: http.Client(),
              baseUrl: Config.baseUrl,
              userAgent: 'FileCast',
              ip: '',
              tokenProvider: sessionService.getValidAccessToken,
              onUnauthorized: (rejected) => sessionService.refreshTokenIfNeeded(
                rejectedAccessToken: rejected,
              ),
              currentTokenProvider: sessionService.getStoredAccessToken,
              hasStoredSession: sessionService.hasStoredSession,
              onSessionExpired: sessionController.unauthenticated,
            ),
      ),
      ProxyProvider<Http, RequisitionService>(
        update: (_, http, previous) =>
            previous ?? RequisitionService(http: http),
      ),
      ProxyProvider<Http, RequisitionDetailService>(
        update: (_, http, previous) =>
            previous ?? RequisitionDetailService(http: http),
      ),
      ProxyProvider3<
        AuthSessionController,
        Http,
        EvidenceCryptoService,
        EvidenceKeyExchangeService
      >(
        update: (_, session, http, crypto, previous) {
          final service =
              previous ??
              EvidenceKeyExchangeService(
                http: http,
                crypto: crypto,
              );
          service.updateSessionScope(session.user?.id?.toString());
          return service;
        },
      ),
      ProxyProvider4<
        DeviceStorageService,
        LocalEvidenceDatabaseService,
        RequisitionDetailService,
        EvidenceKeyExchangeService,
        EvidenceStorageRepository
      >(
        update: (_, device, database, detailService, keyExchange, previous) =>
            previous ??
            EvidenceStorageRepositoryImpl(
              device: device,
              database: database,
              detailService: detailService,
              keyExchange: keyExchange,
            ),
      ),
      ProxyProvider5<
        RequisitionService,
        RequisitionDetailService,
        LocalEvidenceDatabaseService,
        ConnectivityRepository,
        AuthSessionController,
        RequisitionRepository
      >(
        update:
            (
              _,
              service,
              detailService,
              database,
              connectivity,
              session,
              previous,
            ) {
              final repository = previous is OfflineFirstRequisitionRepository
                  ? previous
                  : OfflineFirstRequisitionRepository(
                      remote: service,
                      detailService: detailService,
                      local: database,
                      connectivity: connectivity,
                    );
              final authorization = InspectorAuthorizationPolicy.fromUser(
                session.user,
              );
              repository.updateAuthorization(
                canReadAll: authorization.canReadAll,
                allowParticipatedOffline: !authorization.isSupervisor,
                actorId: session.user?.id?.toString(),
              );
              return repository;
            },
      ),
      Provider<InspectorDeviceMetadataService>(
        create: (_) => InspectorDeviceMetadataService(),
      ),
      ProxyProvider<InspectorDeviceMetadataService, EvidencePickerService>(
        update: (_, inspector, previous) =>
            previous ?? EvidencePickerService(inspectorDevice: inspector),
      ),
      Provider<AudioPlaybackService>(
        create: (_) => JustAudioPlaybackService(),
      ),
      Provider<RemoteDocumentPreviewService>(
        lazy: false,
        create: (_) {
          const service = RemoteDocumentPreviewService();
          unawaited(service.purgeOfficeViewerCache().catchError((Object _) {}));
          unawaited(RemoteEvidencePreviewService.ensureStartupCleanup());
          return service;
        },
      ),
      ProxyProvider4<
        Http,
        EvidenceCryptoService,
        RemoteDocumentPreviewService,
        EvidenceKeyExchangeService,
        EvidencePreviewService
      >(
        update:
            (context, http, crypto, documentPreview, keyExchange, previous) =>
                previous ??
                RemoteEvidencePreviewService(
                  http: http,
                  crypto: crypto,
                  keyExchange: keyExchange,
                  documentPreview: documentPreview,
                  storage: context.read<DeviceStorageService>(),
                ),
      ),
      Provider<LocationService>(create: (_) => const LocationService()),
      ProxyProvider<AuthSessionController, EvidenceSyncService>(
        update: (context, session, previous) {
          final service =
              previous ??
              EvidenceSyncService(
                http: context.read<Http>(),
                database: context.read<LocalEvidenceDatabaseService>(),
                crypto: context.read<EvidenceCryptoService>(),
                keyExchange: context.read<EvidenceKeyExchangeService>(),
                notifications: context.read<LocalNotificationService>(),
                backgroundScheduler: context
                    .read<EvidenceBackgroundSyncService>(),
                connectivity: context.read<ConnectivityRepository>(),
                evidenceStorage: context.read<EvidenceStorageRepository>(),
                isAppForeground: () =>
                    switch (WidgetsBinding.instance.lifecycleState) {
                      AppLifecycleState.hidden ||
                      AppLifecycleState.paused ||
                      AppLifecycleState.detached => false,
                      _ => true,
                    },
              );
          final authorization = InspectorAuthorizationPolicy.fromUser(
            session.user,
          );
          service.updateAuthorization(
            isAuthenticated: session.isAuthenticated,
            canUploadEvidence: authorization.canUploadEvidence,
          );
          if (previous == null) service.start();
          return service;
        },
      ),
      ProxyProvider5<
        Http,
        LocalEvidenceDatabaseService,
        EvidenceCryptoService,
        EvidenceKeyExchangeService,
        EvidenceStorageRepository,
        EvidenceOfflineSyncService
      >(
        update:
            (
              context,
              http,
              database,
              crypto,
              keyExchange,
              evidenceStorage,
              previous,
            ) =>
                previous ??
                EvidenceOfflineSyncService(
                  http: http,
                  database: database,
                  crypto: crypto,
                  keyExchange: keyExchange,
                  storage: context.read<DeviceStorageService>(),
                  storageRepository: evidenceStorage,
                  notifications: context.read<LocalNotificationService>(),
                  backgroundScheduler: context
                      .read<EvidenceBackgroundSyncService>(),
                ),
      ),
      ProxyProvider<AuthSessionController, RequisitionDetailRepository>(
        update: (context, session, previous) {
          final repository = previous is RemoteRequisitionDetailRepository
              ? previous
              : RemoteRequisitionDetailRepository(
                  detailService: context.read<RequisitionDetailService>(),
                  pickerService: context.read<EvidencePickerService>(),
                  cryptoService: context.read<EvidenceCryptoService>(),
                  database: context.read<LocalEvidenceDatabaseService>(),
                  syncService: context.read<EvidenceSyncService>(),
                  keyExchange: context.read<EvidenceKeyExchangeService>(),
                  connectivity: context.read<ConnectivityRepository>(),
                  offlineSyncService: context
                      .read<EvidenceOfflineSyncService>(),
                  storage: context.read<DeviceStorageService>(),
                );
          final authorization = InspectorAuthorizationPolicy.fromUser(
            session.user,
          );
          repository.updateAuthorization(
            actorId: session.user?.id?.toString(),
            canReadAll: authorization.canReadAll,
            canReadEncryptedEvidence: authorization.canReadEncryptedEvidence,
            allowParticipatedOffline: !authorization.isSupervisor,
          );
          return repository;
        },
      ),
      ProxyProvider<Http, RequisitionCreationService>(
        update: (_, http, previous) =>
            previous ?? RequisitionCreationService(http: http),
      ),
      ProxyProvider<RequisitionCreationService, RequisitionCreationRepository>(
        update: (_, service, previous) =>
            previous ??
            RequisitionCreationRepositoryImpl(
              service: service,
              enableFallbackFixtures: false,
            ),
      ),
      Provider<AdbClient>(create: (_) => AdbClient()),
      Provider<EvidenceVideoThumbnailService>(
        create: (context) => PersistedEvidenceVideoThumbnailService(
          platformService: defaultTargetPlatform == TargetPlatform.iOS
              ? IosEvidenceVideoThumbnailService()
              : AndroidEvidenceVideoThumbnailService(
                  adbClient: context.read<AdbClient>(),
                ),
          database: context.read<LocalEvidenceDatabaseService>(),
        ),
      ),
      ProxyProvider<AdbClient, AndroidAcquisitionPlatformService>(
        update: (_, adbClient, previousService) =>
            previousService ??
            AndroidAcquisitionPlatformService(adbClient: adbClient),
      ),
      ProxyProvider4<
        AndroidAcquisitionPlatformService,
        RequisitionDetailRepository,
        RemoteDocumentPreviewService,
        EvidenceSyncService,
        AcquisitionRepository
      >(
        update:
            (
              context,
              platformService,
              detailRepository,
              documentPreviewService,
              syncService,
              previousRepository,
            ) =>
                previousRepository ??
                AcquisitionRepositoryImpl(
                  platformService: platformService,
                  detailRepository: detailRepository,
                  documentPreviewService: documentPreviewService,
                  inspectorDevice: context
                      .read<InspectorDeviceMetadataService>(),
                  syncService: syncService,
                ),
      ),
      ProxyProvider<AuthSessionController, GoRouter>(
        update: (_, sessionController, previousRouter) =>
            previousRouter ??
            createAppRouter(authSessionController: sessionController),
      ),
      ChangeNotifierProxyProvider<SecureStorageService, ThemeController>(
        create: (context) => ThemeController(
          storage: context.read<SecureStorageService>(),
          initialDarkMode: initialDarkMode,
        ),
        update: (_, storage, controller) =>
            controller ??
            ThemeController(storage: storage, initialDarkMode: initialDarkMode),
      ),
    ];
  }
}
