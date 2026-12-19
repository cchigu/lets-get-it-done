import 'package:material_ui/material_ui.dart';

import '../data/sync_engine.dart';
import '../logic/labels.dart';
import '../services/cloud.dart';

/// "Just now", "5 min ago", "3:40 PM", "Dec 18".
String syncedLabel(DateTime at, DateTime now) {
  final ago = now.difference(at);
  if (ago.inSeconds < 60) return 'just now';
  if (ago.inMinutes < 60) return '${ago.inMinutes} min ago';
  if (dayLabel(at, now) == 'Today') return 'at ${timeLabel(at)}';
  return dayLabel(at, now);
}

/// Sign in with Google to back up and sync; shows how syncing is going.
class AccountSection extends StatelessWidget {
  const AccountSection({super.key, required this.cloud});
  final Cloud cloud;

  Future<void> _signIn(BuildContext context) async {
    final error = await cloud.signIn();
    if (error != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
            'Your tasks stay on this phone, but changes stop syncing until you sign in again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true) await cloud.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListenableBuilder(
      listenable: cloud,
      builder: (context, _) {
        final user = cloud.user;
        if (user == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: const Text('Back up and sync'),
                subtitle: Text(
                  'Sign in to keep your tasks and lists safe in the cloud and on every phone you use.',
                  style: TextStyle(color: muted),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: cloud.busy ? null : () => _signIn(context),
                    icon: cloud.busy
                        ? const SizedBox.square(
                            dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.login),
                    label: const Text('Sign in with Google'),
                  ),
                ),
              ),
            ],
          );
        }

        final sync = cloud.sync;
        final last = sync.lastSynced;
        final (icon, status) = switch (sync.state) {
          SyncState.syncing => (Icons.sync, 'Syncing…'),
          SyncState.failed => (
              Icons.sync_problem,
              'Couldn\'t sync. It will try again when you\'re back online.'
            ),
          SyncState.upToDate => (
              Icons.cloud_done_outlined,
              last == null ? 'Up to date' : 'Synced ${syncedLabel(last, DateTime.now())}'
            ),
          SyncState.off => (Icons.cloud_off_outlined, 'Not syncing'),
        };
        final photo = user.photoURL;
        return Column(
          children: [
            ListTile(
              leading: CircleAvatar(
                radius: 18,
                backgroundImage: photo == null ? null : NetworkImage(photo),
                child: photo == null ? Text((user.displayName ?? user.email ?? '?')[0]) : null,
              ),
              title: Text(user.displayName ?? user.email ?? 'Signed in'),
              subtitle: user.displayName == null || user.email == null
                  ? null
                  : Text(user.email!, style: TextStyle(color: muted)),
              trailing: TextButton(
                onPressed: cloud.busy ? null : () => _signOut(context),
                child: const Text('Sign out'),
              ),
            ),
            ListTile(
              leading: Icon(icon,
                  color: sync.state == SyncState.failed ? theme.colorScheme.error : null),
              title: Text(status),
              trailing: IconButton(
                tooltip: 'Sync now',
                icon: const Icon(Icons.refresh),
                onPressed: sync.state == SyncState.syncing ? null : sync.pushNow,
              ),
            ),
          ],
        );
      },
    );
  }
}
