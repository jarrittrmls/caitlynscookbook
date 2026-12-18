import '../units/units.dart';

/// What the parser understood from one ingredient line. [raw] is always kept,
/// so a bad parse never loses what the user typed.
class ParsedIngredient {
  const ParsedIngredient({
    required this.raw,
    required this.name,
    required this.foodKey,
    this.quantity,
    this.quantityMax,
    this.unit,
    this.note,
  });

  final String raw;
  final double? quantity;
  final double? quantityMax;

  /// A [UnitDef.code], or null when there is no unit ("3 eggs").
  final String? unit;
  final String name;
  final String? note;

  /// Used to merge shopping-list lines: lower case, singular, without prep
  /// words. "2 cloves garlic, minced" and "1 tsp minced garlic" both give
  /// `garlic`.
  final String foodKey;

  @override
  String toString() =>
      'ParsedIngredient(q: $quantity–$quantityMax, unit: $unit, name: $name, note: $note, key: $foodKey)';
}

const _unicodeFractions = {
  '½': '1/2',
  '⅓': '1/3',
  '⅔': '2/3',
  '¼': '1/4',
  '¾': '3/4',
  '⅕': '1/5',
  '⅖': '2/5',
  '⅗': '3/5',
  '⅘': '4/5',
  '⅙': '1/6',
  '⅚': '5/6',
  '⅛': '1/8',
  '⅜': '3/8',
  '⅝': '5/8',
  '⅞': '7/8',
};

const _number = r'(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)';
final _quantityRe = RegExp('^$_number(?:\\s*(?:-|–|—|to)\\s*$_number)?\\s*');
final _articleRe = RegExp(r'^(a|an|one)\s+', caseSensitive: false);
final _leadingParenRe = RegExp(r'^\(([^)]*)\)\s*');
final _innerParenRe = RegExp(r'\s*\(([^)]*)\)');
final _bulletRe = RegExp(r'^[\-\*•·▢□☐✓✔]+\s*');
final _spacesRe = RegExp(r'\s+');

ParsedIngredient parseIngredient(String raw) {
  var text = _normalize(raw);
  double? quantity;
  double? quantityMax;
  String? unit;
  final notes = <String>[];

  // 1. Quantity: "2", "1 1/2", "1/2", "1.5", "1-2", "2 to 3", or "a"/"an"
  //    before a unit ("a pinch of salt").
  final q = _quantityRe.matchAsPrefix(text);
  if (q != null) {
    quantity = _toNumber(q.group(1)!);
    if (q.group(2) != null) quantityMax = _toNumber(q.group(2)!);
    text = text.substring(q.end);
  } else {
    final a = _articleRe.matchAsPrefix(text);
    if (a != null) {
      final rest = text.substring(a.end);
      if (_takeUnit(rest) != null) {
        quantity = 1;
        text = rest;
      }
    }
  }

  // 2. A size in brackets right after the number: "2 (14 oz) cans".
  final paren = _leadingParenRe.matchAsPrefix(text);
  if (paren != null) {
    notes.add(paren.group(1)!.trim());
    text = text.substring(paren.end);
  }

  // 3. Unit. Only looked for after a quantity, except pinch and dash
  //    ("pinch of salt"), so a name like "Can-do sauce" isn't misread.
  final taken = _takeUnit(text);
  if (taken != null &&
      (quantity != null ||
          taken.unit.dimension == Dimension.other)) {
    unit = taken.unit.code;
    text = taken.rest;
  }
  if (text.toLowerCase().startsWith('of ')) text = text.substring(3);

  // 4. Name and notes: "chicken thighs, cut into strips (about 1 lb)".
  var name = text;
  final comma = name.indexOf(',');
  if (comma >= 0) {
    final after = name.substring(comma + 1).trim();
    if (after.isNotEmpty) notes.add(after);
    name = name.substring(0, comma);
  }
  name = name.replaceAllMapped(_innerParenRe, (m) {
    final inner = m.group(1)!.trim();
    if (inner.isNotEmpty) notes.add(inner);
    return '';
  }).trim();

  // 5. "2 garlic cloves": the unit comes last.
  if (unit == null && quantity != null) {
    final words = name.split(' ');
    if (words.length > 1) {
      final last = matchUnitWord(words.last);
      if (last != null && last.dimension == Dimension.count) {
        unit = last.code;
        name = words.sublist(0, words.length - 1).join(' ');
      }
    }
  }

  if (name.isEmpty) name = raw.trim();

  return ParsedIngredient(
    raw: raw.trim(),
    quantity: quantity,
    quantityMax: quantityMax,
    unit: unit,
    name: name,
    note: notes.isEmpty ? null : notes.join('; '),
    foodKey: foodKeyFor(name),
  );
}

/// Splits pasted text into ingredient lines, skipping blanks.
List<String> splitLines(String text) => text
    .split(RegExp(r'\r?\n'))
    .map((l) => l.trim())
    .where((l) => l.isNotEmpty)
    .toList();

