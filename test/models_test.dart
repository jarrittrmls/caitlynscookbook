import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/core/json.dart';
import 'package:meals_app/features/plan/domain/plan_entry.dart';
import 'package:meals_app/features/recipes/domain/ingredient.dart';
import 'package:meals_app/features/recipes/domain/recipe.dart';

void main() {
  test('recipe survives a round trip through JSON', () {
    final recipe = Recipe(
      id: 'r1',
      title: 'Black bean tacos',
      servings: 4,
      prepMinutes: 10,
      cookMinutes: 15,
      ingredients: [
        Ingredient.fromLine('i1', '2 cans black beans, drained'),
        Ingredient.fromLine('i2', '8 corn tortillas'),
      ],
      steps: const [RecipeStep(id: 's1', text: 'Warm the beans.')],
      dietary: const Dietary(vegetarian: true),
      difficulty: Difficulty.easy,
    );

    final back = Recipe.fromJson('r1', recipe.toJson());
    expect(back.title, 'Black bean tacos');
    expect(back.totalMinutes, 25);
    expect(back.ingredients.first.unit, 'can');
    expect(back.ingredients.first.note, 'drained');
    expect(back.steps.single.text, 'Warm the beans.');
    expect(back.dietary.vegetarian, isTrue);
    expect(back.difficulty, Difficulty.easy);
  });

  test('odd documents load with defaults instead of throwing', () {
    final r = Recipe.fromJson('x', {
      'title': 42,
      'ingredients': [
        {'raw': '1 cup milk', 'name': 'milk'},
        'not a map',
      ],
      'difficulty': 'Complexity.easy',
    });
    expect(r.title, 'Untitled recipe');
    expect(r.ingredients.single.foodKey, 'milk');
    expect(r.difficulty, isNull);
  });

  test('ingredient amounts scale with servings', () {
    final i = Ingredient.fromLine('i', '1 1/2 cups yogurt');
    expect(i.amount(), '1½ cups');
    expect(i.amount(2), '3 cups');
    expect(i.amount(0.5), '¾ cup');
  });

  test('plan dates have no time zone', () {
    expect(dateKey(DateTime(2026, 3, 7, 23, 59)), '2026-03-07');
    expect(parseDateKey('2026-12-18'), DateTime(2026, 12, 18));
    expect(MealType.parse('lunch'), MealType.lunch);
    expect(MealType.parse(null), MealType.dinner);
  });
}
