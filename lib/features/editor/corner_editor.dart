import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';

/// Shows the photo with four draggable corner handles, and a magnified view
/// of the corner while it is being dragged.
class CornerEditor extends StatefulWidget {
  const CornerEditor(
      {super.key,
      required this.image,
      required this.corners,
      required this.onChanged});
  final ui.Image image;
  final Corners corners;
  final ValueChanged<Corners> onChanged;

  @override
  State<CornerEditor> createState() => _CornerEditorState();
}

class _CornerEditorState extends State<CornerEditor> {
  static const _padding = 28.0;
  static const _grabRadius = 48.0;

  int? _dragging;

  /// From the finger to the corner, so the corner does not jump when grabbed.
  Offset _grabOffset = Offset.zero;

  Rect _imageRect(Size size) {
    final image =
        Size(widget.image.width.toDouble(), widget.image.height.toDouble());
    final area = (Offset.zero & size).deflate(_padding);
    if (area.width <= 0 || area.height <= 0) return Rect.zero;
    return Alignment.center
        .inscribe(applyBoxFit(BoxFit.contain, image, area.size).destination, area);
  }

  void _start(Offset position, Rect rect) {
    var nearest = _grabRadius;
    for (final (i, c) in widget.corners.points.indexed) {
      final offset = _toScreen(c, rect) - position;
      if (offset.distance < nearest) {
        nearest = offset.distance;
        _dragging = i;
        _grabOffset = offset;
      }
    }
    setState(() {});
  }

  void _move(Offset position, Rect rect) {
    final index = _dragging;
    if (index == null) return;
    final target = position + _grabOffset - rect.topLeft;
    final moved = widget.corners.withPoint(
        index,
        Point((target.dx / rect.width).clamp(0.0, 1.0),
            (target.dy / rect.height).clamp(0.0, 1.0)));
    if (moved.isValid) widget.onChanged(moved);
  }

  void _end() => setState(() => _dragging = null);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final rect = _imageRect(constraints.biggest);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (d) => _start(d.localPosition, rect),
            onPanUpdate: (d) => _move(d.localPosition, rect),
            onPanEnd: (_) => _end(),
            onPanCancel: _end,
            child: CustomPaint(
              size: constraints.biggest,
              painter: _CornerPainter(widget.image, widget.corners, rect,
                  _dragging, Theme.of(context).colorScheme.primary),
            ),
          );
        },
      );
}

Offset _toScreen(Point<double> c, Rect rect) =>
    rect.topLeft + Offset(c.x * rect.width, c.y * rect.height);

class _CornerPainter extends CustomPainter {
  _CornerPainter(this.image, this.corners, this.rect, this.active, this.color);
  final ui.Image image;
  final Corners corners;
  final Rect rect;
  final int? active;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (rect.isEmpty) return;
    final points = [for (final c in corners.points) _toScreen(c, rect)];
    _paintPhoto(canvas);

    final outline = Path()..addPolygon(points, true);
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(rect), outline),
        Paint()..color = Colors.black54);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawPath(outline, line);
    for (final (i, point) in points.indexed) {
      final radius = i == active ? 14.0 : 11.0;
      canvas.drawCircle(point, radius, Paint()..color = Colors.white);
      canvas.drawCircle(point, radius, line);
    }

    final index = active;
    if (index != null) _paintLoupe(canvas, size, points[index], outline, line);
  }

  void _paintPhoto(Canvas canvas) => canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      rect,
      Paint()..filterQuality = FilterQuality.medium);

  void _paintLoupe(
      Canvas canvas, Size size, Offset focus, Path outline, Paint line) {
    const radius = 56.0, zoom = 2.5;
    // In the top corner away from the finger.
    final centre = Offset(
        focus.dx < size.width / 2 ? size.width - radius - 12 : radius + 12,
        radius + 12);
    final circle = Path()
      ..addOval(Rect.fromCircle(center: centre, radius: radius));
    canvas.save();
    canvas.clipPath(circle);
    canvas.drawPath(circle, Paint()..color = Colors.black);
    canvas.translate(centre.dx, centre.dy);
    canvas.scale(zoom);
    canvas.translate(-focus.dx, -focus.dy);
    _paintPhoto(canvas);
    canvas.drawPath(
        outline,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1);
    canvas.restore();
    canvas.drawPath(circle, line);
  }

  @override
  bool shouldRepaint(_CornerPainter old) =>
      old.image != image ||
      old.corners != corners ||
      old.rect != rect ||
      old.active != active ||
      old.color != color;
}
