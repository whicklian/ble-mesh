import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../mesh_core/crypto/identity.dart';
import '../../../shared/widgets/aether_theme.dart';
import '../../../shared/widgets/identicon_badge.dart';
import '../../../shared/widgets/signal_bars.dart';
import '../domain/contact_entity.dart';
import 'contacts_controller.dart';
import 'qr_scanner_screen.dart';

class ContactsScreen extends StatelessWidget {
  const ContactsScreen({
    super.key,
    required this.identity,
    required this.onOpenChatWithContact,
  });

  final MeshIdentity identity;
  final void Function(ContactEntity contact) onOpenChatWithContact;

  Future<void> _showMyQrSheet(BuildContext context) async {
    final uri = await identity.toContactUri();
    if (!context.mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                IdenticonBadge(hintHex: identity.hintHex, size: 42, verified: true),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        identity.callsign,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                      Text(
                        'Hint: ${identity.hintHex.toUpperCase()} · ${identity.safetyFingerprint()}',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: AetherPalette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: QrImageView(
                data: uri,
                version: QrVersions.auto,
                size: 210,
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: uri));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Signed blemesh://v1 contact URI copied')),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy Signed Contact URI'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openScanner(BuildContext context) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (result != null && context.mounted) {
      await context.read<ContactsController>().importQrUri(result);
    }
  }

  Future<void> _showDirectoryLookupDialog(BuildContext context) async {
    final result = await showDialog<({String hint, String alias})>(
      context: context,
      builder: (_) => const _DirectoryLookupDialog(),
    );
    if (result == null || !context.mounted) return;
    await context.read<ContactsController>().lookupDirectoryHint(
          result.hint,
          result.alias,
        );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<ContactsController>();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                IdenticonBadge(hintHex: identity.hintHex, size: 50, verified: true),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        identity.callsign,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'HINT ${identity.hintHex.toUpperCase()}',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: AetherPalette.signalCyan,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        identity.safetyFingerprint(),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: AetherPalette.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _showMyQrSheet(context),
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: const Text('My QR'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _openScanner(context),
                icon: const Icon(Icons.qr_code_scanner_rounded),
                label: const Text('Scan / Paste QR'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _showDirectoryLookupDialog(context),
                icon: const Icon(Icons.manage_search_rounded),
                label: const Text('Hint Lookup'),
              ),
            ),
          ],
        ),
        if (ctrl.statusMessage != null) ...[
          const SizedBox(height: 10),
          StatusPill(
            label: ctrl.statusMessage!,
            color: AetherPalette.encryptedEmerald,
            icon: Icons.check_circle_outline,
          ),
        ],
        if (ctrl.errorMessage != null) ...[
          const SizedBox(height: 10),
          StatusPill(
            label: ctrl.errorMessage!,
            color: AetherPalette.alertCoral,
            icon: Icons.error_outline,
          ),
        ],
        const SizedBox(height: 16),
        Text(
          'VERIFIED CONTACTS (${ctrl.contacts.length})',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            color: AetherPalette.textMuted,
          ),
        ),
        const SizedBox(height: 8),
        if (ctrl.contacts.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Icon(Icons.people_outline_rounded, size: 36, color: AetherPalette.textMuted),
                  const SizedBox(height: 10),
                  const Text(
                    'No encrypted contacts yet. Exchange QR codes offline or resolve a 4-byte hint via the directory.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AetherPalette.textMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
          )
        else
          ...ctrl.contacts.map(
            (contact) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: IdenticonBadge(
                    hintHex: contact.hintHex,
                    verified: contact.verified,
                  ),
                  title: Text(
                    contact.alias,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Hint ${contact.hintHex.toUpperCase()} · ${contact.verified ? 'Ed25519 QR Verified' : 'Directory / Unverified'}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: AetherPalette.textMuted,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Open E2EE DM',
                        icon: const Icon(Icons.lock_outline_rounded, color: AetherPalette.encryptedEmerald),
                        onPressed: () => onOpenChatWithContact(contact),
                      ),
                      IconButton(
                        tooltip: 'Remove contact',
                        icon: const Icon(Icons.delete_outline_rounded, color: AetherPalette.textMuted),
                        onPressed: () => ctrl.deleteContact(contact.hintHex),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _DirectoryLookupDialog extends StatefulWidget {
  const _DirectoryLookupDialog();

  @override
  State<_DirectoryLookupDialog> createState() => _DirectoryLookupDialogState();
}

class _DirectoryLookupDialogState extends State<_DirectoryLookupDialog> {
  final TextEditingController _hintCtrl = TextEditingController();
  final TextEditingController _aliasCtrl = TextEditingController();

  @override
  void dispose() {
    _hintCtrl.dispose();
    _aliasCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Lookup by 4-Byte Hint'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Resolves a 32-byte X25519 public key from the optional backend directory using only a 4-byte SHA-256 hint.',
            style: TextStyle(fontSize: 12, color: AetherPalette.textMuted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _hintCtrl,
            style: const TextStyle(fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: '4-Byte Hint (8 hex chars)',
              hintText: 'b7c8f753',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _aliasCtrl,
            decoration: const InputDecoration(
              labelText: 'Contact Alias',
              hintText: 'BRAVO-02',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            (hint: _hintCtrl.text, alias: _aliasCtrl.text),
          ),
          child: const Text('Resolve'),
        ),
      ],
    );
  }
}
