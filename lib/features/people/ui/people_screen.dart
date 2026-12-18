import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/widgets/common.dart';

class PeopleScreen extends ConsumerWidget {
  const PeopleScreen({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('Sign out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok ?? false) await ref.read(firebaseAuthProvider).signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuild on sign-in changes; read the user straight from Firebase.
    ref.watch(authStateProvider);
    final user = ref.watch(firebaseAuthProvider).currentUser;
    final theme = Theme.of(context);
    return TabPage(
      title: 'People',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const SectionLabel('Account'),
          AppCard(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(
                  _initial(user?.displayName ?? user?.email),
                  style: TextStyle(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              title: Text(user?.displayName?.isNotEmpty == true
                  ? user!.displayName!
                  : 'Signed in'),
              subtitle: Text(user?.email ?? ''),
            ),
          ),
          const SizedBox(height: 20),
          const SectionLabel('Household and friends'),
          const AppCard(
            padding: EdgeInsets.all(16),
            child: Text(
              'Coming soon: invite your household to share recipes, the plan '
              'and the shopping list, and send recipes to friends.',
            ),
          ),
          const SizedBox(height: 24),
          OutlinedButton(
            onPressed: () => _signOut(context, ref),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
  }

  static String _initial(String? name) =>
      (name == null || name.isEmpty) ? '?' : name.characters.first.toUpperCase();
}
