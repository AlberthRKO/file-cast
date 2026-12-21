import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:file_cast/core/errors/either.dart';
import 'package:file_cast/core/utils/constants.dart';
import 'package:file_cast/data/models/error_model.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart';

class Http {
  Http({
    required Client client,
    required String baseUrl,
    required String userAgent,
    required String ip,
    String? uniqueDeviceId,
    Future<String?> Function()? tokenProvider,
    Future<bool> Function(String? rejectedAccessToken)? onUnauthorized,
    Future<String?> Function()? currentTokenProvider,
    Future<bool> Function()? hasStoredSession,
    VoidCallback? onSessionExpired,
  }) : _client = client,
       _baseUrl = baseUrl,
       _userAgent = userAgent,
       _ip = ip,
       _uniqueDeviceId = uniqueDeviceId,
       _tokenProvider = tokenProvider,
       _onUnauthorized = onUnauthorized,
       _currentTokenProvider = currentTokenProvider,
       _hasStoredSession = hasStoredSession,
       _onSessionExpired = onSessionExpired;

  final Client _client;
  final String _baseUrl;
  final String _userAgent;
  final String _ip;
  //final IpServices _ipServices;
  final String? _uniqueDeviceId;
  final Future<String?> Function()? _tokenProvider;
  final Future<bool> Function(String? rejectedAccessToken)? _onUnauthorized;
  final Future<String?> Function()? _currentTokenProvider;
  final Future<bool> Function()? _hasStoredSession;
  final VoidCallback? _onSessionExpired;
  final Stopwatch _unauthorizedBackoff = Stopwatch();
  String? _rejectedAccessToken;

  Future<bool> _authorizationDeferred() async {
    if (_rejectedAccessToken == null ||
        _unauthorizedBackoff.elapsed >= const Duration(minutes: 1)) {
      return false;
    }
    final provider = _currentTokenProvider ?? _tokenProvider;
    return await provider?.call() == _rejectedAccessToken;
  }

  void _deferRejectedToken(String? token) {
    if (token == null || token.isEmpty) return;
    _rejectedAccessToken = token;
    _unauthorizedBackoff
      ..reset()
      ..start();
  }

  String get xAplicacion => appInspector;

