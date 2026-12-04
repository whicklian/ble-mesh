import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/widgets/aether_theme.dart';
import '../../../shared/widgets/signal_bars.dart';
import 'onboarding_controller.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.onCompleted,
  });

  final Future<void> Function() onCompleted;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _callsignCtrl = TextEditingController(text: 'RANGER-01');
  final TextEditingController _seedCtrl = TextEditingController();
  bool _showSeedRestore = false;
  bool _publishToDirectory = false;

  @override
  void dispose() {
    _callsignCtrl.dispose();
    _seedCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ctrl = context.read<OnboardingController>();
    final ok = await ctrl.createIdentity(
      callsign: _callsignCtrl.text,
      masterSeedHex: _showSeedRestore ? _seedCtrl.text : null,
      publishToDirectory: _publishToDirectory,
    );
    if (ok && mounted) {
      await widget.onCompleted();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<OnboardingController>();

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AetherPalette.signalCyan.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AetherPalette.signalCyan.withValues(alpha: 0.4)),
                      ),
                      child: const Icon(
                        Icons.radar_rounded,
                        color: AetherPalette.signalCyan,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AETHERMESH',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.4,
                            ),
                          ),
                          Text(
                            'Zero-Knowledge Offline BLE Advertising Mesh',
                            style: TextStyle(
                              fontSize: 12,
                              color: AetherPalette.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                const Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusPill(
                      label: '0xFFFF / 0xA1 Protocol',
                      color: AetherPalette.signalCyan,
                      icon: Icons.bluetooth_searching_rounded,
                    ),
                    StatusPill(
                      label: 'X25519 + XChaCha20',
                      color: AetherPalette.encryptedEmerald,
                      icon: Icons.lock_outline_rounded,
                    ),
                    StatusPill(
                      label: 'No Internet Required',
                      color: AetherPalette.phosphorAmber,
                      icon: Icons.wifi_off_rounded,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'INITIALIZE NODE IDENTITY',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                            color: AetherPalette.signalCyan,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Generates local Ed25519 signing and X25519 encryption keypairs plus a 4-byte SHA-256 routing hint. Private keys never leave your device.',
                          style: TextStyle(fontSize: 13, color: AetherPalette.textMuted),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _callsignCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Node Callsign',
                            hintText: 'e.g. ALPHA-01',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _showSeedRestore,
                          onChanged: (v) => setState(() => _showSeedRestore = v),
                          title: const Text('Restore from 32-byte Master Seed', style: TextStyle(fontSize: 14)),
                          subtitle: const Text(
                            'Optional 64-hex seed backup',
                            style: TextStyle(fontSize: 12, color: AetherPalette.textMuted),
                          ),
                        ),
                        if (_showSeedRestore) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: _seedCtrl,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                            decoration: const InputDecoration(
                              labelText: 'Master Seed (64 hex chars)',
                              hintText: '1111...1111',
                            ),
                          ),
                        ],
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _publishToDirectory,
                          onChanged: (v) => setState(() => _publishToDirectory = v),
                          title: const Text('Publish Hint to Optional Directory', style: TextStyle(fontSize: 14)),
                          subtitle: const Text(
                            'Stores only (4B hint, 32B public key) when gateway is reachable',
                            style: TextStyle(fontSize: 12, color: AetherPalette.textMuted),
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: ctrl.grantPermissions,
                          icon: Icon(
                            ctrl.permissionsGranted ? Icons.check_circle_outline : Icons.bluetooth_rounded,
                            color: ctrl.permissionsGranted
                                ? AetherPalette.encryptedEmerald
                                : AetherPalette.signalCyan,
                          ),
                          label: Text(
                            ctrl.permissionsGranted
                                ? 'BLE Permissions Ready'
                                : 'Grant Bluetooth Scan / Advertise Permissions',
                          ),
                        ),
                        if (ctrl.errorMessage != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            ctrl.errorMessage!,
                            style: const TextStyle(color: AetherPalette.alertCoral, fontSize: 12),
                          ),
                        ],
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: FilledButton.icon(
                            onPressed: ctrl.isLoading ? null : _submit,
                            icon: ctrl.isLoading
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.bolt_rounded),
                            label: const Text(
                              'Generate Keys & Launch Radio',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
