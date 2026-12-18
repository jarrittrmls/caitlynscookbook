/// The unit table. Firestore stores only a unit's [UnitDef.code]; codes are
/// never renamed, so adding or reordering units can't break saved recipes
/// (the old app's enum strings could).
library;

enum Dimension { volume, mass, count, other }

enum UnitSystem { us, metric, both }

class UnitDef {
  const UnitDef({
    required this.code,
    required this.singular,
    required this.plural,
    required this.dimension,
    this.toBase,
    this.system = UnitSystem.both,
    this.aliases = const [],
  });

  /// Stored in Firestore, e.g. `tbsp`.
  final String code;

  /// Shown in the app: "1 tbsp", "2 tbsp", "1 clove", "2 cloves".
  final String singular;
  final String plural;

  final Dimension dimension;

  /// Millilitres (volume) or grams (mass) in one of this unit; null for
  /// count and other units, which can only be added to themselves.
  final double? toBase;

  final UnitSystem system;

  /// Lower-case words the parser recognises, besides [code], [singular] and
  /// [plural].
  final List<String> aliases;

  String label(double? quantity) =>
      (quantity == null || quantity <= 1) ? singular : plural;

  bool get canConvert => toBase != null;
}

const List<UnitDef> kUnits = [
  // Volume (base: ml)
  UnitDef(code: 'tsp', singular: 'tsp', plural: 'tsp', dimension: Dimension.volume, toBase: 4.92892, system: UnitSystem.us, aliases: ['teaspoon', 'teaspoons', 'tsps']),
  UnitDef(code: 'tbsp', singular: 'tbsp', plural: 'tbsp', dimension: Dimension.volume, toBase: 14.7868, system: UnitSystem.us, aliases: ['tablespoon', 'tablespoons', 'tbs', 'tbl', 'tbsps']),
  UnitDef(code: 'floz', singular: 'fl oz', plural: 'fl oz', dimension: Dimension.volume, toBase: 29.5735, system: UnitSystem.us, aliases: ['fluid ounce', 'fluid ounces', 'fl. oz']),
  UnitDef(code: 'cup', singular: 'cup', plural: 'cups', dimension: Dimension.volume, toBase: 236.588, system: UnitSystem.us, aliases: ['c']),
  UnitDef(code: 'pint', singular: 'pint', plural: 'pints', dimension: Dimension.volume, toBase: 473.176, system: UnitSystem.us, aliases: ['pt', 'pts']),
  UnitDef(code: 'quart', singular: 'quart', plural: 'quarts', dimension: Dimension.volume, toBase: 946.353, system: UnitSystem.us, aliases: ['qt', 'qts']),
  UnitDef(code: 'gallon', singular: 'gallon', plural: 'gallons', dimension: Dimension.volume, toBase: 3785.41, system: UnitSystem.us, aliases: ['gal', 'gals']),
  UnitDef(code: 'ml', singular: 'ml', plural: 'ml', dimension: Dimension.volume, toBase: 1, system: UnitSystem.metric, aliases: ['milliliter', 'milliliters', 'millilitre', 'millilitres', 'mls']),
  UnitDef(code: 'l', singular: 'l', plural: 'l', dimension: Dimension.volume, toBase: 1000, system: UnitSystem.metric, aliases: ['liter', 'liters', 'litre', 'litres', 'ltr']),

  // Mass (base: g)
  UnitDef(code: 'oz', singular: 'oz', plural: 'oz', dimension: Dimension.mass, toBase: 28.3495, system: UnitSystem.us, aliases: ['ounce', 'ounces', 'ozs']),
  UnitDef(code: 'lb', singular: 'lb', plural: 'lb', dimension: Dimension.mass, toBase: 453.592, system: UnitSystem.us, aliases: ['pound', 'pounds', 'lbs']),
  UnitDef(code: 'g', singular: 'g', plural: 'g', dimension: Dimension.mass, toBase: 1, system: UnitSystem.metric, aliases: ['gram', 'grams', 'gr', 'grs']),
  UnitDef(code: 'kg', singular: 'kg', plural: 'kg', dimension: Dimension.mass, toBase: 1000, system: UnitSystem.metric, aliases: ['kilogram', 'kilograms', 'kilo', 'kilos', 'kgs']),

  // Counted things
  UnitDef(code: 'clove', singular: 'clove', plural: 'cloves', dimension: Dimension.count),
  UnitDef(code: 'slice', singular: 'slice', plural: 'slices', dimension: Dimension.count),
  UnitDef(code: 'piece', singular: 'piece', plural: 'pieces', dimension: Dimension.count, aliases: ['pc', 'pcs']),
  UnitDef(code: 'can', singular: 'can', plural: 'cans', dimension: Dimension.count, aliases: ['tin', 'tins']),
  UnitDef(code: 'jar', singular: 'jar', plural: 'jars', dimension: Dimension.count),
  UnitDef(code: 'package', singular: 'package', plural: 'packages', dimension: Dimension.count, aliases: ['pkg', 'pkgs', 'packet', 'packets', 'pack', 'packs']),
  UnitDef(code: 'bunch', singular: 'bunch', plural: 'bunches', dimension: Dimension.count),
  UnitDef(code: 'sprig', singular: 'sprig', plural: 'sprigs', dimension: Dimension.count),
  UnitDef(code: 'head', singular: 'head', plural: 'heads', dimension: Dimension.count),
  UnitDef(code: 'stalk', singular: 'stalk', plural: 'stalks', dimension: Dimension.count),
  UnitDef(code: 'stick', singular: 'stick', plural: 'sticks', dimension: Dimension.count),
  UnitDef(code: 'serving', singular: 'serving', plural: 'servings', dimension: Dimension.count),

  // Amounts too small to add up
  UnitDef(code: 'pinch', singular: 'pinch', plural: 'pinches', dimension: Dimension.other),
  UnitDef(code: 'dash', singular: 'dash', plural: 'dashes', dimension: Dimension.other),
];

