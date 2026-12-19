import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/features/recipes/domain/ingredient.dart';
import 'package:meals_app/features/recipes/domain/recipe.dart';
import 'package:meals_app/features/shopping/domain/aisles.dart';
import 'package:meals_app/features/shopping/domain/list_builder.dart';
import 'package:meals_app/features/shopping/domain/merge.dart';
import 'package:meals_app/features/shopping/domain/shopping_item.dart';

ShoppingSource src(double? q, String? unit, [String title = 'R']) =>
    ShoppingSource(recipeTitle: title, quantity: q, unit: unit);

void main() {
  group('aisleFor', () {
    test('main noun decides', () {
      expect(aisleFor('chicken thigh'), 'Meat & Seafood');
      expect(aisleFor('chicken broth'), 'Pantry');
      expect(aisleFor('tomato'), 'Produce');
      expect(aisleFor('tomato sauce'), 'Pantry');
      expect(aisleFor('black pepper'), 'Baking & Spices');
      expect(aisleFor('red bell pepper'), 'Produce');
      expect(aisleFor('garlic powder'), 'Baking & Spices');
      expect(aisleFor('heavy cream'), 'Dairy & Eggs');
      expect(aisleFor('ice cream'), 'Frozen');
      expect(aisleFor('egg'), 'Dairy & Eggs');
      expect(aisleFor('black bean'), 'Pantry');
      expect(aisleFor('birthday candle'), 'Other');
      expect(aisleFor('lemon juice'), 'Produce');
    });

    test('a saved choice wins', () {
      expect(aisleFor('olive', overrides: {'olive': 'Produce'}), 'Produce');
    });
  });

  group('mergeAmounts', () {
    test('volumes add across units', () {
      final m = mergeAmounts([src(0.5, 'cup'), src(2, 'tbsp')]);
      expect(m.unit, 'cup');
      expect(m.label, '⅝ cup');
    });

    test('weights add and pick a natural unit', () {
      final m = mergeAmounts([src(1.5, 'lb'), src(16, 'oz')]);
      expect(m.label, '2½ lb');
    });

    test('counts and measures stay side by side', () {
      final m = mergeAmounts([src(4, 'clove'), src(1, 'tsp'), src(2, 'clove')]);
      expect(m.label, '6 cloves + 1 tsp');
    });

    test('plain numbers add; pinches only when alone', () {
      expect(mergeAmounts([src(2, null), src(1, null)]).label, '3');
      expect(mergeAmounts([src(1, 'pinch'), src(2, null)]).label, '2');
      expect(mergeAmounts([src(1, 'pinch')]).label, '1 pinch');
      expect(mergeAmounts([src(null, null)]).label, '');
    });

    test('metric totals', () {
      final m = mergeAmounts([src(250, 'ml'), src(1, 'cup')], metric: true);
      expect(m.label, '487 ml');
    });
  });

  test('bestName and sourceSummary', () {
    expect(bestName(['minced garlic', 'garlic', 'garlic cloves']), 'Garlic');
    expect(
      sourceSummary([src(1, null, 'Tacos'), src(1, null, 'Chili'), src(1, null, 'Tacos')]),
      'Tacos, Chili',
    );
  });

  group('list builder', () {
    Recipe recipe(String id, String title, List<String> lines) => Recipe(
          id: id,
          title: title,
          ingredients: [
            for (final (i, l) in lines.indexed) Ingredient.fromLine('$i', l),
          ],
        );

    final tacos = recipe('t', 'Tacos', ['1 lb ground beef', '2 cloves garlic', '1 tsp salt']);
    final chili = recipe('c', 'Chili', ['1 pound ground beef', '3 garlic cloves', '1 can black beans']);

    var n = 0;
    String newId() => 'new${n++}';

    test('combines the same food across meals, staples start unticked', () {
      final result = buildCandidates(
        meals: [
          MealToShop(recipe: tacos, planEntryId: 'p1'),
          MealToShop(recipe: chili, planEntryId: 'p2', factor: 2),
        ],
        existing: const [],
        staples: {'salt'},
      );
      final byKey = {for (final c in result.candidates) c.foodKey: c};
      expect(byKey['ground beef']!.amount.label, '3 lb');
      expect(byKey['garlic']!.amount.label, '8 cloves');
      expect(byKey['salt']!.selected, isFalse);
      expect(byKey['black bean']!.aisle, 'Pantry');
      expect(sourceSummary(byKey['garlic']!.sources), 'Tacos, Chili');
    });

    test('adds to unchecked lines and skips meals already added', () {
      final first = applyCandidates(
        existing: const [],
        chosen: buildCandidates(meals: [MealToShop(recipe: tacos, planEntryId: 'p1')], existing: const []).candidates,
        newId: newId,
      );
      final again = buildCandidates(
        meals: [MealToShop(recipe: tacos, planEntryId: 'p1'), MealToShop(recipe: chili, planEntryId: 'p2')],
        existing: first,
      );
      expect(again.skippedMeals, 1);
      final beef = again.candidates.firstWhere((c) => c.foodKey == 'ground beef');
      expect(beef.onListAlready, isTrue);
      final saved = applyCandidates(existing: first, chosen: [beef], newId: newId);
      expect(saved.single.id, first.firstWhere((i) => i.foodKey == 'ground beef').id);
      expect(saved.single.quantity, 2);
    });

    test('quick add parses and merges', () {
      final a = quickAddItem(text: '2 lb chicken thighs', existing: const [], newId: newId)!;
      expect(a.name, 'Chicken thighs');
      expect(a.aisle, 'Meat & Seafood');
      expect(a.manual, isTrue);
      final b = quickAddItem(text: '1 lb chicken thigh', existing: [a], newId: newId)!;
      expect(b.id, a.id);
      expect(b.quantity, 3);
      expect(quickAddItem(text: 'chicken thighs', existing: [b], newId: newId), isNull);
      expect(quickAddItem(text: '  ', existing: const [], newId: newId), isNull);
    });

    test('an old line with no breakdown keeps its amount', () {
      const old = ShoppingItem(id: 'o', name: 'Milk', foodKey: 'milk', aisle: 'Dairy & Eggs', quantity: 1, unit: 'gallon');
      final b = quickAddItem(text: '2 cups milk', existing: [old], newId: newId)!;
      expect(b.id, 'o');
      // 1 gallon + 2 cups: big volumes are shown in gallons or quarts.
      expect(b.unit, 'gallon');
      expect(b.quantity, closeTo(1.125, 0.001));
      expect(b.amountLabel, '1⅛ gallons');
    });
  });
}
