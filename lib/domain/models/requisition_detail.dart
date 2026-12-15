import 'package:file_cast/domain/models/requisition.dart';

enum RequisitionEvidenceType { image, video, audio, document, other }

enum EvidencePickerSource { files, photoLibrary }

enum RequisitionSessionStatus { open, completed, failed, cancelled }

final class RequisitionSubjectSummary {
  const RequisitionSubjectSummary({
    required this.name,
    this.documentNumber,
    this.role,
    this.personId,
    this.caseSubjectId,
    this.alias,
    this.identityReserved = false,
    this.subjectTypeColorHex,
    this.subjectTypeLevel,
    this.subjectTypeId,
    this.legalSituationId,
    this.legalEntityName,
    this.currentSubjectState,
    this.snapshot,
  });

  final String name;
  final String? documentNumber;
  final String? role;
  final int? personId;
  final int? caseSubjectId;
  final String? alias;
  final bool identityReserved;
  final String? subjectTypeColorHex;
  final int? subjectTypeLevel;
  final int? subjectTypeId;
  final int? legalSituationId;
  final String? legalEntityName;
  final String? currentSubjectState;
  final Map<String, dynamic>? snapshot;

  bool get canAnchor => personId != null;
}

final class RequisitionParticipantSummary {
  const RequisitionParticipantSummary({
    required this.actorId,
    required this.role,
    this.fullName,
    this.documentNumber,
  });

  final String actorId;
  final String role;
  final String? fullName;
  final String? documentNumber;
}

final class RequisitionCaseCrime {
  const RequisitionCaseCrime({
    required this.name,
    required this.isPrimary,
    this.id,
    this.priorityName,
    this.priorityColorHex,
  });

  final int? id;
  final String name;
  final bool isPrimary;
  final String? priorityName;
  final String? priorityColorHex;
}

final class RequisitionCaseOfficial {
  const RequisitionCaseOfficial({
    required this.fullName,
    required this.isPrimary,
    this.id,
    this.personId,
    this.documentNumber,
    this.position,
    this.divisionName,
  });

  final int? id;
  final int? personId;
  final String fullName;
  final String? documentNumber;
  final String? position;
  final String? divisionName;
  final bool isPrimary;
}

final class RequisitionCaseInfo {
  const RequisitionCaseInfo({
    required this.linkId,
    required this.cud,
    required this.linkedAt,
    required this.subjects,
    required this.crimes,
    required this.officials,
    this.externalCaseId,
    this.status,
    this.stage,
    this.complaintType,
    this.division,
    this.divisionMunicipality,
    this.divisionDepartment,
    this.factAt,
    this.factAddress,
    this.factMunicipality,
    this.factZone,
    this.factLatitude,
    this.factLongitude,
    this.story,
    this.isReserved = false,
    this.involvesMinors = false,
    this.isArchived = false,
  });

  final String linkId;
  final int? externalCaseId;
  final String cud;
  final DateTime linkedAt;
  final String? status;
  final String? stage;
  final String? complaintType;
  final String? division;
  final String? divisionMunicipality;
  final String? divisionDepartment;
  final List<RequisitionCaseCrime> crimes;
  final DateTime? factAt;
  final String? factAddress;
  final String? factMunicipality;
  final String? factZone;
  final double? factLatitude;
  final double? factLongitude;
  final String? story;
  final bool isReserved;
  final bool involvesMinors;
  final bool isArchived;
  final List<RequisitionSubjectSummary> subjects;
  final List<RequisitionCaseOfficial> officials;

  RequisitionCaseCrime? get primaryCrime {
    for (final crime in crimes) {
      if (crime.isPrimary) return crime;
    }
    return crimes.isEmpty ? null : crimes.first;
  }
}

final class RequisitionPersonInfo {
  const RequisitionPersonInfo({
    required this.requisitionSubjectId,
    required this.documentNumber,
    required this.fullName,
    this.personId,
    this.birthDate,
    this.address,
    this.phone,
    this.role,
  });

