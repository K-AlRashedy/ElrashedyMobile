import 'package:flutter/material.dart';

import '../core/constants/colors.dart';
import '../core/constants/config.dart';

class OsMark extends StatelessWidget {
  const OsMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.24),
      child: Image.asset(
        'assets/images/os_icon.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
      ),
    );
  }
}

class OsBrandPanel extends StatelessWidget {
  const OsBrandPanel({super.key, this.expanded = false});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return OsGreenPanel(
      child: Padding(
        padding: EdgeInsets.all(expanded ? 32 : 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OsMark(size: expanded ? 86 : 54),
            SizedBox(height: expanded ? 28 : 10),
            Text(
              AppConfig.appName,
              style: TextStyle(
                color: Colors.white,
                fontSize: expanded ? 34 : 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              expanded
                  ? 'إدارة الفروع والمخزون والتشغيل'
                  : AppConfig.englishAppName,
              style:
                  const TextStyle(color: AppColors.primaryAccent, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

class OsGreenPanel extends StatelessWidget {
  const OsGreenPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: ColoredBox(
        color: AppColors.primaryDark,
        child: Stack(
          children: [
            const PositionedDirectional(
              end: -62,
              top: -64,
              bottom: -90,
              width: 240,
              child:
                  RepaintBoundary(child: CustomPaint(painter: _BrandLines())),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _BrandLines extends CustomPainter {
  const _BrandLines();

  @override
  void paint(Canvas canvas, Size size) {
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x38B8DF85);
    for (var line = 0; line < 7; line++) {
      final spread = line * 13.0;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(size.width * .71, size.height * .56),
          width: 82 + spread * 2,
          height: 104 + spread * 2,
        ),
        brush,
      );
    }
  }

  @override
  bool shouldRepaint(_BrandLines oldDelegate) => false;
}
