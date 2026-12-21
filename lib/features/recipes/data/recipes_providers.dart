import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/photos/photo_service.dart';
import '../../../core/repositories.dart';
import '../../../core/session.dart';
import '../domain/recipe.dart';

/// All of the household's recipes, loaded once and kept in memory. Saves and
/// deletes update this list straight away, so screens don't wait on a reload.
final recipesProvider =
    AsyncNotifierProvider<RecipesNotifier, List<Recipe>>(RecipesNotifier.new);

class RecipesNotifier extends AsyncNotifier<List<Recipe>> {
  @override
  Future<List<Recipe>> build() async {
    final repo = await ref.watch(recipeRepositoryProvider.future);
    return repo.fetchAll();
  }

  List<Recipe> get _current => state.hasValue ? state.requireValue : const [];

  /// Pull-to-refresh.
  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Recipe? byId(String id) {
    for (final r in _current) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<String> newId() async =>
      (await ref.read(recipeRepositoryProvider.future)).newRecipeId();

  /// Creates or updates a recipe and returns it as saved.
  Future<Recipe> save(Recipe recipe) async {
    final repo = await ref.read(recipeRepositoryProvider.future);
    final session = await ref.read(sessionProvider.future);
    if (session == null) throw StateError('Not signed in');
    await repo.save(recipe, uid: session.uid);
    final now = DateTime.now();
    final saved = recipe.copyWith(
      createdAt: recipe.createdAt ?? now,
      createdBy: recipe.createdBy ?? session.uid,
      updatedAt: now,
    );
    _put(saved);
    return saved;
  }

  Future<void> toggleFavorite(Recipe recipe) async {
    final updated = recipe.copyWith(favorite: !recipe.favorite);
    _put(updated);
    try {
      final repo = await ref.read(recipeRepositoryProvider.future);
      await repo.setFavorite(recipe.id, updated.favorite);
    } catch (_) {
      _put(recipe); // put it back if the save failed
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    final repo = await ref.read(recipeRepositoryProvider.future);
    final old = byId(id);
    await repo.delete(id);
    state = AsyncData([..._current.where((r) => r.id != id)]);
    if (old != null) {
      await ref.read(photoServiceProvider).delete([old.photoPath, old.thumbPath]);
    }
  }

  /// Records a share link made or removed on the server, so the next save
  /// from this phone keeps (or drops) it.
  void setShareId(String recipeId, String? shareId) {
    final r = byId(recipeId);
    if (r == null) return;
    _put(shareId == null ? r.copyWith(clearShareId: true) : r.copyWith(shareId: shareId));
  }

  void _put(Recipe recipe) {
    final list = [..._current.where((r) => r.id != recipe.id), recipe]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    state = AsyncData(list);
  }
}

/// The household's collections (formerly categories).
final collectionsProvider =
    AsyncNotifierProvider<CollectionsNotifier, List<RecipeCollection>>(
  CollectionsNotifier.new,
);

class CollectionsNotifier extends AsyncNotifier<List<RecipeCollection>> {
  @override
  Future<List<RecipeCollection>> build() async {
    final repo = await ref.watch(recipeRepositoryProvider.future);
    return repo.fetchCollections();
  }

  List<RecipeCollection> get _current =>
      state.hasValue ? state.requireValue : const [];

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<RecipeCollection> create(String name, int color) async {
    final repo = await ref.read(recipeRepositoryProvider.future);
    final collection = RecipeCollection(
      id: repo.newCollectionId(),
      name: name.trim(),
      color: color,
      sortOrder: _current.length,
    );
    await repo.saveCollection(collection);
    state = AsyncData([..._current, collection]);
    return collection;
  }
}