final Map<String, UnitDef> _byCode = {for (final u in kUnits) u.code: u};

final Map<String, UnitDef> _byWord = () {
  final map = <String, UnitDef>{};
  for (final u in kUnits) {
    for (final w in [u.code, u.singular, u.plural, ...u.aliases]) {
      map[w.toLowerCase()] = u;
    }
  }
  return map;
}();

UnitDef? unitByCode(String? code) => code == null ? null : _byCode[code];

/// Finds a unit from a word as written in a recipe ("Tbsp.", "cups", "T").
/// A capital "T" means tablespoon and a lower-case "t" teaspoon, as in many
/// handwritten recipes.
UnitDef? matchUnitWord(String word) {
  final w = word.endsWith('.') ? word.substring(0, word.length - 1) : word;
  if (w == 'T' || w == 'Tb' || w == 'Tbsp') return _byCode['tbsp'];
  if (w == 't') return _byCode['tsp'];
  if (w.isEmpty) return null;
  return _byWord[w.toLowerCase()];
}

/// Converts [quantity] of [from] into [to]; null if they can't be converted.
double? convert(double quantity, UnitDef from, UnitDef to) {
  if (from.code == to.code) return quantity;
  if (from.dimension != to.dimension || !from.canConvert || !to.canConvert) {
    return null;
  }
  return quantity * from.toBase! / to.toBase!;
}

/// Picks a natural unit to show [base] ml or g in, e.g. 45 ml -> 3 tbsp,
/// 1500 g -> 1.5 kg.
({double quantity, UnitDef unit}) bestUnitFor(
  double base,
  Dimension dimension, {
  required bool metric,
}) {
  final String code;
  if (dimension == Dimension.volume) {
    if (metric) {
      code = base >= 1000 ? 'l' : 'ml';
    } else if (base >= 236.588 * 0.25) {
      code = 'cup';
    } else if (base >= 14.7868) {
      code = 'tbsp';
    } else {
      code = 'tsp';
    }
  } else if (dimension == Dimension.mass) {
    if (metric) {
      code = base >= 1000 ? 'kg' : 'g';
    } else {
      code = base >= 453.592 * 0.5 ? 'lb' : 'oz';
    }
  } else {
    throw ArgumentError('Only volume and mass can be converted');
  }
  final unit = _byCode[code]!;
  return (quantity: base / unit.toBase!, unit: unit);
}
