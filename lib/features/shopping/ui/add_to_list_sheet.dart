import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../../../core/json.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/common.dart';
import '../data/shopping_providers.dart';
import '../domain/list_builder.dart';
import '../domain/merge.dart';

/// Shows the ingredients about to go on the list, combined, with a tick
/// box each. Pass [weekStart] to add a week of planned meals (with a choice
/// of this week or next), or [meal] to add one recipe. Returns how many
/// lines were added or topped up, or null if nothing was saved.
Future<int?> showAddToListSheet(
  BuildContext context, {
  String? weekStart,
  int weekStartsOn = DateTime.monday,
  MealToShop? meal,
}) {
  assert(weekStart != null || meal != null);
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (ctx, scroll) => _AddToListSheet(
        scroll: scroll,
        weekStart: weekStart,
        weekStartsOn: weekStartsOn,
        meal: meal,
      ),
    ),
  );
}

class _AddToListSheet extends ConsumerStatefulWidget {
  const _AddToListSheet({
    required this.scroll,
    required this.weekStart,
    required this.weekStartsOn,
    required this.meal,
  });

  final ScrollController scroll;
  final String? weekStart;
  final int weekStartsOn;
  final MealToShop? meal;

  @override
  ConsumerState<_AddToListSheet> createState() => _AddToListSheetState();
}

class _AddToListSheetState extends ConsumerState<_AddToListSheet> {
  late String? _week = widget.weekStart;
  Future<CandidateResult>? _load;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<CandidateResult> _fetch() async {
    final notifier = ref.read(shoppingProvider.notifier);
    final meals = widget.meal != null
        ? [widget.meal!]
        : await notifier.mealsForWeek(_week!);
    return notifier.candidatesFor(meals);
  }

  void _reload() => setState(() => _load = _fetch());

  Future<void> _save(List<ListCandidate> all) async {
    setState(() => _saving = true);
    try {
      final n = await ref
          .read(shoppingProvider.notifier)
          .addCandidates(all.where((c) => c.selected).toList());
      if (mounted) Navigator.pop(context, n);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = widget.meal != null
        ? 'Add ${widget.meal!.recipe.title}'
        : 'Add meals to the list';

    return FutureBuilder<CandidateResult>(
      future: _load,
      builder: (context, snap) {
        final result = snap.data;
        final candidates = result?.candidates ?? const <ListCandidate>[];
        final selected = candidates.where((c) => c.selected).length;

        Widget body;
        if (snap.hasError) {
          body = EmptyState(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load the meals",
            message: friendlyError(snap.error),
            actionLabel: 'Try again',
            onAction: _reload,
          );
        } else if (result == null) {
          body = const Center(child: CircularProgressIndicator());
        } else if (candidates.isEmpty) {
          body = EmptyState(
            icon: Icons.shopping_basket_outlined,
            title: result.skippedMeals > 0
                ? 'Already on the list'
                : 'No ingredients to add',
            message: result.skippedMeals > 0
                ? "This week's meals were added to the list before."
                : widget.meal != null
                    ? "This recipe doesn't have any ingredients yet."
                    : 'Plan some meals with recipes for this week first.',
          );
        } else {
          body = _CandidateList(
            scroll: widget.scroll,
            candidates: candidates,
            skippedMeals: result.skippedMeals,
            onChanged: () => setState(() {}),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                title,
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
            if (widget.weekStart != null) _weekPicker(),
            Expanded(child: body),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  onPressed: (_saving || selected == 0)
                      ? null
                      : () => _save(candidates),
                  child: Text(
                    _saving
                        ? 'Adding…'
                        : selected == 0
                            ? 'Nothing selected'
                            : 'Add $selected item${selected == 1 ? '' : 's'}',
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _weekPicker() {
    final shown = parseDateKey(widget.weekStart!);
    final thisWeek = weekStartFor(DateTime.now(), widget.weekStartsOn);
    final weeks = <DateTime>{
      shown,
      addDays(shown, 7),
    }.toList();
    String label(DateTime w) {
      if (isSameDay(w, thisWeek)) return 'This week';
      if (isSameDay(w, addDays(thisWeek, 7))) return 'Next week';
      return weekLabel(w);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: SegmentedButton<String>(
        segments: [
          for (final w in weeks)
            ButtonSegment(value: keyOf(w), label: Text(label(w))),
        ],
        selected: {_week!},
        onSelectionChanged: (s) {
          _week = s.first;
          _reload();
        },
      ),
    );
  }
}

class _CandidateList extends StatelessWidget {
  const _CandidateList({
    required this.scroll,
    required this.candidates,
    required this.skippedMeals,
    required this.onChanged,
  });

  final ScrollController scroll;
  final List<ListCandidate> candidates;
  final int skippedMeals;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final toBuy = candidates.where((c) => !c.staple).toList();
    final staples = candidates.where((c) => c.staple).toList();
    final allOn = toBuy.every((c) => c.selected);

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        if (skippedMeals > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '$skippedMeals meal${skippedMeals == 1 ? ' was' : 's were'} '
              'added before, so ${skippedMeals == 1 ? "it's" : "they're"} left out.',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
        if (toBuy.isNotEmpty) ...[
          Row(
            children: [
              const Expanded(child: SectionLabel('To buy')),
              TextButton(
                onPressed: () {
                  for (final c in toBuy) {
                    c.selected = !allOn;
                  }
                  onChanged();
                },
                child: Text(allOn ? 'Select none' : 'Select all'),
              ),
            ],
          ),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final c in toBuy) _CandidateRow(c, onChanged: onChanged),
              ],
            ),
          ),
        ],
        if (staples.isNotEmpty) ...[
          const SizedBox(height: 16),
          const SectionLabel('You usually have these'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final c in staples) _CandidateRow(c, onChanged: onChanged),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CandidateRow extends StatelessWidget {
  const _CandidateRow(this.c, {required this.onChanged});

  final ListCandidate c;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final from = sourceSummary(c.sources);
    final details = [
      if (from.isNotEmpty) from,
      if (c.onListAlready) 'adds to the line on your list',
    ].join(' · ');

    return CheckboxListTile(
      value: c.selected,
      onChanged: (v) {
        c.selected = v ?? false;
        onChanged();
      },
      controlAffinity: ListTileControlAffinity.leading,
      activeColor: AppColors.brown,
      dense: true,
      title: Row(
        children: [
          Expanded(
            child: Text(
              c.name,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
          if (c.amount.label.isNotEmpty)
            Text(
              c.amount.label,
              style: TextStyle(color: muted, fontWeight: FontWeight.w600),
            ),
        ],
      ),
      subtitle: details.isEmpty
          ? null
          : Text(details, maxLines: 2, overflow: TextOverflow.ellipsis),
    );
  }
}
