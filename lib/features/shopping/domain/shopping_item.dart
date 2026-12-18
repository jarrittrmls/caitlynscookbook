import '../../../core/json.dart';

/// Which planned meal asked for part of a shopping line.
class ShoppingSource {
  const ShoppingSource({
    required this.recipeTitle,
    this.planEntryId,
    this.recipeId,
    this.quantity,
    this.unit,
  });

  factory ShoppingSource.fromJson(Json j) => ShoppingSource(
        recipeTitle: readString(j, 'recipeTitle'),
        planEntryId: readStringOrNull(j, 'planEntryId'),
        recipeId: readStringOrNull(j, 'recipeId'),
        quantity: readDouble(j, 'quantity'),
        unit: readStringOrNull(j, 'unit'),
      );

  final String recipeTitle;
  final String? planEntryId;
  final String? recipeId;
  final double? quantity;
  final String? unit;

  Json toJson() => compact({
        'recipeTitle': recipeTitle,
        'planEntryId': planEntryId,
        'recipeId': recipeId,
        'quantity': quantity,
        'unit': unit,
      });
}

/// `households/{hid}/shoppingItems/{id}`: one merged line on the list.
class ShoppingItem {
  const ShoppingItem({
    required this.id,
    required this.name,
    required this.foodKey,
    required this.aisle,
    this.quantity,
    this.unit,
    this.extra,
    this.checked = false,
    this.checkedBy,
    this.manual = false,
    this.sources = const [],
    this.sortOrder = 0,
    this.updatedAt,
  });

  factory ShoppingItem.fromJson(String id, Json j) => ShoppingItem(
        id: id,
        name: readString(j, 'name'),
        foodKey: readString(j, 'foodKey'),
        aisle: readString(j, 'aisle', 'Other'),
        quantity: readDouble(j, 'quantity'),
        unit: readStringOrNull(j, 'unit'),
        extra: readStringOrNull(j, 'extra'),
        checked: readBool(j, 'checked'),
        checkedBy: readStringOrNull(j, 'checkedBy'),
        manual: readBool(j, 'manual'),
        sources: readObjectList(j, 'sources', ShoppingSource.fromJson),
        sortOrder: readInt(j, 'sortOrder') ?? 0,
        updatedAt: readDate(j, 'updatedAt'),
      );

  final String id;
  final String name;
  final String foodKey;
  final String aisle;
  final double? quantity;
  final String? unit;

  /// Amounts that can't be added to [quantity], e.g. "+ 1 tsp" when the
  /// main amount is in cloves.
  final String? extra;
  final bool checked;
  final String? checkedBy;

  /// Typed in by hand rather than added from the plan.
  final bool manual;
  final List<ShoppingSource> sources;
  final int sortOrder;
  final DateTime? updatedAt;

  Json toJson() => compact({
        'name': name,
        'foodKey': foodKey,
        'aisle': aisle,
        'quantity': quantity,
        'unit': unit,
        'extra': extra,
        'checked': checked,
        'checkedBy': checkedBy,
        'manual': manual,
        'sources': [for (final s in sources) s.toJson()],
        'sortOrder': sortOrder,
        'updatedAt': updatedAt,
      });
}
