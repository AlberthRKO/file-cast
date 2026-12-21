import 'dart:async';
import 'dart:convert';

import 'package:file_cast/core/storage/access_token_validity.dart';
import 'package:file_cast/core/storage/auth_session_lock.dart';
import 'package:file_cast/core/storage/secure_storage_service.dart';
import 'package:file_cast/data/services/auth_session_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Backend backend;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    backend = _Backend();
  });

  test('JWT usa UTC y el margen es 10% de su duración con tope de 3 min', () {
    final issued = DateTime.utc(2026, 12, 16, 19, 6, 8);
    for (final (lifetime, margin) in [
      (const Duration(seconds: 60), const Duration(seconds: 6)),
      (const Duration(minutes: 5), const Duration(seconds: 30)),
      (const Duration(hours: 24), const Duration(minutes: 3)),
    ]) {
      final expires = issued.add(lifetime);
      final jwt = _jwt(issued, lifetime);
      expect(AccessTokenValidity.expiration(jwt), expires);
      expect(AccessTokenValidity.shouldRefresh(jwt, null, issued), isFalse);
      expect(
        AccessTokenValidity.shouldRefresh(
          jwt,
          null,
          expires.subtract(margin).subtract(const Duration(milliseconds: 1)),
        ),
        isFalse,
      );
      expect(
        AccessTokenValidity.shouldRefresh(jwt, null, expires.subtract(margin)),
        isTrue,
      );
    }
    expect(AccessTokenValidity.expiration('malformed'), isNull);
    expect(
      AccessTokenValidity.shouldRefresh('malformed', null, issued),
      isFalse,
    );
  });

  test(
    'login guarda exp y varias peticiones reutilizan token hasta los últimos 6 s',
    () async {
      final service = backend.service();
      await service.login(numeroDocumento: 'test', password: 'test');
      final original = await backend.storage.getToken();
      expect(
        await backend.storage.getTokenExpiresAt(),
        backend.now.add(const Duration(minutes: 1)).toIso8601String(),
      );
      expect(backend.refreshRequests, isEmpty);

      backend.now = backend.now.add(const Duration(seconds: 53));
      for (var i = 0; i < 4; i++) {
        expect(await service.getValidAccessToken(), original);
      }
      expect(backend.refreshRequests, isEmpty);
      backend.now = backend.now.add(const Duration(seconds: 1));
      final renewed = await service.getValidAccessToken();
      expect(renewed, isNot(original));
      expect(await backend.storage.getRefreshToken(), 'refresh-1');
      expect(
        await backend.storage.getTokenExpiresAt(),
        backend.now.add(const Duration(minutes: 1)).toIso8601String(),
      );
      for (var i = 0; i < 5; i++) {
        expect(await service.getValidAccessToken(), renewed);
      }
      expect(backend.refreshRequests, ['refresh-0']);
    },
  );

  test(
    'con access de 24 h y refresh de 72 h reutiliza la sesión y renueva al volver después de 70 h',
    () async {
      backend
        ..accessLifetime = const Duration(hours: 24)
        ..refreshLifetime = const Duration(hours: 72);
      final loginTime = backend.now;
      final app = backend.service();
      await app.login(numeroDocumento: 'test', password: 'test');
      final original = await backend.storage.getToken();
      expect(
        await backend.storage.getTokenExpiresAt(),
        loginTime.add(const Duration(hours: 24)).toIso8601String(),
      );
      backend.now = loginTime.add(
        const Duration(hours: 23, minutes: 56, seconds: 59),
      );
      for (var i = 0; i < 5; i++) {
        expect(await app.getValidAccessToken(), original);
      }
      expect(backend.refreshRequests, isEmpty);
      backend.now = loginTime.add(const Duration(hours: 70));
      final worker = backend.service();
      final renewed = await worker.getValidAccessToken();
      expect(renewed, isNot(original));
      expect(await backend.storage.getRefreshToken(), 'refresh-1');
      expect(
        await backend.storage.getTokenExpiresAt(),
        backend.now.add(const Duration(hours: 24)).toIso8601String(),
      );
      for (var i = 0; i < 5; i++) {
        expect(await worker.getValidAccessToken(), renewed);
      }
      expect(backend.refreshRequests, ['refresh-0']);
      backend.now = backend.now.add(const Duration(hours: 72, seconds: 1));
      expect(await backend.service().getValidAccessToken(), isNull);
      expect(await backend.storage.getRefreshToken(), isNull);
      expect(backend.refreshRequests, ['refresh-0', 'refresh-1']);
    },
  );

  test(
    'restaura una sesión con JWT anterior aunque falte la fecha guardada',
    () async {
      await backend.storage.saveToken(
        _jwt(backend.now, const Duration(minutes: 1)),
      );
      await backend.storage.saveRefreshToken('refresh-0');
      backend.now = backend.now.add(const Duration(seconds: 55));
      await backend.service().restoreCurrentUser();
      expect(backend.refreshRequests, ['refresh-0']);
      expect(backend.meRequests, 1);
      expect(await backend.storage.getTokenExpiresAt(), isNotNull);
    },
  );

  test(
    'el 401 y una respuesta tardía reutilizan la rotación entre dos servicios',
    () async {
      final main = backend.service();
      final worker = backend.service();
      await main.login(numeroDocumento: 'test', password: 'test');
      final original = (await backend.storage.getToken())!;
      await Future.wait([
        main.refreshTokenIfNeeded(rejectedAccessToken: original),
        worker.refreshTokenIfNeeded(rejectedAccessToken: original),
      ]);
      expect(
        await worker.refreshTokenIfNeeded(rejectedAccessToken: original),
        isTrue,
      );
      expect(backend.refreshRequests, ['refresh-0']);
    },
  );

  test(
    'rotación simultánea preventiva desde UI y worker relee el par vigente',
    () async {
      final main = backend.service();
      final worker = backend.service();
      await main.login(numeroDocumento: 'test', password: 'test');
      backend.now = backend.now.add(const Duration(seconds: 54));
      final results = await Future.wait([
        main.getValidAccessToken(),
        worker.getValidAccessToken(),
        main.getValidAccessToken(),
      ]);
      expect(results.toSet(), hasLength(1));
      expect(backend.refreshRequests, ['refresh-0']);
    },
  );

  test(
    'el perfil intenta refresh por 401 con un JWT vigente y reintenta una vez',
    () async {
      final service = backend.service();
      await service.login(numeroDocumento: 'test', password: 'test');
      backend.rejectedAccess = await backend.storage.getToken();
      await service.validateCurrentUserOnline();
      expect(backend.meRequests, 3);
      expect(backend.refreshRequests, ['refresh-0']);
    },
  );

  test(
    'el refresh inválido elimina sesión, un error de servidor la conserva',
    () async {
      final service = backend.service();
      await service.login(numeroDocumento: 'test', password: 'test');
      final original = await backend.storage.getToken();
      backend.refreshStatus = 503;
      expect(await service.getValidAccessToken(), original);
      expect(backend.refreshRequests, isEmpty);
      expect(
        await service.refreshTokenIfNeeded(rejectedAccessToken: original),
        isFalse,
      );
      expect(await backend.storage.getToken(), original);
      expect(await backend.storage.getAuthenticatedUser(), isNotNull);
      expect(
        await service.refreshTokenIfNeeded(rejectedAccessToken: original),
        isFalse,
      );
      expect(backend.refreshRequests, ['refresh-0']);
      backend
        ..now = backend.now.add(const Duration(seconds: 15))
        ..refreshStatus = 401;
      expect(
        await service.refreshTokenIfNeeded(rejectedAccessToken: original),
        isFalse,
      );
      expect(await backend.storage.getToken(), isNull);
      expect(await backend.storage.getRefreshToken(), isNull);
      expect(await backend.storage.getTokenExpiresAt(), isNull);
    },
  );

  test(
    'un fallo temporal de renovación permite restaurar el perfil offline',
    () async {
      final service = backend.service();
      await service.login(numeroDocumento: 'test', password: 'test');
      backend
        ..rejectedAccess = await backend.storage.getToken()
        ..refreshStatus = 503;
      final cached = await service.restoreCurrentUser();
      expect(cached.id, 7);
      await expectLater(
        service.validateCurrentUserOnline(),
        throwsA(
          isA<AuthSessionException>().having(
            (error) => error.isNetwork,
            'isNetwork',
            true,
          ),
        ),
      );
      expect(backend.refreshRequests, ['refresh-0']);
      expect(await backend.storage.getRefreshToken(), 'refresh-0');
    },
  );

  test(
    'un refresh sin expiresAt usa exp nuevo y descarta el vencimiento anterior',
    () async {
      final service = backend.service();
      await service.login(numeroDocumento: 'test', password: 'test');
      final original = await backend.storage.getToken();
      backend
        ..includeExpiry = false
        ..now = backend.now.add(const Duration(seconds: 54));
      final renewed = await service.getValidAccessToken();
      expect(renewed, isNot(original));
      expect(
        await backend.storage.getTokenExpiresAt(),
        backend.now.add(const Duration(minutes: 1)).toIso8601String(),
      );
      expect(await service.getValidAccessToken(), renewed);
      expect(backend.refreshRequests, ['refresh-0']);
    },
  );
}

