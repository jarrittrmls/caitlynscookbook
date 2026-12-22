import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/dates.dart';
import '../../../core/firebase_providers.dart';
import '../../../core/session.dart';
import '../../../core/widgets/common.dart';
import '../../auth/data/account_service.dart';
import '../../household/data/household_service.dart';
import '../../recipes/data/recipes_providers.dart';

class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  var _busy = false;
  late bool _verified = ref.read(firebaseAuthProvider).currentUser?.emailVerified ?? true;

  HouseholdService get _service => ref.read(householdServiceProvider);

  /// Runs a household change, then reloads everything for the new household.
  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    try {
      final message = await action();
      ref.invalidate(sessionProvider);
      if (mounted && message != null) showMessage(context, message);
    } catch (e) {
      if (mounted) {
        showMessage(context, e is HouseholdFailure ? e.message : friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _signOut() async {
    if (await _confirm('Sign out?', 'You can sign back in any time.', 'Sign out')) {
      await ref.read(firebaseAuthProvider).signOut();
    }
  }

  Future<void> _resendVerification() async {
    try {
      await ref.read(accountServiceProvider).resendVerification();
      if (mounted) showMessage(context, 'Sent. Check your inbox (and spam folder).');
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  Future<void> _checkVerified() async {
    final ok = await ref.read(accountServiceProvider).checkVerified();
    if (!mounted) return;
    setState(() => _verified = ok);
    showMessage(context, ok ? 'Email verified. Thanks!' : "Not verified yet. Tap the link in the email first.");
  }

  Future<void> _changePassword() async {
    final done = await showDialog<bool>(
      context: context,
      builder: (ctx) => const _ChangePasswordDialog(),
    );
    if ((done ?? false) && mounted) showMessage(context, 'Password changed.');
  }

  Future<void> _deleteAccount(Session session) async {
    final alone = session.household.memberUids.length == 1;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _DeleteAccountDialog(
        consequences: alone
            ? 'This deletes your account, your recipes and photos, your plan, '
                'your shopping list and any links you shared. It can\'t be undone.'
            : 'This deletes your account and any links you shared, and takes you '
                'out of ${session.household.name}. Its recipes, plan and list stay '
                'with the others. It can\'t be undone.',
      ),
    );
    // On success the account is gone and the app is back at sign-in.
  }

  Future<void> _invite(Session session) async {
    setState(() => _busy = true);
    try {
      final invite = await _service.createInvite();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => _InviteDialog(invite: invite, householdName: session.household.name),
      );
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join(Session session) async {
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => const _JoinDialog(),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;

    final alone = session.household.memberUids.length == 1;
    final recipes = ref.read(recipesProvider);
    final count = recipes.hasValue ? recipes.requireValue.length : 0;
    final ok = await _confirm(
      'Join a household?',
      alone
          ? 'Your ${count == 1 ? 'recipe comes' : '$count recipes come'} with you. '
              "Your plan and shopping list don't, and are deleted."
          : "You'll leave ${session.household.name}. Its recipes, plan and list "
              'stay with the others.',
      'Join',
    );
    if (!ok) return;
    await _run(() async {
      final r = await _service.join(code);
      final moved = r.recipesMoved == 0
          ? ''
          : ' ${r.recipesMoved} recipe${r.recipesMoved == 1 ? '' : 's'} came with you.';
      return 'Welcome to ${r.householdName}.$moved';
    });
  }

  Future<void> _leave(Session session) async {
    final ok = await _confirm(
      'Leave ${session.household.name}?',
      'Its recipes, plan and shopping list stay with the others. You start '
          'again with an empty kitchen of your own.',
      'Leave',
    );
    if (!ok) return;
    await _run(() async {
      await _service.leave();
      return 'You left ${session.household.name}.';
    });
  }

  Future<void> _remove(Session session, String uid) async {
    final name = session.nameOf(uid).isEmpty ? 'this person' : session.nameOf(uid);
    final ok = await _confirm(
      'Remove $name?',
      "They won't see this household's recipes, plan or list any more. "
          'They get an empty kitchen of their own.',
      'Remove',
    );
    if (!ok) return;
    await _run(() async {
      await _service.removeMember(uid);
      return 'Removed $name.';
    });
  }

  Future<void> _rename(Session session) async {
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => _TextDialog(
        title: 'Household name',
        initial: session.household.name,
        action: 'Save',
      ),
    );
    if (name == null || name.trim().isEmpty || name.trim() == session.household.name) return;
    await _run(() async {
      await _service.rename(name);
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return TabPage(
      title: 'People',
      onRefresh: () => ref.refresh(sessionProvider.future),
      child: AsyncView<Session?>(
        value: session,
        onRetry: () => ref.invalidate(sessionProvider),
        data: (s) => s == null ? const SizedBox.shrink() : _list(s),
      ),
    );
  }

  Widget _list(Session session) {
    final theme = Theme.of(context);
    final household = session.household;
    final count = household.memberUids.length;
    final isOwner = household.ownerUid == session.uid;
    final muted = theme.colorScheme.onSurfaceVariant;

    return ListView(
      // Always scrollable so pull-to-refresh works on a short list.
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        const SectionLabel('Household'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      household.name,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Rename household',
                    icon: Icon(Icons.edit_outlined, color: muted, size: 20),
                    onPressed: _busy ? null : () => _rename(session),
                  ),
                ],
              ),
              Text(
                count == 1
                    ? 'Just you for now. Invite someone to share recipes, the plan and the list.'
                    : '$count people share recipes, the plan and the list.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
              const SizedBox(height: 8),
              for (final uid in household.memberUids)
                _MemberRow(
                  name: session.nameOf(uid).isEmpty ? 'Member' : session.nameOf(uid),
                  isYou: uid == session.uid,
                  isOwner: uid == household.ownerUid,
                  onRemove: (isOwner && uid != session.uid && !_busy)
                      ? () => _remove(session, uid)
                      : null,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _busy ? null : () => _invite(session),
          icon: const Icon(Icons.person_add_alt_1_outlined),
          label: const Text('Invite someone'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy ? null : () => _join(session),
          child: const Text('Join another household'),
        ),
        if (count > 1)
          TextButton(
            onPressed: _busy ? null : () => _leave(session),
            child: const Text('Leave this household'),
          ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Center(child: CircularProgressIndicator()),
          ),
        const SizedBox(height: 20),
        const SectionLabel('Account'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(session.user.displayName),
                subtitle: Text(session.user.email),
              ),
              if (!_verified) ...[
                Text(
                  'Please verify your email: tap the link we sent you. It lets '
                  'you reset your password if you ever forget it.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton(onPressed: _resendVerification, child: const Text('Send again')),
                    TextButton(onPressed: _checkVerified, child: const Text("I've verified it")),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: _changePassword, child: const Text('Change password')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _signOut, child: const Text('Sign out')),
        const SizedBox(height: 24),
        TextButton(
          onPressed: _busy ? null : () => _deleteAccount(session),
          style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
          child: const Text('Delete account'),
        ),
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.name,
    required this.isYou,
    required this.isOwner,
    this.onRemove,
  });

  final String name;
  final bool isYou;
  final bool isOwner;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: scheme.primaryContainer,
            child: Text(
              name.characters.first.toUpperCase(),
              style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: isYou ? '$name (you)' : name),
                if (isOwner)
                  TextSpan(
                    text: '  owner',
                    style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                  ),
              ]),
            ),
          ),
          if (onRemove != null)
            PopupMenuButton<String>(
              tooltip: 'Options for $name',
              onSelected: (_) => onRemove!(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'remove', child: Text('Remove from household')),
              ],
            )
          else
            const SizedBox(height: 48),
        ],
      ),
    );
  }
}

