import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_cast/domain/models/requisition_detail.dart';
import 'package:file_cast/domain/models/evidence_offline_sync.dart';
import 'package:file_cast/domain/services/evidence_preview_service.dart';
import 'package:file_cast/domain/services/audio_playback_service.dart';
import 'package:file_cast/ui/core/theme/layout_tokens.dart';
import 'package:file_cast/ui/core/widgets/audio_preview_player.dart';
import 'package:file_cast/ui/core/widgets/document_preview_content.dart';
import 'package:file_cast/ui/core/widgets/office_document_preview.dart';
import 'package:file_cast/ui/core/widgets/video_preview_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:flutter_svg/flutter_svg.dart';

class EvidencePreviewSheet extends StatefulWidget {
  const EvidencePreviewSheet({
    required this.evidence,
    required this.prepare,
    this.prepareWithProgress,
    required this.disposePreview,
    required this.audioPlaybackService,
    this.showHandle = false,
    super.key,
  });

  final RequisitionEvidence evidence;
  final Future<PreparedEvidencePreview> Function() prepare;
  final Future<PreparedEvidencePreview> Function(
    void Function(EvidenceOfflineSyncStage stage, double? downloadFraction),
  )?
  prepareWithProgress;
  final Future<void> Function(PreparedEvidencePreview preview) disposePreview;
  final AudioPlaybackService audioPlaybackService;
  final bool showHandle;

  @override
  State<EvidencePreviewSheet> createState() => _EvidencePreviewSheetState();
}

class _EvidencePreviewSheetState extends State<EvidencePreviewSheet> {
  late Future<PreparedEvidencePreview> _previewFuture;
  PreparedEvidencePreview? _preview;
  int _preparationGeneration = 0;
  double? _mediaAspectRatio;
  bool _closing = false;
  EvidenceOfflineSyncStage _loadingStage = EvidenceOfflineSyncStage.preparing;
  double? _downloadFraction;

  bool get _needsNativeViewerTeardown {
    final extension = widget.evidence.name.toLowerCase().split('.').last;
    return _isPdf(widget.evidence) ||
        OfficeDocumentPreview.supportedExtensions.contains(extension);
  }

