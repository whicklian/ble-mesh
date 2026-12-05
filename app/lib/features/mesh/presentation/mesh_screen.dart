import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../mesh_core/crypto/identity.dart';
import '../../../shared/widgets/aether_theme.dart';
import '../../../shared/widgets/hex_frame_inspector.dart';
import '../../../shared/widgets/mesh_radar_painter.dart';
import '../../../shared/widgets/signal_bars.dart';
import 'mesh_controller.dart';

class MeshScreen extends StatelessWidget {
  const MeshScreen({
    super.key,
    required this.identity,
  });

  final MeshIdentity identity;

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<MeshController>();
    final t = ctrl.telemetry;
    final radarPeers = t.recentBeacons
        .map(
          (b) => RadarPeerNode(
            label: b.senderTagHex.substring(0, 6).toUpperCase(),
            hintHex: b.senderTagHex,
            rssi: b.rssi,
            isSimulated: t.capabilities.isSimulated,
            lastSeenMs: b.timestampMs,
          ),
        )
        .toList(growable: false);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Transport status & radio controls
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    StatusPill(
                      label: t.capabilities.isSimulated ? 'RF SANDBOX MODE' : 'HARDWARE BLE',
                      color: t.capabilities.isSimulated
                          ? AetherPalette.phosphorAmber
                          : AetherPalette.encryptedEmerald,
                      icon: t.capabilities.isSimulated
                          ? Icons.hub_rounded
                          : Icons.bluetooth_connected_rounded,
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: t.capabilities.extendedAdvertisingSupported
                          ? 'BLE 5 EXT (${t.capabilities.maxAdvertisingDataLength}B)'
                          : 'LEGACY (${t.capabilities.maxAdvertisingDataLength}B)',
                      color: AetherPalette.signalCyan,
                    ),
                    const Spacer(),
                    Switch.adaptive(
                      value: t.scanning,
                      onChanged: (_) => ctrl.toggleRadio(),
                    ),
                  ],
                ),
                if (!t.capabilities.isSimulated && (!t.hasPermissions || !t.capabilities.bluetoothEnabled)) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!t.hasPermissions)
                        FilledButton.tonalIcon(
                          onPressed: ctrl.requestPermissionsAndStart,
                          icon: const Icon(Icons.security_rounded, size: 16),
                          label: const Text('Grant BLE Permissions'),
                        ),
                      if (!t.capabilities.bluetoothEnabled)
                        FilledButton.icon(
                          onPressed: ctrl.requestEnableBluetooth,
                          icon: const Icon(Icons.bluetooth_rounded, size: 16),
                          label: const Text('Turn On Bluetooth'),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 250, maxWidth: 320),
                    child: MeshRadarView(
                      selfHintHex: identity.hintHex,
                      peers: radarPeers,
                      scanning: t.scanning,
                      pulseTick: ctrl.pulseTick,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: ctrl.sendPhase1HelloBeacon,
                        icon: const Icon(Icons.sensors_rounded, size: 18),
                        label: const Text('Tx 16B HELLO'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => ctrl.setSimulationMode(!ctrl.isSimulated),
                        icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                        label: Text(ctrl.isSimulated ? 'Use Hardware BLE' : 'Use RF Sandbox'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Telemetry metrics grid
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 2.35,
          children: [
            _MetricCard('RELAY QUEUE', '${t.relayQueueDepth} / 256', AetherPalette.signalCyan),
            _MetricCard('SEEN DEDUP CACHE', '${t.seenCacheSize} / 4096', AetherPalette.encryptedEmerald),
            _MetricCard('RELAYED FRAMES', '${t.totalRelayed}', AetherPalette.phosphorAmber),
            _MetricCard('DUPLICATES DROPPED', '${t.totalDuplicatesDropped}', AetherPalette.textPrimary),
          ],
        ),
        const SizedBox(height: 12),

        // Interactive Protocol Verification Lab (Phases 1-4)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'PROTOCOL VERIFICATION LAB',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: AetherPalette.signalCyan,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      label: const Text('Phase 1: 16B HELLO'),
                      onPressed: () => ctrl.runLabScenario('phase1_hello'),
                    ),
                    ActionChip(
                      label: const Text('Phase 2: 500-char 3-Chunk'),
                      onPressed: () => ctrl.runLabScenario('phase2_chunk_500'),
                    ),
                    ActionChip(
                      label: const Text('Phase 3+4: A->B->C Relay'),
                      onPressed: () => ctrl.runLabScenario('phase3_relay_3node'),
                    ),
                    ActionChip(
                      label: const Text('Phase 5: P99 Bench'),
                      onPressed: () => ctrl.runLabScenario('phase5_p99_bench'),
                    ),
                  ],
                ),
                if (ctrl.lastLabOutput != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AetherPalette.bgObsidian.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      ctrl.lastLabOutput!,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: AetherPalette.encryptedEmerald,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Discovered Phase 1 Beacons
        if (t.recentBeacons.isNotEmpty) ...[
          const Text(
            'DISCOVERED RAW BEACONS (0xFFFF / 0xA1)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.1,
              color: AetherPalette.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          ...t.recentBeacons.map(
            (b) => Card(
              child: ListTile(
                dense: true,
                leading: SignalBars(rssi: b.rssi),
                title: Text(
                  '${b.senderTagHex.toUpperCase()} · "${b.payloadText}"',
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  'Seq #${b.sequence} · ${b.rssi} dBm · ${b.sourceLabel}',
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Zero-Knowledge Frame Inspector
        const Text(
          'ZERO-KNOWLEDGE WIRE FRAME INSPECTOR',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: AetherPalette.textMuted,
          ),
        ),
        const SizedBox(height: 6),
        if (t.recentHeaders.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No relayed or scanned v1 frames observed yet. Send a message or run a relay test to inspect header fields and verify zero plaintext leakage.',
                style: TextStyle(color: AetherPalette.textMuted, fontSize: 12),
              ),
            ),
          )
        else
          ...t.recentHeaders.take(8).map(
                (header) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: HexFrameInspector(header: header),
                ),
              ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: AetherPalette.textMuted,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
