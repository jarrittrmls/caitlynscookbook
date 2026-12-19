import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/json.dart';
import '../domain/shopping_item.dart';

/// Reads and writes `households/{hid}/shoppingItems`. Merging a week's
/// ingredients into list lines happens in the shopping feature (phase 6);
/// this class only stores the result.
class ShoppingRepository {
  ShoppingRepository(this._db, this.householdId);

  final FirebaseFirestore _db;
  final String householdId;

  CollectionReference<Json> get _items =>
      _db.collection('households').doc(householdId).collection('shoppingItems');

  String newId() => _items.doc().id;

  Future<List<ShoppingItem>> fetchAll() async {
    final snap = await _items.get();
    final list = [
      for (final d in snap.docs) ShoppingItem.fromJson(d.id, d.data()),
    ];
    list.sort((a, b) {
      final byAisle = a.aisle.compareTo(b.aisle);
      return byAisle != 0 ? byAisle : a.sortOrder.compareTo(b.sortOrder);
    });
    return list;
  }

  /// Writes several lines at once (adding a week from the plan).
  Future<void> saveAll(List<ShoppingItem> items) async {
    final batch = _db.batch();
    for (final item in items) {
      batch.set(_items.doc(item.id), {
        ...item.toJson(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> save(ShoppingItem item) => saveAll([item]);

  Future<void> setChecked(String id, {required bool checked, required String uid}) =>
      _items.doc(id).update({
        'checked': checked,
        'checkedBy': checked ? uid : FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Future<void> delete(String id) => _items.doc(id).delete();

  /// Removes every checked-off line in one go.
  Future<void> clearChecked() async {
    final snap = await _items.where('checked', isEqualTo: true).get();
    final batch = _db.batch();
    for (final d in snap.docs) {
      batch.delete(d.reference);
    }
    await batch.commit();
  }
}
