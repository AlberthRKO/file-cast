import 'dart:async';
import 'dart:io';

import 'package:file_cast/core/network/http.dart';
import 'package:file_cast/core/storage/secure_storage_service.dart';
import 'package:file_cast/data/services/evidence_background_sync_service.dart';
import 'package:file_cast/data/services/evidence_crypto_service.dart';
import 'package:file_cast/data/services/evidence_key_exchange_service.dart';
import 'package:file_cast/data/services/evidence_sync_service.dart';
import 'package:file_cast/data/services/local_evidence_database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' as sql;

class _Database extends Mock implements LocalEvidenceDatabaseService {}

class _Scheduler extends Mock implements EvidenceBackgroundSyncService {}

class _Crypto extends Mock implements EvidenceCryptoService {}

class _KeyExchange extends Mock implements EvidenceKeyExchangeService {}

class _Storage extends Mock implements SecureStorageService {}

class _Transaction extends Mock implements sql.Transaction {}

class _SqlDatabase extends Mock implements sql.Database {
  _SqlDatabase(this.txn);

  final sql.Transaction txn;

  @override
  Future<T> transaction<T>(
    Future<T> Function(sql.Transaction) action, {
    bool? exclusive,
  }) => action(txn);
}

class _DatabaseUnderTest extends LocalEvidenceDatabaseService {
  _DatabaseUnderTest({required super.storage, required this.connection});

  final sql.Database connection;

  @override
  Future<sql.Database> get database async => connection;

  @override
  Future<T> withSyncLock<T>(
    Future<T> Function() operation, {
    Duration waitTimeout = const Duration(seconds: 30),
  }) => operation();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Database database;
  late _Scheduler scheduler;
  late _Crypto crypto;
  late _KeyExchange keyExchange;
  late bool hasWork;
  late List<LocalEvidenceRecord> Function() claim;

  setUpAll(() {
    registerFallbackValue(<String>[]);
    registerFallbackValue(<String, Object?>{});
  });

  setUp(() {
    database = _Database();
    scheduler = _Scheduler();
    crypto = _Crypto();
    keyExchange = _KeyExchange();
    hasWork = true;
    claim = () => [];
    when(
      () => database.hasAutomaticUploadWork(),
    ).thenAnswer((_) async => hasWork);
    when(
      () => database.claimPending(
        limit: any(named: 'limit'),
        automaticOnly: any(named: 'automaticOnly'),
        requisitionId: any(named: 'requisitionId'),
        evidenceId: any(named: 'evidenceId'),
        excludedEvidenceIds: any(named: 'excludedEvidenceIds'),
      ),
    ).thenAnswer((_) async => claim());
  });

  EvidenceSyncService createService({
    EvidenceBackgroundSyncService? backgroundScheduler,
    http.Client? client,
  }) {
    final service = EvidenceSyncService(
      http: Http(
        client:
            client ??
            MockClient((_) async => throw StateError('HTTP inesperado')),
        baseUrl: 'https://example.test',
        userAgent: 'FileCastTest',
        ip: '',
      ),
      database: database,
      crypto: crypto,
      keyExchange: keyExchange,
      backgroundScheduler: backgroundScheduler,
    );
    service.updateAuthorization(
      isAuthenticated: true,
      canUploadEvidence: true,
      startInitialSync: false,
    );
    addTearDown(service.dispose);
    return service;
  }

  test(
    'la subida visible espera el respaldo y nunca cancela el worker',
    () async {
      final scheduled = Completer<void>();
      final schedulingStarted = Completer<void>();
      var claims = 0;
      claim = () {
        claims++;
        return [];
      };
      when(() => scheduler.scheduleUpload(ensureFollowUp: false)).thenAnswer((
        _,
      ) {
        if (!schedulingStarted.isCompleted) schedulingStarted.complete();
        return scheduled.future;
      });
      final service = createService(backgroundScheduler: scheduler);

      final visible = service.syncPendingInForeground(requisitionId: 'requisa');
      await schedulingStarted.future;
      expect(claims, 0);
      scheduled.complete();
      await visible;

      expect(claims, 1);
      verifyNever(() => scheduler.cancelUpload());
    },
  );

  test(
    'una reserva vigente mantiene el trabajo de WorkManager reintentable',
    () async {
      final worker = createService();
      expect(await worker.syncPendingInBackground(), isFalse);

      hasWork = false;
      expect(await worker.syncPendingInBackground(), isTrue);
    },
  );

  test(
    'pausar una requisa conserva el trabajo persistente de las demás',
    () async {
      when(
        () => database.pausePendingForRequisition('requisa'),
      ).thenAnswer((_) async {});
      final service = createService(backgroundScheduler: scheduler);

      await service.cancelPendingEvidence(requisitionId: 'requisa');

      verify(() => database.pausePendingForRequisition('requisa')).called(1);
      verifyNever(() => scheduler.cancelUpload());
    },
  );

