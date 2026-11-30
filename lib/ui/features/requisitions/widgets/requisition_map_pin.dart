import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Pin cuya punta inferior corresponde a la coordenada seleccionada.
class RequisitionMapPin extends StatelessWidget {
  const RequisitionMapPin({super.key});

  static const double width = 34;
  static const double height = 48;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(
      painter: _RequisitionMapPinPainter(Theme.of(context).colorScheme.primary),
    ),
  );
}

class _RequisitionMapPinPainter extends CustomPainter {
  const _RequisitionMapPinPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 1.0;
    final left = inset;
    final right = size.width - inset;
    final centerX = size.width / 2;
    final radius = (right - left) / 2;
    final top = inset;
    final centerY = top + radius;
    final tipY = size.height - inset;
    final quarterCircle = radius * 0.5522848;

    final path = ui.Path()
      ..moveTo(centerX, tipY)
      ..cubicTo(
        centerX - size.width * .12,
        tipY - size.height * .1,
        left,
        centerY + radius * .7,
        left,
        centerY,
      )
      ..cubicTo(
        left,
        centerY - quarterCircle,
        centerX - quarterCircle,
        top,
        centerX,
        top,
      )
      ..cubicTo(
        centerX + quarterCircle,
        top,
        right,
        centerY - quarterCircle,
        right,
        centerY,
      )
      ..cubicTo(
        right,
        centerY + radius * .7,
        centerX + size.width * .12,
        tipY - size.height * .1,
        centerX,
        tipY,
      )
      ..close();

    canvas.drawShadow(path, color.withValues(alpha: .4), 5, false);
    canvas.drawPath(path, ui.Paint()..color = color);
    canvas.drawPath(
      path,
      ui.Paint()
        ..color = Colors.white
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = ui.StrokeJoin.round,
    );
    canvas.drawCircle(
      Offset(centerX, centerY),
      radius * .24,
      ui.Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _RequisitionMapPinPainter oldDelegate) =>
      oldDelegate.color != color;
}
