import 'package:material_ui/material_ui.dart';

import 'inbox_store.dart';

class ProjectOrderIcon extends StatelessWidget {
  const ProjectOrderIcon(
    this.approach, {
    super.key,
    this.size = 18,
    this.color,
  });

  final CompletionApproach approach;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final label = switch (approach) {
      CompletionApproach.parallel => 'Parallel project',
      CompletionApproach.sequential => 'Sequential project',
    };
    return Tooltip(
      message: label,
      child: CustomPaint(
        size: Size.square(size),
        painter: _OrderArrows(
          approach,
          color ??
              IconTheme.of(context).color ??
              Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

class _OrderArrows extends CustomPainter {
  const _OrderArrows(this.approach, this.color);
  final CompletionApproach approach;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void arrow(double left, double right, double y, double head) {
      final path = Path()
        ..moveTo(left, y)
        ..lineTo(right, y)
        ..moveTo(right - head, y - head)
        ..lineTo(right, y)
        ..lineTo(right - head, y + head);
      canvas.drawPath(path, stroke);
    }

    switch (approach) {
      case CompletionApproach.parallel:
        arrow(3, 20, 7, 3.5);
        arrow(3, 20, 17, 3.5);
      case CompletionApproach.sequential:
        arrow(2, 10, 12, 3.5);
        arrow(14, 22, 12, 3.5);
    }
  }

  @override
  bool shouldRepaint(_OrderArrows old) =>
      old.approach != approach || old.color != color;
}
