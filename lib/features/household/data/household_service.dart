import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/session.dart';

/// An invite someone can redeem with its code.
class HouseholdInvite {
  const HouseholdInvite({required this.code, required this.expiresAt});

  final String code;
  final DateTime expiresAt;

  /// "ABC 123", easier to read out or type.
  String get display => '${code.substring(0, 3)} ${code.substring(3)}';
}

/// A message to show as is, e.g. "That invite has expired."
class HouseholdFailure implements Exception {
  const HouseholdFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

final householdServiceProvider = Provider<HouseholdService>(
  (ref) => HouseholdService(ref),
);

/// Invites, joining, leaving and removing people. Changing who is in a
/// household goes through Cloud Functions; the rules don't let the app do it.
/// After a join, leave or removal the caller reloads the session.
class HouseholdService {
  HouseholdService(this._ref);

  final Ref _ref;

  static const inviteDays = 7;

  // No 0/O or 1/I, so a code read aloud or squinted at can't be mistaken.
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String newCode([Random? random]) {
    final r = random ?? Random.secure();
    return List.generate(6, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
  }

  Future<Session> _session() async {
    final s = await _ref.read(sessionProvider.future);
    if (s == null) throw StateError('Not signed in');
    return s;
  }

  Future<HouseholdInvite> createInvite() async {
    final session = await _session();
    final db = _ref.read(firestoreProvider);
    final expiresAt = DateTime.now().add(const Duration(days: inviteDays));
    // A code that's already taken counts as an update, which the rules
    // refuse; then try another.
    for (var attempt = 0; attempt < 4; attempt++) {
      final code = newCode();
      try {
        await db.collection('householdInvites').doc(code).set({
          'householdId': session.householdId,
          'householdName': session.household.name,
          'createdBy': session.uid,
          'createdByName': session.user.displayName,
          'createdAt': FieldValue.serverTimestamp(),
          'expiresAt': Timestamp.fromDate(expiresAt),
        });
        return HouseholdInvite(code: code, expiresAt: expiresAt);
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied' || attempt == 3) rethrow;
      }
    }
    throw StateError('unreachable');
  }

  /// Returns the household's name and how many recipes came along.
  Future<({String householdName, int recipesMoved})> join(String code) async {
    final data = await _call('joinHousehold', {'code': code});
    return (
      householdName: (data['householdName'] as String?) ?? 'the household',
      recipesMoved: (data['recipesMoved'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> leave() => _call('leaveHousehold', const {});

  Future<void> removeMember(String uid) => _call('removeMember', {'uid': uid});

  Future<void> rename(String name) async {
    final session = await _session();
    await _ref
        .read(firestoreProvider)
        .collection('households')
        .doc(session.householdId)
        .update({'name': name.trim()});
  }

  Future<Map<String, Object?>> _call(String name, Map<String, Object?> data) async {
    try {
      final result = await _ref
          .read(functionsProvider)
          .httpsCallable(name)
          .call<Map<Object?, Object?>>(data);
      return result.data.map((k, v) => MapEntry(k.toString(), v));
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'unavailable') {
        throw const HouseholdFailure(
          "Couldn't reach the server. Check your connection and try again.",
        );
      }
      if (e.code == 'internal' || e.message == null) {
        throw const HouseholdFailure('Something went wrong. Please try again.');
      }
      throw HouseholdFailure(e.message!);
    }
  }
}
