import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/household/domain/household.dart';
import 'firebase_providers.dart';

/// Who is signed in and which household's data the app shows.
class Session {
  const Session({required this.user, required this.household});

  final AppUser user;
  final Household household;

  String get uid => user.uid;
  String get householdId => household.id;

  String nameOf(String? uid) =>
      uid == null ? '' : (household.memberNames[uid] ?? '');
}

final sessionRepositoryProvider = Provider<SessionRepository>(
  (ref) => SessionRepository(ref.watch(firestoreProvider)),
);

/// The current session, or null when signed out. Every data provider builds
/// on this, so signing out or switching household reloads everything.
final sessionProvider = FutureProvider<Session?>((ref) async {
  final user = await ref.watch(authStateProvider.future);
  if (user == null) return null;
  return ref.watch(sessionRepositoryProvider).ensure(user);
});

class SessionRepository {
  SessionRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) =>
      _db.collection('users').doc(uid);

  DocumentReference<Map<String, dynamic>> _householdDoc(String id) =>
      _db.collection('households').doc(id);

  /// Loads the user's profile and household, creating both the first time
  /// someone signs in. Migrated accounts already have them.
  Future<Session> ensure(User user) async {
    final name = _displayName(user);
    final userSnap = await _userDoc(user.uid).get();
    final existing = userSnap.exists
        ? AppUser.fromJson(user.uid, userSnap.data()!)
        : null;

    final householdId = existing?.householdId;
    if (existing != null && householdId != null) {
      final household = await _tryLoadHousehold(householdId, user.uid);
      if (household != null) {
        return _syncName(existing, household, user);
      }
    }

    // First sign-in (or the household is gone): make a household of one.
    // Its id is the user's uid, so two sign-ins racing each other write the
    // same document instead of creating two households.
    final household = Household(
      id: user.uid,
      name: 'Our kitchen',
      ownerUid: user.uid,
      memberUids: [user.uid],
      memberNames: {user.uid: name},
    );
    final appUser = AppUser(
      uid: user.uid,
      displayName: name,
      email: user.email ?? '',
      householdId: household.id,
      metric: existing?.metric ?? false,
    );

    final batch = _db.batch()
      ..set(_householdDoc(household.id), {
        ...household.toJson(),
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(_userDoc(user.uid), appUser.toJson(), SetOptions(merge: true));
    await batch.commit();
    return Session(user: appUser, household: household);
  }

  /// Saves a new display name to the profile and the household's member list.
  Future<void> rename(Session session, String name) async {
    final batch = _db.batch()
      ..set(_userDoc(session.uid), {'displayName': name},
          SetOptions(merge: true))
      ..update(_householdDoc(session.householdId),
          {'memberNames.${session.uid}': name});
    await batch.commit();
  }

  /// Marks a food as something the household always has (salt, oil...).
  Future<void> setStaple(String householdId, String foodKey, bool staple) =>
      _householdDoc(householdId).update({
        'staples': staple
            ? FieldValue.arrayUnion([foodKey])
            : FieldValue.arrayRemove([foodKey]),
      });

  /// Remembers which aisle a food goes in, for the next list.
  Future<void> setAisleOverride(String householdId, String foodKey, String aisle) =>
      _householdDoc(householdId).update({
        FieldPath(['aisleOverrides', foodKey]): aisle,
      });

  /// Turns planner meal slots on or off for the whole household.
  Future<void> setMealTypes(String householdId, List<String> mealTypes) =>
      _householdDoc(householdId).update({'mealTypes': mealTypes});

  /// [day] is DateTime.monday (1) or DateTime.sunday (7).
  Future<void> setWeekStartsOn(String householdId, int day) =>
      _householdDoc(householdId).update({'weekStartsOn': day});

  Future<Household?> _tryLoadHousehold(String id, String uid) async {
    try {
      final snap = await _householdDoc(id).get();
      if (!snap.exists) return null;
      final household = Household.fromJson(snap.id, snap.data()!);
      return household.memberUids.contains(uid) ? household : null;
    } on FirebaseException catch (e) {
      // Not a member any more: the rules refuse the read.
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  /// Picks up a name set after the account was created (sign-up sets the
  /// display name a moment after the account exists).
  Future<Session> _syncName(
    AppUser existing,
    Household household,
    User user,
  ) async {
    final authName = user.displayName?.trim() ?? '';
    final needsUpdate = authName.isNotEmpty &&
        (existing.displayName != authName ||
            household.memberNames[user.uid] != authName);
    if (!needsUpdate) {
      return Session(user: existing, household: household);
    }
    final session = Session(user: existing, household: household);
    await rename(session, authName);
    return Session(
      user: AppUser(
        uid: existing.uid,
        displayName: authName,
        email: existing.email,
        householdId: existing.householdId,
        handle: existing.handle,
        metric: existing.metric,
        schemaVersion: existing.schemaVersion,
        migratedAt: existing.migratedAt,
      ),
      household: Household(
        id: household.id,
        name: household.name,
        ownerUid: household.ownerUid,
        memberUids: household.memberUids,
        memberNames: {...household.memberNames, user.uid: authName},
        weekStartsOn: household.weekStartsOn,
        mealTypes: household.mealTypes,
        staples: household.staples,
        aisleOverrides: household.aisleOverrides,
        createdAt: household.createdAt,
      ),
    );
  }

  static String _displayName(User user) {
    final name = user.displayName?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final email = user.email ?? '';
    return email.contains('@') ? email.split('@').first : 'Me';
  }
}
