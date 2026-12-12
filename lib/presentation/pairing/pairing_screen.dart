import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/entities/space.dart';
import '../../domain/logic/invite_code.dart';
import '../providers.dart';
import '../widgets/async_view.dart';
import 'pairing_controller.dart';

class PairingScreen extends ConsumerStatefulWidget {
  const PairingScreen({super.key});

  @override
  ConsumerState<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends ConsumerState<PairingScreen> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pairingControllerProvider, (_, next) {
      if (next is AsyncError) showError(context, next.error);
    });
    final busy = ref.watch(pairingControllerProvider).isLoading;
    final space = ref.watch(spaceProvider).value;
    final user = ref.watch(currentUserProvider).value;
    final controller = ref.read(pairingControllerProvider.notifier);
    final pending = space != null && space.status == SpaceStatus.pending ? space : null;
    final ended = space?.status == SpaceStatus.ended;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pair with your partner'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => ref.read(authRepositoryProvider).signOut(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Hi ${user?.displayName ?? ''} 👋',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text(
            'Looma connects exactly two people in a private space. '
            'One of you creates a code, the other enters it.',
          ),
          if (ended) ...[
            const SizedBox(height: 12),
            const Card(
              child: ListTile(
                leading: Icon(Icons.info_outline),
                title: Text('Your previous space has ended.'),
                subtitle: Text('Create a new code or join your partner again.'),
              ),
            ),
          ],
          const SizedBox(height: 24),
          _InviteCard(
            pending: pending,
            busy: busy,
            onCreate: controller.createInvite,
            onCancel: pending == null ? null : () => controller.cancelInvite(pending.id),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Have a code?', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _code,
                    keyboardType: TextInputType.number,
                    maxLength: InviteCode.length,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 28, letterSpacing: 8),
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(hintText: '000000', counterText: ''),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: busy ? null : () => controller.join(_code.text),
                    icon: const Icon(Icons.link),
                    label: const Text('Join space'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InviteCard extends StatelessWidget {
  const _InviteCard({
    required this.pending,
    required this.busy,
    required this.onCreate,
    required this.onCancel,
  });

  final Space? pending;
  final bool busy;
  final VoidCallback onCreate;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = pending?.inviteCode;
    final expires = pending?.inviteExpiresAt;
    final expired = expires != null && expires.isBefore(DateTime.now());

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Invite your partner', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            if (code == null)
              FilledButton.tonalIcon(
                onPressed: busy ? null : onCreate,
                icon: const Icon(Icons.add),
                label: const Text('Create a 6-digit code'),
              )
            else ...[
              SelectableText(
                '${code.substring(0, 3)} ${code.substring(3)}',
                textAlign: TextAlign.center,
                style: theme.textTheme.displaySmall?.copyWith(
                  letterSpacing: 6,
                  fontWeight: FontWeight.bold,
                  color: expired ? theme.disabledColor : theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                expired
                    ? 'This code expired. Create a new one.'
                    : 'Single use · expires ${_formatExpiry(expires)}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              const Text('Waiting for your partner to join…', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context)
                          .showSnackBar(const SnackBar(content: Text('Code copied')));
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : onCreate,
                    icon: const Icon(Icons.refresh),
                    label: const Text('New code'),
                  ),
                  TextButton(onPressed: busy ? null : onCancel, child: const Text('Cancel')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _formatExpiry(DateTime? t) {
    if (t == null) return 'in 24 h';
    final d = t.difference(DateTime.now());
    if (d.inHours >= 1) return 'in ${d.inHours} h';
    return 'in ${d.inMinutes.clamp(1, 59)} min';
  }
}
