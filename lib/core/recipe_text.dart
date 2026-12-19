/// Turning pasted text into recipe parts, and back.
library;

final _stepNumber = RegExp(r'^\s*(?:step\s*)?\d+\s*[.):\-]\s*', caseSensitive: false);
final _blankLines = RegExp(r'\n\s*\n');

/// Splits a method into steps. Blank lines separate steps when there are
/// any; otherwise each line is a step. Leading "1.", "2)", "Step 3:" go.
List<String> splitSteps(String text) {
  final t = text.replaceAll('\r\n', '\n').trim();
  if (t.isEmpty) return const [];
  final chunks = _blankLines.hasMatch(t) ? t.split(_blankLines) : t.split('\n');
  return [
    for (final c in chunks)
      if (c.trim().isNotEmpty)
        c.trim().replaceFirst(_stepNumber, '').replaceAll(RegExp(r'\s*\n\s*'), ' '),
  ];
}

/// One ingredient line, with the section heading it falls under, if any.
typedef IngredientLine = ({String text, String? section});

/// Splits pasted ingredients into lines. A line ending in ":" ("Sauce:")
/// starts a section instead of being an ingredient.
List<IngredientLine> splitIngredientLines(String text) {
  String? section;
  final out = <IngredientLine>[];
  for (final raw in text.replaceAll('\r\n', '\n').split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.endsWith(':') && line.length > 1) {
      section = line.substring(0, line.length - 1).trim();
      continue;
    }
    out.add((text: line, section: section));
  }
  return out;
}

/// The reverse of [splitIngredientLines], for editing an existing recipe.
String joinIngredientLines(List<({String raw, String? section})> items) {
  final buf = StringBuffer();
  String? section;
  for (final i in items) {
    if (i.section != section && i.section != null) {
      if (buf.isNotEmpty) buf.writeln();
      buf.writeln('${i.section}:');
    }
    section = i.section;
    buf.writeln(i.raw);
  }
  return buf.toString().trimRight();
}

final _timerRe = RegExp(
  r'(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*(\d+(?:\.\d+)?))?\s*(hours?|hrs?|minutes?|mins?|seconds?|secs?)\b',
  caseSensitive: false,
);

/// The first cooking time mentioned in a step ("simmer 20-25 minutes" ->
/// 25 minutes), or null. Ranges use the longer time.
Duration? findTimer(String step) {
  final m = _timerRe.firstMatch(step);
  if (m == null) return null;
  final value = double.parse(m.group(2) ?? m.group(1)!);
  final unit = m.group(3)!.toLowerCase();
  final seconds = unit.startsWith('h')
      ? value * 3600
      : unit.startsWith('m')
          ? value * 60
          : value;
  if (seconds <= 0 || seconds > 48 * 3600) return null;
  return Duration(seconds: seconds.round());
}

/// "25 min", "1 hr 30 min", "45 sec".
String formatDuration(Duration d) {
  if (d.inSeconds < 60) return '${d.inSeconds} sec';
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h == 0) return '$m min';
  return m == 0 ? '$h hr' : '$h hr $m min';
}

/// "12:05" or "1:02:05" for a running timer.
String formatClock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}
