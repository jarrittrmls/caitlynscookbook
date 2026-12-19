import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/json.dart';
import '../domain/plan_entry.dart';

/// Reads and writes `households/{hid}/plan`.
class PlanRepository {
  PlanRepository(this._db, this.householdId);

  final FirebaseFirestore _db;
  final String householdId;

  CollectionReference<Json> get _plan =>
      _db.collection('households').doc(householdId).collection('plan');

  String newId() => _plan.doc().id;

  /// Entries from [from] to [to] inclusive, as "YYYY-MM-DD" keys. Date keys
  /// sort as text, so one range query covers the week.
  Future<List<PlanEntry>> fetchRange(String from, String to) async {
    final snap = await _plan
        .where('date', isGreaterThanOrEqualTo: from)
        .where('date', isLessThanOrEqualTo: to)
        .get();
    final list = [for (final d in snap.docs) PlanEntry.fromJson(d.id, d.data())];
    list.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      final bySlot = a.mealType.index.compareTo(b.mealType.index);
      return bySlot != 0 ? bySlot : a.sortOrder.compareTo(b.sortOrder);
    });
    return list;
  }

  Future<void> save(PlanEntry entry) => _plan.doc(entry.id).set(entry.toJson());

  /// Moves a meal to another day or slot (drag and drop).
  Future<void> move(String id, {required String date, required MealType mealType}) =>
      _plan.doc(id).update({'date': date, 'mealType': mealType.name});

  Future<void> delete(String id) => _plan.doc(id).delete();

  /// Copies every entry from one week to another, e.g. "copy last week".
  Future<List<PlanEntry>> copyWeek(
    List<PlanEntry> source, {
    required int dayOffset,
    required String uid,
    required String name,
  }) async {
    final batch = _db.batch();
    final copies = <PlanEntry>[];
    for (final e in source) {
      final day = parseDateKey(e.date).add(Duration(days: dayOffset));
      final copy = PlanEntry(
        id: newId(),
        date: dateKey(day),
        mealType: e.mealType,
        recipeId: e.recipeId,
        recipeTitle: e.recipeTitle,
        thumbPath: e.thumbPath,
        thumbUrl: e.thumbUrl,
        note: e.note,
        servings: e.servings,
        sortOrder: e.sortOrder,
        addedBy: uid,
        addedByName: name,
      );
      batch.set(_plan.doc(copy.id), copy.toJson());
      copies.add(copy);
    }
    await batch.commit();
    return copies;
  }
}
