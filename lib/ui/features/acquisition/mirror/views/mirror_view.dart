import 'dart:math' as math;

import 'package:file_cast/core/constants/complemento.dart';
import 'package:file_cast/domain/models/acquisition.dart';
import 'package:file_cast/domain/repositories/acquisition_repository.dart';
import 'package:file_cast/domain/repositories/requisition_detail_repository.dart';
import 'package:file_cast/domain/services/audio_playback_service.dart';
import 'package:file_cast/domain/services/evidence_preview_service.dart';
import 'package:file_cast/domain/policies/inspector_authorization_policy.dart';
import 'package:file_cast/ui/core/navigation/route_args/mirror_route_args.dart';
import 'package:file_cast/ui/core/navigation/app_route.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/core/widgets/evidence_preview_dialog.dart';
import 'package:file_cast/ui/features/acquisition/mirror/view_models/mirror_view_model.dart';
import 'package:file_cast/ui/features/acquisition/mirror/widgets/interactive_mirror_texture.dart';
import 'package:file_cast/ui/features/acquisition/mirror/widgets/mirror_capture_controls.dart';
import 'package:file_cast/ui/features/acquisition/mirror/widgets/mirror_diagnostics_panel.dart';
import 'package:file_cast/ui/features/acquisition/mirror/widgets/mirror_evidence_fab.dart';
import 'package:file_cast/ui/features/acquisition/mirror/widgets/mirror_evidence_pane.dart';
import 'package:file_cast/ui/features/acquisition/mirror/widgets/mirror_status_overlay.dart';
import 'package:file_cast/ui/features/auth/session/auth_session_controller.dart';
import 'package:file_cast/ui/features/acquisition/shared/widgets/acquisition_subject_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

class MirrorRoute extends StatelessWidget {
  const MirrorRoute({
    required this.args,
    required this.requisitionId,
    required this.sessionId,
    super.key,
  });
  final MirrorRouteArgs args;
  final String requisitionId;
  final String sessionId;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (context) => MirrorViewModel(
      repository: context.read<AcquisitionRepository>(),
      detailRepository: context.read<RequisitionDetailRepository>(),
      authorization: InspectorAuthorizationPolicy.fromUser(
        context.read<AuthSessionController>().user,
      ),
      actorId: context.read<AuthSessionController>().user?.id?.toString(),
      previewService: context.read<EvidencePreviewService>(),
      requisitionId: requisitionId,
      sessionId: sessionId,
      textureId: args.textureId,
      videoWidth: args.videoSize.width.round(),
      videoHeight: args.videoSize.height.round(),
    )..load(),
    child: MirrorView(args: args),
  );
}