  String? _bearer(Map<String, String> headers) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == 'authorization' &&
          entry.value.startsWith('Bearer ')) {
        return entry.value.substring(7);
      }
    }
    return null;
  }

  Map<String, String> _withBearer(
    Map<String, String> headers,
    String token,
  ) => {
    for (final entry in headers.entries)
      if (entry.key.toLowerCase() != 'authorization') entry.key: entry.value,
    'Authorization': 'Bearer $token',
  };

  Future<String?> _recoverUnauthorized(String? rejected) async {
    final refreshed = await _onUnauthorized?.call(rejected) ?? false;
    if (!refreshed) {
      _deferRejectedToken(rejected);
      if (_hasStoredSession == null || !await _hasStoredSession()) {
        _onSessionExpired?.call();
      }
      return null;
    }
    final provider = _currentTokenProvider ?? _tokenProvider;
    final token = await provider?.call();
    return token != null && token.isNotEmpty ? token : null;
  }

  Future<Response> _sendRequest({
    required HttpMethod method,
    required Uri url,
    required Map<String, String> headers,
    required String body,
    required Duration timeOut,
  }) {
    return switch (method) {
      HttpMethod.get => _client.get(url, headers: headers).timeout(timeOut),
      HttpMethod.post =>
        _client.post(url, headers: headers, body: body).timeout(timeOut),
      HttpMethod.put =>
        _client.put(url, headers: headers, body: body).timeout(timeOut),
      HttpMethod.patch =>
        _client.patch(url, headers: headers, body: body).timeout(timeOut),
      HttpMethod.delete =>
        _client.delete(url, headers: headers, body: body).timeout(timeOut),
    };
  }

  //static Function()? onUnauthorized;

  Future<Either<ErrorModel, R>> request<R>(
    String path, {
    required R Function(dynamic responseBody) onSucces,
    HttpMethod method = HttpMethod.get,
    Map<String, String> headers = const {},
    Map<String, String> queryParameters = const {},
    Map<String, dynamic> body = const {},
    Duration timeOut = const Duration(seconds: 60),
    bool isImage = false,
    bool isFile = false,
    bool isFileV2 = false,
    bool isAppStatic = false,
  }) async {
    // final ipServer = await _ipServices.ipServer;
    // Haremos que imprima logs para saber lso errores
    Map<String, dynamic> logs = {};
    StackTrace? stackTrace;

    try {
      if (await _authorizationDeferred()) {
        return Either.left(
          ErrorModel(
            status: 401,
            message: 'Autorización aplazada temporalmente.',
          ),
        );
      }
      Uri url;
      /* if (ipServer != null) {
        url = Uri.parse(
          path.startsWith('http') ? path : '$ipServer$path',
        );
      } else {
        url = Uri.parse(
          path.startsWith('http') ? path : '$_baseUrl$path',
        );
      } */
      url = Uri.parse(
        path.startsWith('http') || path.startsWith('https')
            ? path
            : '$_baseUrl$path',
      );
      if (queryParameters.isNotEmpty) {
        url = url.replace(
          queryParameters: queryParameters,
        );
      }

      final token = await _tokenProvider?.call();
      final Map<String, String> requestHeaders = {
        'x-aplicacion': isAppStatic ? 'roma' : xAplicacion,
        'x-user-ip': _ip,
        'user-agent': _userAgent,
        if (_uniqueDeviceId != null) 'x-dispositivo-unico': _uniqueDeviceId,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        if (isImage)
          'Accept': 'image/*'
        else if (isFile)
          'Accept': 'application/pdf'
        else if (isFileV2)
          'Accept': '*/*'
        else
          'Content-Type': 'application/json',
        ...headers,
      };

      final bodyString = json.encode(body);

      // antes de hacer la solicitud mandamos a log la url
      logs = {
        'url': url.toString(),
        'headers': _redactHeaders(requestHeaders),
        'method': method.name,
        'body': _redactValue(body),
        'startTime': DateTime.now().toString(),
      };

      var response = await _sendRequest(
        method: method,
        url: url,
        headers: requestHeaders,
        body: bodyString,
        timeOut: timeOut,
      );

      if (response.statusCode == 401 && _onUnauthorized != null) {
        final refreshedToken = await _recoverUnauthorized(
          _bearer(requestHeaders),
        );
        if (refreshedToken != null) {
          response = await _sendRequest(
            method: method,
            url: url,
            headers: _withBearer(requestHeaders, refreshedToken),
            body: bodyString,
            timeOut: timeOut,
          );
          if (response.statusCode == 401) {
            _deferRejectedToken(refreshedToken);
            _onSessionExpired?.call();
          }
        }
      }

      final statusCode = response.statusCode;
      final responseBody = isImage
          ? response
          : isFile
          ? response
          : isFileV2
          ? statusCode >= 200 && statusCode < 300
                ? response.bodyBytes
                : parserResponseBody(response.body)
          : parserResponseBody(response.body);
      //print("Aqui muestra lo que devuelve el responseBody: $responseBody");
      logs = {
        ...logs,
        'statusCode': statusCode,
        'responseBody': isFileV2 && responseBody is List<int>
            ? {'byteLength': responseBody.length}
            : _redactValue(responseBody),
      };

      if (statusCode >= 200 && statusCode < 300) {
        // aqui le pasamos el valor retornado de la funcion
        // print('Respuesta Exitosa');
        return Either.right(
          onSucces(responseBody),
        );
      }

      if (statusCode == 401) {
        return Either.left(_errorFromResponse(responseBody, statusCode));
      }

      return Either.left(_errorFromResponse(responseBody, statusCode));
    } catch (e, s) {
      stackTrace = s;
      logs = {
        ...logs,
        'exception': e.runtimeType.toString(),
        'exceptionMessage': e.toString(),
        // 'stacktrace': s.toString(),
      };
      if (e is TimeoutException) {
        logs = {
          ...logs,
          'exception': 'TimeoutException',
        };
        return Either.left(
          ErrorModel(
            error: 'timeout',
            message:
                'El servidor tardó demasiado en responder. Vuelve a intentarlo.',
          ),
        );
      }
      if (e is SocketException || e is ClientException) {
        logs = {
          ...logs,
          'exception': 'NetworkException',
        };
        // Si entra aqui es por error de conexion
        return Either.left(
          ErrorModel(error: 'network', message: 'Error de conexion'),
        );
      }

      return Either.left(
        ErrorModel(error: 'unexpected', message: 'Error desconocido'),
      );
    } finally {
      logs = {
        ...logs,
        'endTime': DateTime.now().toString(),
      };
      if (kDebugMode && !isImage && !isFile) {
        log(
          '''------------------------------------------------
          ${const JsonEncoder.withIndent('  ').convert(logs)}
          ---------------------------------------------''',
          stackTrace: stackTrace,
        );
      }
    }
  }

  /// Descarga un archivo directamente al destino privado sin acumular su
  /// contenido en memoria. El caller entrega una ruta temporal y la instala
  /// sólo después de verificar su hash e integridad.
  Future<int> downloadToFile(
    String path,
    String destinationPath, {
    required int expectedBytes,
    Duration timeOut = const Duration(seconds: 60),
    Map<String, String> headers = const {},
    void Function(int received, int total)? onProgress,
  }) async {
    if (await _authorizationDeferred()) {
      throw StateError('Autorización aplazada temporalmente.');
    }
    if (expectedBytes <= 0) {
      throw StateError('La evidencia no tiene un tamaño válido.');
    }
    final url = Uri.parse(
      path.startsWith('http://') || path.startsWith('https://')
          ? path
          : '$_baseUrl$path',
    );

    final token = await _tokenProvider?.call();
    final requestHeaders = <String, String>{
      'x-aplicacion': xAplicacion,
      'x-user-ip': _ip,
      'user-agent': _userAgent,
      if (_uniqueDeviceId != null) 'x-dispositivo-unico': _uniqueDeviceId,
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      'Accept': '*/*',
      ...headers,
    };

    Future<StreamedResponse> send(Map<String, String> requestHeaders) {
      final request = Request('GET', url);
      request.headers.addAll(requestHeaders);
      return _client.send(request).timeout(timeOut);
    }

    var response = await send(requestHeaders);
    if (response.statusCode == 401 && _onUnauthorized != null) {
      await response.stream.drain<void>().timeout(timeOut);
      final refreshed = await _recoverUnauthorized(_bearer(requestHeaders));
      if (refreshed == null) {
        throw StateError('No se pudo renovar la sesión durante la descarga.');
      }
      response = await send(_withBearer(requestHeaders, refreshed));
      if (response.statusCode == 401) _deferRejectedToken(refreshed);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401) _onSessionExpired?.call();
      final body = await response.stream.bytesToString();
      final error = _errorFromResponse(
        parserResponseBody(body),
        response.statusCode,
      );
      throw StateError(
        error.message ??
            'No se pudo descargar la evidencia (HTTP ${response.statusCode}).',
      );
    }

    final destination = File(destinationPath);
    final sink = destination.openWrite();
    var received = 0;
    try {
      await sink.addStream(
        response.stream.timeout(timeOut).map((chunk) {
          received += chunk.length;
          onProgress?.call(received, expectedBytes);
          if (received > expectedBytes) {
            throw StateError(
              'La evidencia descargada supera el tamaño esperado.',
            );
          }
          return chunk;
        }),
      );
      await sink.flush();
      await sink.close();
      if (received != expectedBytes) {
        throw StateError('El tamaño de la evidencia descargada no coincide.');
      }
      return received;
    } catch (_) {
      await sink.close();
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }

  ErrorModel _errorFromResponse(dynamic responseBody, int statusCode) {
    if (responseBody is Map) {
      final body = Map<String, dynamic>.from(responseBody);
      body['status'] ??= statusCode;
      return ErrorModel.fromJson(body);
    }
    return ErrorModel(
      message: _readableHttpErrorMessage(responseBody, statusCode),
      status: statusCode,
    );
  }

  Future<Either<ErrorModel, R>> multipartRequest<R>(
    String path, {
    required R Function(dynamic responseBody) onSuccess,
    HttpMethod method = HttpMethod.post,
    Map<String, String> headers = const {},
    Map<String, String> queryParameters = const {},
    Map<String, String> fields = const {},
    MultipartFile? files,
    Future<MultipartFile> Function()? fileFactory,
    Duration timeOut = const Duration(seconds: 60),
  }) => _multipartRequest(
    path,
    onSuccess: onSuccess,
    method: method,
    headers: headers,
    queryParameters: queryParameters,
    fields: fields,
    timeOut: timeOut,
    createFiles: fileFactory != null
        ? () async => [await fileFactory()]
        : () async => files == null ? [] : [files],
    canReplay: fileFactory != null || files == null,
  );

  Future<Either<ErrorModel, R>> multipartRequestList<R>(
    String path, {
    required R Function(dynamic responseBody) onSuccess,
    HttpMethod method = HttpMethod.post,
    Map<String, String> headers = const {},
    Map<String, String> queryParameters = const {},
    Map<String, String> fields = const {},
    List<MultipartFile>? files,
    Future<List<MultipartFile>> Function()? filesFactory,
    Duration timeOut = const Duration(seconds: 60),
  }) => _multipartRequest(
    path,
    onSuccess: onSuccess,
    method: method,
    headers: headers,
    queryParameters: queryParameters,
    fields: fields,
    timeOut: timeOut,
    createFiles: filesFactory ?? () async => files ?? [],
    canReplay: filesFactory != null || files == null || files.isEmpty,
  );

  Future<Either<ErrorModel, R>> _multipartRequest<R>(
    String path, {
    required R Function(dynamic) onSuccess,
    required HttpMethod method,
    required Map<String, String> headers,
    required Map<String, String> queryParameters,
    required Map<String, String> fields,
    required Duration timeOut,
    required Future<List<MultipartFile>> Function() createFiles,
    required bool canReplay,
  }) async {
    Map<String, dynamic> logs = {};
    StackTrace? stackTrace;
    try {
      if (await _authorizationDeferred()) {
        return Either.left(
          ErrorModel(
            status: 401,
            message: 'Autorización aplazada temporalmente.',
          ),
        );
      }
      var url = Uri.parse(
        path.startsWith('http://') || path.startsWith('https://')
            ? path
            : '$_baseUrl$path',
      );
      if (queryParameters.isNotEmpty) {
        url = url.replace(queryParameters: queryParameters);
      }
      final token = await _tokenProvider?.call();
      final requestHeaders = <String, String>{
        'x-aplicacion': xAplicacion,
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
        ...headers,
      };
      Future<Response> send(Map<String, String> requestHeaders) async {
        final request = MultipartRequest(method.name, url);
        request.headers.addAll(requestHeaders);
        request.fields.addAll(fields);
        request.files.addAll(await createFiles());
        return _client.send(request).then(Response.fromStream).timeout(timeOut);
      }

      logs = {
        'url': url.toString(),
        'headers': _redactHeaders(requestHeaders),
        'method': method.name,
        'fields': _redactValue(fields),
        'startTime': DateTime.now().toString(),
      };
      var response = await send(requestHeaders);
      if (response.statusCode == 401 && _onUnauthorized != null) {
        final refreshed = await _recoverUnauthorized(_bearer(requestHeaders));
        // A MultipartFile is a one-shot stream. Retry only with fresh files.
        if (refreshed != null && canReplay) {
          response = await send(_withBearer(requestHeaders, refreshed));
          if (response.statusCode == 401) {
            _deferRejectedToken(refreshed);
            _onSessionExpired?.call();
          }
        }
      }
      final parsedBody = parserResponseBody(response.body);
      logs = {
        ...logs,
        'statusCode': response.statusCode,
        'responseBody': _redactValue(parsedBody),
      };
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return Either.right(onSuccess(parsedBody));
      }
      return Either.left(_errorFromResponse(parsedBody, response.statusCode));
    } catch (e, s) {
      stackTrace = s;
      logs = {...logs, 'exception': e.runtimeType.toString()};
      if (e is SocketException || e is ClientException) {
        return Either.left(ErrorModel(message: 'Error de conexión'));
      }
      return Either.left(ErrorModel(message: 'Error en multipart request: $e'));
    } finally {
      logs = {...logs, 'endTime': DateTime.now().toString()};
      if (kDebugMode) {
        log(
          const JsonEncoder.withIndent('  ').convert(logs),
          stackTrace: stackTrace,
        );
      }
    }
  }

  static Future<MultipartFile> multipartFileFromPath({
    required String field,
    required String filePath,
    String? filename,
    MediaType? contentType,
  }) async {
    return MultipartFile.fromPath(
      field,
      filePath,
      filename: filename,
      contentType: contentType,
    );
  }

  static MultipartFile multipartFileFromBytes({
    required String field,
    required List<int> bytes,
    required String filename,
    MediaType? contentType,
  }) {
    return MultipartFile.fromBytes(
      field,
      bytes,
      filename: filename,
      contentType: contentType,
    );
  }

  static MultipartFile multipartFileFromString({
    required String field,
    required String value,
  }) {
    return MultipartFile.fromString(field, value);
  }
}

