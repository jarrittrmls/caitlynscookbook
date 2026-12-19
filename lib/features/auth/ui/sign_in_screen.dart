import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/session.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/common.dart';

enum _Mode { signIn, signUp, reset }

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  var _mode = _Mode.signIn;
  var _busy = false;
  var _showPassword = false;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  // Keeps what was typed (so the email carries over to "Forgot password").
  void _switchTo(_Mode mode) => setState(() => _mode = mode);

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final auth = ref.read(firebaseAuthProvider);
    // Kept so the session can be refreshed after this screen has closed.
    final container = ProviderScope.containerOf(context, listen: false);
    final email = _email.text.trim();
    try {
      switch (_mode) {
        case _Mode.signIn:
          await auth.signInWithEmailAndPassword(
            email: email,
            password: _password.text,
          );
        case _Mode.signUp:
          final cred = await auth.createUserWithEmailAndPassword(
            email: email,
            password: _password.text,
          );
          await cred.user?.updateDisplayName(_name.text.trim());
          // The session (profile + household) may already have been created
          // with a placeholder name; reloading it saves the real one.
          container.invalidate(sessionProvider);
          await cred.user?.sendEmailVerification();
        case _Mode.reset:
          await auth.sendPasswordResetEmail(email: email);
          if (!mounted) return;
          showMessage(
            context,
            'If an account exists for $email, a reset link is on its way.',
          );
          _switchTo(_Mode.signIn);
      }
      // A successful sign-in or sign-up is picked up by the router, which
      // moves to the Plan tab by itself.
    } on FirebaseAuthException catch (e) {
      if (mounted) showMessage(context, _authMessage(e.code));
    } catch (_) {
      if (mounted) showMessage(context, 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = switch (_mode) {
      _Mode.signIn => 'Welcome back',
      _Mode.signUp => 'Create your account',
      _Mode.reset => 'Reset your password',
    };
    final action = switch (_mode) {
      _Mode.signIn => 'Sign in',
      _Mode.signUp => 'Create account',
      _Mode.reset => 'Send reset link',
    };

    return Scaffold(
      backgroundColor: AppColors.brown,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                child: Column(
                  children: [
                    Image.asset(
                      'lib/assets/images/cc_icon.png',
                      height: 150,
                      semanticLabel: "Caitlyn's Cookbook logo",
                    ),
                    const SizedBox(height: 8),
                    Text("Caitlyn's Cookbook", style: wordmarkStyle()),
                  ],
                ),
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: SafeArea(
                  top: false,
                  child: Form(
                    key: _form,
                    child: AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          if (_mode == _Mode.reset) ...[
                            const SizedBox(height: 8),
                            Text(
                              "Enter your email and we'll send you a link to choose a new password.",
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          if (_mode == _Mode.signUp) ...[
                            TextFormField(
                              controller: _name,
                              decoration: _field('Your name'),
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.name],
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Please enter your name'
                                  : null,
                            ),
                            const SizedBox(height: 14),
                          ],
                          TextFormField(
                            controller: _email,
                            decoration: _field('Email'),
                            keyboardType: TextInputType.emailAddress,
                            autocorrect: false,
                            textInputAction: _mode == _Mode.reset
                                ? TextInputAction.done
                                : TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                            onFieldSubmitted:
                                _mode == _Mode.reset ? (_) => _submit() : null,
                            validator: _validateEmail,
                          ),
                          if (_mode != _Mode.reset) ...[
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _password,
                              decoration: _field('Password').copyWith(
                                suffixIcon: IconButton(
                                  tooltip: _showPassword
                                      ? 'Hide password'
                                      : 'Show password',
                                  icon: Icon(_showPassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined),
                                  onPressed: () => setState(
                                    () => _showPassword = !_showPassword,
                                  ),
                                ),
                              ),
                              obscureText: !_showPassword,
                              textInputAction: _mode == _Mode.signUp
                                  ? TextInputAction.next
                                  : TextInputAction.done,
                              autofillHints: [
                                _mode == _Mode.signUp
                                    ? AutofillHints.newPassword
                                    : AutofillHints.password,
                              ],
                              onFieldSubmitted: _mode == _Mode.signIn
                                  ? (_) => _submit()
                                  : null,
                              validator: (v) {
                                if (v == null || v.isEmpty) {
                                  return 'Please enter your password';
                                }
                                if (_mode == _Mode.signUp && v.length < 8) {
                                  return 'Use at least 8 characters';
                                }
                                return null;
                              },
                            ),
                          ],
                          if (_mode == _Mode.signUp) ...[
                            const SizedBox(height: 14),
                            TextFormField(
                              controller: _confirm,
                              decoration: _field('Confirm password'),
                              obscureText: !_showPassword,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _submit(),
                              validator: (v) => v != _password.text
                                  ? "Passwords don't match"
                                  : null,
                            ),
                          ],
                          if (_mode == _Mode.signIn)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _switchTo(_Mode.reset),
                                child: const Text('Forgot password?'),
                              ),
                            )
                          else
                            const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _busy ? null : _submit,
                            child: _busy
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  )
                                : Text(action),
                          ),
                          const SizedBox(height: 12),
                          _ModeSwitch(
                            mode: _mode,
                            onSwitch: _busy ? null : _switchTo,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _field(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Theme.of(context).brightness == Brightness.light
            ? Colors.white
            : null,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      );

  String? _validateEmail(String? value) {
    final v = value?.trim() ?? '';
    final ok = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v);
    return ok ? null : 'Please enter a valid email address';
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.mode, required this.onSwitch});

  final _Mode mode;
  final void Function(_Mode)? onSwitch;

  @override
  Widget build(BuildContext context) {
    final (prompt, label, target) = switch (mode) {
      _Mode.signIn => ('New here?', 'Create an account', _Mode.signUp),
      _Mode.signUp => ('Already have an account?', 'Sign in', _Mode.signIn),
      _Mode.reset => ('Remembered it?', 'Back to sign in', _Mode.signIn),
    };
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(prompt),
        TextButton(
          onPressed: onSwitch == null ? null : () => onSwitch!(target),
          child: Text(label),
        ),
      ],
    );
  }
}

String _authMessage(String code) => switch (code) {
      'invalid-email' => "That email address doesn't look right.",
      'user-disabled' => 'This account has been turned off.',
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' =>
        "That email and password don't match an account.",
      'email-already-in-use' =>
        'There is already an account with that email. Try signing in.',
      'weak-password' => 'Choose a longer password (at least 8 characters).',
      'too-many-requests' =>
        'Too many attempts. Wait a few minutes, or reset your password.',
      'network-request-failed' =>
        "Couldn't reach the server. Check your connection.",
      _ => 'Something went wrong. Please try again.',
    };