class MirrorView extends StatelessWidget {
  const MirrorView({required this.args, super.key});
  final MirrorRouteArgs args;

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<MirrorViewModel>();
    if (viewModel.authorizationDenied) {
      return Scaffold(
        appBar: AppBar(title: const Text('Adquisición no disponible')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.l),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(viewModel.message ?? 'No tienes acceso a esta requisa.'),
                const SizedBox(height: AppSpace.m),
                FilledButton(
                  onPressed: () => context.goNamed(
                    AppRouteName.requisitionDetail,
                    pathParameters: {
                      'requisitionId': viewModel.requisitionId,
                    },
                  ),
                  child: const Text('Volver'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final compactWindow = MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      // Interactive sheets handle the keyboard inset; do not resize the
      // mirror/evidence panes underneath while a rename sheet is focused.
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        backgroundColor: Theme.of(context).cardColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Captura del dispositivo',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              'CUD ${viewModel.detail?.requisition.cud ?? viewModel.requisitionId}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            onPressed: viewModel.toggleDiagnostics,
            tooltip: viewModel.showDiagnostics
                ? 'Ocultar diagnóstico'
                : 'Mostrar diagnóstico',
            icon: Icon(
              viewModel.showDiagnostics
                  ? Icons.bug_report
                  : Icons.bug_report_outlined,
            ),
          ),
          IconButton(
            onPressed:
                viewModel.isRestarting ||
                    viewModel.isCapturing ||
                    viewModel.recordingPhase != AcquisitionRecordingPhase.idle
                ? null
                : viewModel.restartMirror,
            tooltip: 'Recargar imagen del mirror',
            icon: viewModel.isRestarting
                ? const SizedBox.square(
                    dimension: AppSize.iconM,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : SvgPicture.asset(
                    '${assetImgIcon}refresh.svg',
                    width: AppSize.iconM,
                    height: AppSize.iconM,
                    colorFilter: ColorFilter.mode(
                      IconTheme.of(context).color ??
                          Theme.of(context).colorScheme.onSurface,
                      BlendMode.srcIn,
                    ),
                  ),
          ),
          IconButton(
            onPressed: viewModel.canChangeSubject
                ? () => showAcquisitionSubjectPicker(
                    context: context,
                    subjects: viewModel.availableSubjects,
                    selectedPersonId: viewModel.selectedSubjectPersonId,
                    onSelected: viewModel.selectSubject,
                    deviceName: args.deviceName,
                  )
                : null,
            tooltip: viewModel.availableSubjects.isEmpty
                ? 'La requisa no tiene sujetos de un CUD para vincular'
                : viewModel.selectedSubject == null
                ? 'Vincular dispositivo a un sujeto'
                : 'Cambiar sujeto vinculado',
            icon: Icon(
              viewModel.selectedSubject == null
                  ? Icons.person_add_alt_1_outlined
                  : Icons.person_pin_circle_rounded,
            ),
          ),
          if (!compactWindow)
            Padding(
              padding: const EdgeInsets.only(right: AppSpace.m),
              child: _ConnectionChip(
                deviceName: args.deviceName,
                subjectName: viewModel.selectedSubject?.name.toUpperCase(),
              ),
            ),
        ],
      ),
      floatingActionButton: viewModel.showEvidence
          ? null
          : MirrorEvidenceFab(
              heroTag: 'mirror-evidence',
              totalCount: viewModel.totalEvidence,
              pendingCount: viewModel.pendingEvidenceCount,
              onPressed: viewModel.toggleEvidence,
            ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final expanded = constraints.maxWidth >= 840;
            final mirror = _MirrorPane(
              args: args,
              viewModel: viewModel,
              showDeviceLabel: compactWindow,
            );
            final evidence = viewModel.evidencePaneInitialized
                ? MirrorEvidencePane(
                    key: const ValueKey('mirror-evidence-pane'),
                    evidence: viewModel.evidence,
                    totalEvidence: viewModel.totalEvidence,
                    compact: !expanded,
                    visible: viewModel.showEvidence,
                    onClose: viewModel.hideEvidence,
                    onRename: viewModel.renameEvidence,
                    onOpenEvidence: (evidence) => showEvidencePreviewDialog(
                      context: context,
                      evidence: evidence,
                      prepare: () => viewModel.prepareEvidencePreview(evidence),
                      disposePreview: viewModel.disposeEvidencePreview,
                      audioPlaybackService: context
                          .read<AudioPlaybackService>(),
                    ),
                  )
                : null;
            if (expanded) {
              return Padding(
                padding: const EdgeInsets.all(AppSpace.m),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: mirror),
                    if (viewModel.showEvidence)
                      const SizedBox(width: AppSpace.m),
                    if (evidence != null)
                      Offstage(
                        offstage: !viewModel.showEvidence,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 320,
                            maxWidth: 420,
                          ),
                          child: evidence,
                        ),
                      ),
                  ],
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.s,
                AppSpace.s,
                AppSpace.s,
                0,
              ),
              child: Column(
                children: [
                  Expanded(child: mirror),
                  if (viewModel.showEvidence)
                    const SizedBox(height: AppSpace.s),
                  if (evidence != null)
                    Offstage(
                      offstage: !viewModel.showEvidence,
                      child: SizedBox(
                        height: math.min(200, constraints.maxHeight * .34),
                        child: evidence,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MirrorPane extends StatelessWidget {
  const _MirrorPane({
    required this.args,
    required this.viewModel,
    required this.showDeviceLabel,
  });
  final MirrorRouteArgs args;
  final MirrorViewModel viewModel;
  final bool showDeviceLabel;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpace.s),
    decoration: _cardDecoration(context),
    child: Column(
      children: [
        if (showDeviceLabel) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: _ConnectionChip(
              deviceName: args.deviceName,
              subjectName: viewModel.selectedSubject?.name.toUpperCase(),
            ),
          ),
          const SizedBox(height: AppSpace.s),
        ],
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(AppRadius.m),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.m),
                      child: InteractiveMirrorTexture(
                        textureId: viewModel.textureId,
                        videoSize: Size(
                          viewModel.videoWidth > 0
                              ? viewModel.videoWidth.toDouble()
                              : args.videoSize.width,
                          viewModel.videoHeight > 0
                              ? viewModel.videoHeight.toDouble()
                              : args.videoSize.height,
                        ),
                        interactionEnabled: !viewModel.isRestarting,
                        onTouch: viewModel.sendTouch,
                        onScroll: viewModel.sendScroll,
                      ),
                    ),
                  ),
                ),
                if (viewModel.showDiagnostics)
                  Positioned(
                    top: AppSpace.s,
                    right: AppSpace.s,
                    width: math.min(
                      420,
                      math.max(0, constraints.maxWidth - AppSpace.m),
                    ),
                    height: math.min(260, constraints.maxHeight * .55),
                    child: MirrorDiagnosticsPanel(
                      log: viewModel.diagnosticLog,
                      onRefresh: viewModel.refreshDiagnostics,
                      onClose: viewModel.toggleDiagnostics,
                    ),
                  ),
                if (viewModel.message != null ||
                    viewModel.recordingPhase ==
                        AcquisitionRecordingPhase.starting ||
                    viewModel.recordingPhase ==
                        AcquisitionRecordingPhase.saving)
                  Positioned(
                    left: AppSpace.s,
                    right: AppSpace.s,
                    bottom: AppSpace.s,
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: MirrorStatusOverlay(
                            message:
                                viewModel.message ??
                                (viewModel.recordingPhase ==
                                        AcquisitionRecordingPhase.starting
                                    ? 'Preparando la grabación desde el siguiente frame clave…'
                                    : 'Guardando el video de forma segura…'),
                            isError: viewModel.messageIsError,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpace.s),
        MirrorCaptureControls(
          recordingPhase: viewModel.recordingPhase,
          recordingDurationLabel: viewModel.recordingDurationLabel,
          isCapturing: viewModel.isCapturing,
          onBack: viewModel.isRestarting ? null : viewModel.sendBack,
          onHome: viewModel.isRestarting ? null : viewModel.sendHome,
          onCapture: viewModel.isRestarting
              ? null
              : viewModel.captureScreenshot,
          onToggleRecording: viewModel.isRestarting
              ? null
              : viewModel.toggleRecording,
        ),
      ],
    ),
  );
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.deviceName, this.subjectName});
  final String deviceName;
  final String? subjectName;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 220),
    padding: const EdgeInsets.symmetric(horizontal: AppSpace.s, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.green.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.circle, size: 8, color: Colors.green),
        const SizedBox(width: AppSpace.xs),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                deviceName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
              if (subjectName != null)
                Text(
                  subjectName!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
  color: Theme.of(context).cardColor,
  borderRadius: BorderRadius.circular(AppRadius.l),
  boxShadow: const [
    BoxShadow(color: Color(0x0D000000), blurRadius: 15, offset: Offset(0, 7)),
  ],
);
