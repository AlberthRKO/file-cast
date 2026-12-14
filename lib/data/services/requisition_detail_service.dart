import 'dart:convert';
import 'dart:math';

import 'package:file_cast/core/errors/either.dart';
import 'package:file_cast/core/network/http.dart';
import 'package:file_cast/data/services/remote_request_exception.dart';
import 'package:file_cast/domain/models/requisition.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/models/evidence_storage.dart';

/// Cliente HTTP del detalle de una requisa.
///
/// El backend devuelve el detalle dentro de `response.data`; este servicio
/// convierte ese DTO en modelos de dominio antes de entregarlo al repositorio.
class RequisitionDetailService {
  RequisitionDetailService({required Http http}) : _http = http;

  final Http _http;
  final Random _random = Random.secure();
  final Map<String, String> _pendingDeleteKeys = {};

  // Una acción nueva obtiene una clave nueva; Http conserva la misma clave
  // si reintenta esta solicitud tras renovar el token.
  String _idempotencyKey(
    String operation,
    String requisitionId,
    String evidenceId,
  ) {
    final suffix = _random.nextInt(0x7fffffff).toRadixString(36);
    return '$operation-$requisitionId-$evidenceId-'
        '${DateTime.now().microsecondsSinceEpoch}-$suffix';
  }

  Future<RequisitionDetail> getDetail(String requisitionId) async {
    return (await getDetailSnapshot(requisitionId)).detail;
  }

  Future<RequisitionDetailSnapshot> getDetailSnapshot(
    String requisitionId,
  ) async {
    final result = await _http.request<RequisitionDetailSnapshot>(
      '/api/v1/requisitions/$requisitionId',
      onSucces: (body) => RequisitionDetailSnapshot(
        detail: _parseDetail(body),
        payloadJson: jsonEncode(body),
      ),
    );

    return switch (result) {
      Left(leftValue: final error) => throw RemoteRequestException(
        message: error.message ?? 'No se pudo cargar el detalle de la requisa.',
        statusCode: error.status,
        isTransportFailure: const {'network', 'timeout'}.contains(
          error.error?.toString(),
        ),
      ),
      Right(rightValue: final snapshot) => snapshot,
      Either() => throw StateError(
        'Respuesta inesperada al cargar el detalle de la requisa.',
      ),
    };
  }

  RequisitionDetail parseCachedSnapshot(String payloadJson) =>
      _parseDetail(jsonDecode(payloadJson));

  Future<EvidenceStorageReceipt> getStorageReceipt({
    required String requisitionId,
    required String evidenceId,
  }) async {
    final result = await _http.request<EvidenceStorageReceipt>(
      '/api/v1/requisitions/$requisitionId/evidences/$evidenceId/storage-receipt',
      onSucces: (body) {
        final data = _asMap(_asMap(body)['response'])['data'];
        final receipt = _asMap(data);
        final byteLength = int.tryParse('${receipt['ciphertextByteLength']}');
        final confirmedAt = DateTime.tryParse('${receipt['confirmedAt']}');
        final requiredText = [
          'receiptId',
          'requisitionId',
          'evidenceId',
          'msFileId',
          'ciphertextSha256',
          'custodyEventHash',
        ];
        if (receipt['receiptVersion'] != 1 ||
            receipt['status'] != 'AVAILABLE' ||
            byteLength == null ||
            byteLength <= 0 ||
            confirmedAt == null ||
            requiredText.any(
              (key) =>
                  receipt[key] is! String ||
                  (receipt[key] as String).trim().isEmpty,
            )) {
          throw StateError('El servidor no confirmó una copia verificable.');
        }
        return EvidenceStorageReceipt(
          receiptId: '${receipt['receiptId']}',
          requisitionId: '${receipt['requisitionId']}',
          evidenceId: '${receipt['evidenceId']}',
          msFileId: '${receipt['msFileId']}',
          ciphertextSha256: '${receipt['ciphertextSha256']}',
          ciphertextByteLength: byteLength,
          confirmedAt: confirmedAt,
          custodyEventHash: '${receipt['custodyEventHash']}',
        );
      },
    );
    return switch (result) {
      Left(leftValue: final error) => throw RemoteRequestException(
        message: error.message ?? 'No se pudo confirmar la copia remota.',
        statusCode: error.status,
      ),
      Right(rightValue: final receipt) => receipt,
      Either() => throw StateError(
        'Respuesta inesperada del comprobante remoto.',
      ),
    };
  }

