import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/repositories.dart';
import '../../../core/session.dart';
import '../../plan/data/plan_providers.dart';
import '../../recipes/data/recipes_providers.dart';
import '../../recipes/domain/recipe.dart';
import '../domain/aisles.dart';
import '../domain/list_builder.dart';
import '../domain/shopping_item.dart';

/// The household's staples and aisle choices, plus the person's units.
/// Kept here rather than re-reading the session, so changing a staple
/// doesn't reload every screen.
class ShoppingPrefs {
  const ShoppingPrefs({
    this.staples = const {},
    this.aisleOverrides = const {},
    this.metric = false,
  });

  final Set<String> staples;
  final Map<String, String> aisleOverrides;
  final bool metric;
}

final shoppingPrefsProvider =
    AsyncNotifierProvider<ShoppingPrefsNotifier, ShoppingPrefs>(
  ShoppingPrefsNotifier.new,
);

class ShoppingPrefsNotifier extends AsyncNotifier<ShoppingPrefs> {
  @override
  Future<ShoppingPrefs> build() async {
    final session = await ref.watch(sessionProvider.future);
    if (session == null) return const ShoppingPrefs();
    return ShoppingPrefs(
      staples: session.household.staples.toSet(),
      aisleOverrides: session.household.aisleOverrides,
      metric: session.user.metric,
    );
  }

  ShoppingPrefs get _current =>
      state.hasValue ? state.requireValue : const ShoppingPrefs();

