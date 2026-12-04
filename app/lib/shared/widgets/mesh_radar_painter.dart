import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'aether_theme.dart';

class RadarPeerNode {
  const RadarPeerNode({
    required this.label,
    required this.hintHex,
    required this.rssi,
    required this.isSimulated,
    required this.lastSeenMs,
  });

  final String label;
  final String hintHex;
  final int rssi;
  final bool isSimulated;
  final int lastSeenMs;
}

/// Animated BLE advertising radar showing signal rings, sweep beam, and nearby peers by RSSI.
class MeshRadarView extends StatefulWidget {
  const MeshRadarView({
    super.key,
    required this.selfHintHex,
    required this.peers,
    required this.scanning,
    required this.pulseTick,
  });

  final String selfHintHex;
  final List<RadarPeerNode> peers;
  final bool scanning;
  final int pulseTick;

  @override
  State<MeshRadarView> createState() => _MeshRadarViewState();
}

class _MeshRadarViewState extends State<MeshRadarView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    if (widget.scanning) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant MeshRadarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scanning && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.scanning && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1.15,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _MeshRadarPainter(
              sweepProgress: _controller.value,
              scanning: widget.scanning,
              selfHintHex: widget.selfHintHex,
              peers: widget.peers,
            ),
          );
        },
      ),
    );
  }
}

class _MeshRadarPainter extends CustomPainter {
  _MeshRadarPainter({
    required this.sweepProgress,
    required this.scanning,
    required this.selfHintHex,
    required this.peers,
  });

  final double sweepProgress;
  final bool scanning;
  final String selfHintHex;
  final List<RadarPeerNode> peers;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.44;

    final ringPaint = Paint()
      ..color = AetherPalette.signalCyan.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // Concentric RSSI distance rings (-45, -65, -85 dBm)
    for (final factor in [0.34, 0.67, 1.0]) {
      canvas.drawCircle(center, maxR * factor, ringPaint);
    }

    // Crosshairs
    canvas.drawLine(
      Offset(center.dx - maxR, center.dy),
      Offset(center.dx + maxR, center.dy),
      ringPaint,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy - maxR),
      Offset(center.dx, center.dy + maxR),
      ringPaint,
    );

    // Sweeping radar cone when scanning
    if (scanning) {
      final sweepAngle = sweepProgress * 2 * math.pi;
      final sweepGradient = SweepGradient(
        startAngle: 0.0,
        endAngle: math.pi / 2.2,
        colors: [
          AetherPalette.signalCyan.withValues(alpha: 0.0),
          AetherPalette.signalCyan.withValues(alpha: 0.24),
        ],
        transform: GradientRotation(sweepAngle),
      );
      final rect = Rect.fromCircle(center: center, radius: maxR);
      canvas.drawArc(
        rect,
        sweepAngle,
        math.pi / 2.2,
        true,
        Paint()..shader = sweepGradient.createShader(rect),
      );
    }

    // Draw local center beacon node
    canvas.drawCircle(
      center,
      10,
      Paint()..color = AetherPalette.signalCyan.withValues(alpha: 0.25),
    );
    canvas.drawCircle(center, 5.5, Paint()..color = AetherPalette.signalCyan);

    final labelStyle = const TextStyle(
      color: AetherPalette.textMuted,
      fontSize: 10,
      fontFamily: 'monospace',
    );

    _drawText(canvas, 'SELF ${selfHintHex.toUpperCase()}', center + const Offset(8, -14), labelStyle);

    // Plot peers deterministically around the radar using hint hash & RSSI
    for (final peer in peers) {
      final hash = peer.hintHex.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0xFFFF);
      final angle = (hash % 360) * (math.pi / 180.0);
      final normalizedDist = ((-peer.rssi).clamp(35, 95) - 35) / 60.0;
      final r = maxR * (0.28 + normalizedDist * 0.68);
      final pos = Offset(center.dx + r * math.cos(angle), center.dy + r * math.sin(angle));

      final dotColor = peer.isSimulated
          ? AetherPalette.phosphorAmber
          : AetherPalette.encryptedEmerald;

      canvas.drawLine(
        center,
        pos,
        Paint()
          ..color = dotColor.withValues(alpha: 0.22)
          ..strokeWidth = 1.0,
      );
      canvas.drawCircle(pos, 9, Paint()..color = dotColor.withValues(alpha: 0.22));
      canvas.drawCircle(pos, 4.5, Paint()..color = dotColor);
      _drawText(
        canvas,
        '${peer.label} (${peer.rssi}dBm)',
        pos + const Offset(7, -6),
        labelStyle.copyWith(color: dotColor, fontWeight: FontWeight.w600),
      );
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 140);
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _MeshRadarPainter oldDelegate) => true;
}