String _jwt(
  DateTime issued,
  Duration lifetime, {
  String signature = 'signature',
}) {
  final iat = issued.millisecondsSinceEpoch ~/ 1000;
  final claims = base64Url
      .encode(
        utf8.encode(jsonEncode({'iat': iat, 'exp': iat + lifetime.inSeconds})),
      )
      .replaceAll('=', '');
  return 'header.$claims.$signature';
}

class _MemoryLock extends AuthSessionLock {
  Future<void> _tail = Future.value();

  @override
  Future<T> synchronized<T>(Future<T> Function() operation) async {
    final previous = _tail;
    final release = Completer<void>();
    _tail = release.future;
    await previous;
    try {
      return await operation();
    } finally {
      release.complete();
    }
  }
}

class _Backend {
  final storage = SecureStorageService(const FlutterSecureStorage());
  final lock = _MemoryLock();
  DateTime now = DateTime.utc(2026, 12, 16, 19, 6, 8);
  final refreshRequests = <String>[];
  int meRequests = 0;
  String? rejectedAccess;
  int refreshStatus = 201;
  bool includeExpiry = true;
  Duration accessLifetime = const Duration(minutes: 1);
  Duration? refreshLifetime;
  DateTime? _refreshExpiresAt;

  AuthSessionService service() => AuthSessionService(
    client: MockClient(_handle),
    storage: storage,
    sessionLock: lock,
    now: () => now,
    baseUrl: 'https://example.test',
  );