  Future<void> deleteEvidence({
    required String requisitionId,
    required String evidenceId,
  }) async {
    final result = await _http.request<void>(
      '/api/v1/requisitions/$requisitionId/evidences/$evidenceId',
      method: HttpMethod.delete,
      headers: {
        'Idempotency-Key': _pendingDeleteKeys.putIfAbsent(
          '$requisitionId:$evidenceId',
          () => _idempotencyKey('delete-evidence', requisitionId, evidenceId),
        ),
      },
      onSucces: (_) {},
    );

    switch (result) {
      case Left(leftValue: final error):
        throw StateError(
          error.message ?? 'No se pudo eliminar la evidencia del servidor.',
        );
      case Right():
        _pendingDeleteKeys.remove('$requisitionId:$evidenceId');
        return;
      case Either():
        throw StateError(
          'Respuesta inesperada al eliminar la evidencia del servidor.',
        );
    }
  }

  Future<RequisitionEvidence> renameEvidence({
    required String requisitionId,
    required String evidenceId,
    required String displayName,
  }) async {
    final result = await _http.request<RequisitionEvidence>(
      '/api/v1/requisitions/$requisitionId/evidences/$evidenceId/name',
      method: HttpMethod.patch,
      headers: {
        'Idempotency-Key': _idempotencyKey(
          'rename-evidence',
          requisitionId,
          evidenceId,
        ),
      },
      body: {'displayName': displayName.trim()},
      onSucces: (body) {
        final envelope = _asMap(body);
        final response = _asMap(envelope['response']);
        final data = _asMap(response['data']);
        return _parseEvidence(data, requisitionId, const []);
      },
    );
    return switch (result) {
      Left(leftValue: final error) => throw StateError(
        error.message ?? 'No se pudo cambiar el nombre de la evidencia.',
      ),
      Right(rightValue: final evidence) => evidence,
      Either() => throw StateError(
        'Respuesta inesperada al cambiar el nombre.',
      ),
    };
  }

  Future<RequisitionEvidence> setEvidenceSubjects({
    required String requisitionId,
    required String evidenceId,
    required List<int> personIds,
  }) async {
    final result = await _http.request<RequisitionEvidence>(
      '/api/v1/requisitions/$requisitionId/evidences/$evidenceId/subjects',
      method: HttpMethod.put,
      headers: {
        'Idempotency-Key': _idempotencyKey(
          'evidence-subjects',
          requisitionId,
          evidenceId,
        ),
      },
      body: {'personIds': personIds},
      onSucces: (body) {
        final envelope = _asMap(body);
        final response = _asMap(envelope['response']);
        final data = _asMap(response['data']);
        return _parseEvidence(data, requisitionId, const []);
      },
    );
    return switch (result) {
      Left(leftValue: final error) => throw StateError(
        error.message ??
            'No se pudieron actualizar los sujetos de la evidencia.',
      ),
      Right(rightValue: final evidence) => evidence,
      Either() => throw StateError(
        'Respuesta inesperada al actualizar sujetos.',
      ),
    };
  }

