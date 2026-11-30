import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:file_cast/core/network/debug_http_overrides.dart';
import 'package:file_cast/core/storage/secure_storage_service.dart';
import 'package:file_cast/data/services/evidence_background_sync_service.dart';
import 'package:file_cast/ui/core/theme/theme_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:media_kit/media_kit.dart';
import 'package:video_player_media_kit/video_player_media_kit.dart';

Future<void> bootstrap(
  FutureOr<Widget> Function(bool initialDarkMode) builder,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  final initialDarkMode = await ThemeController.readInitialDarkMode(
    SecureStorageService(const FlutterSecureStorage()),
  );
  configureDebugHttpOverrides();
  await EvidenceBackgroundSyncService.initializeDispatcher();
  if (Platform.isIOS) MediaKit.ensureInitialized();
  VideoPlayerMediaKit.ensureInitialized(android: true);

  FlutterError.onError = (details) {
    log(details.exceptionAsString(), stackTrace: details.stack);
  };

  // Add cross-flavor configuration here

  runApp(await builder(initialDarkMode));
}