class _InviteDialog extends StatelessWidget {
  const _InviteDialog({required this.invite, required this.householdName});

  final HouseholdInvite invite;
  final String householdName;

  String get _message =>
      "Join $householdName in Caitlyn's Cookbook: open the app, go to People, "
      'tap "Join another household" and enter the code ${invite.display}. '
      'It works once, until ${shortDate(invite.expiresAt)}.';

  Future<void> _text(BuildContext context) async {
    final body = Uri.encodeComponent(_message);
    // iOS reads the body after "&", Android after "?".
    final uri = Uri.parse(
      defaultTargetPlatform == TargetPlatform.iOS ? 'sms:&body=$body' : 'sms:?body=$body',
    );
    final opened = await launchUrl(uri);
    if (!opened && context.mounted) await _copy(context);
  }

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _message));
    if (context.mounted) showMessage(context, 'Invite copied. Paste it into a message.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Invite someone'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Send them this code. They enter it under People → Join another household.'),
          const SizedBox(height: 16),
          SelectableText(
            invite.display,
            textAlign: TextAlign.center,
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w900,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Works once, until ${shortDate(invite.expiresAt)}.',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => _copy(context), child: const Text('Copy')),
        TextButton(onPressed: () => _text(context), child: const Text('Text it')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ],
    );
  }
}

class _JoinDialog extends StatefulWidget {
  const _JoinDialog();

  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Join a household'),
      content: TextField(
        controller: _c,
        autofocus: true,
        autocorrect: false,
        textCapitalization: TextCapitalization.characters,
        maxLength: 7,
        decoration: const InputDecoration(hintText: 'Invite code, e.g. ABC 123', counterText: ''),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text('Next')),
      ],
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  String? _error;
  var _saving = false;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_next.text.length < 8) {
      setState(() => _error = 'The new password needs at least 8 characters.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(accountServiceProvider).changePassword(current: _current.text, next: _next.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e is AccountFailure ? e.message : friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Change password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _current,
            obscureText: true,
            autofocus: true,
            autofillHints: const [AutofillHints.password],
            decoration: const InputDecoration(labelText: 'Current password'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _next,
            obscureText: true,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(labelText: 'New password', errorText: _error),
            onSubmitted: (_) => _save(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
      ],
    );
  }
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog({required this.consequences});

  final String consequences;

  @override
  ConsumerState<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _password = TextEditingController();
  String? _error;
  var _deleting = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await ref.read(accountServiceProvider).deleteAccount(_password.text);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _deleting = false;
          _error = e is AccountFailure ? e.message : friendlyError(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      title: const Text('Delete your account?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.consequences),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: 'Your password, to confirm',
              errorText: _error,
            ),
            onSubmitted: (_) => _delete(),
          ),
          if (_deleting) ...[
            const SizedBox(height: 12),
            const Text('Deleting… this can take a minute.'),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _deleting ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _deleting ? null : _delete,
          style: TextButton.styleFrom(foregroundColor: error),
          child: const Text('Delete account'),
        ),
      ],
    );
  }
}

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.initial, required this.action});

  final String title;
  final String initial;
  final String action;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _c,
        autofocus: true,
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(counterText: ''),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, _c.text), child: Text(widget.action)),
      ],
    );
  }
}
