import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/json.dart';
import '../../recipes/data/recipes_providers.dart';
import '../../recipes/domain/recipe.dart';

/// A recipe someone shared by link (`shares/{shareId}`).
class SharedRecipe {
  const SharedRecipe({
    required this.shareId,
    required this.sharedByName,
    required this.recipe,
  });

  factory SharedRecipe.fromJson(String shareId, Json j) => SharedRecipe(
        shareId: shareId,
        sharedByName: readString(j, 'sharedByName', 'Someone'),
        recipe: Recipe.fromJson(shareId, readMap(j, 'recipe')),
      );

  final String shareId;
  final String sharedByName;
  final Recipe recipe;
}

/// A message to show as is, e.g. "This recipe is no longer shared."
class ShareFailure implements Exception {
  const ShareFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The recipe behind a share link, or null if it's no longer shared.
final sharedRecipeProvider =
    FutureProvider.autoDispose.family<SharedRecipe?, String>((ref, shareId) async {
  final doc = await ref.read(firestoreProvider).collection('shares').doc(shareId).get();
  final data = doc.data();
  return data == null ? null : SharedRecipe.fromJson(shareId, data);
});

final shareServiceProvider = Provider<ShareService>((ref) => ShareService(ref));

class ShareService {
  ShareService(this._ref);

  final Ref _ref;

  /// Makes the share link (or returns the one it already has).
  Future<String> createLink(Recipe recipe) async {
    final data = await _call('createShare', {'recipeId': recipe.id});
    final shareId = data['shareId'] as String;
    _ref.read(recipesProvider.notifier).setShareId(recipe.id, shareId);
    return data['url'] as String;
  }

  Future<void> stopSharing(Recipe recipe) async {
    await _call('stopShare', {'recipeId': recipe.id});
    _ref.read(recipesProvider.notifier).setShareId(recipe.id, null);
  }

  /// Saves a shared recipe into this household. Returns the recipe id to
  /// open: the new copy, or the one saved before.
  Future<String> save(String shareId) async {
    final data = await _call('saveShare', {'shareId': shareId});
    await _ref.read(recipesProvider.notifier).refresh();
    return data['recipeId'] as String;
  }

  Future<Map<String, Object?>> _call(String name, Map<String, Object?> data) async {
    try {
      final result = await _ref
          .read(functionsProvider)
          .httpsCallable(name)
          .call<Map<Object?, Object?>>(data);
      return result.data.map((k, v) => MapEntry(k.toString(), v));
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'unavailable') {
        throw const ShareFailure("Couldn't reach the server. Check your connection and try again.");
      }
      if (e.code == 'internal' || e.message == null) {
        throw const ShareFailure('Something went wrong. Please try again.');
      }
      throw ShareFailure(e.message!);
    } on FirebaseException catch (e) {
      throw ShareFailure(e.message ?? 'Something went wrong. Please try again.');
    }
  }
}

/// The text sent with a link: says what it is, since texts show no preview.
String shareMessage({required String sharerName, required String title, required String url}) =>
    '$sharerName shared $title with you: $url';
