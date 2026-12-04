import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/utils/logger.dart';
import '../../../mesh_core/crypto/identity.dart';
import '../../../mesh_core/routing/scheduler.dart';
import '../../../shared/widgets/aether_theme.dart';
import '../../../shared/widgets/signal_bars.dart';
import 'settings_controller.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.identity,
    required this.logger,
    required this.onDutyProfileChanged,
    required this.onForegroundServiceChanged,
    required this.onWipeIdentity,
  });

  final MeshIdentity identity;
  final AppLogger logger;
  final Future<void> Function(DutyCycleProfile profile) onDutyProfileChanged;
  final Future<void> Function(bool enabled) onForegroundServiceChanged;
  final Future<void> Function() onWipeIdentity;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _urlCtrl;

  @override
  void initState() {
    super.initState();
    _urlCtrl = TextEditingController(
      text: context.read<SettingsController>().settings.backendUrl,
    );
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<SettingsController>();
    final s = ctrl.settings;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Battery & Duty-Cycle Profile
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'BATTERY & BLE DUTY-CYCLE MODE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: AetherPalette.signalCyan,
                  ),
                ),
                const SizedBox(height: 10),
                ...DutyCycleProfile.values.map((profile) {
                  final selected = s.dutyProfile == profile;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        await ctrl.updateDutyProfile(profile);
                        await widget.onDutyProfileChanged(profile);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: selected
                              ? AetherPalette.signalCyan.withValues(alpha: 0.12)
                              : AetherPalette.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? AetherPalette.signalCyan
                                : AetherPalette.borderSubtle,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  selected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  size: 18,
                                  color: selected
                                      ? AetherPalette.signalCyan
                                      : AetherPalette.textMuted,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    profile.label,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Text(
                                  '~${profile.estimatedDrainMa} mA',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    color: AetherPalette.phosphorAmber,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                              value: profile.dutyRatio,
                              minHeight: 5,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Scan ${profile.scanWindowMs}ms / ${profile.scanIntervalMs}ms · Adv ${profile.advIntervalMs}ms',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 10,
                                color: AetherPalette.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: s.adaptiveBatteryEnabled,
                  onChanged: ctrl.setAdaptiveBattery,
                  title: const Text('Adaptive Low-Battery Throttling'),
                  subtitle: const Text(
                    'Automatically steps down to Stealth mode below 15% charge',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: s.foregroundServiceEnabled,
                  onChanged: (v) async {
                    await ctrl.setForegroundService(v);
                    await widget.onForegroundServiceChanged(v);
                  },
                  title: const Text('Android Foreground Relay Service'),
                  subtitle: const Text(
                    'Keeps BLE advertising & scanning active while screen is off',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: s.daylightHighContrast,
                  onChanged: ctrl.setDaylightHighContrast,
                  title: const Text('Daylight High-Contrast Theme'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Optional Backend Gateway & Zero-Knowledge Directory
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'OPTIONAL BACKEND GATEWAY & DIRECTORY',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: AetherPalette.phosphorAmber,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'BLE phone-to-phone mesh runs completely offline. Connect an optional Node.js gateway to publish your 4-byte hint + public key or check server p99 health.',
                  style: TextStyle(fontSize: 12, color: AetherPalette.textMuted),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _urlCtrl,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Gateway URL',
                    hintText: 'http://127.0.0.1:3000',
                  ),
                  onChanged: ctrl.setBackendUrl,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: ctrl.isCheckingHealth ? null : ctrl.checkGatewayHealth,
                        icon: const Icon(Icons.health_and_safety_outlined, size: 18),
                        label: const Text('Ping /health'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => ctrl.registerIdentityInDirectory(
                          publicKeyHex: widget.identity.x25519PublicKeyHex,
                          hintHex: widget.identity.hintHex,
                        ),
                        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                        label: const Text('Publish Hint'),
                      ),
                    ),
                  ],
                ),
                if (ctrl.gatewayHealth != null) ...[
                  const SizedBox(height: 10),
                  StatusPill(
                    label: ctrl.gatewayHealth!.reachable
                        ? 'Gateway ${ctrl.gatewayHealth!.status.toUpperCase()} · DB: ${ctrl.gatewayHealth!.database} · p99 ${ctrl.gatewayHealth!.p99Ms} ms'
                        : 'Gateway Offline (BLE mesh unaffected)',
                    color: ctrl.gatewayHealth!.reachable
                        ? AetherPalette.encryptedEmerald
                        : AetherPalette.phosphorAmber,
                  ),
                ],
                if (ctrl.directorySyncStatus != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    ctrl.directorySyncStatus!,
                    style: const TextStyle(fontSize: 12, color: AetherPalette.signalCyan),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // Diagnostic Log
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'DIAGNOSTIC TELEMETRY LOG',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                        color: AetherPalette.textMuted,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: widget.logger.clear,
                      child: const Text('Clear'),
                    ),
                  ],
                ),
                ValueListenableBuilder<int>(
                  valueListenable: widget.logger.revision,
                  builder: (context, _, __) {
                    final logs = widget.logger.entries.reversed.take(10).toList();
                    if (logs.isEmpty) {
                      return const Text(
                        'No diagnostic events yet.',
                        style: TextStyle(fontSize: 12, color: AetherPalette.textMuted),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: logs
                          .map(
                            (e) => Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '[${e.tag}] ${e.message}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: AetherPalette.textMuted,
                                ),
                              ),
                            ),
                          )
                          .toList(growable: false),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AetherPalette.alertCoral,
            side: const BorderSide(color: AetherPalette.alertCoral),
          ),
          onPressed: widget.onWipeIdentity,
          icon: const Icon(Icons.restart_alt_rounded),
          label: const Text('Reset / Rotate Local Node Identity'),
        ),
      ],
    );
  }
}
