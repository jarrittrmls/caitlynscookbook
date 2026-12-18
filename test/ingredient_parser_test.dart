import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/core/ingredients/ingredient_parser.dart';

void main() {
  group('parseIngredient', () {
    test('mixed number, unit, hyphenated name and note', () {
      final p = parseIngredient('2 1/2 cups all-purpose flour, sifted');
      expect(p.quantity, 2.5);
      expect(p.unit, 'cup');
      expect(p.name, 'all-purpose flour');
      expect(p.note, 'sifted');
      expect(p.foodKey, 'flour');
    });

    test('unicode fraction stuck to a number', () {
      final p = parseIngredient('1½ lb chicken thighs');
      expect(p.quantity, 1.5);
      expect(p.unit, 'lb');
      expect(p.name, 'chicken thighs');
      expect(p.foodKey, 'chicken thigh');
    });

    test('garlic written three ways shares one food key', () {
      final a = parseIngredient('4 cloves garlic, minced');
      final b = parseIngredient('1 tsp minced garlic');
      final c = parseIngredient('2 garlic cloves');
      expect(a.unit, 'clove');
      expect(a.name, 'garlic');
      expect(a.note, 'minced');
      expect(b.unit, 'tsp');
      expect(c.unit, 'clove');
      expect(c.name, 'garlic');
      expect({a.foodKey, b.foodKey, c.foodKey}, {'garlic'});
    });

    test('package size in brackets', () {
      final p = parseIngredient('2 (14 oz) cans crushed tomatoes');
      expect(p.quantity, 2);
      expect(p.unit, 'can');
      expect(p.note, '14 oz');
      expect(p.name, 'crushed tomatoes');
      expect(p.foodKey, 'tomato');
    });

    test('ranges', () {
      final a = parseIngredient('1-2 jalapeños');
      expect(a.quantity, 1);
      expect(a.quantityMax, 2);
      expect(a.unit, isNull);
      expect(a.foodKey, 'jalapeño');

      final b = parseIngredient('2 to 3 tbsp olive oil');
      expect(b.quantity, 2);
      expect(b.quantityMax, 3);
      expect(b.unit, 'tbsp');
      expect(b.foodKey, 'olive oil');
    });

    test('"a pinch of" and no quantity at all', () {
      final a = parseIngredient('a pinch of salt');
      expect(a.quantity, 1);
      expect(a.unit, 'pinch');
      expect(a.name, 'salt');

      final b = parseIngredient('Salt to taste');
      expect(b.quantity, isNull);
      expect(b.unit, isNull);
      expect(b.foodKey, 'salt');
    });

    test('counted items without a unit', () {
      final p = parseIngredient('3 large eggs');
      expect(p.quantity, 3);
      expect(p.unit, isNull);
      expect(p.name, 'large eggs');
      expect(p.foodKey, 'egg');
    });

    test('unit stuck to the number', () {
      final p = parseIngredient('400g spaghetti');
      expect(p.quantity, 400);
      expect(p.unit, 'g');
      expect(p.name, 'spaghetti');
    });

    test('capital T is tablespoon, lower-case t is teaspoon', () {
      expect(parseIngredient('2 T butter').unit, 'tbsp');
      expect(parseIngredient('1 t vanilla').unit, 'tsp');
    });

    test('two-word unit', () {
      final p = parseIngredient('1 fl oz lemon juice');
      expect(p.unit, 'floz');
      expect(p.name, 'lemon juice');
    });

    test('bullets and bracketed notes', () {
      final a = parseIngredient('▢ 1 cup rice');
      expect(a.quantity, 1);
      expect(a.unit, 'cup');
      expect(a.name, 'rice');

      final b = parseIngredient('1/2 cup heavy cream (optional)');
      expect(b.quantity, 0.5);
      expect(b.name, 'heavy cream');
      expect(b.note, 'optional');
    });

    test('raw text is always kept', () {
      expect(parseIngredient('  2 cups milk ').raw, '2 cups milk');
    });
  });

  group('foodKeyFor', () {
    test('drops prep words and singularises the last word', () {
      expect(foodKeyFor('Fresh basil leaves'), 'basil leaf');
      expect(foodKeyFor('extra-virgin olive oil'), 'olive oil');
      expect(foodKeyFor('berries'), 'berry');
      expect(foodKeyFor('peaches'), 'peach');
      expect(foodKeyFor('molasses'), 'molasses');
    });
  });

  test('splitLines skips blank lines', () {
    expect(splitLines('1 cup rice\n\n  2 eggs \r\n'), ['1 cup rice', '2 eggs']);
  });
}