  test(
    'el worker recupera una subida interrumpida sin cambiar su idempotencia',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'file_cast_upload_',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/evidence.fce')
        ..writeAsStringSync('encrypted-fixture');
      final evidence = _evidence(file.path, file.lengthSync(), attempt: 2);
      when(
        () => database.isRequisitionAccessDenied('requisa'),
      ).thenAnswer((_) async => false);
      when(
        () => database.localAcquisitionSession('session'),
      ).thenAnswer((_) async => null);
      when(
        () => database.renewUploadClaim(evidence),
      ).thenAnswer((_) async => true);
      when(() => database.markUploaded(evidence, 'remote-file')).thenAnswer((
        _,
      ) async {
        hasWork = false;
        return true;
      });
      when(() => keyExchange.requisitionKey('requisa')).thenAnswer(
        (_) async => const RequisitionKeyEnvelope(
          keyId: 'requisa-key',
          keyVersion: 1,
          algorithm: 'AES-256-GCM',
          recipientId: 'device',
          wrappedKey: 'key',
        ),
      );
      when(
        () => crypto.wrapLocalDataKeyForRequisition(
          wrappedKey: 'local-key',
          evidenceId: 'evidence',
          requisitionId: 'requisa',
          requisitionKeyId: 'requisa-key',
          requisitionKeyVersion: 1,
        ),
      ).thenAnswer((_) async => 'wrapped');

      final uploadKeys = <String?>[];
      final worker = createService(
        client: MockClient((request) async {
          if (request.url.path.endsWith('/evidence-intents')) {
            return http.Response(
              '{"response":{"data":{"id":"evidence"}}}',
              201,
            );
          }
          expect(request.url.path, endsWith('/evidences/upload'));
          uploadKeys.add(request.headers['idempotency-key']);
          return http.Response(
            '{"response":{"data":{"msFileId":"remote-file"}}}',
            201,
          );
        }),
      );

      // El proceso anterior todavía tiene una reserva no caducada.
      expect(await worker.syncPendingInBackground(), isFalse);
      expect(uploadKeys, isEmpty);

      // SQLCipher recupera la reserva tras su caducidad; una instancia nueva del
      // worker puede terminar utilizando los mismos IDs durables de la outbox.
      var reclaimed = false;
      claim = () {
        if (reclaimed) return [];
        reclaimed = true;
        return [evidence];
      };
      expect(await worker.syncPendingInBackground(), isTrue);
      expect(uploadKeys, ['original-upload-operation']);
      verify(() => database.markUploaded(evidence, 'remote-file')).called(1);
    },
  );

  test(
    'la reclamación vigente excluye al siguiente sincronizador y el intento caducado pierde propiedad',
    () async {
      final txn = _Transaction();
      final connection = _SqlDatabase(txn);
      final storage = _Storage();
      when(
        () => storage.getAuthenticatedAccountId(),
      ).thenAnswer((_) async => 'operator');
      final local = _DatabaseUnderTest(
        storage: storage,
        connection: connection,
      );
      final oldClaim = _evidence('/evidence.fce', 17, attempt: 1);
      when(() => connection.rawQuery(any(), any())).thenAnswer((
        invocation,
      ) async {
        final query = invocation.positionalArguments.first as String;
        expect(query, contains("'PENDIENTE', 'ERROR', 'SUBIENDO'"));
        expect(query, contains('o.reintento_automatico = 1'));
        expect(invocation.positionalArguments[1], ['operator']);
        return [
          {'1': 1},
        ];
      });
      var active = true;
      var selectCount = 0;
      when(() => txn.rawQuery(any(), any())).thenAnswer((invocation) async {
        final query = invocation.positionalArguments.first as String;
        if (query.contains('SELECT 1 FROM outbox_evidencias')) {
          expect(query, contains("o.estado = 'SUBIENDO'"));
          expect(invocation.positionalArguments[1], ['operator']);
          return active
              ? [
                  {'1': 1},
                ]
              : [];
        }
        selectCount++;
        expect(query, contains('o.intentos AS upload_attempt'));
        return [
          {...oldClaim.toMap(), 'upload_attempt': 1},
        ];
      });
      when(() => txn.rawUpdate(any(), any())).thenAnswer((invocation) async {
        final statement = invocation.positionalArguments.first as String;
        if (statement.contains("SET estado = 'SINCRONIZADA'")) {
          final args = invocation.positionalArguments[1] as List<Object?>;
          expect(statement, contains('intentos = ?'));
          return args[2] == 2 ? 1 : 0;
        }
        return 1;
      });
      when(
        () => txn.update(
          any(),
          any(),
          where: any(named: 'where'),
          whereArgs: any(named: 'whereArgs'),
        ),
      ).thenAnswer((_) async => 1);

      expect(await local.hasAutomaticUploadWork(), isTrue);
      expect(await local.claimPending(automaticOnly: true), isEmpty);
      expect(selectCount, 0);

      active = false;
      final recovered = (await local.claimPending(automaticOnly: true)).single;
      expect(recovered.uploadAttempt, 2);
      expect(await local.markUploaded(oldClaim, 'remote-file'), isFalse);
      expect(await local.markUploaded(recovered, 'remote-file'), isTrue);
    },
  );
}

LocalEvidenceRecord _evidence(String path, int bytes, {required int attempt}) =>
    LocalEvidenceRecord(
      id: 'evidence',
      requisitionId: 'requisa',
      sessionId: 'session',
      originalName: 'image.jpg',
      mimeType: 'image/jpeg',
      type: 'IMAGE',
      acquisitionMethod: 'IMPORTED_FILE',
      encryptedPath: path,
      plaintextByteLength: 10,
      ciphertextByteLength: bytes,
      plaintextSha256: 'plain-hash',
      ciphertextSha256: 'encrypted-hash',
      encryptionAlgorithm: 'AES-256-GCM',
      encryptionVersion: 1,
      aadHash: 'aad',
      wrappedKey: 'local-key',
      keyVersion: 1,
      state: 'ERROR',
      clientOperationId: 'original-upload-operation',
      createdAt: DateTime.utc(2026, 12, 22),
      uploadAttempt: attempt,
    );