Map<String, String> _redactHeaders(Map<String, String> headers) {
  final redacted = <String, String>{};
  for (final entry in headers.entries) {
    final key = entry.key.toLowerCase();
    redacted[entry.key] =
        key == 'authorization' ||
            key == 'cookie' ||
            key == 'idempotency-key' ||
            key == 'x-dispositivo-unico' ||
            key == 'x-session-token'
        ? '[REDACTED]'
        : entry.value;
  }
  return redacted;
}

dynamic _redactValue(dynamic value) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key: _isSensitiveKey(entry.key.toString())
            ? '[REDACTED]'
            : _redactValue(entry.value),
    };
  }
  if (value is Iterable) return value.map(_redactValue).toList(growable: false);
  return value;
}

bool _isSensitiveKey(String key) {
  final normalized = key.toLowerCase().replaceAll(RegExp(r'[_-]'), '');
  return normalized.contains('authorization') ||
      normalized.contains('token') ||
      normalized.contains('password') ||
      normalized.contains('reason') ||
      normalized.contains('motivo') ||
      normalized.contains('wrappedkey') ||
      normalized.contains('claveenvuelta');
}

// casos de Error

class HttpFailure {
  HttpFailure({
    this.statusCode,
    this.exception,
  });

  final int? statusCode;
  final Object? exception;
}

