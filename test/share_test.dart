import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/features/recipes/domain/recipe.dart';
import 'package:meals_app/features/sharing/data/share_service.dart';

void main() {
  test('a share reads into a recipe', () {
    final s = SharedRecipe.fromJson('k7Qm2xPa9fLw', {
      'sharedByName': 'Caitlyn',
      'recipe': {
        'title': 'Tacos',
        'servings': 4,
        'ingredients': [
          {'id': 'i1', 'raw': '1 lb ground beef'},
        ],
        'steps': [
          {'id': 's1', 'text': 'Brown the beef.'},
        ],
      },
    });
    expect(s.sharedByName, 'Caitlyn');
    expect(s.recipe.title, 'Tacos');
    expect(s.recipe.ingredients.single.unit, 'lb');
    expect(s.recipe.steps.single.text, 'Brown the beef.');
  });

  test('saved copies remember the link; share ids survive a round trip', () {
    final r = Recipe.fromJson('r1', {
      'title': 'Tacos',
      'shareId': 'abcdefghijkm',
      'sharedFrom': {'uid': 'u2', 'name': 'Caitlyn', 'shareId': 'zzzzzzzzzzzz'},
    });
    expect(r.shareId, 'abcdefghijkm');
    expect(r.sharedFrom?.shareId, 'zzzzzzzzzzzz');
    final again = Recipe.fromJson('r1', r.toJson());
    expect(again.shareId, 'abcdefghijkm');
    expect(again.sharedFrom?.name, 'Caitlyn');
    expect(r.copyWith(clearShareId: true).shareId, isNull);
  });

  test('the message names the recipe', () {
    expect(
      shareMessage(sharerName: 'Caitlyn', title: 'Tacos', url: 'https://x/r/1'),
      'Caitlyn shared Tacos with you: https://x/r/1',
    );
  });
}
