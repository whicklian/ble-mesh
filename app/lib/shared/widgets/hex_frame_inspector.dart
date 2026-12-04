import 'package:flutter/material.dart';

import '../../mesh_core/framing/packet.dart';
import 'aether_theme.dart';

/// Displays zero-knowledge header inspection and binary frame structure without exposing plaintext.
class HexFrameInspector extends StatelessWidget {
  const HexFrameInspector({
    super.key,
    required this.header,
  });

  final PacketHeaderView header;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AetherPalette.bgObsidian.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: header.encrypted
              ? AetherPalette.encryptedEmerald.withValues(alpha: 0.45)
              : AetherPalette.phosphorAmber.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _SegmentChip(
                label: 'MAGIC 0xA1',
                color: AetherPalette.signalCyan,
              ),
              const SizedBox(width: 6),
              _SegmentChip(
                label: header.packetType.name.toUpperCase(),
                color: AetherPalette.phosphorAmber,
              ),
              const SizedBox(width: 6),
              _SegmentChip(
                label: header.encrypted ? 'XChaCha20 SEALED' : 'CLEAR BROADCAST',
                color: header.encrypted
                    ? AetherPalette.encryptedEmerald
                    : AetherPalette.alertCoral,
              ),
              const Spacer(),
              Text(
                '${header.totalBytes} B',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AetherPalette.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _KvMono('MSG', '0x${header.messageId.toRadixString(16).padLeft(8, '0')}'),
              _KvMono('CHUNK', '${header.chunkIndex + 1}/${header.chunkTotal}'),
              _KvMono('HINT', header.recipientHintHex.toUpperCase()),
              _KvMono('TTL/HOP', '${header.ttl}/${header.hopCount}'),
              _KvMono('PAYLOAD', '${header.payloadLength} B'),
            ],
          ),
        ],
      ),
    );
  }
}

class _SegmentChip extends StatelessWidget {
  const _SegmentChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _KvMono extends StatelessWidget {
  const _KvMono(this.k, this.v);
  final String k;
  final String v;

  @override
  Widget build(BuildContext context) {
    return RichText(
      text: TextSpan(
        style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
        children: [
          TextSpan(
            text: '$k ',
            style: const TextStyle(color: AetherPalette.textMuted),
          ),
          TextSpan(
            text: v,
            style: const TextStyle(
              color: AetherPalette.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
