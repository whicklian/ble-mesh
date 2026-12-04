import 'package:flutter/material.dart';

/// Deterministic 5x5 symmetric geometric identicon derived from a node's 4-byte hex hint.
class IdenticonBadge extends StatelessWidget {
  const IdenticonBadge({
    super.key,
    required this.hintHex,
    this.size = 44,
    this.verified = false,
  });

  final String hintHex;
  final double size;
  final bool verified;

  @override
  Widget build(BuildContext context) {
    final seed = int.tryParse(hintHex.padRight(8, '0').substring(0, 8), radix: 16) ?? 0x424C4501;
    final hue = (seed % 360).toDouble();
    final accent = HSLColor.fromAHSL(1.0, hue, 0.78, 0.58).toColor();

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(size * 0.26),
            border: Border.all(color: accent.withValues(alpha: 0.65), width: 1.3),
          ),
          padding: EdgeInsets.all(size * 0.16),
          child: CustomPaint(
            painter: _IdenticonGridPainter(seed: seed, color: accent),
          ),
        ),
        if (verified)
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.verified_rounded,
                size: 14,
                color: Color(0xFF10B981),
              ),
            ),
          ),
      ],
    );
  }
}

class _IdenticonGridPainter extends CustomPainter {
  _IdenticonGridPainter({required this.seed, required this.color});
  final int seed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final cellW = size.width / 5;
    final cellH = size.height / 5;
    var bits = seed ^ (seed >> 7) ^ 0xA155;

    for (var row = 0; row < 5; row++) {
      for (var col = 0; col < 3; col++) {
        final on = (bits & 1) == 1 || (row == 2 && col == 2);
        bits = (bits >> 1) | ((bits & 1) << 23);
        if (!on) continue;
        final rectL = Rect.fromLTWH(col * cellW + 0.5, row * cellH + 0.5, cellW - 1, cellH - 1);
        canvas.drawRRect(RRect.fromRectAndRadius(rectL, const Radius.circular(1.5)), paint);
        if (col != 2) {
          final mirrorCol = 4 - col;
          final rectR = Rect.fromLTWH(
            mirrorCol * cellW + 0.5,
            row * cellH + 0.5,
            cellW - 1,
            cellH - 1,
          );
          canvas.drawRRect(RRect.fromRectAndRadius(rectR, const Radius.circular(1.5)), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _IdenticonGridPainter oldDelegate) =>
      oldDelegate.seed != seed || oldDelegate.color != color;
}
