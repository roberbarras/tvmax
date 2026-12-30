import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/presentation/theme/app_theme.dart';

enum BannerCorner { topLeft, topRight }

/// Over the posters of what is downloaded, in the top left corner.
class DownloadedRibbon extends AvailabilityBanner {
  const DownloadedRibbon({super.key})
      : super(
          text: 'DESCARGADO',
          color: AppColors.downloaded,
          corner: BannerCorner.topLeft,
          size: 64,
          bannerHeight: 14,
          fontSize: 8,
        );
}

class AvailabilityBanner extends StatelessWidget {
  final String text;
  final Color color;
  final BannerCorner corner;
  final double size; // The square size of the banner widget container
  final double bannerHeight; // Thickness of the ribbon
  final double fontSize;

  const AvailabilityBanner({
    super.key,
    required this.text,
    required this.color,
    this.corner = BannerCorner.topRight,
    this.size = 40, // Reduced from 50
    this.bannerHeight = 12, // Reduced from 16
    this.fontSize = 7, // Reduced from 8
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: ClipRect( 
        child: CustomPaint(
          painter: _BannerPainter(
            color: color, 
            text: text, 
            corner: corner,
            bannerHeight: bannerHeight,
            fontSize: fontSize
          ),
        ),
      ),
    );
  }
}

class _BannerPainter extends CustomPainter {
  final Color color;
  final String text;
  final BannerCorner corner;
  final double bannerHeight;
  final double fontSize;

  _BannerPainter({
    required this.color, 
    required this.text,
    required this.corner,
    required this.bannerHeight,
    required this.fontSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    canvas.save();
    if (corner == BannerCorner.topRight) {
      canvas.translate(size.width, 0);
      canvas.rotate(math.pi / 4);
    } else {
      canvas.rotate(-math.pi / 4);
    }
    
    final textPainter = TextPainter(
      text: TextSpan(
        text: text.toUpperCase(),
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout();

    // Close to the corner, but far enough for the text to fit: the visible
    // length of the ribbon at distance d from the corner is 2 * d.
    final offsetFromCorner = math.min(
      math.max(size.width / 3.2, textPainter.width / 2 + 2),
      size.width / math.sqrt2 - bannerHeight / 2,
    );

    canvas.drawRect(
      Rect.fromCenter(
        center: Offset(0, offsetFromCorner), 
        width: size.width * 3, 
        height: bannerHeight
      ), 
      paint,
    );

    textPainter.paint(
      canvas, 
      Offset(-textPainter.width / 2, offsetFromCorner - textPainter.height / 2),
    );
    
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
