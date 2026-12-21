import 'dart:convert';

import 'package:file_cast/core/constants/storage_keys.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureStorageService {
  SecureStorageService(this._storage);

  final FlutterSecureStorage _storage;

  Future<String?> read(String key) => _storage.read(key: key);
  Future<void> delete(String key) => _storage.delete(key: key);
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  Future<String?> getToken() => _storage.read(key: StorageKeys.token);
  Future<void> saveToken(String token) =>
      _storage.write(key: StorageKeys.token, value: token);
  Future<void> deleteToken() => _storage.delete(key: StorageKeys.token);

  Future<String?> getRefreshToken() =>
      _storage.read(key: StorageKeys.refreshToken);
  Future<void> saveRefreshToken(String token) =>
      _storage.write(key: StorageKeys.refreshToken, value: token);
  Future<void> deleteRefreshToken() =>
      _storage.delete(key: StorageKeys.refreshToken);

  Future<String?> getTokenExpiresAt() =>
      _storage.read(key: StorageKeys.tokenExpiresAt);
  Future<void> saveTokenExpiresAt(String value) =>
      _storage.write(key: StorageKeys.tokenExpiresAt, value: value);
  Future<void> deleteTokenExpiresAt() =>
      _storage.delete(key: StorageKeys.tokenExpiresAt);

  Future<String?> getTrustedDeviceToken() =>
      _storage.read(key: StorageKeys.trustedDeviceToken);
  Future<void> saveTrustedDeviceToken(String value) =>
      _storage.write(key: StorageKeys.trustedDeviceToken, value: value);

  Future<String?> getAuthenticatedUser() =>
      _storage.read(key: StorageKeys.authenticatedUser);

  Future<String?> getAuthenticatedAccountId() async {
    final raw = await getAuthenticatedUser();
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      for (final key in const ['id', 'usuarioId', 'idUsuario', 'userId']) {
        final value = decoded[key]?.toString().trim();
        if (value != null && value.isNotEmpty) return value;
      }
      final username = decoded['usuario']?.toString().trim();
      if (username != null && username.isNotEmpty) return 'usuario:$username';
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> saveAuthenticatedUser(Map<String, dynamic> user) => _storage
      .write(key: StorageKeys.authenticatedUser, value: jsonEncode(user));
  Future<void> deleteAuthenticatedUser() =>
      _storage.delete(key: StorageKeys.authenticatedUser);

  Future<String?> getDeviceId() => _storage.read(key: StorageKeys.deviceId);
  Future<void> saveDeviceId(String value) =>
      _storage.write(key: StorageKeys.deviceId, value: value);

  Future<void> clearAuthSession() async {
    await Future.wait([
      deleteToken(),
      deleteRefreshToken(),
      deleteTokenExpiresAt(),
      delete(StorageKeys.refreshRetry),
      deleteAuthenticatedUser(),
    ]);
  }

  Future<String?> getTokenAgetic() =>
      _storage.read(key: StorageKeys.tokenAgetic);
  Future<void> saveTokenAgetic(String token) =>
      _storage.write(key: StorageKeys.tokenAgetic, value: token);
  Future<void> deleteTokenAgetic() =>
      _storage.delete(key: StorageKeys.tokenAgetic);

  Future<String?> getBinacle() => _storage.read(key: StorageKeys.binacle);
  Future<void> saveBinacle(String value) =>
      _storage.write(key: StorageKeys.binacle, value: value);
  Future<void> deleteBinacle() => _storage.delete(key: StorageKeys.binacle);

  Future<String?> getIpServer() => _storage.read(key: StorageKeys.ipServer);
  Future<void> saveIpServer(String value) =>
      _storage.write(key: StorageKeys.ipServer, value: value);
  Future<void> deleteIpServer() => _storage.delete(key: StorageKeys.ipServer);

  Future<String?> getAlmuerzo() => _storage.read(key: StorageKeys.isAlmuerzo);
  Future<void> saveAlmuerzo(String value) =>
      _storage.write(key: StorageKeys.isAlmuerzo, value: value);
  Future<void> deleteAlmuerzo() => _storage.delete(key: StorageKeys.isAlmuerzo);

  Future<void> clearAll() async => _storage.deleteAll();
}