class NewtworkException {}

enum HttpMethod {
  get,
  post,
  put,
  patch,
  delete,
}

// parseamos el response.body para el log
dynamic parserResponseBody(String responseBody) {
  try {
    return jsonDecode(responseBody);
  } catch (_) {
    return responseBody;
  }
}

String _readableHttpErrorMessage(dynamic responseBody, int statusCode) {
  if (statusCode == 413) {
    return 'El archivo fue rechazado porque supera el límite de carga del '
        'servidor o del túnel (HTTP 413). La evidencia permanece pendiente; '
        'aumenta ese límite y vuelve a intentarlo.';
  }

  if (responseBody is String) {
    final text = responseBody.trim();
    if (text.isEmpty) return 'Error HTTP $statusCode';

    // Algunos proxies devuelven HTML aunque la API trabaje con JSON. No se
    // debe mostrar ese documento completo en la interfaz.
    if (RegExp('<[^>]+>').hasMatch(text)) {
      final title = RegExp(
        '<title[^>]*>(.*?)</title>',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(text)?.group(1)?.replaceAll(RegExp(r'\s+'), ' ').trim();
      return title == null || title.isEmpty
          ? 'El servidor rechazó la solicitud (HTTP $statusCode).'
          : 'El servidor rechazó la solicitud: $title (HTTP $statusCode).';
    }

    return text.length > 512 ? text.substring(0, 512) : text;
  }

  return 'Error HTTP $statusCode';
}
