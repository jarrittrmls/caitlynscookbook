import '../../../core/ingredients/ingredient_parser.dart';
import '../../recipes/domain/recipe.dart';
import 'aisles.dart';
import 'merge.dart';
import 'shopping_item.dart';

/// One recipe to shop for: a planned meal (with its plan entry id) or a
/// recipe added straight from its page. [factor] scales the amounts when
/// the meal is planned for more or fewer servings than the recipe makes.
class MealToShop {
  const MealToShop({required this.recipe, this.planEntryId, this.factor = 1});

  final Recipe recipe;
  final String? planEntryId;
  final double factor;
}

/// A line shown in the "Add to list" preview before anything is saved.
class ListCandidate {
  ListCandidate({
    required this.foodKey,
    required this.name,
    required this.aisle,
    required this.sources,
    required this.amount,
    required this.staple,
    required this.onListAlready,
  }) : selected = !staple;

  final String foodKey;
  final String name;
  final String aisle;
  final List<ShoppingSource> sources;
  final MergedAmount amount;

  /// Something the household always has; left unticked to start with.
  final bool staple;

  /// An unchecked line for this food is already on the list; this adds to it.
  final bool onListAlready;

  /// Ticked in the preview.
  bool selected;
}

class CandidateResult {
  const CandidateResult(this.candidates, this.skippedMeals);

  final List<ListCandidate> candidates;

  /// Planned meals left out because they were added to the list before.
  final int skippedMeals;
}

String keyFor(String foodKey, String name) {
  final k = foodKey.trim();
  return k.isNotEmpty ? k : name.trim().toLowerCase();
}

/// The amounts an item is made of. Lines from the old app (and edited lines)
/// may have an amount with no breakdown; that amount counts as one source so
/// adding to the line doesn't lose it.
List<ShoppingSource> sourcesOf(ShoppingItem item) {
  if (item.sources.isNotEmpty) return item.sources;
  if (item.quantity == null) return const [];
  return [
    ShoppingSource(recipeTitle: '', quantity: item.quantity, unit: item.unit),
  ];
}

/// Gathers the ingredients of [meals] into one line per food, ready for the
/// preview. Meals whose plan entry is already on the list are skipped, so
/// pressing "Add to list" twice doesn't double everything.
CandidateResult buildCandidates({
  required List<MealToShop> meals,
  required List<ShoppingItem> existing,
  Set<String> staples = const {},
  Map<String, String> aisleOverrides = const {},
  bool metric = false,
}) {
  final addedEntries = <String>{
    for (final item in existing)
      for (final s in item.sources)
        if (s.planEntryId != null) s.planEntryId!,
  };
  final onList = <String>{
    for (final item in existing)
      if (!item.checked) keyFor(item.foodKey, item.name),
  };

  final groups = <String, ({List<String> names, List<ShoppingSource> sources})>{};
  var skipped = 0;
  for (final meal in meals) {
    if (meal.planEntryId != null && addedEntries.contains(meal.planEntryId)) {
      skipped++;
      continue;
    }
    for (final ing in meal.recipe.ingredients) {
      final key = keyFor(ing.foodKey, ing.name);
      if (key.isEmpty) continue;
      final q = ing.quantityMax ?? ing.quantity;
      final group = groups.putIfAbsent(key, () => (names: [], sources: []));
      group.names.add(ing.name);
      group.sources.add(ShoppingSource(
        recipeTitle: meal.recipe.title,
        recipeId: meal.recipe.id,
        planEntryId: meal.planEntryId,
        quantity: q == null ? null : q * meal.factor,
        unit: ing.unit,
      ));
    }
  }

  final candidates = [
    for (final e in groups.entries)
      ListCandidate(
        foodKey: e.key,
        name: bestName(e.value.names),
        aisle: aisleFor(e.key, overrides: aisleOverrides),
        sources: e.value.sources,
        amount: mergeAmounts(e.value.sources, metric: metric),
        staple: staples.contains(e.key),
        onListAlready: onList.contains(e.key),
      ),
  ]..sort((a, b) {
      final byAisle = kAisles.indexOf(a.aisle).compareTo(kAisles.indexOf(b.aisle));
      return byAisle != 0 ? byAisle : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return CandidateResult(candidates, skipped);
}

/// Puts [sources] for a food onto the list: added to the unchecked line for
/// that food if there is one, otherwise as a new line. Returns the line to
/// save. [working] is updated, so several calls in a row see each other.
ShoppingItem addToList({
  required Map<String, ShoppingItem> working,
  required String foodKey,
  required String name,
  required String aisle,
  required List<ShoppingSource> sources,
  required String Function() newId,
  bool manual = false,
  bool metric = false,
}) {
  ShoppingItem? match;
  for (final item in working.values) {
    if (!item.checked && keyFor(item.foodKey, item.name) == foodKey) {
      match = item;
      break;
    }
  }

  final all = [...?(match == null ? null : sourcesOf(match)), ...sources];
  final amount = mergeAmounts(all, metric: metric);
  final ShoppingItem saved;
  if (match != null) {
    saved = match.copyWith(
      clearAmount: true,
      quantity: amount.quantity,
      unit: amount.unit,
      extra: amount.extra,
      sources: all,
    );
  } else {
    saved = ShoppingItem(
      id: newId(),
      name: name,
      foodKey: foodKey,
      aisle: aisle,
      quantity: amount.quantity,
      unit: amount.unit,
      extra: amount.extra,
      manual: manual,
      sources: all,
    );
  }
  working[saved.id] = saved;
  return saved;
}

/// Saves the ticked preview lines. Returns the lines to write.
List<ShoppingItem> applyCandidates({
  required List<ShoppingItem> existing,
  required List<ListCandidate> chosen,
  required String Function() newId,
  bool metric = false,
}) {
  final working = {for (final i in existing) i.id: i};
  final changed = <String, ShoppingItem>{};
  for (final c in chosen) {
    final saved = addToList(
      working: working,
      foodKey: c.foodKey,
      name: c.name,
      aisle: c.aisle,
      sources: c.sources,
      newId: newId,
      metric: metric,
    );
    changed[saved.id] = saved;
  }
  return changed.values.toList();
}

/// Turns "2 lb chicken thighs" typed into the box into a list line, adding
/// to the line already there for that food. Returns null when the text has
/// no item, or names something already on the list without an amount.
ShoppingItem? quickAddItem({
  required String text,
  required List<ShoppingItem> existing,
  required String Function() newId,
  Map<String, String> aisleOverrides = const {},
  bool metric = false,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final p = parseIngredient(trimmed);
  final name = p.name.trim().isEmpty ? trimmed : p.name.trim();
  final key = keyFor(p.foodKey, name);
  final working = {for (final i in existing) i.id: i};

  final q = p.quantityMax ?? p.quantity;
  final alreadyThere = working.values
      .any((i) => !i.checked && keyFor(i.foodKey, i.name) == key);
  if (alreadyThere && q == null) return null;

  return addToList(
    working: working,
    foodKey: key,
    name: bestName([name]),
    aisle: aisleFor(key, overrides: aisleOverrides),
    sources: [ShoppingSource(recipeTitle: '', quantity: q, unit: p.unit)],
    newId: newId,
    manual: true,
    metric: metric,
  );
}
