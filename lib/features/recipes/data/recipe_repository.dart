import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/json.dart';
import '../domain/recipe.dart';

/// Reads and writes `households/{hid}/recipes` and `.../collections`.
/// Every read is a one-off `get()`; nothing listens for live changes.
class RecipeRepository {
  RecipeRepository(this._db, this.householdId);

  final FirebaseFirestore _db;
  final String householdId;

  DocumentReference<Json> get _household =>
      _db.collection('households').doc(householdId);
  CollectionReference<Json> get _recipes => _household.collection('recipes');
  CollectionReference<Json> get _collections =>
      _household.collection('collections');
  CollectionReference<Json> get _plan => _household.collection('plan');

  String newRecipeId() => _recipes.doc().id;
  String newCollectionId() => _collections.doc().id;

  Future<List<Recipe>> fetchAll() async {
    final snap = await _recipes.get();
    final list = [for (final d in snap.docs) Recipe.fromJson(d.id, d.data())];
    list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return list;
  }

  Future<Recipe?> fetch(String id) async {
    final snap = await _recipes.doc(id).get();
    final data = snap.data();
    return data == null ? null : Recipe.fromJson(snap.id, data);
  }

  /// Creates or replaces a recipe, and updates the title and photo shown on
  /// any planned meals that use it.
  Future<void> save(Recipe recipe, {required String uid}) async {
    final isNew = recipe.createdAt == null;
    final data = {
      ...recipe.toJson(),
      'updatedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
      if (isNew && recipe.createdBy == null) 'createdBy': uid,
    };

    final batch = _db.batch()..set(_recipes.doc(recipe.id), data);
    if (!isNew) {
      final planned =
          await _plan.where('recipeId', isEqualTo: recipe.id).get();
      for (final entry in planned.docs) {
        batch.update(entry.reference, {
          'recipeTitle': recipe.title,
          'thumbPath': recipe.thumbPath ?? FieldValue.delete(),
          'thumbUrl': recipe.listPhotoUrl ?? FieldValue.delete(),
        });
      }
    }
    await batch.commit();
  }

  Future<void> setFavorite(String id, bool favorite) =>
      _recipes.doc(id).update({'favorite': favorite});

  /// Deletes a recipe. Meals already planned with it stay on the plan as a
  /// note with the recipe's name, so the week doesn't silently change.
  Future<void> delete(String id) async {
    final batch = _db.batch()..delete(_recipes.doc(id));
    final planned = await _plan.where('recipeId', isEqualTo: id).get();
    for (final entry in planned.docs) {
      final title = readString(entry.data(), 'recipeTitle', 'Deleted recipe');
      batch.update(entry.reference, {
        'recipeId': FieldValue.delete(),
        'thumbPath': FieldValue.delete(),
        'thumbUrl': FieldValue.delete(),
        'note': title,
      });
    }
    await batch.commit();
  }

  // ---- Collections --------------------------------------------------------

  Future<List<RecipeCollection>> fetchCollections() async {
    final snap = await _collections.get();
    final list = [
      for (final d in snap.docs) RecipeCollection.fromJson(d.id, d.data()),
    ];
    list.sort((a, b) {
      final byOrder = a.sortOrder.compareTo(b.sortOrder);
      return byOrder != 0
          ? byOrder
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  Future<void> saveCollection(RecipeCollection collection) =>
      _collections.doc(collection.id).set(collection.toJson());

  /// Deletes a collection and takes it off every recipe that was in it.
  Future<void> deleteCollection(String id) async {
    final batch = _db.batch()..delete(_collections.doc(id));
    final tagged =
        await _recipes.where('collectionIds', arrayContains: id).get();
    for (final r in tagged.docs) {
      batch.update(r.reference, {
        'collectionIds': FieldValue.arrayRemove([id]),
      });
    }
    await batch.commit();
  }
}
