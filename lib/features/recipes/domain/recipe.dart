import '../../../core/json.dart';
import 'ingredient.dart';

enum Difficulty { easy, medium, hard }

/// One step of a recipe's method.
class RecipeStep {
  const RecipeStep({required this.id, required this.text, this.section});

  factory RecipeStep.fromJson(Json j) => RecipeStep(
        id: readString(j, 'id'),
        text: readString(j, 'text'),
        section: readStringOrNull(j, 'section'),
      );

  final String id;
  final String text;
  final String? section;

  Json toJson() => compact({'id': id, 'text': text, 'section': section});
}

/// Dietary flags carried over from the old app.
class Dietary {
  const Dietary({
    this.glutenFree = false,
    this.dairyFree = false,
    this.vegan = false,
    this.vegetarian = false,
  });

  factory Dietary.fromJson(Json j) => Dietary(
        glutenFree: readBool(j, 'glutenFree'),
        dairyFree: readBool(j, 'dairyFree'),
        vegan: readBool(j, 'vegan'),
        vegetarian: readBool(j, 'vegetarian'),
      );

  final bool glutenFree;
  final bool dairyFree;
  final bool vegan;
  final bool vegetarian;

  Json toJson() => {
        'glutenFree': glutenFree,
        'dairyFree': dairyFree,
        'vegan': vegan,
        'vegetarian': vegetarian,
      };
}

/// Who shared a recipe that was saved from a share link.
class SharedFrom {
  const SharedFrom({required this.uid, required this.name, this.shareId});

  factory SharedFrom.fromJson(Json j) => SharedFrom(
        uid: readString(j, 'uid'),
        name: readString(j, 'name'),
        shareId: readStringOrNull(j, 'shareId'),
      );

  final String uid;
  final String name;

  /// The link it was saved from, so saving it again opens this copy.
  final String? shareId;

  Json toJson() => compact({'uid': uid, 'name': name, 'shareId': shareId});
}

/// `households/{hid}/recipes/{id}`
class Recipe {
  const Recipe({
    required this.id,
    required this.title,
    this.description,
    this.photoPath,
    this.thumbPath,
    this.photoUrl,
    this.thumbUrl,
    this.sourceUrl,
    this.sourceName,
    this.servings,
    this.prepMinutes,
    this.cookMinutes,
    this.ingredients = const [],
    this.steps = const [],
    this.collectionIds = const [],
    this.tags = const [],
    this.dietary = const Dietary(),
    this.difficulty,
    this.cost,
    this.favorite = false,
    this.rating,
    this.notes,
    this.timesCooked = 0,
    this.lastCookedAt,
    this.createdBy,
    this.sharedFrom,
    this.shareId,
    this.legacyId,
    this.createdAt,
    this.updatedAt,
  });

  factory Recipe.fromJson(String id, Json j) {
    final sharedFrom = readMap(j, 'sharedFrom');
    return Recipe(
      id: id,
      title: readString(j, 'title', 'Untitled recipe'),
      description: readStringOrNull(j, 'description'),
      photoPath: readStringOrNull(j, 'photoPath'),
      thumbPath: readStringOrNull(j, 'thumbPath'),
      photoUrl: readStringOrNull(j, 'photoUrl'),
      thumbUrl: readStringOrNull(j, 'thumbUrl'),
      sourceUrl: readStringOrNull(j, 'sourceUrl'),
      sourceName: readStringOrNull(j, 'sourceName'),
      servings: readDouble(j, 'servings'),
      prepMinutes: readInt(j, 'prepMinutes'),
      cookMinutes: readInt(j, 'cookMinutes'),
      ingredients: readObjectList(j, 'ingredients', Ingredient.fromJson),
      steps: readObjectList(j, 'steps', RecipeStep.fromJson),
      collectionIds: readStringList(j, 'collectionIds'),
      tags: readStringList(j, 'tags'),
      dietary: Dietary.fromJson(readMap(j, 'dietary')),
      difficulty: _difficulty(readStringOrNull(j, 'difficulty')),
      cost: readInt(j, 'cost'),
      favorite: readBool(j, 'favorite'),
      rating: readInt(j, 'rating'),
      notes: readStringOrNull(j, 'notes'),
      timesCooked: readInt(j, 'timesCooked') ?? 0,
      lastCookedAt: readDate(j, 'lastCookedAt'),
      createdBy: readStringOrNull(j, 'createdBy'),
      sharedFrom: sharedFrom.isEmpty ? null : SharedFrom.fromJson(sharedFrom),
      shareId: readStringOrNull(j, 'shareId'),
      legacyId: readStringOrNull(j, 'legacyId'),
      createdAt: readDate(j, 'createdAt'),
      updatedAt: readDate(j, 'updatedAt'),
    );
  }

  final String id;
  final String title;
  final String? description;

  /// Cloud Storage paths, e.g. `households/h1/recipes/r1/p1.jpg`.
  final String? photoPath;
  final String? thumbPath;

  /// Download URLs for the two files, saved with the recipe so lists can
  /// show photos without asking Storage for each one.
  final String? photoUrl;
  final String? thumbUrl;

  /// The small photo if there is one, else the large one.
  String? get listPhotoUrl => thumbUrl ?? photoUrl;

