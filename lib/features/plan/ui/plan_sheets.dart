import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../../../core/widgets/recipe_photo.dart';
import '../../recipes/data/recipes_providers.dart';
import '../../recipes/domain/recipe.dart';
import '../domain/plan_entry.dart';

/// A day and meal slot picked by [pickDayAndSlot].
typedef DaySlot = ({DateTime date, MealType mealType});

/// Asks which day (next 3 weeks) and which meal slot. Used by "Add to plan"
/// on a recipe and by "Move to..." on a planned meal.
Future<DaySlot?> pickDayAndSlot(
  BuildContext context, {
  required String title,
  required List<MealType> mealTypes,
  DateTime? initialDate,
  MealType initialType = MealType.dinner,
}) {
  return showModalBottomSheet<DaySlot>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _DaySlotSheet(
      title: title,
      mealTypes: mealTypes,
      initialDate: initialDate,
      initialType: initialType,
    ),
  );
}

class _DaySlotSheet extends StatefulWidget {
  const _DaySlotSheet({
    required this.title,
    required this.mealTypes,
    required this.initialDate,
    required this.initialType,
  });

  final String title;
  final List<MealType> mealTypes;
  final DateTime? initialDate;
  final MealType initialType;

  @override
  State<_DaySlotSheet> createState() => _DaySlotSheetState();
}

class _DaySlotSheetState extends State<_DaySlotSheet> {
  late DateTime _date = dayOnly(widget.initialDate ?? DateTime.now());
  late MealType _type = widget.mealTypes.contains(widget.initialType)
      ? widget.initialType
      : (widget.mealTypes.isEmpty ? MealType.dinner : widget.mealTypes.last);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = dayOnly(DateTime.now());
    final first = _date.isBefore(today) ? _date : today;
    final days = [for (var i = 0; i < 21; i++) addDays(first, i)];
    final types = widget.mealTypes.isEmpty ? MealType.values : widget.mealTypes;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 16),
            const Text('Day', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            SizedBox(
              height: 72,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: days.length,
                separatorBuilder: (context, index) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final d = days[i];
                  final selected = isSameDay(d, _date);
                  return _DayChip(
                    date: d,
                    selected: selected,
                    isToday: isSameDay(d, today),
                    onTap: () => setState(() => _date = d),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            const Text('Meal', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final t in types)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: _type == t,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.pop(context, (date: _date, mealType: _type)),
              child: Text('${_type.label} on ${shortDate(_date)}'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.date,
    required this.selected,
    required this.isToday,
    required this.onTap,
  });

  final DateTime date;
  final bool selected;
  final bool isToday;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      label: shortDate(date),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 54,
          decoration: BoxDecoration(
            color: selected ? scheme.primary : null,
            border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                isToday ? 'Today' : weekdayShort(date),
                style: TextStyle(
                  fontSize: 12,
                  color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
              ),
              Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: selected ? scheme.onPrimary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the person chose to put in a meal slot.
sealed class MealChoice {
  const MealChoice();
}

class RecipeChoice extends MealChoice {
  const RecipeChoice(this.recipe);
  final Recipe recipe;
}

class NoteChoice extends MealChoice {
  const NoteChoice(this.note);
  final String note;
}

/// Pick a recipe (search, favorites first) or a quick note for a slot.
Future<MealChoice?> showAddMealSheet(
  BuildContext context, {
  required DateTime date,
  required MealType mealType,
}) {
  return showModalBottomSheet<MealChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (ctx, scroll) => _AddMealSheet(
        scroll: scroll,
        title: '${mealType.label} · ${shortDate(date)}',
      ),
    ),
  );
}

class _AddMealSheet extends ConsumerStatefulWidget {
  const _AddMealSheet({required this.scroll, required this.title});

  final ScrollController scroll;
  final String title;

  @override
  ConsumerState<_AddMealSheet> createState() => _AddMealSheetState();
}

class _AddMealSheetState extends ConsumerState<_AddMealSheet> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _customNote() async {
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final c = TextEditingController();
        return AlertDialog(
          title: const Text('Add a note'),
          content: TextField(
            controller: c,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: "e.g. Pizza night at Mom's"),
            onSubmitted: (v) => Navigator.pop(ctx, v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Add')),
          ],
        );
      },
    );
    if (note != null && note.trim().isNotEmpty && mounted) {
      Navigator.pop(context, NoteChoice(note.trim()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recipes = ref.watch(recipesProvider);
    final all = recipes.hasValue ? recipes.requireValue : <Recipe>[];
    final query = _search.text.trim().toLowerCase();
    final matches = all
        .where((r) => query.isEmpty || r.title.toLowerCase().contains(query))
        .toList()
      ..sort((a, b) {
        // Favorites first, then most often cooked, then A–Z.
        if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
        final byCooked = b.timesCooked.compareTo(a.timesCooked);
        return byCooked != 0 ? byCooked : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });

    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(
          widget.title,
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final note in const ['Leftovers', 'Eating out'])
              ActionChip(
                label: Text(note),
                onPressed: () => Navigator.pop(context, NoteChoice(note)),
              ),
            ActionChip(
              avatar: const Icon(Icons.edit_note, size: 18),
              label: const Text('Write a note'),
              onPressed: _customNote,
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search recipes',
            prefixIcon: const Icon(Icons.search),
            filled: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(24),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (recipes.isLoading && all.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
        for (final r in matches)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: RecipePhoto(url: r.listPhotoUrl, seed: r.id, size: 44),
            title: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: r.favorite ? const Text('Favorite') : null,
            onTap: () => Navigator.pop(context, RecipeChoice(r)),
          ),
        if (!recipes.isLoading && matches.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No recipes match.', textAlign: TextAlign.center),
          ),
      ],
    );
  }
}
