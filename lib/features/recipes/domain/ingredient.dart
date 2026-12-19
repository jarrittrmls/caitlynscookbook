import '../../../core/ingredients/ingredient_parser.dart';
import '../../../core/json.dart';
import '../../../core/units/quantity_format.dart';
import '../../../core/units/units.dart';

/// One ingredient line of a recipe, stored as a map inside the recipe
/// document.
class Ingredient {
  const Ingredient({
    required this.id,
    required this.raw,
    required this.name,
    required this.foodKey,
    this.quantity,
    this.quantityMax,
    this.unit,
    this.note,
    this.section,
  });

  /// Builds an ingredient from a line the user typed or pasted.
  factory Ingredient.fromLine(String id, String line, {String? section}) {
    final p = parseIngredient(line);
    return Ingredient(
      id: id,
      raw: p.raw,
      quantity: p.quantity,
      quantityMax: p.quantityMax,
      unit: p.unit,
      name: p.name,
      note: p.note,
      foodKey: p.foodKey,
      section: section,
    );
  }

  factory Ingredient.fromJson(Json j) {
    // Recipes imported by the server script store only the line as written;
    // parse it here, the same way as a line typed into the editor.
    if (!j.containsKey('name') && j['raw'] is String) {
      return Ingredient.fromLine(
        readString(j, 'id'),
        readString(j, 'raw'),
        section: readStringOrNull(j, 'section'),
      );
    }
    final name = readString(j, 'name', readString(j, 'raw'));
    return Ingredient(
      id: readString(j, 'id'),
      raw: readString(j, 'raw', name),
      quantity: readDouble(j, 'quantity'),
      quantityMax: readDouble(j, 'quantityMax'),
      unit: readStringOrNull(j, 'unit'),
      name: name,
      note: readStringOrNull(j, 'note'),
      foodKey: readStringOrNull(j, 'foodKey') ?? foodKeyFor(name),
      section: readStringOrNull(j, 'section'),
    );
  }

  final String id;
  final String raw;
  final double? quantity;
  final double? quantityMax;
  final String? unit;
  final String name;
  final String? note;
  final String foodKey;

  /// Optional group heading inside the recipe ("Dough", "Sauce").
  final String? section;

  Json toJson() => compact({
        'id': id,
        'raw': raw,
        'quantity': quantity,
        'quantityMax': quantityMax,
        'unit': unit,
        'name': name,
        'note': note,
        'foodKey': foodKey,
        'section': section,
      });

  /// The amount scaled by [factor] (servings wanted / servings in recipe),
  /// e.g. "1½ cups".
  String amount([double factor = 1]) => formatAmount(
        quantity == null ? null : quantity! * factor,
        quantityMax == null ? null : quantityMax! * factor,
        unit,
      );

  /// The amount scaled by [factor] and, when [metric] is set, converted to
  /// metric (true) or US (false) units. Counts and pinches never convert.
  String displayAmount({double factor = 1, bool? metric}) {
    final unitDef = unitByCode(unit);
    final q = quantity;
    if (metric == null || q == null || unitDef == null || !unitDef.canConvert) {
      return amount(factor);
    }
    final alreadyThere = metric
        ? unitDef.system == UnitSystem.metric
        : unitDef.system == UnitSystem.us;
    if (alreadyThere) return amount(factor);

    final low = bestUnitFor(q * factor * unitDef.toBase!, unitDef.dimension,
        metric: metric);
    final max = quantityMax;
    if (max == null) return formatAmount(low.quantity, null, low.unit.code);
    final highQ = max * factor * unitDef.toBase! / low.unit.toBase!;
    return formatAmount(low.quantity, highQ, low.unit.code);
  }

  /// "garlic, minced"
  String get description => note == null ? name : '$name, $note';
}
