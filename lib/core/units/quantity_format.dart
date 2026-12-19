import 'units.dart';

const _fractions = <(double, String)>[
  (0.0, ''),
  (1 / 8, '⅛'),
  (1 / 4, '¼'),
  (1 / 3, '⅓'),
  (3 / 8, '⅜'),
  (1 / 2, '½'),
  (5 / 8, '⅝'),
  (2 / 3, '⅔'),
  (3 / 4, '¾'),
  (7 / 8, '⅞'),
  (1.0, ''),
];

/// Formats a quantity the way recipes write it: 1.5 -> "1½", 0.333 -> "⅓",
/// 2 -> "2". Amounts of 10 or more are rounded to whole numbers, and
/// fractions that aren't close to a common one show one decimal place.
String formatQuantity(double value) {
  if (value <= 0) return '0';
  if (value >= 10) return value.round().toString();

  final whole = value.floor();
  final frac = value - whole;
  var best = _fractions.first;
  var bestDiff = double.infinity;
  for (final f in _fractions) {
    final diff = (frac - f.$1).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = f;
    }
  }
  if (bestDiff > 0.04) {
    final s = value.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }
  final w = best.$1 == 1 ? whole + 1 : whole;
  if (w == 0) {
    // Tiny amounts (under ⅛) still show something useful.
    return best.$2.isEmpty ? value.toStringAsFixed(2) : best.$2;
  }
  return '$w${best.$2}';
}

/// "1–2", "½", or "" when there's no quantity.
String formatRange(double? quantity, double? quantityMax) {
  if (quantity == null) return '';
  final low = formatQuantity(quantity);
  if (quantityMax == null || quantityMax <= quantity) return low;
  return '$low–${formatQuantity(quantityMax)}';
}

/// Metric amounts read as decimals: 1.4 kg, 0.5 l, 177 ml.
String formatDecimal(double value) {
  if (value >= 10) return value.round().toString();
  final s = value.toStringAsFixed(1);
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

/// "1½ cups", "2 cloves", "1.4 kg", "3" (no unit), or "" (nothing).
String formatAmount(double? quantity, double? quantityMax, String? unitCode) {
  final unit = unitByCode(unitCode);
  final String q;
  if (unit?.system == UnitSystem.metric && quantity != null) {
    final low = formatDecimal(quantity);
    q = (quantityMax == null || quantityMax <= quantity)
        ? low
        : '$low–${formatDecimal(quantityMax)}';
  } else {
    q = formatRange(quantity, quantityMax);
  }
  if (unit == null) return q;
  final label = unit.label(quantityMax ?? quantity);
  return q.isEmpty ? label : '$q $label';
}
