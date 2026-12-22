import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';

/// A message to show as is, e.g. "That password isn't right."
class AccountFailure implements Exception {
  const AccountFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

final accountServiceProvider = Provider<AccountService>((ref) => AccountService(ref));

class AccountService {
  AccountService(this._ref);

  final Ref _ref;

  FirebaseAuth get _auth => _ref.read(firebaseAuthProvider);

  User get _user {
    final u = _auth.currentUser;
    if (u == null) throw const AccountFailure('Please sign in again.');
    return u;
  }

  /// Checks the password again. Firebase asks for this before changing the
  /// password, and the app asks before deleting an account.
  Future<void> _confirm(String password) async {
    final user = _user;
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: user.email ?? '', password: password),
      );
    } on FirebaseAuthException catch (e) {
      throw AccountFailure(switch (e.code) {
        'wrong-password' || 'invalid-credential' || 'invalid-login-credentials' =>
          "That password isn't right.",
        'too-many-requests' => 'Too many tries. Wait a few minutes and try again.',
        'network-request-failed' => "Couldn't reach the server. Check your connection.",
        _ => e.message ?? 'Something went wrong. Please try again.',
      });
    }
  }

  Future<void> changePassword({required String current, required String next}) async {
    await _confirm(current);
    try {
      await _user.updatePassword(next);
    } on FirebaseAuthException catch (e) {
      throw AccountFailure(e.code == 'weak-password'
          ? 'Choose a longer password (at least 8 characters).'
          : e.message ?? 'Something went wrong. Please try again.');
    }
  }

  /// Deletes the account and its data on the server, then signs out here.
  Future<void> deleteAccount(String password) async {
    await _confirm(password);
    try {
      await _ref.read(functionsProvider).httpsCallable(
            'deleteAccount',
            options: HttpsCallableOptions(timeout: const Duration(minutes: 5)),
          ).call<Object?>();
    } on FirebaseFunctionsException catch (e) {
      throw AccountFailure(e.code == 'unavailable'
          ? "Couldn't reach the server. Check your connection and try again."
          : "Couldn't delete the account. Please try again.");
    }
    await _auth.signOut();
  }

  Future<void> resendVerification() => _user.sendEmailVerification();

  /// True once the person has tapped the link in the verification email.
  Future<bool> checkVerified() async {
    await _user.reload();
    return _auth.currentUser?.emailVerified ?? false;
  }
}