  final String requisitionSubjectId;
  final int? personId;
  final String documentNumber;
  final String fullName;
  final DateTime? birthDate;
  final String? address;
  final String? phone;
  final String? role;
}

enum RequisitionParticipantRole { editor, viewer }

extension RequisitionParticipantRoleApi on RequisitionParticipantRole {
  String get apiValue => switch (this) {
    RequisitionParticipantRole.editor => 'EDITOR',
    RequisitionParticipantRole.viewer => 'VIEWER',
  };

  String get label => switch (this) {
    RequisitionParticipantRole.editor => 'Editor',
    RequisitionParticipantRole.viewer => 'Lector',
  };
}

/// Usuario institucional devuelto por ms-auth para vincularlo a una requisa.
final class RequisitionParticipantUser {
  const RequisitionParticipantUser({
    required this.id,
    required this.username,
    required this.fullName,
    required this.personId,
    required this.ci,
    required this.firstName,
    required this.lastName,
    required this.secondLastName,
    required this.personProfileId,
    this.employeeId,
  });

  final int id;
  final String username;
  final String fullName;
  final int personId;
  final String ci;
  final String firstName;
  final String lastName;
  final String secondLastName;
  final int personProfileId;
  final int? employeeId;
}

final class RequisitionAcquisitionSession {
  const RequisitionAcquisitionSession({
    required this.id,
    required this.status,
    required this.sourcePlatform,
    required this.transport,
    required this.startedAt,
    this.sourceDeviceId,
    this.sourceModel,
    this.sourceOsVersion,
    this.sourceDeviceNames = const {},
    this.endedAt,
  });

  final String id;
  final RequisitionSessionStatus status;
  final String sourcePlatform;
  final String? sourceDeviceId;
  final String? sourceModel;
  final String? sourceOsVersion;
  final Map<String, String> sourceDeviceNames;
  final String transport;
  final DateTime startedAt;
  final DateTime? endedAt;

  bool get isOpen => status == RequisitionSessionStatus.open;
}

final class ImportedEvidenceDraft {
  const ImportedEvidenceDraft({
    required this.name,
    required this.type,
    required this.sizeLabel,
    required this.byteLength,
    this.localPath,
    this.sha256,
    this.sourcePath,
    this.capturedAt,
    this.sourceCreatedAt,
    this.metadata,
    this.sessionId,
    this.mimeType,
    this.acquisitionMethod,
    this.encrypted = false,
    this.encryptionAlgorithm,
    this.encryptionVersion,
    this.plaintextByteLength,
    this.plaintextSha256,
    this.aadHash,
    this.wrappedKey,
    this.keyVersion,
    this.subjectPersonIds = const [],
    this.preserveSource = false,
  });

  final String name;
  final RequisitionEvidenceType type;
  final String sizeLabel;
  final int byteLength;
  final String? localPath;
  final String? sha256;
  final String? sourcePath;
  final DateTime? capturedAt;
  final DateTime? sourceCreatedAt;
  final Map<String, dynamic>? metadata;
  final String? sessionId;
  final String? mimeType;
  final String? acquisitionMethod;
  final bool encrypted;
  final String? encryptionAlgorithm;
  final int? encryptionVersion;
  final int? plaintextByteLength;
  final String? plaintextSha256;
  final String? aadHash;
  final String? wrappedKey;
  final int? keyVersion;
  final List<int> subjectPersonIds;
  final bool preserveSource;

  ImportedEvidenceDraft copyWith({
    String? sessionId,
    List<int>? subjectPersonIds,
    bool? preserveSource,
  }) {
    return ImportedEvidenceDraft(
      name: name,
      type: type,
      sizeLabel: sizeLabel,
      byteLength: byteLength,
      localPath: localPath,
      sha256: sha256,
      sourcePath: sourcePath,
      capturedAt: capturedAt,
      sourceCreatedAt: sourceCreatedAt,
      metadata: metadata,
      sessionId: sessionId ?? this.sessionId,
      mimeType: mimeType,
      acquisitionMethod: acquisitionMethod,
      encrypted: encrypted,
      encryptionAlgorithm: encryptionAlgorithm,
      encryptionVersion: encryptionVersion,
      plaintextByteLength: plaintextByteLength,
      plaintextSha256: plaintextSha256,
      aadHash: aadHash,
      wrappedKey: wrappedKey,
      keyVersion: keyVersion,
      subjectPersonIds: subjectPersonIds ?? this.subjectPersonIds,
      preserveSource: preserveSource ?? this.preserveSource,
    );
  }
}

