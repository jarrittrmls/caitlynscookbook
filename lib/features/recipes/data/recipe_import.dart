import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase_providers.dart';
import '../../../core/json.dart';
import '../../../core/photos/photo_service.dart';
import '../../../core/session.dart';
import '../domain/ingredient.dart';
import '../domain/recipe.dart';

/// What the importRecipe Cloud Function read from a web page.
class ImportedRecipe {
  const ImportedRecipe({
    required this.title,
    required this.sourceUrl,
    this.description,
    this.servings,
    this.prepMinutes,
    this.cookMinutes,
    this.ingredientLines = const [],
    this.steps = const [],
    this.sourceName,
    this.photo,
  });

  factory ImportedRecipe.fromJson(Json j) {
    final photo = readMap(j, 'photo');
    return ImportedRecipe(
      title: readString(j, 'title'),
      sourceUrl: readString(j, 'sourceUrl'),
      description: readStringOrNull(j, 'description'),
      servings: readDouble(j, 'servings'),
      prepMinutes: readInt(j, 'prepMinutes'),
      cookMinutes: readInt(j, 'cookMinutes'),
      ingredientLines: readStringList(j, 'ingredients'),
      steps: readObjectList(j, 'steps', (s) => (
        text: readString(s, 'text'),
        section: readStringOrNull(s, 'section'),
      )),
      sourceName: readStringOrNull(j, 'sourceName'),
      photo: readStringOrNull(photo, 'photoUrl') == null
          ? null
          : UploadedPhoto(
              photoPath: readString(photo, 'photoPath'),
              thumbPath: readString(photo, 'thumbPath'),
              photoUrl: readString(photo, 'photoUrl'),
              thumbUrl: readString(photo, 'thumbUrl'),
            ),
    );
  }

  final String title;
  final String sourceUrl;
  final String? description;
  final double? servings;
  final int? prepMinutes;
  final int? cookMinutes;

  /// As written on the page. A line ending in ":" starts a section, as in
  /// the editor.
  final List<String> ingredientLines;
  final List<({String text, String? section})> steps;
  final String? sourceName;

  /// The site's photo, already saved to Cloud Storage for this recipe.
  final UploadedPhoto? photo;

  List<Ingredient> get ingredients {
    final out = <Ingredient>[];
    String? section;
    for (final line in ingredientLines) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (t.endsWith(':') && t.length < 60) {
        section = t.substring(0, t.length - 1).trim();
        continue;
      }
      out.add(Ingredient.fromLine('i${out.length + 1}', t, section: section));
    }
    return out;
  }

  List<RecipeStep> get recipeSteps => [
        for (final (i, s) in steps.indexed)
          RecipeStep(id: 's${i + 1}', text: s.text, section: s.section),
      ];

  /// Fills a saved link-only recipe with what was imported. The person's own
  /// title, collections, notes and other choices are kept.
  Recipe applyTo(Recipe r) => r.copyWith(
        title: r.title.trim().isEmpty ? title : null,
        description: r.description ?? description,
        servings: r.servings ?? servings,
        prepMinutes: r.prepMinutes ?? prepMinutes,
        cookMinutes: r.cookMinutes ?? cookMinutes,
        ingredients: ingredients,
        steps: recipeSteps,
        sourceName: r.sourceName ?? sourceName,
        photoPath: r.photoUrl == null ? photo?.photoPath : null,
        thumbPath: r.photoUrl == null ? photo?.thumbPath : null,
        photoUrl: r.photoUrl == null ? photo?.photoUrl : null,
        thumbUrl: r.photoUrl == null ? photo?.thumbUrl : null,
      );
}

/// Shown to the person as is, e.g. "Couldn't find a recipe on that page."
class ImportFailure implements Exception {
  const ImportFailure(this.message, {this.code});

  final String message;

  /// Why, from the server: refused, rate-limited, timeout, no-recipe...
  final String? code;

  /// The website wouldn't let the server read it, but a browser on the
  /// phone probably can.
  bool get browserMayWork =>
      const {'refused', 'rate-limited', 'timeout', 'fetch-failed'}.contains(code);

  @override
  String toString() => message;
}

final recipeImporterProvider = Provider<RecipeImporter>(
  (ref) => RecipeImporter(ref),
);

class RecipeImporter {
  RecipeImporter(this._ref);

  final Ref _ref;

  /// Reads the recipe at [url]. With [recipeId], the site's photo is also
  /// saved for that recipe.
  Future<ImportedRecipe> importUrl(String url, {String? recipeId}) =>
      _call('importRecipe', {'url': url.trim()}, recipeId);

  /// Reads the recipe from a page opened in the app's own browser. [html]
  /// is the recipe parts of that page; [savedUrl] is the link to keep.
  Future<ImportedRecipe> importHtml({
    required String pageUrl,
    required String html,
    String? savedUrl,
    String? recipeId,
  }) =>
      _call(
        'importRecipeHtml',
        {'url': pageUrl, 'html': html, if (savedUrl != null) 'savedUrl': savedUrl},
        recipeId,
      );

  Future<ImportedRecipe> _call(
    String name,
    Map<String, Object?> data,
    String? recipeId,
  ) async {
    final session = await _ref.read(sessionProvider.future);
    if (session == null) throw StateError('Not signed in');
    final callable = _ref.read(functionsProvider).httpsCallable(
          name,
          options: HttpsCallableOptions(timeout: const Duration(seconds: 70)),
        );
    try {
      final result = await callable.call<Map<Object?, Object?>>({
        ...data,
        if (recipeId != null) 'householdId': session.householdId,
        if (recipeId != null) 'recipeId': recipeId,
      });
      return ImportedRecipe.fromJson(
        result.data.map((k, v) => MapEntry(k.toString(), v)),
      );
    } on FirebaseFunctionsException catch (e) {
      final details = e.details;
      final code = details is Map ? details['code']?.toString() : null;
      switch (e.code) {
        case 'failed-precondition':
        case 'invalid-argument':
          throw ImportFailure(e.message ?? "Couldn't import that page.", code: code);
        case 'deadline-exceeded':
          throw const ImportFailure('That website took too long to answer.', code: 'timeout');
        case 'unavailable':
          throw const ImportFailure(
            "Couldn't reach the server. Check your connection and try again.",
          );
        default:
          throw const ImportFailure("Couldn't import that page. Please try again.");
      }
    }
  }
}

/// A web address in [text], if there is one (for pasting a whole message).
String? findUrl(String text) {
  final m = RegExp(r'https?://[^\s<>"]+').firstMatch(text);
  return m?.group(0)?.replaceAll(RegExp(r'[).,;!?]+$'), '');
}
