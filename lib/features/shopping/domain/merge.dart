import '../../../core/units/quantity_format.dart';
import '../../../core/units/units.dart';
import 'shopping_item.dart';

/// The combined amount for one shopping line: a main quantity and unit, plus
/// any amounts that couldn't be added to it ("+ 1 tsp" next to cloves).
class MergedAmount {
  const MergedAmount({this.quantity, this.unit, this.extra});

  final double? quantity;
  final String? unit;
  final String? extra;

  /// "4 cloves + 1 tsp", "2½ lb", "3", or "" when nothing was measured.
  String get label {
    final main = formatAmount(quantity, null, unit);
    if (extra == null) return main;
    return main.isEmpty ? extra! : '$main + $extra';
  }
}

/// Adds up the amounts in [sources] (all for the same food).
///
/// - Volumes are added together whatever their unit (½ cup + 2 tbsp), and
///   so are weights; each total is shown in a natural unit.
/// - Counted things are added per unit (cloves with cloves, cans with
///   cans); plain numbers ("3 eggs") are added together.
/// - Pinches, dashes and "to taste" amounts don't add up to anything to buy,
///   so they only appear when there is nothing else.
MergedAmount mergeAmounts(Iterable<ShoppingSource> sources, {bool metric = false}) {
  var volume = 0.0;
  var mass = 0.0;
  final counts = <String, double>{}; // unit code, or '' for no unit
  final small = <String, double>{};

  for (final s in sources) {
    final q = s.quantity;
    if (q == null || q <= 0) continue;
    final unit = unitByCode(s.unit);
    if (unit == null) {
      counts[''] = (counts[''] ?? 0) + q;
    } else if (unit.dimension == Dimension.volume) {
      volume += q * unit.toBase!;
    } else if (unit.dimension == Dimension.mass) {
      mass += q * unit.toBase!;
    } else if (unit.dimension == Dimension.count) {
      counts[unit.code] = (counts[unit.code] ?? 0) + q;
    } else {
      small[unit.code] = (small[unit.code] ?? 0) + q;
    }
  }

  final parts = <({double quantity, String? unit})>[];
  // Counted pieces first ("3 onions"), then weight, then volume.
  final plain = counts.remove('');
  if (plain != null) parts.add((quantity: plain, unit: null));
  for (final e in counts.entries) {
    parts.add((quantity: e.value, unit: e.key));
  }
  if (mass > 0) {
    final b = bestUnitFor(mass, Dimension.mass, metric: metric);
    parts.add((quantity: b.quantity, unit: b.unit.code));
  }
  if (volume > 0) parts.add(_shoppingVolume(volume, metric));
  if (parts.isEmpty) {
    for (final e in small.entries) {
      parts.add((quantity: e.value, unit: e.key));
    }
  }
  if (parts.isEmpty) return const MergedAmount();

  final first = parts.first;
  final rest = parts.skip(1).map((p) => formatAmount(p.quantity, null, p.unit)).toList();
  return MergedAmount(
    quantity: _tidy(first.quantity),
    unit: first.unit,
    extra: rest.isEmpty ? null : rest.join(' + '),
  );
}

/// Converting through ml or g leaves tiny errors (1 lb + 2 lb comes back as
/// 2.9999999999999996 lb); round them away before the amount is stored.
double _tidy(double q) => (q * 1e6).round() / 1e6;

/// Like [bestUnitFor], but a big amount of milk or stock reads better in
/// quarts or gallons than as "18 cups".
({double quantity, String? unit}) _shoppingVolume(double ml, bool metric) {
  if (!metric) {
    final gallon = unitByCode('gallon')!;
    final quart = unitByCode('quart')!;
    if (ml >= gallon.toBase!) return (quantity: ml / gallon.toBase!, unit: 'gallon');
    if (ml >= quart.toBase! * 2) return (quantity: ml / quart.toBase!, unit: 'quart');
  }
  final b = bestUnitFor(ml, Dimension.volume, metric: metric);
  return (quantity: b.quantity, unit: b.unit.code);
}

/// "Garlic" from "garlic", "minced garlic" and "garlic cloves": the shortest
/// name people used, with a capital first letter.
String bestName(Iterable<String> names) {
  final cleaned = names.map((n) => n.trim()).where((n) => n.isNotEmpty).toList();
  if (cleaned.isEmpty) return 'Item';
  cleaned.sort((a, b) => a.length.compareTo(b.length));
  final n = cleaned.first;
  return n[0].toUpperCase() + n.substring(1);
}

/// "Tikka masala, Black bean tacos" (each recipe once).
String sourceSummary(Iterable<ShoppingSource> sources) {
  final titles = <String>[];
  for (final s in sources) {
    if (s.recipeTitle.isNotEmpty && !titles.contains(s.recipeTitle)) {
      titles.add(s.recipeTitle);
    }
  }
  return titles.join(', ');
}