final class RequisitionEvidence {
  const RequisitionEvidence({
    required this.id,
    required this.name,
    required this.type,
    required this.createdAt,
    required this.sizeLabel,
    required this.byteLength,
    this.isBackendRecord = false,
    this.displayName,
    this.linkedSubjects = const [],
    this.requisitionId,
    this.localPath,
    this.sha256,
    this.sourcePath,
    this.acquisitionMethod,
    this.sourceCreatedAt,
    this.metadata,
    this.sessionId,
    this.mimeType,
    this.encrypted = false,
    this.encryptionAlgorithm,
    this.encryptionVersion,
    this.plaintextByteLength,
    this.plaintextSha256,
    this.aadHash,
    this.wrappedKey,
    this.remoteWrappedKey,
    this.remoteWrapAlgorithm,
    this.keyVersion,
    this.uploadStatus,
    this.contentUrl,
    this.downloadUrl,
    this.contentSessionToken,
  });

  final String id;
  final bool isBackendRecord;
  final String? requisitionId;
  final String name;
  final String? displayName;
  final List<RequisitionEvidenceSubject> linkedSubjects;
  final RequisitionEvidenceType type;
  final DateTime createdAt;
  final String sizeLabel;
  final int byteLength;
  final String? localPath;
  final String? sha256;
  final String? sourcePath;
  final String? acquisitionMethod;
  final DateTime? sourceCreatedAt;
  final Map<String, dynamic>? metadata;
  final String? sessionId;
  final String? mimeType;
  final bool encrypted;
  final String? encryptionAlgorithm;
  final int? encryptionVersion;
  final int? plaintextByteLength;
  final String? plaintextSha256;
  final String? aadHash;
  final String? wrappedKey;
  final String? remoteWrappedKey;
  final String? remoteWrapAlgorithm;
  final int? keyVersion;
  final String? uploadStatus;
  final String? contentUrl;
  final String? downloadUrl;
  final String? contentSessionToken;

  String get effectiveName =>
      displayName?.trim().isNotEmpty == true ? displayName!.trim() : name;

  RequisitionEvidence copyWith({String? name, String? displayName}) {
    return RequisitionEvidence(
      id: id,
      isBackendRecord: isBackendRecord,
      requisitionId: requisitionId,
      name: name ?? this.name,
      displayName: displayName ?? this.displayName,
      type: type,
      createdAt: createdAt,
      sizeLabel: sizeLabel,
      byteLength: byteLength,
      localPath: localPath,
      sha256: sha256,
      sourcePath: sourcePath,
      acquisitionMethod: acquisitionMethod,
      sourceCreatedAt: sourceCreatedAt,
      metadata: metadata,
      sessionId: sessionId,
      mimeType: mimeType,
      encrypted: encrypted,
      encryptionAlgorithm: encryptionAlgorithm,
      encryptionVersion: encryptionVersion,
      plaintextByteLength: plaintextByteLength,
      plaintextSha256: plaintextSha256,
      aadHash: aadHash,
      wrappedKey: wrappedKey,
      remoteWrappedKey: remoteWrappedKey,
      remoteWrapAlgorithm: remoteWrapAlgorithm,
      keyVersion: keyVersion,
      uploadStatus: uploadStatus,
      contentUrl: contentUrl,
      downloadUrl: downloadUrl,
      contentSessionToken: contentSessionToken,
      linkedSubjects: linkedSubjects,
    );
  }
}

