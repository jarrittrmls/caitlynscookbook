import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/dates.dart';
import '../../../core/json.dart';
import '../../../core/repositories.dart';
import '../../../core/session.dart';
import '../../recipes/domain/recipe.dart';
import '../domain/plan_entry.dart';

/// One week of the plan, keyed by the week's first day ("2026-12-14").
/// Loaded when the week is first shown; changes update it in place.
final planWeekProvider =
    AsyncNotifierProvider.family<PlanWeekNotifier, List<PlanEntry>, String>(
  PlanWeekNotifier.new,
);

class PlanWeekNotifier extends AsyncNotifier<List<PlanEntry>> {
  PlanWeekNotifier(this.weekStart);

  final String weekStart;

  String get _weekEnd => keyOf(addDays(parseDateKey(weekStart), 6));

  bool _inThisWeek(String date) =>
      date.compareTo(weekStart) >= 0 && date.compareTo(_weekEnd) <= 0;

  @override
  Future<List<PlanEntry>> build() async {
    final repo = await ref.watch(planRepositoryProvider.future);
    return repo.fetchRange(weekStart, _weekEnd);
  }

  List<PlanEntry> get _current => state.hasValue ? state.requireValue : const [];

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  /// Plans [recipe] (or a free-text [note]) on [date] in [mealType].
  Future<void> add({
    required String date,
    required MealType mealType,
    Recipe? recipe,
    String? note,
  }) async {
    final repo = await ref.read(planRepositoryProvider.future);
    final session = await ref.read(sessionProvider.future);
    if (session == null) throw StateError('Not signed in');
    final sameSlot =
        _current.where((e) => e.date == date && e.mealType == mealType).length;
    final entry = PlanEntry(
      id: repo.newId(),
      date: date,
      mealType: mealType,
      recipeId: recipe?.id,
      recipeTitle: recipe?.title,
      thumbPath: recipe?.thumbPath,
      thumbUrl: recipe?.listPhotoUrl,
      note: recipe == null ? note : null,
      servings: recipe?.servings,
      sortOrder: sameSlot,
      addedBy: session.uid,
      addedByName: session.user.displayName,
    );
    await repo.save(entry);
    if (_inThisWeek(date)) {
      _set([..._current, entry]);
    } else {
      // Planned into another week: that week reloads when it's next shown.
      ref.invalidate(planWeekProvider(keyOf(
        weekStartFor(parseDateKey(date), session.household.weekStartsOn),
      )));
    }
  }

  Future<void> remove(String id) async {
    final before = _current;
    _set(before.where((e) => e.id != id).toList());
    try {
      final repo = await ref.read(planRepositoryProvider.future);
      await repo.delete(id);
    } catch (_) {
      _set(before);
      rethrow;
    }
  }

  /// Moves an entry to another day or slot. Moves within the week show at
  /// once; a move to another week takes the entry off this one.
  Future<void> move(PlanEntry entry, {required String date, required MealType mealType}) async {
    final before = _current;
    final moved = PlanEntry(
      id: entry.id,
      date: date,
      mealType: mealType,
      recipeId: entry.recipeId,
      recipeTitle: entry.recipeTitle,
      thumbPath: entry.thumbPath,
      thumbUrl: entry.thumbUrl,
      note: entry.note,
      servings: entry.servings,
      sortOrder: entry.sortOrder,
      addedBy: entry.addedBy,
      addedByName: entry.addedByName,
    );
    final rest = before.where((e) => e.id != entry.id).toList();
    _set(_inThisWeek(date) ? [...rest, moved] : rest);
    try {
      final repo = await ref.read(planRepositoryProvider.future);
      await repo.move(entry.id, date: date, mealType: mealType);
    } catch (_) {
      _set(before);
      rethrow;
    }
    if (!_inThisWeek(date)) {
      final session = await ref.read(sessionProvider.future);
      final startsOn = session?.household.weekStartsOn ?? DateTime.monday;
      ref.invalidate(planWeekProvider(keyOf(weekStartFor(parseDateKey(date), startsOn))));
    }
  }

  /// Copies the previous week's meals into this week. Returns how many.
  Future<int> copyPreviousWeek() async {
    final repo = await ref.read(planRepositoryProvider.future);
    final session = await ref.read(sessionProvider.future);
    if (session == null) throw StateError('Not signed in');
    final start = parseDateKey(weekStart);
    final previous = await repo.fetchRange(
      keyOf(addDays(start, -7)),
      keyOf(addDays(start, -1)),
    );
    if (previous.isEmpty) return 0;
    final copies = await repo.copyWeek(
      previous,
      dayOffset: 7,
      uid: session.uid,
      name: session.user.displayName,
    );
    _set([..._current, ...copies]);
    return copies.length;
  }

  void _set(List<PlanEntry> entries) {
    final list = [...entries]..sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      final bySlot = a.mealType.index.compareTo(b.mealType.index);
      return bySlot != 0 ? bySlot : a.sortOrder.compareTo(b.sortOrder);
    });
    state = AsyncData(list);
  }
}
