import 'package:flutter/material.dart';

import 'aether_theme.dart';

class SignalBars extends StatelessWidget {
  const SignalBars({super.key, required this.rssi});
  final int rssi;

  @override
  Widget build(BuildContext context) {
    final bars = rssi >= -55
        ? 4
        : rssi >= -68
            ? 3
            : rssi >= -82
                ? 2
                : 1;
    final color = bars >= 3
        ? AetherPalette.encryptedEmerald
        : bars == 2
            ? AetherPalette.phosphorAmber
            : AetherPalette.alertCoral;

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(4, (i) {
        final active = i < bars;
        return Container(
          width: 3.5,
          height: 5.0 + i * 3.0,
          margin: const EdgeInsets.only(right: 2),
          decoration: BoxDecoration(
            color: active ? color : AetherPalette.borderSubtle,
            borderRadius: BorderRadius.circular(1.5),
          ),
        );
      }),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