final class RequisitionEvidenceSubject {
  const RequisitionEvidenceSubject({
    required this.personId,
    required this.name,
    this.documentNumber,
    this.caseSubjectId,
    this.subjectTypeName,
    this.subjectTypeColorHex,
    this.source,
  });

  final int personId;
  final String name;
  final String? documentNumber;
  final int? caseSubjectId;
  final String? subjectTypeName;
  final String? subjectTypeColorHex;
  final String? source;
}

final class RequisitionDetail {
  const RequisitionDetail({
    required this.requisition,
    required this.division,
    required this.subjects,
    required this.sessionId,
    required this.evidence,
    this.sessions = const [],
    this.subjectDetails = const [],
    this.caseSubjects = const [],
    this.participants = const [],
    this.caseInfo,
    this.personInfo,
    this.description,
    this.procedureAt,
    this.locationLabel,
    this.latitude,
    this.longitude,
    this.version = 1,
    this.createdAt,
    this.updatedAt,
  });

  final Requisition requisition;
  final String division;
  final List<String> subjects;
  final List<RequisitionSubjectSummary> subjectDetails;
  final List<RequisitionSubjectSummary> caseSubjects;
  final List<RequisitionParticipantSummary> participants;
  final RequisitionCaseInfo? caseInfo;
  final RequisitionPersonInfo? personInfo;
  final String sessionId;
  final List<RequisitionEvidence> evidence;
  final List<RequisitionAcquisitionSession> sessions;
  final String? description;
  final DateTime? procedureAt;
  final String? locationLabel;
  final double? latitude;
  final double? longitude;
  final int version;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  List<RequisitionSubjectSummary> get anchorableSubjects {
    if (caseInfo == null || caseSubjects.isEmpty) return const [];
    final byPersonId = <int, RequisitionSubjectSummary>{};
    for (final subject in caseSubjects) {
      final personId = subject.personId;
      if (personId != null) byPersonId.putIfAbsent(personId, () => subject);
    }
    return List.unmodifiable(byPersonId.values);
  }

  List<RequisitionSubjectSummary> get importableSubjects {
    if (requisition.cud?.trim().isNotEmpty != true) return const [];
    return anchorableSubjects
        .where((subject) => (subject.personId ?? 0) > 0)
        .toList(growable: false);
  }

  RequisitionLocation? get location {
    final lat = latitude;
    final lng = longitude;
    if (lat == null || lng == null) return null;
    final value = RequisitionLocation(
      latitude: lat,
      longitude: lng,
      label: locationLabel,
    );
    return value.isValid ? value : null;
  }

  RequisitionDetail withParticipantRole({
    required String actorId,
    required String role,
  }) {
    return RequisitionDetail(
      requisition: requisition,
      division: division,
      subjects: subjects,
      subjectDetails: subjectDetails,
      caseSubjects: caseSubjects,
      participants: List.unmodifiable(
        participants.map(
          (participant) => participant.actorId == actorId
              ? RequisitionParticipantSummary(
                  actorId: participant.actorId,
                  role: role,
                  fullName: participant.fullName,
                  documentNumber: participant.documentNumber,
                )
              : participant,
        ),
      ),
      caseInfo: caseInfo,
      personInfo: personInfo,
      sessionId: sessionId,
      evidence: evidence,
      sessions: sessions,
      description: description,
      procedureAt: procedureAt,
      locationLabel: locationLabel,
      latitude: latitude,
      longitude: longitude,
      version: version,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  RequisitionDetail withoutParticipant(String actorId) => RequisitionDetail(
    requisition: requisition,
    division: division,
    subjects: subjects,
    subjectDetails: subjectDetails,
    caseSubjects: caseSubjects,
    participants: List.unmodifiable(
      participants.where((participant) => participant.actorId != actorId),
    ),
    caseInfo: caseInfo,
    personInfo: personInfo,
    sessionId: sessionId,
    evidence: evidence,
    sessions: sessions,
    description: description,
    procedureAt: procedureAt,
    locationLabel: locationLabel,
    latitude: latitude,
    longitude: longitude,
    version: version,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}
