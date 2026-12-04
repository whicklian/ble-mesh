import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../mesh_core/framing/generated_protocol.dart';
import '../../../shared/widgets/aether_theme.dart';
import '../../../shared/widgets/signal_bars.dart';
import 'chat_controller.dart';

class ChatPeerTarget {
  const ChatPeerTarget({
    required this.hintHex,
    required this.alias,
    this.x25519PublicKey,
  });

  final String hintHex;
  final String alias;
  final Uint8List? x25519PublicKey;
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.peers,
  });

  final List<ChatPeerTarget> peers;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _msgCtrl = TextEditingController();

  @override
  void dispose() {
    _msgCtrl.dispose();
    super.dispose();
  }

  Future<void> _send(ChatController ctrl) async {
    final text = _msgCtrl.text;
    if (text.trim().isEmpty) return;
    _msgCtrl.clear();

    if (ctrl.isBroadcastChannel) {
      await ctrl.sendBroadcast(text);
    } else {
      final peer = widget.peers
          .where((p) => p.hintHex.toLowerCase() == ctrl.activePeerHintHex.toLowerCase())
          .firstOrNull;
      if (peer?.x25519PublicKey != null) {
        await ctrl.sendDirectMessage(
          plaintext: text,
          recipientPublicKey: peer!.x25519PublicKey!,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<ChatController>();
    final messages = ctrl.activeThreadMessages;
    final activePeer = widget.peers
        .where((p) => p.hintHex.toLowerCase() == ctrl.activePeerHintHex.toLowerCase())
        .firstOrNull;

    return Column(
      children: [
        // Channel selector strip
        SizedBox(
          height: 54,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: ctrl.isBroadcastChannel,
                  onSelected: (_) => ctrl.selectThread(ProtocolConstants.broadcastHintHex),
                  avatar: const Icon(Icons.cell_tower_rounded, size: 16),
                  label: const Text('Mesh Broadcast'),
                ),
              ),
              ...widget.peers.map((peer) {
                final selected =
                    peer.hintHex.toLowerCase() == ctrl.activePeerHintHex.toLowerCase();
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    selected: selected,
                    onSelected: (_) => ctrl.selectThread(peer.hintHex),
                    avatar: const Icon(
                      Icons.lock_rounded,
                      size: 15,
                      color: AetherPalette.encryptedEmerald,
                    ),
                    label: Text(peer.alias),
                  ),
                );
              }),
              ActionChip(
                avatar: const Icon(
                  Icons.sensors_rounded,
                  size: 16,
                  color: AetherPalette.phosphorAmber,
                ),
                label: const Text('Ping HELLO (16B)'),
                onPressed: ctrl.triggerQuickHelloBeacon,
              ),
            ],
          ),
        ),
        if (ctrl.statusNotice != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            child: StatusPill(
              label: ctrl.statusNotice!,
              color: AetherPalette.phosphorAmber,
              icon: Icons.sensors_rounded,
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Icon(
                ctrl.isBroadcastChannel ? Icons.public_rounded : Icons.verified_user_rounded,
                size: 14,
                color: ctrl.isBroadcastChannel
                    ? AetherPalette.phosphorAmber
                    : AetherPalette.encryptedEmerald,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  ctrl.isBroadcastChannel
                      ? 'Public Mesh Channel · Unencrypted multi-hop BLE broadcast'
                      : 'E2EE Sealed Box to ${activePeer?.alias ?? ctrl.activePeerHintHex.toUpperCase()} · Zero-knowledge relay',
                  style: const TextStyle(fontSize: 11, color: AetherPalette.textMuted),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: messages.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          ctrl.isBroadcastChannel
                              ? Icons.podcasts_rounded
                              : Icons.enhanced_encryption_rounded,
                          size: 44,
                          color: AetherPalette.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          ctrl.isBroadcastChannel
                              ? 'Send a mesh broadcast over BLE advertising (automatically chunked & relayed).'
                              : 'Messages here are sealed with X25519 + XChaCha20-Poly1305 & signed with Ed25519.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AetherPalette.textMuted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(14),
                  itemCount: messages.length,
                  itemBuilder: (context, idx) {
                    final m = messages[idx];
                    return Align(
                      alignment:
                          m.isOutbound ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 340),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: m.isOutbound
                              ? AetherPalette.signalCyan.withValues(alpha: 0.14)
                              : AetherPalette.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: m.encrypted
                                ? AetherPalette.encryptedEmerald.withValues(alpha: 0.45)
                                : AetherPalette.borderSubtle,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(m.body, style: const TextStyle(fontSize: 14)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                Text(
                                  m.encrypted ? 'E2EE' : 'CLEAR',
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: m.encrypted
                                        ? AetherPalette.encryptedEmerald
                                        : AetherPalette.phosphorAmber,
                                  ),
                                ),
                                Text(
                                  '${m.chunkTotal} frame${m.chunkTotal == 1 ? '' : 's'}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10,
                                    color: AetherPalette.textMuted,
                                  ),
                                ),
                                Text(
                                  'HOP ${m.hopCount}',
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10,
                                    color: AetherPalette.textMuted,
                                  ),
                                ),
                                Text(
                                  m.status.toUpperCase(),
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
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _msgCtrl,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(ctrl),
                    decoration: InputDecoration(
                      hintText: ctrl.isBroadcastChannel
                          ? 'Broadcast to nearby BLE mesh...'
                          : 'Encrypted message to ${activePeer?.alias ?? 'peer'}...',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: ctrl.isSending ? null : () => _send(ctrl),
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
