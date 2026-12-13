import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../models/surface_preview.dart';

class InteractiveSurfaceView extends StatefulWidget {
  const InteractiveSurfaceView({
    super.key,
    required this.data,
    this.verticalScale = .55,
  });

  final SurfacePreviewData data;
  final double verticalScale;

  @override
  State<InteractiveSurfaceView> createState() => _InteractiveSurfaceViewState();
}

class _InteractiveSurfaceViewState extends State<InteractiveSurfaceView> {
  static const _defaultYaw = -math.pi / 4;
  static const _defaultPitch = math.pi * 34 / 180;

  double _yaw = _defaultYaw;
  double _pitch = _defaultPitch;
  double _zoom = 1.0;
  bool _interacting = false;

  void _reset() {
    setState(() {
      _yaw = _defaultYaw;
      _pitch = _defaultPitch;
      _zoom = 1.0;
      _interacting = false;
    });
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() {
      _yaw += details.delta.dx * 0.009;
      _pitch = (_pitch - details.delta.dy * 0.009).clamp(-1.2, 1.2);
    });
  }

  void _onPanStart(DragStartDetails details) {
    setState(() => _interacting = true);
  }

  void _onPanEnd(DragEndDetails details) {
    setState(() => _interacting = false);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) {
      return;
    }
    setState(() {
      _zoom = (_zoom * math.exp(-event.scrollDelta.dy / 600)).clamp(0.55, 3.2);
    });
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.grab,
      child: Listener(
        onPointerSignal: _onPointerSignal,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: _onPanStart,
          onPanUpdate: _onPanUpdate,
          onPanEnd: _onPanEnd,
          onPanCancel: () => setState(() => _interacting = false),
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(
                  painter: _SurfacePainter(
                    data: widget.data,
                    yaw: _yaw,
                    pitch: _pitch,
                    zoom: _zoom,
                    interacting: _interacting,
                    verticalScale: widget.verticalScale,
                    textDirection: Directionality.of(context),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filledTonal(
                  tooltip: '重置三维视角',
                  onPressed: _reset,
                  icon: const Icon(Icons.restart_alt, size: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SurfacePainter extends CustomPainter {
  _SurfacePainter({
    required this.data,
    required this.yaw,
    required this.pitch,
    required this.zoom,
    required this.interacting,
    required this.verticalScale,
    required this.textDirection,
  });

  final SurfacePreviewData data;
  final double yaw;
  final double pitch;
  final double zoom;
  final bool interacting;
  final double verticalScale;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final rows = data.rows;
    final columns = data.columns;
    if (rows < 2 || columns < 2) {
      return;
    }

    final plotSize = math.min(size.width, size.height);
    final center = Offset(size.width * 0.48, size.height * 0.52);
    final span = math.max(data.scaleMaxUm - data.scaleMinUm, 1e-6);
    final centerSpan = data.centerSpanUm > 1e-9 ? data.centerSpanUm : span / 20;
    final maxExtent = math.max(
      (columns - 1) * data.spacingXUm,
      (rows - 1) * data.spacingYUm,
    );
    final points = List<List<_ProjectedPoint>>.generate(rows, (row) {
      return List<_ProjectedPoint>.generate(columns, (column) {
        final value = data.heights[row][column];
        final x =
            (column / (columns - 1) - 0.5) *
            1.45 *
            ((columns - 1) * data.spacingXUm / maxExtent);
        final y =
            (row / (rows - 1) - 0.5) *
            1.45 *
            ((rows - 1) * data.spacingYUm / maxExtent);
        final vertical = value == null
            ? 0.0
            : (value / centerSpan).clamp(-1.25, 1.25);
        final z = vertical * 0.22 * verticalScale;
        return _project(x, y, z, center, plotSize);
      }, growable: false);
    }, growable: false);

    final faces = <_SurfaceFace>[];
    final interactionStep = math.max(1, (math.max(rows, columns) / 72).ceil());
    final step = interacting ? interactionStep : 1;
    for (var row = 0; row < rows - 1; row += step) {
      final nextRow = math.min(row + step, rows - 1);
      for (var column = 0; column < columns - 1; column += step) {
        final nextColumn = math.min(column + step, columns - 1);
        final values = [
          data.heights[row][column],
          data.heights[row][nextColumn],
          data.heights[nextRow][nextColumn],
          data.heights[nextRow][column],
        ];
        if (values.any((value) => value == null)) {
          continue;
        }
        final average =
            values.cast<double>().reduce((left, right) => left + right) / 4;
        final projected = [
          points[row][column],
          points[row][nextColumn],
          points[nextRow][nextColumn],
          points[nextRow][column],
        ];
        faces.add(
          _SurfaceFace(
            points: projected,
            depth:
                projected.fold<double>(0, (sum, point) => sum + point.depth) /
                4,
            value: average,
          ),
        );
      }
    }
    faces.sort((left, right) => left.depth.compareTo(right.depth));

    final fill = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    for (final face in faces) {
      final normalized = ((face.value - data.scaleMinUm) / span).clamp(
        0.0,
        1.0,
      );
      fill.color = _paletteColor(data.colorTable, data.palette, normalized);
      final path = Path()..moveTo(face.points.first.x, face.points.first.y);
      for (final point in face.points.skip(1)) {
        path.lineTo(point.x, point.y);
      }
      path.close();
      canvas.drawPath(path, fill);
    }
    _drawLegend(canvas, size);
    _drawAxisLabel(canvas, size);
  }

  _ProjectedPoint _project(
    double x,
    double y,
    double z,
    Offset center,
    double plotSize,
  ) {
    final cosYaw = math.cos(yaw);
    final sinYaw = math.sin(yaw);
    final cosPitch = math.cos(pitch);
    final sinPitch = math.sin(pitch);
    final screenX = -sinYaw * x + cosYaw * y;
    final upX = -sinPitch * cosYaw;
    final upY = -sinPitch * sinYaw;
    final screenUp = upX * x + upY * y + cosPitch * z;
    final depth = cosPitch * cosYaw * x + cosPitch * sinYaw * y + sinPitch * z;
    final scale = plotSize * 0.78 * zoom;
    return _ProjectedPoint(
      center.dx + screenX * scale,
      center.dy - screenUp * scale,
      depth,
    );
  }

  void _drawLegend(Canvas canvas, Size size) {
    const barWidth = 9.0;
    final top = size.height * 0.16;
    final bottom = size.height * 0.84;
    final left = size.width - 34;
    final rect = Rect.fromLTRB(left, top, left + barWidth, bottom);
    for (var index = 0; index < 80; index++) {
      final value = index / 79;
      final y = bottom - (bottom - top) * value;
      canvas.drawLine(
        Offset(rect.left, y),
        Offset(rect.right, y),
        Paint()
          ..color = _paletteColor(data.colorTable, data.palette, value)
          ..strokeWidth = (bottom - top) / 79 + 0.8,
      );
    }
    canvas.drawRect(
      rect,
      Paint()
        ..color = const Color(0xFF66716D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
    _drawText(
      canvas,
      _formatUm(data.scaleMaxUm),
      Offset(rect.right + 7, top - 6),
      const TextStyle(fontSize: 9, color: Color(0xFF59645F)),
    );
    _drawText(
      canvas,
      _formatUm(data.scaleMinUm),
      Offset(rect.right + 7, bottom - 6),
      const TextStyle(fontSize: 9, color: Color(0xFF59645F)),
    );
  }

  void _drawAxisLabel(Canvas canvas, Size size) {
    _drawText(
      canvas,
      'X',
      Offset(size.width * 0.18, size.height - 22),
      const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    );
    _drawText(
      canvas,
      'Y',
      Offset(size.width * 0.75, size.height - 22),
      const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    );
    _drawText(
      canvas,
      'Z',
      Offset(size.width - 58, size.height * 0.10),
      const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    );
  }

  void _drawText(Canvas canvas, String text, Offset offset, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
    )..layout();
    painter.paint(canvas, offset);
  }

  String _formatUm(double value) {
    final absolute = value.abs();
    if (absolute > 0 && absolute < 0.01) {
      return '${(value * 1000).toStringAsFixed(1)} nm';
    }
    return '${value.toStringAsFixed(3)} µm';
  }

  @override
  bool shouldRepaint(covariant _SurfacePainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.zoom != zoom ||
        oldDelegate.interacting != interacting ||
        oldDelegate.verticalScale != verticalScale;
  }
}

class _ProjectedPoint {
  const _ProjectedPoint(this.x, this.y, this.depth);

  final double x;
  final double y;
  final double depth;
}

class _SurfaceFace {
  const _SurfaceFace({
    required this.points,
    required this.depth,
    required this.value,
  });

  final List<_ProjectedPoint> points;
  final double depth;
  final double value;
}

Color _paletteColor(List<List<int>> colorTable, String palette, double value) {
  if (colorTable.isNotEmpty) {
    final scaled = value.clamp(0.0, 1.0) * (colorTable.length - 1);
    final lower = scaled.floor().clamp(0, colorTable.length - 1);
    final upper = scaled.ceil().clamp(0, colorTable.length - 1);
    final fraction = scaled - lower;
    final low = colorTable[lower];
    final high = colorTable[upper];
    return Color.lerp(
      Color.fromARGB(255, low[0], low[1], low[2]),
      Color.fromARGB(255, high[0], high[1], high[2]),
      fraction,
    )!;
  }
  final colors = switch (palette) {
    'c1' => const [
      Color(0xFF4F7190),
      Color(0xFF78AFB9),
      Color(0xFFD8C87E),
      Color(0xFFE9B079),
      Color(0xFFB66B67),
    ],
    'viridis' => const [
      Color(0xFF440154),
      Color(0xFF31688E),
      Color(0xFF35B779),
      Color(0xFFFDE725),
    ],
    'turbo' => const [
      Color(0xFF30123B),
      Color(0xFF28BCEB),
      Color(0xFFA2FC3C),
      Color(0xFFFB8022),
      Color(0xFF7A0403),
    ],
    'rdbu' => const [
      Color(0xFF2166AC),
      Color(0xFF67A9CF),
      Color(0xFFF7F7F7),
      Color(0xFFEF8A62),
      Color(0xFFB2182B),
    ],
    'coolwarm' => const [
      Color(0xFF3B4CC0),
      Color(0xFF8DB0FE),
      Color(0xFFF7F7F7),
      Color(0xFFF4987A),
      Color(0xFFB40426),
    ],
    'greys' => const [
      Color(0xFFFFFFFF),
      Color(0xFFBDBDBD),
      Color(0xFF636363),
      Color(0xFF000000),
    ],
    'terrain' => const [
      Color(0xFF333399),
      Color(0xFF00A884),
      Color(0xFFFEDC00),
      Color(0xFFA6611A),
      Color(0xFF7A3B12),
    ],
    _ => const [
      Color(0xFF0004D9),
      Color(0xFF017F59),
      Color(0xFF4AD406),
      Color(0xFFDBBA07),
      Color(0xFFDE5005),
      Color(0xFFDC0D07),
    ],
  };
  final scaled = value * (colors.length - 1);
  final lower = scaled.floor().clamp(0, colors.length - 1);
  final upper = scaled.ceil().clamp(0, colors.length - 1);
  final fraction = scaled - lower;
  return Color.lerp(colors[lower], colors[upper], fraction)!;
}