  Future<void> setStaple(String foodKey, bool staple) async {
    final session = await ref.read(sessionProvider.future);
    if (session == null) return;
    final before = _current;
    final staples = {...before.staples};
    staple ? staples.add(foodKey) : staples.remove(foodKey);
    state = AsyncData(ShoppingPrefs(
      staples: staples,
      aisleOverrides: before.aisleOverrides,
      metric: before.metric,
    ));
    try {
      await ref
          .read(sessionRepositoryProvider)
          .setStaple(session.householdId, foodKey, staple);
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }

  Future<void> setAisle(String foodKey, String aisle) async {
    final session = await ref.read(sessionProvider.future);
    if (session == null) return;
    final before = _current;
    state = AsyncData(ShoppingPrefs(
      staples: before.staples,
      aisleOverrides: {...before.aisleOverrides, foodKey: aisle},
      metric: before.metric,
    ));
    try {
      await ref
          .read(sessionRepositoryProvider)
          .setAisleOverride(session.householdId, foodKey, aisle);
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }
}

/// The shared shopping list, loaded on demand like everything else.
final shoppingProvider =
    AsyncNotifierProvider<ShoppingNotifier, List<ShoppingItem>>(
  ShoppingNotifier.new,
);

class ShoppingNotifier extends AsyncNotifier<List<ShoppingItem>> {
  @override
  Future<List<ShoppingItem>> build() async {
    final repo = await ref.watch(shoppingRepositoryProvider.future);
    return _sorted(await repo.fetchAll());
  }

  List<ShoppingItem> get _current =>
      state.hasValue ? state.requireValue : const [];

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<ShoppingPrefs> _prefs() => ref.read(shoppingPrefsProvider.future);

  /// Adds a line typed into the box. Returns false when there was nothing
  /// new to add (the item is already on the list).
  Future<bool> quickAdd(String text) async {
    final repo = await ref.read(shoppingRepositoryProvider.future);
    final prefs = await _prefs();
    final item = quickAddItem(
      text: text,
      existing: await future,
      newId: repo.newId,
      aisleOverrides: prefs.aisleOverrides,
      metric: prefs.metric,
    );
    if (item == null) return false;
    final before = _current;
    _put([item]);
    try {
      await repo.save(item);
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
    return true;
  }

  /// The planned meals of the week starting [weekStart] that have a recipe,
  /// scaled to the servings they were planned for.
  Future<List<MealToShop>> mealsForWeek(String weekStart) async {
    final entries = await ref.read(planWeekProvider(weekStart).future);
    final recipes = await ref.read(recipesProvider.future);
    final byId = {for (final r in recipes) r.id: r};
    return [
      for (final e in entries)
        if (e.recipeId != null && byId[e.recipeId] != null)
          MealToShop(
            recipe: byId[e.recipeId]!,
            planEntryId: e.id,
            factor: _factor(e.servings, byId[e.recipeId]!.servings),
          ),
    ];
  }

  static double _factor(double? planned, double? makes) =>
      (planned != null && makes != null && planned > 0 && makes > 0)
          ? planned / makes
          : 1;

  /// A single recipe, from its page, at the servings shown there.
  MealToShop mealForRecipe(Recipe recipe, {double? servings}) =>
      MealToShop(recipe: recipe, factor: _factor(servings, recipe.servings));

  Future<CandidateResult> candidatesFor(List<MealToShop> meals) async {
    final prefs = await _prefs();
    return buildCandidates(
      meals: meals,
      existing: await future,
      staples: prefs.staples,
      aisleOverrides: prefs.aisleOverrides,
      metric: prefs.metric,
    );
  }

  /// Saves the lines ticked in the preview. Returns how many lines changed.
  Future<int> addCandidates(List<ListCandidate> chosen) async {
    if (chosen.isEmpty) return 0;
    final repo = await ref.read(shoppingRepositoryProvider.future);
    final prefs = await _prefs();
    final items = applyCandidates(
      existing: await future,
      chosen: chosen,
      newId: repo.newId,
      metric: prefs.metric,
    );
    final before = _current;
    _put(items);
    try {
      await repo.saveAll(items);
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
    return items.length;
  }

  Future<void> toggle(ShoppingItem item) async {
    final repo = await ref.read(shoppingRepositoryProvider.future);
    final session = await ref.read(sessionProvider.future);
    if (session == null) return;
    final updated = item.copyWith(
      checked: !item.checked,
      checkedBy: session.uid,
    );
    _put([updated]);
    try {
      await repo.setChecked(item.id, checked: updated.checked, uid: session.uid);
    } catch (_) {
      _put([item]);
      rethrow;
    }
  }

  /// Saves a line changed in the edit sheet.
  Future<void> saveItem(ShoppingItem item) async {
    final repo = await ref.read(shoppingRepositoryProvider.future);
    final old = _current.where((i) => i.id == item.id).firstOrNull;
    _put([item]);
    try {
      await repo.save(item);
    } catch (_) {
      if (old != null) _put([old]);
      rethrow;
    }
  }

  Future<void> remove(ShoppingItem item) async {
    final repo = await ref.read(shoppingRepositoryProvider.future);
    final before = _current;
    state = AsyncData([...before.where((i) => i.id != item.id)]);
    try {
      await repo.delete(item.id);
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }

  /// Undo for [remove].
  Future<void> restore(ShoppingItem item) async {
    final repo = await ref.read(shoppingRepositoryProvider.future);
    _put([item]);
    await repo.save(item);
  }

  /// Removes everything ticked off. Returns the removed lines for undo.
  Future<List<ShoppingItem>> clearChecked() async {
    final repo = await ref.read(shoppingRepositoryProvider.future);
    final before = _current;
    final removed = before.where((i) => i.checked).toList();
    state = AsyncData([...before.where((i) => !i.checked)]);
    try {
      await repo.clearChecked();
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
    return removed;
  }

  /// Undo for [clearChecked].
  Future<void> restoreAll(List<ShoppingItem> items) async {
    final repo = await ref.read(shoppingRepositoryProvider.future);
    _put(items);
    await repo.saveAll(items);
  }

  void _put(List<ShoppingItem> items) {
    final ids = {for (final i in items) i.id};
    state = AsyncData(
      _sorted([..._current.where((i) => !ids.contains(i.id)), ...items]),
    );
  }

  static List<ShoppingItem> _sorted(List<ShoppingItem> items) {
    int rank(String aisle) {
      final i = kAisles.indexOf(aisle);
      return i < 0 ? kAisles.length : i;
    }

    return [...items]..sort((a, b) {
        final byAisle = rank(a.aisle).compareTo(rank(b.aisle));
        return byAisle != 0
            ? byAisle
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
  }
}