  Future<void> _close() async {
    if (_closing) return;
    if (!_needsNativeViewerTeardown) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _closing = true);
    // Remove the native WebView before the sheet's reverse animation starts.
    // Its Android surface may otherwise expose a white frame during dispose.
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 64));
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

  void _setMediaAspectRatio(double value) {
    if (!value.isFinite || value <= 0) return;
    if (_mediaAspectRatio != null && (_mediaAspectRatio! - value).abs() < .01) {
      return;
    }
    setState(() => _mediaAspectRatio = value);
  }

  double _heightFactor(Size available) {
    final extension = widget.evidence.name.toLowerCase().split('.').last;
    if (widget.evidence.type == RequisitionEvidenceType.image ||
        _isPdf(widget.evidence) ||
        widget.evidence.type == RequisitionEvidenceType.document ||
        OfficeDocumentPreview.supportedExtensions.contains(extension)) {
      return .9;
    }
    if (widget.evidence.type == RequisitionEvidenceType.audio) {
      return available.height < 480 ? .86 : .58;
    }
    final aspectRatio = _mediaAspectRatio;
    if (aspectRatio == null) return .72;
    final contentWidth = math.min(available.width - AppSpace.m * 2, 840.0);
    final desiredHeight = contentWidth / aspectRatio + 180;
    final minimum = available.height < 480 ? .72 : .32;
    return (desiredHeight / available.height).clamp(minimum, .9).toDouble();
  }

  @override
  void initState() {
    super.initState();
    _previewFuture = _startPreparation();
  }

  Future<PreparedEvidencePreview> _startPreparation() {
    final generation = ++_preparationGeneration;
    var timedOut = false;
    _loadingStage = EvidenceOfflineSyncStage.preparing;
    _downloadFraction = null;
    final preparation =
        widget.prepareWithProgress?.call((stage, downloadFraction) {
          if (timedOut || !mounted || generation != _preparationGeneration) {
            return;
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || timedOut || generation != _preparationGeneration) {
              return;
            }
            setState(() {
              _loadingStage = stage;
              _downloadFraction = downloadFraction;
            });
          });
        }) ??
        widget.prepare();
    final future = preparation.timeout(
      widget.prepareWithProgress == null
          ? const Duration(seconds: 90)
          : const Duration(minutes: 15),
      onTimeout: () {
        timedOut = true;
        throw TimeoutException(
          'La vista previa tardó demasiado. Comprueba la conexión o '
          'sincroniza esta evidencia para usarla sin conexión.',
        );
      },
    );
    preparation.then<void>(
      (preview) {
        if (!timedOut && mounted && generation == _preparationGeneration) {
          _preview = preview;
        } else {
          unawaited(widget.disposePreview(preview));
        }
      },
      onError: (Object _, StackTrace __) {},
    );
    return future;
  }

  void _retryPreparation() {
    final previous = _preview;
    _preview = null;
    if (previous != null) unawaited(widget.disposePreview(previous));
    final future = _startPreparation();
    setState(() {
      _previewFuture = future;
    });
  }

  @override
  void dispose() {
    _preparationGeneration += 1;
    final preview = _preview;
    if (preview != null) unawaited(widget.disposePreview(preview));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.biggest;
        return Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: double.infinity,
            height: available.height * _heightFactor(available),
            child: _buildSheet(theme, bottomInset),
          ),
        );
      },
    );
  }

  Widget _buildSheet(ThemeData theme, double bottomInset) => Material(
    color: theme.cardColor,
    borderRadius: const BorderRadius.vertical(
      top: Radius.circular(AppRadius.l),
    ),
    clipBehavior: Clip.antiAlias,
    child: SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpace.m,
          AppSpace.s,
          AppSpace.m,
          AppSpace.m + bottomInset,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showHandle) const Center(child: _PreviewSheetHandle()),
            _PreviewHeader(
              evidence: widget.evidence,
              onClose: () => unawaited(_close()),
            ),
            const SizedBox(height: AppSpace.s),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.m),
                child: ColoredBox(
                  color: theme.scaffoldBackgroundColor,
                  child: _closing
                      ? const SizedBox.expand()
                      : FutureBuilder<PreparedEvidencePreview>(
                          future: _previewFuture,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return _PreviewLoading(
                                stage: _loadingStage,
                                downloadFraction: _downloadFraction,
                              );
                            }
                            if (snapshot.hasError || !snapshot.hasData) {
                              return _PreviewError(
                                message: _previewErrorMessage(snapshot.error),
                                onRetry: _retryPreparation,
                              );
                            }
                            _preview ??= snapshot.data;
                            return _PreviewContent(
                              evidence: widget.evidence,
                              preview: snapshot.data!,
                              audioPlaybackService: widget.audioPlaybackService,
                              onAspectRatio: _setMediaAspectRatio,
                            );
                          },
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PreviewHeader extends StatelessWidget {
  const _PreviewHeader({required this.evidence, required this.onClose});

  final RequisitionEvidence evidence;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Container(
          width: AppSize.minTouchTarget,
          height: AppSize.minTouchTarget,
          padding: const EdgeInsets.all(AppSpace.s + 2),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(AppRadius.m),
          ),
          child: SvgPicture.asset(
            'assets/images/icons/${_evidenceAsset(evidence.type)}',
            colorFilter: ColorFilter.mode(scheme.primary, BlendMode.srcIn),
          ),
        ),
        const SizedBox(width: AppSpace.s),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                evidence.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpace.xxs),
              Text(
                'Vista previa · ${evidence.sizeLabel}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: onClose,
          tooltip: 'Cerrar vista previa',
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

class _PreviewContent extends StatelessWidget {
  const _PreviewContent({
    required this.evidence,
    required this.preview,
    required this.audioPlaybackService,
    required this.onAspectRatio,
  });

  final RequisitionEvidence evidence;
  final PreparedEvidencePreview preview;
  final AudioPlaybackService audioPlaybackService;
  final ValueChanged<double> onAspectRatio;

  @override
  Widget build(BuildContext context) {
    if (evidence.type == RequisitionEvidenceType.image) {
      return InteractiveViewer(
        minScale: .8,
        maxScale: 4,
        child: Center(
          child: Image.file(
            File(preview.path),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const _PreviewError(
              message: 'No se pudo abrir la imagen.',
            ),
          ),
        ),
      );
    }
    if (evidence.type == RequisitionEvidenceType.video) {
      return VideoPreviewPlayer(
        path: preview.path,
        onAspectRatio: onAspectRatio,
      );
    }
    if (evidence.type == RequisitionEvidenceType.audio) {
      return AudioPreviewPlayer(
        path: preview.path,
        playbackService: audioPlaybackService,
      );
    }
    if (_isPdf(evidence)) {
      return PDFView(filePath: preview.path, enableSwipe: true);
    }
    final extension = evidence.name.toLowerCase().split('.').last;
    if (OfficeDocumentPreview.supportedExtensions.contains(extension)) {
      return OfficeDocumentPreview(
        path: preview.path,
        name: evidence.name,
        extension: extension,
        fallbackText: preview.documentText,
      );
    }
    if (preview.documentText != null) {
      return DocumentPreviewContent(
        content: preview.documentText!,
        extension: extension,
      );
    }
    return const _PreviewError(
      message: 'Este formato todavía no tiene una vista previa disponible.',
    );
  }
}

class _PreviewLoading extends StatelessWidget {
  const _PreviewLoading({required this.stage, this.downloadFraction});

  final EvidenceOfflineSyncStage stage;
  final double? downloadFraction;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: AppSpace.m),
        Text(switch (stage) {
          EvidenceOfflineSyncStage.downloading => 'Descargando evidencia…',
          EvidenceOfflineSyncStage.securing =>
            'Verificando y guardando copia cifrada…',
          EvidenceOfflineSyncStage.preparing ||
          EvidenceOfflineSyncStage.completed ||
          EvidenceOfflineSyncStage.error => 'Preparando vista previa segura…',
        }),
        if (stage == EvidenceOfflineSyncStage.downloading) ...[
          const SizedBox(height: AppSpace.m),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: LinearProgressIndicator(
              value: downloadFraction != null && downloadFraction! > 0
                  ? downloadFraction
                  : null,
            ),
          ),
          const SizedBox(height: AppSpace.s),
          Text(
            downloadFraction != null && downloadFraction! > 0
                ? '${(downloadFraction! * 100).round()} %'
                : 'Esperando datos del servidor…',
          ),
        ],
      ],
    ),
  );
}