  final String? sourceUrl;
  final String? sourceName;
  final double? servings;
  final int? prepMinutes;
  final int? cookMinutes;
  final List<Ingredient> ingredients;
  final List<RecipeStep> steps;
  final List<String> collectionIds;
  final List<String> tags;
  final Dietary dietary;
  final Difficulty? difficulty;

  /// 1 (cheap) to 3 (pricey).
  final int? cost;
  final bool favorite;

  /// 1 to 5 stars.
  final int? rating;
  final String? notes;
  final int timesCooked;
  final DateTime? lastCookedAt;
  final String? createdBy;
  final SharedFrom? sharedFrom;

  /// This recipe's share link (`shares/{shareId}`), while it's shared.
  final String? shareId;

  /// The document id this recipe had in the old app's `meals` collection.
  final String? legacyId;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// True for recipes that are only a saved website (most of the old app's).
  bool get isLinkOnly =>
      ingredients.isEmpty && steps.isEmpty && sourceUrl != null;

  int? get totalMinutes {
    if (prepMinutes == null && cookMinutes == null) return null;
    return (prepMinutes ?? 0) + (cookMinutes ?? 0);
  }

  Json toJson() => compact({
        'title': title,
        'description': description,
        'photoPath': photoPath,
        'thumbPath': thumbPath,
        'photoUrl': photoUrl,
        'thumbUrl': thumbUrl,
        'sourceUrl': sourceUrl,
        'sourceName': sourceName,
        'servings': servings,
        'prepMinutes': prepMinutes,
        'cookMinutes': cookMinutes,
        'ingredients': [for (final i in ingredients) i.toJson()],
        'steps': [for (final s in steps) s.toJson()],
        'collectionIds': collectionIds,
        'tags': tags,
        'dietary': dietary.toJson(),
        'difficulty': difficulty?.name,
        'cost': cost,
        'favorite': favorite,
        'rating': rating,
        'notes': notes,
        'timesCooked': timesCooked,
        'lastCookedAt': lastCookedAt,
        'createdBy': createdBy,
        'sharedFrom': sharedFrom?.toJson(),
        'shareId': shareId,
        'legacyId': legacyId,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      });

  Recipe copyWith({
    String? title,
    String? description,
    String? photoPath,
    String? thumbPath,
    String? photoUrl,
    String? thumbUrl,
    String? sourceUrl,
    String? sourceName,
    double? servings,
    int? prepMinutes,
    int? cookMinutes,
    List<Ingredient>? ingredients,
    List<RecipeStep>? steps,
    List<String>? collectionIds,
    List<String>? tags,
    Dietary? dietary,
    Difficulty? difficulty,
    int? cost,
    bool? favorite,
    int? rating,
    String? notes,
    int? timesCooked,
    DateTime? lastCookedAt,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? shareId,
    bool clearShareId = false,
  }) =>
      Recipe(
        id: id,
        title: title ?? this.title,
        description: description ?? this.description,
        photoPath: photoPath ?? this.photoPath,
        thumbPath: thumbPath ?? this.thumbPath,
        photoUrl: photoUrl ?? this.photoUrl,
        thumbUrl: thumbUrl ?? this.thumbUrl,
        sourceUrl: sourceUrl ?? this.sourceUrl,
        sourceName: sourceName ?? this.sourceName,
        servings: servings ?? this.servings,
        prepMinutes: prepMinutes ?? this.prepMinutes,
        cookMinutes: cookMinutes ?? this.cookMinutes,
        ingredients: ingredients ?? this.ingredients,
        steps: steps ?? this.steps,
        collectionIds: collectionIds ?? this.collectionIds,
        tags: tags ?? this.tags,
        dietary: dietary ?? this.dietary,
        difficulty: difficulty ?? this.difficulty,
        cost: cost ?? this.cost,
        favorite: favorite ?? this.favorite,
        rating: rating ?? this.rating,
        notes: notes ?? this.notes,
        timesCooked: timesCooked ?? this.timesCooked,
        lastCookedAt: lastCookedAt ?? this.lastCookedAt,
        createdBy: createdBy ?? this.createdBy,
        sharedFrom: sharedFrom,
        shareId: clearShareId ? null : (shareId ?? this.shareId),
        legacyId: legacyId,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  static Difficulty? _difficulty(String? v) {
    for (final d in Difficulty.values) {
      if (d.name == v) return d;
    }
    return null;
  }
}

/// `households/{hid}/collections/{id}` (replaces the old categories).
class RecipeCollection {
  const RecipeCollection({
    required this.id,
    required this.name,
    required this.color,
    this.sortOrder = 0,
  });

  factory RecipeCollection.fromJson(String id, Json j) => RecipeCollection(
        id: id,
        name: readString(j, 'name', 'Untitled'),
        color: readInt(j, 'color') ?? 0xFFF3C9A8,
        sortOrder: readInt(j, 'sortOrder') ?? 0,
      );

  final String id;
  final String name;

  /// ARGB, e.g. 0xFFF3C9A8.
  final int color;
  final int sortOrder;

  Json toJson() => {'name': name, 'color': color, 'sortOrder': sortOrder};
}
