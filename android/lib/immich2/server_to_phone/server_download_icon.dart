import 'package:flutter/material.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';

class ServerDownloadIcon extends StatelessWidget {
  const ServerDownloadIcon({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: 30, child: CustomPaint(painter: _ServerPainter(context.primaryColor)));
  }
}

class _ServerPainter extends CustomPainter {
  const _ServerPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Match the visible width of Material's backup_rounded in a 30 dp box.
    final scale = size.width * 11 / 12 / 72;
    canvas.save();
    canvas.translate((size.width - 72 * scale) / 2, (size.height - 52 * scale) / 2);
    canvas.scale(scale);
    final drive = Path()
      ..fillType = PathFillType.evenOdd
      ..moveTo(0, 26)
      ..quadraticBezierTo(0, 23, 2, 20)
      ..lineTo(12, 4)
      ..quadraticBezierTo(15, 0, 20, 0)
      ..lineTo(52, 0)
      ..quadraticBezierTo(57, 0, 60, 4)
      ..lineTo(70, 20)
      ..quadraticBezierTo(72, 23, 72, 26)
      ..lineTo(72, 44)
      ..quadraticBezierTo(72, 52, 64, 52)
      ..lineTo(8, 52)
      ..quadraticBezierTo(0, 52, 0, 44)
      ..close()
      ..moveTo(32.7, 10.3)
      ..arcToPoint(const Offset(39.3, 10.3), radius: const Radius.circular(3.3))
      ..lineTo(39.3, 17)
      ..lineTo(45, 17)
      ..quadraticBezierTo(48.5, 17, 46.2, 19.5)
      ..lineTo(37.5, 28.2)
      ..quadraticBezierTo(36, 29.8, 34.5, 28.2)
      ..lineTo(25.8, 19.5)
      ..quadraticBezierTo(23.5, 17, 27, 17)
      ..lineTo(32.7, 17)
      ..close()
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(8, 34, 56, 11), const Radius.circular(5.5)))
      ..addOval(Rect.fromCircle(center: const Offset(56, 39.5), radius: 2.6));
    canvas.drawPath(drive, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ServerPainter oldDelegate) => oldDelegate.color != color;
}