  RequisitionDetail _parseDetail(dynamic body) {
    final envelope = _asMap(body);
    final response = _asMap(envelope['response']);
    final data = _asMap(response['data']);
    if (data.isEmpty) {
      throw const FormatException(
        'El backend no devolvió datos para la requisa.',
      );
    }

    final context = _asMap(data['context']);
    final currentCase = _asMap(context['case']).isNotEmpty
        ? _asMap(context['case'])
        : _asMap(data['currentCase']);
    final primarySubject = _asMap(context['person']).isNotEmpty
        ? _asMap(context['person'])
        : _asMap(data['primarySubject']);
    final caseSnapshot = _asMap(currentCase['snapshot']);
    final requisitionId = _text(data['id']) ?? '';
    final caseSubjects = _parseCaseSubjects(
      currentCase['subjects'] ?? data['caseSubjects'],
    );
    final caseInfo = _parseCaseInfo(currentCase, caseSubjects);
    final personInfo = caseInfo == null
        ? _parsePersonInfo(primarySubject)
        : null;
    final evidence = _asList(data['evidences'])
        .map((item) => _parseEvidence(item, requisitionId, caseSubjects))
        .toList(growable: false);
    final sessions = _asList(
      data['sessions'],
    ).map(_parseSession).toList(growable: false);
    RequisitionAcquisitionSession? currentSession;
    for (final session in sessions) {
      if (session.isOpen) {
        currentSession = session;
        break;
      }
    }
    final subjectDetails = caseSubjects.isNotEmpty
        ? caseSubjects
        : _parseSubjectDetails(data['subjects'], caseSnapshot, primarySubject);
    final subjects = subjectDetails
        .map((subject) => subject.name)
        .toList(growable: false);
    final participants = _parseParticipants(data['accesses']);
    final cud = caseInfo?.cud ?? _text(currentCase['cud']);
    final description = _text(data['description']);
    final caseName =
        caseInfo?.primaryCrime?.name ??
        caseInfo?.complaintType ??
        _text(caseSnapshot['type']) ??
        description ??
        (cud == null ? 'Requisa por persona' : 'Caso vinculado');
    final division =
        caseInfo?.division ??
        _text(caseSnapshot['division']) ??
        personInfo?.role ??
        _text(primarySubject['subjectRole'] ?? primarySubject['role']) ??
        'Sin división registrada';
    final evidenceCounts = _asMap(data['evidenceCounts']);
    final imageCount = _int(
      evidenceCounts['images'],
      fallback: evidence
          .where((item) => item.type == RequisitionEvidenceType.image)
          .length,
    );
    final videoCount = _int(
      evidenceCounts['videos'],
      fallback: evidence
          .where((item) => item.type == RequisitionEvidenceType.video)
          .length,
    );

    return RequisitionDetail(
      requisition: Requisition(
        id: _text(data['id']) ?? '',
        caseName: caseName,
        registeredAt:
            _date(data['procedureAt']) ??
            _date(data['createdAt']) ??
            DateTime.fromMillisecondsSinceEpoch(0),
        updatedAt: _date(data['updatedAt']),
        status: _status(data['status']),
        imageEvidenceCount: imageCount,
        videoEvidenceCount: videoCount,
        isSynchronized: evidence.every(
          (item) => item.uploadStatus == 'AVAILABLE',
        ),
        cud: cud,
        subjectName: personInfo?.fullName ?? _text(primarySubject['fullName']),
      ),
      division: division,
      subjects: subjects,
      subjectDetails: subjectDetails,
      caseSubjects: caseSubjects.isNotEmpty ? caseSubjects : subjectDetails,
      participants: participants,
      caseInfo: caseInfo,
      personInfo: personInfo,
      sessionId: currentSession?.id ?? '',
      evidence: evidence,
      sessions: sessions,
      description: description,
      procedureAt: _date(data['procedureAt']),
      locationLabel: _text(data['locationLabel']),
      latitude: _double(data['latitude']),
      longitude: _double(data['longitude']),
      version: _int(data['version'], fallback: 1),
      createdAt: _date(data['createdAt']),
      updatedAt: _date(data['updatedAt']),
    );
  }

