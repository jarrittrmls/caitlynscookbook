import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/features/recipes/data/recipe_import.dart';
import 'package:meals_app/features/recipes/domain/ingredient.dart';
import 'package:meals_app/features/recipes/domain/recipe.dart';

void main() {
  final data = <String, Object?>{
    'title': 'Tikka Masala',
    'sourceUrl': 'https://example.com/tikka',
    'sourceName': 'Example Kitchen',
    'servings': 4,
    'prepMinutes': 20,
    'cookMinutes': 65,
    'description': 'Creamy.',
    'ingredients': ['Marinade:', '1 cup yogurt', '1½ lb chicken thighs', 'Sauce:', '2 cloves garlic'],
    'steps': [
      {'text': 'Mix the yogurt.', 'section': 'Marinade'},
      {'text': 'Grill.'},
    ],
    'photo': {
      'photoPath': 'households/h/recipes/r/1.jpg',
      'thumbPath': 'households/h/recipes/r/1_thumb.jpg',
      'photoUrl': 'https://img/1.jpg',
      'thumbUrl': 'https://img/1_thumb.jpg',
    },
  };

  test('reads what the function returns', () {
    final r = ImportedRecipe.fromJson(data);
    expect(r.servings, 4);
    expect(r.cookMinutes, 65);
    final ing = r.ingredients;
    expect(ing.length, 3);
    expect(ing[0].section, 'Marinade');
    expect(ing[1].unit, 'lb');
    expect(ing[1].quantity, 1.5);
    expect(ing[2].section, 'Sauce');
    expect(r.recipeSteps.first.section, 'Marinade');
    expect(r.photo?.thumbUrl, 'https://img/1_thumb.jpg');
    expect(ImportedRecipe.fromJson({...data, 'photo': null}).photo, isNull);
  });

  test('fills a link-only recipe but keeps what the person set', () {
    const old = Recipe(
      id: 'r',
      title: 'Our tikka',
      sourceUrl: 'https://example.com/tikka',
      favorite: true,
      servings: 6,
      collectionIds: ['c1'],
    );
    final r = ImportedRecipe.fromJson(data).applyTo(old);
    expect(r.title, 'Our tikka');
    expect(r.servings, 6);
    expect(r.favorite, isTrue);
    expect(r.collectionIds, ['c1']);
    expect(r.ingredients.length, 3);
    expect(r.steps.length, 2);
    expect(r.cookMinutes, 65);
    expect(r.photoUrl, 'https://img/1.jpg');
    expect(r.isLinkOnly, isFalse);
  });

  test('ingredients stored as raw lines are parsed when read', () {
    final i = Ingredient.fromJson({'id': 'i1', 'raw': '2 cups milk', 'section': 'Batter'});
    expect(i.quantity, 2);
    expect(i.unit, 'cup');
    expect(i.name, 'milk');
    expect(i.foodKey, 'milk');
    expect(i.section, 'Batter');
  });

  test('findUrl pulls a link out of pasted text', () {
    expect(findUrl('Try this! https://ex.com/a?b=1.'), 'https://ex.com/a?b=1');
    expect(findUrl('no link'), isNull);
  });
}
