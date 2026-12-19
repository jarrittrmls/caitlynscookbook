import '../../../core/json.dart';

enum MealType {
  breakfast('Breakfast'),
  lunch('Lunch'),
  dinner('Dinner'),
  snack('Snack');

  const MealType(this.label);
  final String label;

  static MealType parse(String? v) => MealType.values.firstWhere(
        (m) => m.name == v,
        orElse: () => MealType.dinner,
      );
}

/// `households/{hid}/plan/{id}`: one meal in one slot on one day. Holds
/// either a recipe or a free-text note ("Leftovers", "Eating out").
class PlanEntry {
  const PlanEntry({
    required this.id,
    required this.date,
    required this.mealType,
    this.recipeId,
    this.recipeTitle,
    this.thumbPath,
    this.thumbUrl,
    this.note,
    this.servings,
    this.sortOrder = 0,
    this.addedBy,
    this.addedByName,
  });

  factory PlanEntry.fromJson(String id, Json j) => PlanEntry(
        id: id,
        date: readString(j, 'date'),
        mealType: MealType.parse(readStringOrNull(j, 'mealType')),
        recipeId: readStringOrNull(j, 'recipeId'),
        recipeTitle: readStringOrNull(j, 'recipeTitle'),
        thumbPath: readStringOrNull(j, 'thumbPath'),
        thumbUrl: readStringOrNull(j, 'thumbUrl'),
        note: readStringOrNull(j, 'note'),
        servings: readDouble(j, 'servings'),
        sortOrder: readInt(j, 'sortOrder') ?? 0,
        addedBy: readStringOrNull(j, 'addedBy'),
        addedByName: readStringOrNull(j, 'addedByName'),
      );

  final String id;

  /// "2026-12-18"; see [dateKey].
  final String date;
  final MealType mealType;
  final String? recipeId;

  /// Copied from the recipe so the week view needn't load every recipe;
  /// rewritten whenever the recipe's title or photo changes.
  final String? recipeTitle;
  final String? thumbPath;
  final String? thumbUrl;
  final String? note;
  final double? servings;
  final int sortOrder;
  final String? addedBy;
  final String? addedByName;

  bool get isNote => recipeId == null;

  Json toJson() => compact({
        'date': date,
        'mealType': mealType.name,
        'recipeId': recipeId,
        'recipeTitle': recipeTitle,
        'thumbPath': thumbPath,
        'thumbUrl': thumbUrl,
        'note': note,
        'servings': servings,
        'sortOrder': sortOrder,
        'addedBy': addedBy,
        'addedByName': addedByName,
      });
}