String _normalize(String raw) {
  final buf = StringBuffer();
  final chars = raw.trim().replaceAll('⁄', '/').split('');
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    final frac = _unicodeFractions[c];
    if (frac == null) {
      buf.write(c);
      continue;
    }
    // "2½" -> "2 1/2"; "½cup" -> "1/2 cup"
    if (i > 0 && RegExp(r'\d').hasMatch(chars[i - 1])) buf.write(' ');
    buf.write(frac);
    if (i + 1 < chars.length && chars[i + 1] != ' ') buf.write(' ');
  }
  return buf
      .toString()
      .replaceFirst(_bulletRe, '')
      .replaceAll(_spacesRe, ' ')
      .trim();
}

double _toNumber(String s) {
  final parts = s.trim().split(_spacesRe);
  if (parts.length == 2) return _toNumber(parts[0]) + _toNumber(parts[1]);
  final slash = s.indexOf('/');
  if (slash > 0) {
    final top = double.parse(s.substring(0, slash));
    final bottom = double.parse(s.substring(slash + 1));
    return bottom == 0 ? top : top / bottom;
  }
  return double.parse(s);
}

/// Reads a unit at the start of [text]; tries two words first ("fl oz").
({UnitDef unit, String rest})? _takeUnit(String text) {
  final words = text.split(' ');
  if (words.isEmpty || words.first.isEmpty) return null;
  if (words.length >= 2) {
    final two = matchUnitWord('${words[0]} ${_trimPunct(words[1])}');
    if (two != null) {
      return (unit: two, rest: words.sublist(2).join(' '));
    }
  }
  final one = matchUnitWord(_trimPunct(words[0]));
  if (one == null) return null;
  return (unit: one, rest: words.sublist(1).join(' '));
}

String _trimPunct(String w) =>
    w.endsWith(',') || w.endsWith(';') ? w.substring(0, w.length - 1) : w;

// ---------------------------------------------------------------------------
// Food keys

const _descriptors = {
  'fresh', 'freshly', 'chopped', 'finely', 'roughly', 'coarsely', 'diced',
  'minced', 'sliced', 'thinly', 'thickly', 'grated', 'shredded', 'crushed',
  'peeled', 'seeded', 'deveined', 'boneless', 'skinless', 'large', 'medium',
  'small', 'extra', 'big', 'ripe', 'softened', 'melted', 'cold', 'warm',
  'hot', 'room', 'temperature', 'packed', 'lightly', 'firmly', 'heaping',
  'level', 'divided', 'optional', 'plus', 'more', 'for', 'to', 'taste',
  'about', 'of', 'the', 'and', 'or', 'organic', 'raw', 'uncooked', 'drained',
  'rinsed', 'trimmed', 'halved', 'quartered', 'cubed', 'julienned', 'beaten',
  'whisked', 'sifted', 'all', 'purpose', 'unsalted', 'salted', 'kosher',
  'sea', 'flaky', 'table', 'virgin', 'good', 'quality', 'whole', 'cut',
  'into', 'pieces', 'inch', 'cm',
};

const _irregular = {
  'leaves': 'leaf',
  'halves': 'half',
  'loaves': 'loaf',
  'knives': 'knife',
  'cookies': 'cookie',
  'brownies': 'brownie',
  'smoothies': 'smoothie',
  'calories': 'calorie',
};

const _keepAsIs = {
  'molasses', 'hummus', 'couscous', 'asparagus', 'swiss', 'grits', 'citrus',
  'octopus', 'lettuce', 'cheese', 'rice', 'juice', 'sauce', 'spice',
};

String foodKeyFor(String name) {
  // \p{L} keeps accented letters: "jalapeños" -> "jalapeño".
  final cleaned = name
      .toLowerCase()
      .replaceAll(RegExp(r"[^\p{L}\s\-']", unicode: true), ' ');
  final words = cleaned
      .split(RegExp(r"[\s\-]+"))
      .map((w) => w.replaceAll("'", ''))
      .where((w) => w.isNotEmpty && !_descriptors.contains(w))
      .toList();
  if (words.isEmpty) return name.toLowerCase().trim();
  words[words.length - 1] = singularize(words.last);
  return words.join(' ');
}

String singularize(String w) {
  if (_irregular.containsKey(w)) return _irregular[w]!;
  if (w.length <= 3 || _keepAsIs.contains(w)) return w;
  if (w.endsWith('ies')) return '${w.substring(0, w.length - 3)}y';
  if (w.endsWith('oes')) return w.substring(0, w.length - 2);
  for (final end in const ['ches', 'shes', 'xes', 'sses', 'zes']) {
    if (w.endsWith(end)) return w.substring(0, w.length - 2);
  }
  if (w.endsWith('s') &&
      !w.endsWith('ss') &&
      !w.endsWith('us') &&
      !w.endsWith('is')) {
    return w.substring(0, w.length - 1);
  }
  return w;
}
