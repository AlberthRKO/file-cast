import 'dart:io';

import 'package:file_cast/core/errors/either.dart';
import 'package:file_cast/core/network/http.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'JSON reintenta un 401 con el bearer renovado y mantiene idempotencia',
    () async {
      final fixture = _Client();
      final result = await fixture.client.request(
        '/test',
        method: HttpMethod.post,
        headers: {'Idempotency-Key': 'operation'},
        body: {'value': 1},
        onSucces: (body) => body,
      );
      expect(result, isA<Right>());
      expect(fixture.rejectedTokens, ['old']);
      expect(fixture.bearers, ['Bearer old', 'Bearer new']);
      expect(fixture.idempotencyKeys, ['operation', 'operation']);
    },
  );

  test('un segundo 401 aplaza peticiones para el mismo bearer', () async {
    final fixture = _Client(rejectRenewed: true);
    for (var i = 0; i < 3; i++) {
      expect(
        await fixture.client.request('/test', onSucces: (body) => body),
        isA<Left>(),
      );
    }
    expect(fixture.rejectedTokens, ['old']);
    expect(fixture.bearers, ['Bearer old', 'Bearer new']);
    fixture.token = 'other-session';
    expect(
      await fixture.client.request('/test', onSucces: (body) => body),
      isA<Right>(),
    );
  });

  test(
    'multipart vuelve a abrir el archivo y reintenta sin cambiar idempotencia',
    () async {
      final fixture = _Client();
      final directory = await Directory.systemTemp.createTemp(
        'file_cast_auth_upload',
      );
      final file = File('${directory.path}/test.fce')
        ..writeAsStringSync('ciphertext-fixture');
      try {
        var opens = 0;
        final result = await fixture.client.multipartRequest(
          '/upload',
          headers: {'Idempotency-Key': 'operation'},
          fileFactory: () async {
            opens++;
            return http.MultipartFile.fromPath('file', file.path);
          },
          onSuccess: (body) => body,
        );
        expect(result, isA<Right>());
        expect(opens, 2);
        expect(fixture.bearers, ['Bearer old', 'Bearer new']);
        expect(fixture.idempotencyKeys, ['operation', 'operation']);
        expect(
          fixture.bodies.every((body) => body.contains('ciphertext-fixture')),
          isTrue,
        );
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'descarga reintenta antes de escribir contenido y conserva el tamaño',
    () async {
      final fixture = _Client(response: '12345');
      final directory = await Directory.systemTemp.createTemp(
        'file_cast_auth_download',
      );
      try {
        final target = '${directory.path}/test.fce';
        expect(
          await fixture.client.downloadToFile(
            '/download',
            target,
            expectedBytes: 5,
          ),
          5,
        );
        expect(await File(target).readAsString(), '12345');
        expect(fixture.rejectedTokens, ['old']);
        expect(fixture.bearers, ['Bearer old', 'Bearer new']);
      } finally {
        await directory.delete(recursive: true);
      }
    },
  );
}

class _Client {
  _Client({this.response = '{}', this.rejectRenewed = false}) {
    client = Http(
      client: MockClient((request) async {
        final bearer = request.headers['authorization'];
        bearers.add(bearer);
        idempotencyKeys.add(request.headers['idempotency-key']);
        bodies.add(request.body);
        return bearer == 'Bearer old' ||
                (rejectRenewed && bearer == 'Bearer new')
            ? _response(401)
            : _response(200);
      }),
      baseUrl: 'https://example.test',
      userAgent: 'test',
      ip: '',
      tokenProvider: () async => token,
      currentTokenProvider: () async => token,
      onUnauthorized: (rejected) async {
        rejectedTokens.add(rejected);
        token = 'new';
        return true;
      },
    );
  }

  final String response;
  final bool rejectRenewed;
  late final Http client;
  String token = 'old';
  final rejectedTokens = <String?>[];
  final bearers = <String?>[];
  final idempotencyKeys = <String?>[];
  final bodies = <String>[];
  http.Response _response(int status) => http.Response(response, status);
}
