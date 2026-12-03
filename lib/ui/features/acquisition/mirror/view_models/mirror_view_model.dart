import 'dart:async';

import 'package:file_cast/domain/models/acquisition.dart';
import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/repositories/acquisition_repository.dart';
import 'package:file_cast/domain/repositories/requisition_detail_repository.dart';
import 'package:file_cast/domain/services/evidence_preview_service.dart';
import 'package:file_cast/domain/policies/inspector_authorization_policy.dart';
import 'package:flutter/foundation.dart';

class MirrorViewModel extends ChangeNotifier {
  MirrorViewModel({
    required AcquisitionRepository repository,
    required RequisitionDetailRepository detailRepository,
    required InspectorAuthorizationPolicy authorization,
    required this.actorId,
    required EvidencePreviewService previewService,
    required this.requisitionId,
    required this.sessionId,
    required int textureId,
    required int videoWidth,
    required int videoHeight,
  }) : _repository = repository,
       _detailRepository = detailRepository,
       _authorization = authorization,
       _previewService = previewService,
       _textureId = textureId,
       _videoWidth = videoWidth,
       _videoHeight = videoHeight;

  final AcquisitionRepository _repository;
  final RequisitionDetailRepository _detailRepository;
  final InspectorAuthorizationPolicy _authorization;
  final String? actorId;
  final EvidencePreviewService _previewService;
  final String requisitionId;
  final String sessionId;
  int _textureId;
  int get textureId => _textureId;
  int _videoWidth;
  int get videoWidth => _videoWidth;
  int _videoHeight;
  int get videoHeight => _videoHeight;
  RequisitionDetail? _detail;
  RequisitionDetail? get detail => _detail;
  int? _selectedSubjectPersonId;
  int? get selectedSubjectPersonId => _selectedSubjectPersonId;
  String? _deviceKey;
  List<int> _recordingSubjectPersonIds = const [];
  AcquisitionRecordingPhase _recordingPhase = AcquisitionRecordingPhase.idle;
  AcquisitionRecordingPhase get recordingPhase => _recordingPhase;
  bool _isCapturing = false;
  bool get isCapturing => _isCapturing;
  bool _isRestarting = false;
  bool get isRestarting => _isRestarting;
  String? _message;
  String? get message => _message;
  bool _messageIsError = false;
  bool get messageIsError => _messageIsError;
  bool _showEvidence = false;
  bool get showEvidence => _showEvidence;
  bool _evidencePaneInitialized = false;
  bool get evidencePaneInitialized => _evidencePaneInitialized;
  bool _disposed = false;
  StreamSubscription<void>? _deviceSubscription;
  StreamSubscription<String>? _evidenceChangesSubscription;
  Timer? _recordingTimer;
  Future<void>? _recordingStopInFlight;
  Future<void>? _evidenceRefreshInFlight;
  bool _evidenceRefreshQueued = false;
  Timer? _evidenceStatusTimer;
  Timer? _messageTimer;
  DateTime? _recordingStartedAt;
  bool _touchErrorReported = false;
  bool _showDiagnostics = false;
  bool get showDiagnostics => _showDiagnostics;
  String _diagnosticLog = '';
  String get diagnosticLog => _diagnosticLog;
  Timer? _diagnosticTimer;
  bool _refreshingDiagnostics = false;
  bool _authorizationDenied = false;
  bool get authorizationDenied => _authorizationDenied;

  List<RequisitionSubjectSummary> get availableSubjects =>
      _detail?.anchorableSubjects ?? const [];

  RequisitionSubjectSummary? get selectedSubject {
    final selectedId = _selectedSubjectPersonId;
    if (selectedId == null) return null;
    for (final subject in availableSubjects) {
      if (subject.personId == selectedId) return subject;
    }
    return null;
  }

  bool get canChangeSubject =>
      availableSubjects.isNotEmpty &&
      !_isRestarting &&
      !_isCapturing &&
      _recordingPhase == AcquisitionRecordingPhase.idle;

  void selectSubject(int? personId) {
    if (!canChangeSubject) return;
    if (personId != null &&
        !availableSubjects.any((subject) => subject.personId == personId)) {
      return;
    }
    _selectedSubjectPersonId = personId;
    final deviceKey = _deviceKey;
    if (deviceKey != null) {
      _repository.setSubjectForDevice(
        requisitionId: requisitionId,
        sessionId: sessionId,
        deviceKey: deviceKey,
        personId: personId,
      );
    }
    _safeNotify();
  }

  List<int> get _selectedSubjectIds {
    final personId = selectedSubject?.personId;
    return personId == null ? const [] : [personId];
  }

  List<RequisitionEvidence> get evidence {
    final items = [...?_detail?.evidence]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List.unmodifiable(items);
  }

