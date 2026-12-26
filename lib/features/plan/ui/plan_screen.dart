import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../../../core/json.dart';
import '../../../core/session.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/recipe_photo.dart';
import '../../shopping/ui/add_to_list_sheet.dart';
import '../data/plan_providers.dart';
import '../domain/plan_entry.dart';
import 'plan_sheets.dart';

class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  DateTime? _weekStart;
  final _dayKeys = List.generate(7, (_) => GlobalKey());

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    return AsyncView<Session?>(
      value: session,
      onRetry: () => ref.invalidate(sessionProvider),
      data: (s) => s == null ? const SizedBox.shrink() : _buildWeek(context, s),
    );
  }

  Widget _buildWeek(BuildContext context, Session session) {
    final household = session.household;
    final thisWeek = weekStartFor(DateTime.now(), household.weekStartsOn);
    // Re-aligned in case the household changed which day weeks start on.
    final start = weekStartFor(_weekStart ?? thisWeek, household.weekStartsOn);
    final weekKey = keyOf(start);
    final week = ref.watch(planWeekProvider(weekKey));
    final notifier = ref.read(planWeekProvider(weekKey).notifier);
    final entries = week.hasValue ? week.requireValue : <PlanEntry>[];
    final days = weekDays(start);
    final today = dayOnly(DateTime.now());

    return TabPage(
      title: 'Plan',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isSameDay(start, thisWeek))
            TextButton(
              onPressed: () => setState(() => _weekStart = thisWeek),
              child: const Text('This week'),
            ),
          PopupMenuButton<String>(
            tooltip: 'Plan options',
            onSelected: (v) {
              if (v == 'shop') _addWeekToList(session, weekKey);
              if (v == 'copy') _copyLastWeek(notifier);
              if (v == 'slots') _editSlots(session);
              if (v == 'weekStart') _toggleWeekStart(session);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'shop', child: Text('Add week to shopping list')),
              const PopupMenuItem(value: 'copy', child: Text('Copy last week')),
              const PopupMenuItem(value: 'slots', child: Text('Meal slots')),
              PopupMenuItem(
                value: 'weekStart',
                child: Text(
                  household.weekStartsOn == DateTime.monday
                      ? 'Start weeks on Sunday'
                      : 'Start weeks on Monday',
                ),
              ),
            ],
          ),
        ],
      ),
      onRefresh: notifier.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          _WeekStrip(
            start: start,
            today: today,
            plannedDays: {for (final e in entries) e.date},
            onPrevious: () => setState(() => _weekStart = addDays(start, -7)),
            onNext: () => setState(() => _weekStart = addDays(start, 7)),
            onDay: (i) {
              final ctx = _dayKeys[i].currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 250));
              }
            },
          ),
          const SizedBox(height: 14),
          if (week.hasError && !week.hasValue)
            EmptyState(
              icon: Icons.cloud_off_outlined,
              title: "Couldn't load this week",
              message: friendlyError(week.error),
              actionLabel: 'Try again',
              onAction: () => ref.invalidate(planWeekProvider(weekKey)),
            )
          else if (!week.hasValue)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else
            for (final (i, day) in days.indexed)
              _DayCard(
                key: _dayKeys[i],
                day: day,
                isToday: isSameDay(day, today),
                entries: entries.where((e) => e.date == keyOf(day)).toList(),
                mealTypes: household.mealTypes,
                showWho: household.memberUids.length > 1,
                onAdd: (type) => _add(notifier, day, type),
                onOpen: _open,
                onMenu: (e) => _entryMenu(notifier, household.mealTypes, e),
                onDrop: (e, type) => _move(notifier, e, keyOf(day), type),
              ),
        ],
      ),
    );
  }

  Future<void> _add(PlanWeekNotifier notifier, DateTime day, MealType type) async {
    final choice = await showAddMealSheet(context, date: day, mealType: type);
    if (choice == null) return;
    try {
      switch (choice) {
        case RecipeChoice(:final recipe):
          await notifier.add(date: keyOf(day), mealType: type, recipe: recipe);
        case NoteChoice(:final note):
          await notifier.add(date: keyOf(day), mealType: type, note: note);
      }
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  void _open(PlanEntry e) {
    final id = e.recipeId;
    if (id != null) context.push('/plan/recipe/$id');
  }

  Future<void> _move(PlanWeekNotifier notifier, PlanEntry e, String date, MealType type) async {
    if (e.date == date && e.mealType == type) return;
    await HapticFeedback.selectionClick();
    try {
      await notifier.move(e, date: date, mealType: type);
    } catch (err) {
      if (mounted) showMessage(context, friendlyError(err));
    }
  }

  Future<void> _entryMenu(PlanWeekNotifier notifier, List<MealType> types, PlanEntry e) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (e.recipeId != null)
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('Open recipe'),
                onTap: () => Navigator.pop(ctx, 'open'),
              ),
            ListTile(
              leading: const Icon(Icons.event_repeat),
              title: const Text('Move to another day'),
              onTap: () => Navigator.pop(ctx, 'move'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Remove from plan'),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'open':
        _open(e);
      case 'move':
        final slot = await pickDayAndSlot(
          context,
          title: 'Move ${e.recipeTitle ?? e.note ?? 'meal'}',
          mealTypes: types,
          initialDate: parseDateKey(e.date),
          initialType: e.mealType,
        );
        if (slot != null) await _move(notifier, e, keyOf(slot.date), slot.mealType);
      case 'remove':
        try {
          await notifier.remove(e.id);
        } catch (err) {
          if (mounted) showMessage(context, friendlyError(err));
        }
    }
  }

  Future<void> _addWeekToList(Session session, String weekKey) async {
    final n = await showAddToListSheet(
      context,
      weekStart: weekKey,
      weekStartsOn: session.household.weekStartsOn,
    );
    if (n != null && n > 0 && mounted) {
      showMessage(context, 'Added $n item${n == 1 ? '' : 's'} to the shopping list.');
    }
  }

  Future<void> _copyLastWeek(PlanWeekNotifier notifier) async {
    try {
      final n = await notifier.copyPreviousWeek();
      if (!mounted) return;
      showMessage(
        context,
        n == 0 ? 'Last week had nothing planned.' : 'Copied $n meal${n == 1 ? '' : 's'} from last week.',
      );
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  /// Switches the household's weeks between Monday–Sunday and Sunday–Saturday.
  Future<void> _toggleWeekStart(Session session) async {
    final next = session.household.weekStartsOn == DateTime.monday
        ? DateTime.sunday
        : DateTime.monday;
    try {
      await ref
          .read(sessionRepositoryProvider)
          .setWeekStartsOn(session.householdId, next);
      ref.invalidate(sessionProvider);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  Future<void> _editSlots(Session session) async {
    final chosen = await showDialog<List<MealType>>(
      context: context,
      builder: (ctx) => _SlotsDialog(initial: session.household.mealTypes),
    );
    if (chosen == null || chosen.isEmpty) return;
    try {
      await ref.read(sessionRepositoryProvider).setMealTypes(
            session.householdId,
            [for (final t in chosen) t.name],
          );
      ref.invalidate(sessionProvider);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({
    required this.start,
    required this.today,
    required this.plannedDays,
    required this.onPrevious,
    required this.onNext,
    required this.onDay,
  });

  final DateTime start;
  final DateTime today;
  final Set<String> plannedDays;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<int> onDay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final days = weekDays(start);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous week',
                icon: const Icon(Icons.chevron_left),
                color: scheme.primary,
                onPressed: onPrevious,
              ),
              Expanded(
                child: Text(
                  weekLabel(start),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
              IconButton(
                tooltip: 'Next week',
                icon: const Icon(Icons.chevron_right),
                color: scheme.primary,
                onPressed: onNext,
              ),
            ],
          ),
          Row(
            children: [
              for (final (i, d) in days.indexed)
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => onDay(i),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          Text(
                            weekdayLetter(d),
                            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isSameDay(d, today) ? scheme.primary : null,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${d.day}',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                color: isSameDay(d, today) ? scheme.onPrimary : scheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              color: plannedDays.contains(keyOf(d))
                                  ? scheme.primary.withValues(alpha: 0.7)
                                  : Colors.transparent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({
    super.key,
    required this.day,
    required this.isToday,
    required this.entries,
    required this.mealTypes,
    required this.showWho,
    required this.onAdd,
    required this.onOpen,
    required this.onMenu,
    required this.onDrop,
  });

  final DateTime day;
  final bool isToday;
  final List<PlanEntry> entries;
  final List<MealType> mealTypes;
  final bool showWho;
  final ValueChanged<MealType> onAdd;
  final ValueChanged<PlanEntry> onOpen;
  final ValueChanged<PlanEntry> onMenu;
  final void Function(PlanEntry entry, MealType type) onDrop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Enabled slots, plus any slot that still has a meal in it.
    final types = [
      for (final t in MealType.values)
        if (mealTypes.contains(t) || entries.any((e) => e.mealType == t)) t,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: dayHeading(day)),
                if (isToday)
                  TextSpan(text: '  ·  Today', style: TextStyle(color: scheme.primary)),
              ]),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
            ),
          ),
          AppCard(
            child: Column(
              children: [
                for (final (i, t) in types.indexed) ...[
                  if (i > 0) Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.6)),
                  _Slot(
                    type: t,
                    entries: entries.where((e) => e.mealType == t).toList(),
                    showWho: showWho,
                    onAdd: () => onAdd(t),
                    onOpen: onOpen,
                    onMenu: onMenu,
                    onDrop: (e) => onDrop(e, t),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot({
    required this.type,
    required this.entries,
    required this.showWho,
    required this.onAdd,
    required this.onOpen,
    required this.onMenu,
    required this.onDrop,
  });

  final MealType type;
  final List<PlanEntry> entries;
  final bool showWho;
  final VoidCallback onAdd;
  final ValueChanged<PlanEntry> onOpen;
  final ValueChanged<PlanEntry> onMenu;
  final ValueChanged<PlanEntry> onDrop;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<PlanEntry>(
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, candidates, rejected) => Container(
        color: candidates.isEmpty ? null : scheme.primaryContainer.withValues(alpha: 0.5),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            SizedBox(
              width: 78,
              child: Text(
                type.label.toUpperCase(),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            Expanded(
              child: entries.isEmpty
                  ? _AddButton(onTap: onAdd)
                  : Column(
                      children: [
                        for (final e in entries)
                          LongPressDraggable<PlanEntry>(
                            data: e,
                            feedback: Material(
                              elevation: 6,
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: 240,
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  e.recipeTitle ?? e.note ?? 'Meal',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            childWhenDragging: Opacity(
                              opacity: 0.35,
                              child: _EntryTile(entry: e, showWho: showWho),
                            ),
                            child: _EntryTile(
                              entry: e,
                              showWho: showWho,
                              onTap: () => e.isNote ? onMenu(e) : onOpen(e),
                              onMore: () => onMenu(e),
                            ),
                          ),
                      ],
                    ),
            ),
            if (entries.isNotEmpty)
              IconButton(
                tooltip: 'Add another ${type.label.toLowerCase()}',
                icon: const Icon(Icons.add, size: 20),
                onPressed: onAdd,
              ),
          ],
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant, width: 1.5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(Icons.add, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text('Add a meal', style: TextStyle(color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.showWho, this.onTap, this.onMore});

  final PlanEntry entry;
  final bool showWho;
  final VoidCallback? onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final who = showWho && (entry.addedByName?.isNotEmpty ?? false)
        ? 'added by ${entry.addedByName}'
        : null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            if (!entry.isNote) ...[
              RecipePhoto(url: entry.thumbUrl, seed: entry.recipeId ?? entry.id, size: 38),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.isNote ? (entry.note ?? '') : (entry.recipeTitle ?? 'Recipe'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: entry.isNote
                        ? TextStyle(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant)
                        : const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (who != null)
                    Text(who, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
            if (onMore != null)
              IconButton(
                tooltip: 'Meal options',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.more_vert, size: 20),
                onPressed: onMore,
              ),
          ],
        ),
      ),
    );
  }
}

class _SlotsDialog extends StatefulWidget {
  const _SlotsDialog({required this.initial});

  final List<MealType> initial;

  @override
  State<_SlotsDialog> createState() => _SlotsDialogState();
}

class _SlotsDialogState extends State<_SlotsDialog> {
  late final _on = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Meal slots'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Which meals show on each day, for everyone in the household.'),
          const SizedBox(height: 8),
          for (final t in MealType.values)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(t.label),
              value: _on.contains(t),
              onChanged: (v) => setState(() {
                if (v ?? false) {
                  _on.add(t);
                } else {
                  _on.remove(t);
                }
              }),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(
          onPressed: _on.isEmpty
              ? null
              : () => Navigator.pop(context, [
                    for (final t in MealType.values)
                      if (_on.contains(t)) t,
                  ]),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