  Future<http.Response> _handle(http.Request request) async {
    switch (request.url.path) {
      case '/v1/auth/login':
        return _pair('refresh-0', includeExpiry: false);
      case '/v1/auth/refresh-token':
        refreshRequests.add(
          (jsonDecode(request.body) as Map)['refreshToken'] as String,
        );
        if (refreshStatus != 201) return http.Response('{}', refreshStatus);
        final refreshExpiry = _refreshExpiresAt;
        if (refreshExpiry != null && !now.isBefore(refreshExpiry)) {
          return http.Response('{}', 401);
        }
        return _pair(
          'refresh-${refreshRequests.length}',
          includeExpiry: includeExpiry,
        );
      case '/v1/auth/me':
        meRequests++;
        if (rejectedAccess != null &&
            request.headers['authorization'] == 'Bearer $rejectedAccess') {
          return http.Response('{}', 401);
        }
        return http.Response(
          jsonEncode({
            'response': {
              'id': 7,
              'usuario': 'test',
              'permisos': ['REQUISAS_VER'],
            },
          }),
          200,
        );
      default:
        return http.Response('{}', 404);
    }
  }

  http.Response _pair(String refresh, {required bool includeExpiry}) {
    final lifetime = refreshLifetime;
    _refreshExpiresAt = lifetime == null ? null : now.add(lifetime);
    return http.Response(
      jsonEncode({
        'response': {
          'accessToken': _jwt(now, accessLifetime, signature: refresh),
          'refreshToken': refresh,
          if (includeExpiry)
            'expiresAt': now.add(accessLifetime).toIso8601String(),
        },
      }),
      201,
    );
  }
}
