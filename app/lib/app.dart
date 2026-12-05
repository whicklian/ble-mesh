import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/di/service_locator.dart';
import 'features/chat/presentation/chat_controller.dart';
import 'features/chat/presentation/chat_screen.dart';
import 'features/contacts/presentation/contacts_controller.dart';
import 'features/contacts/presentation/contacts_screen.dart';
import 'features/mesh/presentation/mesh_controller.dart';
import 'features/mesh/presentation/mesh_screen.dart';
import 'features/onboarding/presentation/onboarding_controller.dart';
import 'features/onboarding/presentation/onboarding_screen.dart';
import 'features/settings/presentation/settings_controller.dart';
import 'features/settings/presentation/settings_screen.dart';
import 'shared/widgets/aether_theme.dart';
import 'shared/widgets/signal_bars.dart';

class AetherMeshApp extends StatelessWidget {
  const AetherMeshApp({super.key, required this.services});
  final ServiceLocator services;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<OnboardingController>.value(
          value: services.onboardingController,
        ),
        ChangeNotifierProvider<ContactsController>.value(
          value: services.contactsController,
        ),
        ChangeNotifierProvider<MeshController>.value(
          value: services.meshController,
        ),
        ChangeNotifierProvider<ChatController>.value(
          value: services.chatController,
        ),
        ChangeNotifierProvider<SettingsController>.value(
          value: services.settingsController,
        ),
      ],
      child: Consumer<SettingsController>(
        builder: (context, settingsCtrl, _) {
          final daylight = settingsCtrl.settings.daylightHighContrast;
          return MaterialApp(
            title: 'AetherMesh',
            debugShowCheckedModeBanner: false,
            theme: daylight ? AetherTheme.daylight() : AetherTheme.obsidian(),
            home: _RootShell(services: services),
          );
        },
      ),
    );
  }
}

class _RootShell extends StatefulWidget {
  const _RootShell({required this.services});
  final ServiceLocator services;

  @override
  State<_RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<_RootShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final onboarding = context.watch<OnboardingController>();
    final mesh = context.watch<MeshController>();
    final contacts = context.watch<ContactsController>();
    final chat = context.watch<ChatController>();

    if (onboarding.isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final identity = onboarding.identity;
    if (identity == null) {
      return OnboardingScreen(
        onCompleted: () async {
          final id = onboarding.identity;
          if (id != null) {
            await mesh.attachIdentity(id);
          }
        },
      );
    }

    final peerTargets = contacts.contacts
        .map(
          (c) => ChatPeerTarget(
            hintHex: c.hintHex,
            alias: c.alias,
            x25519PublicKey: c.x25519PublicKeyBytes,
          ),
        )
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            const Icon(Icons.radar_rounded, color: AetherPalette.signalCyan, size: 22),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  identity.callsign,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                Text(
                  'HINT ${identity.hintHex.toUpperCase()}',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    color: AetherPalette.signalCyan,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: StatusPill(
              label: mesh.telemetry.scanning ? 'RX ACTIVE' : 'STANDBY',
              color: mesh.telemetry.scanning
                  ? AetherPalette.encryptedEmerald
                  : AetherPalette.textMuted,
              icon: Icons.bluetooth_searching_rounded,
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          ChatScreen(peers: peerTargets),
          ContactsScreen(
            identity: identity,
            onOpenChatWithContact: (contact) {
              chat.selectThread(contact.hintHex);
              setState(() => _tabIndex = 0);
            },
          ),
          TickerMode(
            enabled: _tabIndex == 2,
            child: MeshScreen(identity: identity),
          ),
          SettingsScreen(
            identity: identity,
            logger: widget.services.logger,
            onDutyProfileChanged: mesh.setDutyProfile,
            onForegroundServiceChanged: (enabled) async {
              await mesh.setForegroundService(enabled);
              if (enabled && !mesh.telemetry.foregroundActive) {
                await widget.services.settingsController.setForegroundService(false);
              }
            },
            onWipeIdentity: () async {
              await mesh.detach();
              await onboarding.wipeIdentity();
              setState(() => _tabIndex = 0);
            },
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.forum_outlined),
            selectedIcon: Icon(Icons.forum_rounded),
            label: 'Comms',
          ),
          NavigationDestination(
            icon: Icon(Icons.qr_code_2_outlined),
            selectedIcon: Icon(Icons.qr_code_2_rounded),
            label: 'Contacts',
          ),
          NavigationDestination(
            icon: Icon(Icons.radar_outlined),
            selectedIcon: Icon(Icons.radar_rounded),
            label: 'Mesh Lab',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: 'Radio',
          ),
        ],
      ),
    );
  }
}