  int get totalEvidence => _detail?.evidence.length ?? 0;

  Future<PreparedEvidencePreview> prepareEvidencePreview(
    RequisitionEvidence evidence,
  ) => _previewService.prepare(evidence);

  Future<void> disposeEvidencePreview(PreparedEvidencePreview preview) =>
      _previewService.disposePreview(preview);

  int get pendingEvidenceCount =>
      _detail?.evidence.where((evidence) {
        final status = evidence.uploadStatus?.toUpperCase();
        return status == 'PENDING_UPLOAD' || status == 'UPLOADING';
      }).length ??
      0;

  void toggleEvidence() {
    _showEvidence = !_showEvidence;
    if (_showEvidence) _evidencePaneInitialized = true;
    _safeNotify();
  }

  void hideEvidence() {
    if (!_showEvidence) return;
    _showEvidence = false;
    _safeNotify();
  }

  String get recordingDurationLabel {
    final startedAt = _recordingStartedAt;
    if (startedAt == null) return '00:00';
    final elapsed = DateTime.now().difference(startedAt);
    final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
    final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> load() async {
    try {
      final detail = await _detailRepository.getDetail(requisitionId);
      if (!_authorization.canAcquire(
        participants: detail.participants,
        actorId: actorId,
        status: detail.requisition.status,
      )) {
        _authorizationDenied = true;
        _showMessage(
          'No tienes acceso para continuar la adquisición en esta requisa.',
          isError: true,
        );
        await _disconnectSafely();
        _safeNotify();
        return;
      }
    } on Object {
      _authorizationDenied = true;
      _showMessage(
        'No se pudo validar el acceso a la requisa. La adquisición se cerró.',
        isError: true,
      );
      await _disconnectSafely();
      _safeNotify();
      return;
    }
    _evidenceChangesSubscription ??= _repository.evidenceChanges.listen((
      changedId,
    ) {
      if (changedId != requisitionId || _disposed) return;
      unawaited(_refreshEvidenceDetail());
    });
    _deviceSubscription ??= _repository.deviceChanges.listen((_) async {
      final session = await _repository.activeSession(
        requisitionId: requisitionId,
        sessionId: sessionId,
      );
      if (session != null) {
        _restoreSubjectAssociation(session);
        _videoWidth = session.videoWidth;
        _videoHeight = session.videoHeight;
      }
      final devices = await _repository.getDevices();
      if (devices.isEmpty) {
        _showMessage(
          'El dispositivo objetivo fue desconectado.',
          isError: true,
          duration: const Duration(seconds: 4),
        );
      }
      _safeNotify();
    });
    try {
      _detail = await _repository.getRequisitionDetail(requisitionId);
      final session = await _repository.activeSession(
        requisitionId: requisitionId,
        sessionId: sessionId,
      );
      if (session != null) _restoreSubjectAssociation(session);
    } catch (_) {
      _showMessage(
        'No se pudo cargar el resumen de la requisa.',
        isError: true,
        duration: const Duration(seconds: 4),
      );
    }
    _safeNotify();
  }

  Future<void> _disconnectSafely() async {
    try {
      await _repository.disconnect();
    } on Object {
      // El error de autorización se muestra aunque el transporte no responda.
    }
  }

  void _restoreSubjectAssociation(AcquisitionMirrorSession session) {
    final deviceKey = session.usbDeviceId ?? session.sourceSessionId;
    _deviceKey = deviceKey;
    final personId = _repository.subjectPersonIdForDevice(
      requisitionId: requisitionId,
      sessionId: sessionId,
      deviceKey: deviceKey,
    );
    if (_detail == null ||
        personId == null ||
        availableSubjects.any((subject) => subject.personId == personId)) {
      _selectedSubjectPersonId = personId;
    } else {
      _repository.setSubjectForDevice(
        requisitionId: requisitionId,
        sessionId: sessionId,
        deviceKey: deviceKey,
        personId: null,
      );
      _selectedSubjectPersonId = null;
    }
  }

  Future<void> _refreshEvidenceDetail() async {
    final inFlight = _evidenceRefreshInFlight;
    if (inFlight != null) {
      _evidenceRefreshQueued = true;
      return inFlight;
    }
    final refresh = () async {
      do {
        _evidenceRefreshQueued = false;
        try {
          final detail = await _repository.getCachedRequisitionDetail(
            requisitionId,
          );
          if (_disposed) return;
          _detail = detail;
          _safeNotify();
        } on Object {
          // El snapshot local existente permanece visible. Un evento recibido
          // durante esta lectura deja otra vuelta en cola para no perder el
          // estado terminal de la subida.
        }
      } while (_evidenceRefreshQueued && !_disposed);
    }();
    _evidenceRefreshInFlight = refresh;
    try {
      await refresh;
    } finally {
      if (identical(_evidenceRefreshInFlight, refresh)) {
        _evidenceRefreshInFlight = null;
      }
    }
  }

  void _updateEvidenceStatusPolling() {
    final hasUnresolved =
        _detail?.evidence.any((evidence) {
          final status = evidence.uploadStatus?.toUpperCase();
          return status == 'PENDING_UPLOAD' ||
              status == 'UPLOADING' ||
              status == 'ERROR';
        }) ??
        false;
    if (!hasUnresolved) {
      _evidenceStatusTimer?.cancel();
      _evidenceStatusTimer = null;
      return;
    }
    _evidenceStatusTimer ??= Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_refreshEvidenceDetail()),
    );
  }

  void toggleDiagnostics() {
    _showDiagnostics = !_showDiagnostics;
    _diagnosticTimer?.cancel();
    if (_showDiagnostics) {
      unawaited(refreshDiagnostics());
      _diagnosticTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(refreshDiagnostics()),
      );
    }
    _safeNotify();
  }

  Future<void> refreshDiagnostics() async {
    if (_refreshingDiagnostics) return;
    _refreshingDiagnostics = true;
    try {
      final log = await _repository.getControlDiagnostics();
      if (_disposed) return;
      _diagnosticLog = log;
      _safeNotify();
    } finally {
      _refreshingDiagnostics = false;
    }
  }

  Future<void> captureScreenshot() async {
    if (_isCapturing || _isRestarting) return;
    _isCapturing = true;
    _clearMessage(notify: false);
    _safeNotify();
    try {
      _detail = await _repository.captureScreenshot(
        requisitionId: requisitionId,
        sessionId: sessionId,
        subjectPersonIds: _selectedSubjectIds,
      );
      _showMessage('Captura guardada.', notify: false);
    } catch (error) {
      _showMessage(
        'No se pudo capturar la pantalla: ${_userFacingError(error)}',
        isError: true,
        duration: const Duration(seconds: 4),
        notify: false,
      );
    }
    _isCapturing = false;
    _safeNotify();
  }

  Future<void> restartMirror() async {
    if (_isRestarting ||
        _isCapturing ||
        _recordingPhase != AcquisitionRecordingPhase.idle) {
      return;
    }
    _isRestarting = true;
    _messageTimer?.cancel();
    _messageTimer = null;
    _message = 'Recargando la imagen del mirror…';
    _messageIsError = false;
    _safeNotify();
    try {
      final restarted = await _repository.restartMirror();
      if (_disposed) return;
      _textureId = restarted.textureId;
      _videoWidth = restarted.videoWidth;
      _videoHeight = restarted.videoHeight;
      _touchErrorReported = false;
      _showMessage('Mirror restablecido.', notify: false);
    } catch (error) {
      if (_disposed) return;
      _showMessage(
        'No se pudo recargar el mirror: ${_userFacingError(error)}',
        isError: true,
        duration: const Duration(seconds: 4),
        notify: false,
      );
    } finally {
      if (!_disposed) {
        _isRestarting = false;
        _safeNotify();
      }
    }
  }

  Future<String?> renameEvidence(
    RequisitionEvidence evidence,
    String displayName,
  ) async {
    try {
      _detail = await _repository.renameEvidence(
        requisitionId: requisitionId,
        evidence: evidence,
        displayName: displayName,
      );
      _safeNotify();
      return null;
    } catch (error) {
      return _userFacingError(error);
    }
  }

  Future<void> toggleRecording() async {
    if (_isRestarting ||
        _recordingPhase == AcquisitionRecordingPhase.starting ||
        _recordingPhase == AcquisitionRecordingPhase.saving) {
      return;
    }
    _clearMessage(notify: false);
    if (_recordingPhase == AcquisitionRecordingPhase.idle) {
      _recordingPhase = AcquisitionRecordingPhase.starting;
      _safeNotify();
      try {
        _recordingSubjectPersonIds = _selectedSubjectIds;
        await _repository.startRecording(
          requisitionId: requisitionId,
          sessionId: sessionId,
        );
        _recordingPhase = AcquisitionRecordingPhase.recording;
        _recordingStartedAt = DateTime.now();
        _recordingTimer = Timer.periodic(
          const Duration(seconds: 1),
          (_) => _safeNotify(),
        );
        _showMessage('Grabación iniciada.', notify: false);
      } catch (error) {
        _recordingSubjectPersonIds = const [];
        _recordingPhase = AcquisitionRecordingPhase.idle;
        _showMessage(
          'No se pudo iniciar la grabación: ${_userFacingError(error)}',
          isError: true,
          duration: const Duration(seconds: 4),
          notify: false,
        );
      }
      _safeNotify();
      return;
    }
    _recordingPhase = AcquisitionRecordingPhase.saving;
    _recordingTimer?.cancel();
    _safeNotify();
    final stopOperation = _repository
        .stopRecording(
          requisitionId: requisitionId,
          sessionId: sessionId,
          subjectPersonIds: _recordingSubjectPersonIds,
        )
        .then<void>((detail) {
          if (!_disposed) _detail = detail;
        });
    _recordingStopInFlight = stopOperation;
    try {
      await stopOperation;
      _showMessage('Video guardado.', notify: false);
    } catch (error) {
      _showMessage(
        'No se pudo completar el guardado del video: ${_userFacingError(error)}',
        isError: true,
        duration: const Duration(seconds: 4),
        notify: false,
      );
    }
    if (identical(_recordingStopInFlight, stopOperation)) {
      _recordingStopInFlight = null;
    }
    _recordingPhase = AcquisitionRecordingPhase.idle;
    _recordingStartedAt = null;
    _recordingSubjectPersonIds = const [];
    _safeNotify();
  }

  void sendTouch(int action, int pointerId, int x, int y) {
    unawaited(_sendTouch(action, pointerId, x, y));
  }

  Future<void> _sendTouch(int action, int pointerId, int x, int y) async {
    try {
      await _repository.sendTouch(action, pointerId, x, y);
    } catch (_) {
      if (_touchErrorReported) return;
      _touchErrorReported = true;
      _showMessage(
        'El canal táctil no respondió. Verifica “Depuración USB (ajustes de seguridad)” en el dispositivo objetivo.',
        isError: true,
        duration: const Duration(seconds: 4),
        notify: false,
      );
      _safeNotify();
    } finally {
      if (action == 1 && _showDiagnostics) {
        unawaited(refreshDiagnostics());
      }
    }
  }

  void sendScroll(int x, int y, int deltaY) {
    unawaited(_sendScroll(x, y, deltaY));
  }

  Future<void> _sendScroll(int x, int y, int deltaY) async {
    try {
      await _repository.sendScroll(x, y, deltaY);
    } catch (_) {
      if (_touchErrorReported) return;
      _touchErrorReported = true;
      _showMessage(
        'El canal de control táctil no respondió.',
        isError: true,
        duration: const Duration(seconds: 4),
      );
    }
  }

  Future<void> sendBack() => _repository.sendBack();
  Future<void> sendHome() => _repository.sendHome();
  Future<void> sendAppSwitch() => _repository.sendAppSwitch();

  void _showMessage(
    String value, {
    bool isError = false,
    Duration duration = const Duration(seconds: 1),
    bool notify = true,
  }) {
    _messageTimer?.cancel();
    _message = value;
    _messageIsError = isError;
    _messageTimer = Timer(duration, () => _clearMessage());
    if (notify) _safeNotify();
  }

  void _clearMessage({bool notify = true}) {
    _messageTimer?.cancel();
    _messageTimer = null;
    if (_message == null) return;
    _message = null;
    _messageIsError = false;
    if (notify) _safeNotify();
  }

  String _userFacingError(Object error) {
    final message = error.toString().replaceFirst('Bad state: ', '').trim();
    final normalized = message.toLowerCase();
    if (normalized.contains('timeout') ||
        normalized.contains('bloqueo de sincronización local')) {
      return 'La sincronización local está ocupada. El archivo quedará en cola y se reintentará automáticamente.';
    }
    if (message.isEmpty) return 'Intenta nuevamente.';
    return message.length > 180 ? '${message.substring(0, 177)}…' : message;
  }

  void _safeNotify() {
    if (_disposed) return;
    _updateEvidenceStatusPolling();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _deviceSubscription?.cancel();
    _evidenceChangesSubscription?.cancel();
    _recordingTimer?.cancel();
    _messageTimer?.cancel();
    _diagnosticTimer?.cancel();
    _evidenceStatusTimer?.cancel();
    unawaited(_releaseAcquisitionSession());
    super.dispose();
  }

  Future<void> _releaseAcquisitionSession() async {
    final pendingStop = _recordingStopInFlight;
    if (pendingStop != null) {
      try {
        await pendingStop;
      } catch (_) {
        // Se libera el mirror aunque la finalización del archivo haya fallado.
      }
      await _repository.disconnect();
      return;
    }
    if (_recordingPhase == AcquisitionRecordingPhase.recording) {
      try {
        await _repository.stopRecording(
          requisitionId: requisitionId,
          sessionId: sessionId,
          subjectPersonIds: _recordingSubjectPersonIds,
        );
      } catch (_) {
        // disconnect() still releases the native mirror even if finalizing the
        // recording fails while the route is being closed.
      }
    }
    await _repository.disconnect();
  }
}