class _PreviewError extends StatelessWidget {
  const _PreviewError({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.l),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSize.messageMaxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: AppSize.minTouchTarget,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: AppSpace.m),
              Text(message, textAlign: TextAlign.center),
              if (onRetry != null) ...[
                const SizedBox(height: AppSpace.l),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppSize.minTouchTarget,
                  ),
                  child: FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Reintentar ahora'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewSheetHandle extends StatelessWidget {
  const _PreviewSheetHandle();

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 4,
    margin: const EdgeInsets.only(bottom: AppSpace.s),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.outlineVariant,
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
  );
}

String _evidenceAsset(RequisitionEvidenceType type) => switch (type) {
  RequisitionEvidenceType.image => 'gallery.svg',
  RequisitionEvidenceType.video => 'video.svg',
  RequisitionEvidenceType.audio => 'microphone.svg',
  RequisitionEvidenceType.document => 'file.svg',
  RequisitionEvidenceType.other => 'paper.svg',
};

bool _isPdf(RequisitionEvidence evidence) =>
    evidence.name.toLowerCase().endsWith('.pdf') ||
    evidence.mimeType == 'application/pdf';

String _previewErrorMessage(Object? error) {
  if (error is FormatException) return error.message;
  if (error is TimeoutException)
    return error.message ?? 'La vista previa tardó demasiado.';
  final message = error?.toString().replaceFirst('Bad state: ', '').trim();
  return message == null || message.isEmpty
      ? 'No se pudo preparar la vista previa.'
      : message;
}
