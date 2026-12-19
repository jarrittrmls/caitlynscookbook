import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/core/recipe_text.dart';
import 'package:meals_app/features/recipes/domain/ingredient.dart';

void main() {
  test('splitSteps by line, by blank line, and strips numbering', () {
    expect(splitSteps('1. Mix.\n2) Bake.\nStep 3: Cool.'), ['Mix.', 'Bake.', 'Cool.']);
    expect(
      splitSteps('Mix the dry\ningredients.\n\nBake 25 minutes.'),
      ['Mix the dry ingredients.', 'Bake 25 minutes.'],
    );
    expect(splitSteps('   '), isEmpty);
  });

  test('ingredient sections round-trip', () {
    final lines = splitIngredientLines('2 cups flour\n\nSauce:\n1 cup cream\n1 tsp salt');
    expect(lines.map((l) => l.text), ['2 cups flour', '1 cup cream', '1 tsp salt']);
    expect(lines.map((l) => l.section), [null, 'Sauce', 'Sauce']);
    expect(
      joinIngredientLines([
        for (final l in lines) (raw: l.text, section: l.section),
      ]),
      '2 cups flour\n\nSauce:\n1 cup cream\n1 tsp salt',
    );
  });

  test('findTimer', () {
    expect(findTimer('Simmer 20-25 minutes until thick'), const Duration(minutes: 25));
    expect(findTimer('Bake for 1 hour'), const Duration(hours: 1));
    expect(findTimer('Rest 30 secs'), const Duration(seconds: 30));
    expect(findTimer('Add 2 cups water'), isNull);
    expect(formatDuration(const Duration(minutes: 90)), '1 hr 30 min');
    expect(formatClock(const Duration(minutes: 12, seconds: 5)), '12:05');
  });

  test('displayAmount converts between US and metric', () {
    final cream = Ingredient.fromLine('i', '3/4 cup heavy cream');
    expect(cream.displayAmount(), '¾ cup');
    expect(cream.displayAmount(metric: true), '177 ml');
    expect(cream.displayAmount(metric: false), '¾ cup');

    final chicken = Ingredient.fromLine('i', '1 1/2 lb chicken thighs');
    expect(chicken.displayAmount(metric: true), '680 g');
    expect(chicken.displayAmount(factor: 2, metric: true), '1.4 kg');

    final garlic = Ingredient.fromLine('i', '4 cloves garlic');
    expect(garlic.displayAmount(metric: true), '4 cloves');

    final stock = Ingredient.fromLine('i', '500 ml stock');
    expect(stock.displayAmount(metric: false), '2⅛ cups');
    expect(stock.displayAmount(), '500 ml');
  });
}