  RequisitionEvidence _parseEvidence(
    Object? raw,
    String requisitionId,
    List<RequisitionSubjectSummary> caseSubjects,
  ) {
    final data = _asMap(raw);
    final byteLength = _int(data['byteLength']);
    final evidenceId = _text(data['id']) ?? '';
    final uploadStatus = _text(data['uploadStatus']);
    final isAvailable = uploadStatus?.toUpperCase() == 'AVAILABLE';
    final contentUrl = isAvailable && evidenceId.isNotEmpty
        ? '/api/v1/requisitions/${Uri.encodeComponent(requisitionId)}'
              '/evidences/${Uri.encodeComponent(evidenceId)}/content'
        : null;
    return RequisitionEvidence(
      id: evidenceId,
      isBackendRecord: true,
      requisitionId: requisitionId,
      name: _text(data['originalName']) ?? 'Evidencia',
      displayName: _text(data['displayName']),
      linkedSubjects: _parseLinkedSubjects(
        data['linkedSubjects'],
        caseSubjects,
      ),
      type: _evidenceType(data['kind']),
      createdAt:
          _date(data['capturedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      sizeLabel: _formatSize(byteLength),
      byteLength: byteLength,
      sha256: _text(data['sha256']),
      sourcePath: _text(data['sourcePath']),
      acquisitionMethod: _text(data['acquisitionMethod']),
      sessionId: _text(data['sessionId']),
      sourceCreatedAt: _date(data['sourceCreatedAt']),
      metadata: data['metadata'] is Map
          ? Map<String, dynamic>.unmodifiable(_asMap(data['metadata']))
          : null,
      mimeType: _text(data['mimeType']),
      encrypted: _text(data['encryptionStatus']) == 'CLIENT_SIDE',
      encryptionAlgorithm: _text(data['encryptionAlgorithm']),
      encryptionVersion: _intOrNull(data['encryptionVersion']),
      plaintextByteLength: _intOrNull(data['plaintextByteLength']),
      plaintextSha256: _text(data['plaintextSha256']),
      uploadStatus: uploadStatus,
      contentUrl: contentUrl,
      downloadUrl: contentUrl,
    );
  }

  List<RequisitionEvidenceSubject> _parseLinkedSubjects(
    Object? raw,
    List<RequisitionSubjectSummary> caseSubjects,
  ) {
    final byPersonId = <int, RequisitionSubjectSummary>{
      for (final subject in caseSubjects)
        if (subject.personId != null) subject.personId!: subject,
    };
    return _asList(raw)
        .map((value) {
          final item = _asMap(value);
          final personId = _intOrNull(item['personId']);
          if (personId == null) return null;
          final subject = byPersonId[personId];
          return RequisitionEvidenceSubject(
            personId: personId,
            name:
                _text(item['fullName']) ?? subject?.name ?? 'Persona $personId',
            documentNumber:
                _text(item['documentNumber']) ?? subject?.documentNumber,
            caseSubjectId:
                _intOrNull(item['caseSubjectId']) ?? subject?.caseSubjectId,
            subjectTypeName: _text(item['subjectTypeName']) ?? subject?.role,
            subjectTypeColorHex:
                _text(item['subjectTypeColorHex']) ??
                subject?.subjectTypeColorHex,
            source: _text(item['source']),
          );
        })
        .whereType<RequisitionEvidenceSubject>()
        .toList(growable: false);
  }

  List<RequisitionSubjectSummary> _parseCaseSubjects(Object? raw) {
    return _asList(raw)
        .map((value) {
          final item = _asMap(value);
          final person = _asMap(item['person']);
          final subjectType = _asMap(item['subjectType']);
          final entity = _asMap(
            item['legalEntity'] ?? item['legalEntitySnapshot'],
          );
          final personId = _intOrNull(item['personId']);
          final name =
              _text(item['fullName']) ??
              _text(item['personFullName']) ??
              _text(person['nombreCompleto']) ??
              _text(item['legalEntityName']) ??
              _text(entity['razonSocial']) ??
              _text(entity['nombre']) ??
              'Sujeto procesal';
          return RequisitionSubjectSummary(
            name: name,
            documentNumber:
                _text(item['documentNumber']) ??
                _text(item['personDocumentNumber']) ??
                _text(person['ci']),
            role: _text(subjectType['name']) ?? _text(item['subjectTypeName']),
            personId: personId,
            caseSubjectId: _intOrNull(item['caseSubjectId']),
            alias: _text(item['alias']),
            identityReserved: item['identityReserved'] == true,
            subjectTypeColorHex:
                _text(subjectType['colorHex']) ??
                _text(item['subjectTypeColorHex']),
            subjectTypeLevel:
                _intOrNull(subjectType['level']) ??
                _intOrNull(item['subjectTypeLevel']),
            subjectTypeId:
                _intOrNull(subjectType['id']) ??
                _intOrNull(item['subjectTypeId']),
            legalSituationId: _intOrNull(item['legalSituationId']),
            legalEntityName:
                _text(item['legalEntityName']) ??
                _text(entity['razonSocial']) ??
                _text(entity['nombre']),
            currentSubjectState:
                _text(item['currentState']) ??
                _text(item['currentSubjectState']),
            snapshot: item['snapshot'] is Map<String, dynamic>
                ? item['snapshot'] as Map<String, dynamic>
                : null,
          );
        })
        .toList(growable: false);
  }

  RequisitionCaseInfo? _parseCaseInfo(
    Map<String, dynamic> data,
    List<RequisitionSubjectSummary> subjects,
  ) {
    final cud = _text(data['cud']);
    if (data.isEmpty || cud == null) return null;
    final state = _asMap(data['state']);
    final stage = _asMap(data['stage']);
    final complaintType = _asMap(data['complaintType']);
    final division = _asMap(data['division']);
    final fact = _asMap(data['fact']);
    final crimes = _asList(data['crimes'])
        .map((raw) {
          final item = _asMap(raw);
          final name = _text(item['name']);
          if (name == null) return null;
          final priority = _asMap(item['priority']);
          return RequisitionCaseCrime(
            id: _intOrNull(item['id']),
            name: name,
            isPrimary: item['isPrimary'] == true,
            priorityName: _text(priority['name']),
            priorityColorHex: _text(priority['colorHex']),
          );
        })
        .whereType<RequisitionCaseCrime>()
        .toList(growable: false);
    final officials = _asList(data['officials'])
        .map((raw) {
          final item = _asMap(raw);
          final fullName = _text(item['fullName']);
          if (fullName == null) return null;
          return RequisitionCaseOfficial(
            id: _intOrNull(item['id']),
            personId: _intOrNull(item['personId']),
            fullName: fullName,
            documentNumber: _text(item['documentNumber']),
            position: _text(item['position']),
            divisionName: _text(item['divisionName']),
            isPrimary: item['isPrimary'] == true,
          );
        })
        .whereType<RequisitionCaseOfficial>()
        .toList(growable: false);
    return RequisitionCaseInfo(
      linkId: _text(data['linkId'] ?? data['id']) ?? '',
      externalCaseId: _intOrNull(data['externalCaseId']),
      cud: cud,
      linkedAt:
          _date(data['linkedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      status: _text(state['name']),
      stage: _text(stage['name']),
      complaintType: _text(complaintType['name']),
      division: _text(division['name']),
      divisionMunicipality: _text(division['municipality']),
      divisionDepartment: _text(division['department']),
      crimes: crimes,
      factAt: _date(fact['occurredAt']),
      factAddress: _text(fact['address']),
      factMunicipality: _text(fact['municipality']),
      factZone: _text(fact['zone']),
      factLatitude: _double(fact['latitude']),
      factLongitude: _double(fact['longitude']),
      story: _text(fact['story']),
      isReserved: data['isReserved'] == true,
      involvesMinors: data['involvesMinors'] == true,
      isArchived: data['isArchived'] == true,
      subjects: subjects,
      officials: officials,
    );
  }

  RequisitionPersonInfo? _parsePersonInfo(Map<String, dynamic> data) {
    final fullName = _text(data['fullName']);
    final documentNumber = _text(data['documentNumber']);
    if (data.isEmpty || fullName == null || documentNumber == null) return null;
    return RequisitionPersonInfo(
      requisitionSubjectId:
          _text(
            data['requisitionSubjectId'] ?? data['id'],
          ) ??
          '',
      personId: _intOrNull(data['personId'] ?? data['externalPersonId']),
      documentNumber: documentNumber,
      fullName: fullName,
      birthDate: _date(data['birthDate']),
      address: _text(data['address']),
      phone: _text(data['phone']),
      role: _text(data['role'] ?? data['subjectRole']),
    );
  }

  RequisitionAcquisitionSession _parseSession(Object? raw) {
    final data = _asMap(raw);
    return RequisitionAcquisitionSession(
      id: _text(data['id']) ?? '',
      status: _sessionStatus(data['status']),
      sourcePlatform: _text(data['sourcePlatform']) ?? 'UNKNOWN',
      sourceDeviceId: _text(data['sourceDeviceId']),
      sourceModel: _text(data['sourceModel']),
      sourceOsVersion: _text(data['sourceOsVersion']),
      sourceDeviceNames: {
        for (final source
            in (data['sources'] is List ? data['sources'] as List : const []))
          if (_text(_asMap(source)['sourceSessionId']) != null &&
              _text(_asMap(source)['sourceDeviceName']) != null)
            _text(_asMap(source)['sourceSessionId'])!: _text(
              _asMap(source)['sourceDeviceName'],
            )!,
      },
      transport: _text(data['transport']) ?? 'UNKNOWN',
      startedAt:
          _date(data['startedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
      endedAt: _date(data['endedAt']),
    );
  }

  List<RequisitionSubjectSummary> _parseSubjectDetails(
    Object? rawSubjects,
    Map<String, dynamic> caseSnapshot,
    Map<String, dynamic> primarySubject,
  ) {
    final subjects = <RequisitionSubjectSummary>[];
    for (final raw in _asList(caseSnapshot['subjects'])) {
      final item = _asMap(raw);
      final name = raw is String ? _text(raw) : _text(item['fullName']);
      if (name != null) {
        subjects.add(
          RequisitionSubjectSummary(
            name: name,
            documentNumber: _text(item['documentNumber']),
            role: _text(item['subjectRole']),
          ),
        );
      }
    }
    if (subjects.isNotEmpty) return List.unmodifiable(subjects);

    for (final raw in _asList(rawSubjects)) {
      final item = _asMap(raw);
      final name = _text(item['fullName']);
      if (name != null) {
        subjects.add(
          RequisitionSubjectSummary(
            name: name,
            documentNumber: _text(item['documentNumber']),
            role: _text(item['subjectRole']),
          ),
        );
      }
    }
    if (subjects.isNotEmpty) return List.unmodifiable(subjects);
    final fallback = _text(primarySubject['fullName']);
    if (subjects.isEmpty && fallback != null) {
      subjects.add(
        RequisitionSubjectSummary(
          name: fallback,
          documentNumber: _text(primarySubject['documentNumber']),
          role: _text(primarySubject['subjectRole']),
        ),
      );
    }
    return List.unmodifiable(subjects);
  }

  List<RequisitionParticipantSummary> _parseParticipants(Object? raw) {
    final participants = <RequisitionParticipantSummary>[];
    for (final value in _asList(raw)) {
      final item = _asMap(value);
      final actorId = _text(item['actorId']);
      if (actorId != null) {
        participants.add(
          RequisitionParticipantSummary(
            actorId: actorId,
            role: _text(item['role']) ?? 'PARTICIPANTE',
            fullName: _text(item['fullName']),
            documentNumber: _text(item['documentNumber']),
          ),
        );
      }
    }
    return List.unmodifiable(participants);
  }

  RequisitionStatus _status(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        'DRAFT' => RequisitionStatus.draft,
        'IN_PROGRESS' => RequisitionStatus.inProgress,
        'FINALIZING' => RequisitionStatus.finalizing,
        'SEALED' => RequisitionStatus.finalized,
        'CANCELLED' => RequisitionStatus.cancelled,
        _ => RequisitionStatus.draft,
      };

  RequisitionSessionStatus _sessionStatus(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        'OPEN' => RequisitionSessionStatus.open,
        'COMPLETED' => RequisitionSessionStatus.completed,
        'FAILED' => RequisitionSessionStatus.failed,
        'CANCELLED' => RequisitionSessionStatus.cancelled,
        _ => RequisitionSessionStatus.failed,
      };

  RequisitionEvidenceType _evidenceType(Object? value) =>
      switch (value?.toString().toUpperCase()) {
        'IMAGE' => RequisitionEvidenceType.image,
        'VIDEO' => RequisitionEvidenceType.video,
        'AUDIO' => RequisitionEvidenceType.audio,
        'DOCUMENT' => RequisitionEvidenceType.document,
        _ => RequisitionEvidenceType.other,
      };

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '$bytes B';
  }

  static Map<String, dynamic> _asMap(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return const {};
  }

  static List<Object?> _asList(Object? value) {
    return value is List ? List<Object?>.from(value) : const [];
  }

  static String? _text(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static int _int(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse(_text(value) ?? '') ?? fallback;
  }

  static int? _intOrNull(Object? value) {
    if (value == null) return null;
    return _int(value);
  }

  static double? _double(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(_text(value) ?? '');
  }

  static DateTime? _date(Object? value) {
    return DateTime.tryParse(_text(value) ?? '')?.toLocal();
  }
}

final class RequisitionDetailSnapshot {
  const RequisitionDetailSnapshot({
    required this.detail,
    required this.payloadJson,
  });

  final RequisitionDetail detail;
  final String payloadJson;
}
