import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/plan/data/plan_repository.dart';
import '../features/recipes/data/recipe_repository.dart';
import '../features/shopping/data/shopping_repository.dart';
import 'firebase_providers.dart';
import 'session.dart';

/// Repositories for the signed-in household. Each waits for the session, so
/// switching household or signing out swaps them automatically.
final recipeRepositoryProvider = FutureProvider<RecipeRepository>((ref) async {
  final session = await ref.watch(sessionProvider.future);
  if (session == null) throw StateError('Not signed in');
  return RecipeRepository(ref.watch(firestoreProvider), session.householdId);
});

final planRepositoryProvider = FutureProvider<PlanRepository>((ref) async {
  final session = await ref.watch(sessionProvider.future);
  if (session == null) throw StateError('Not signed in');
  return PlanRepository(ref.watch(firestoreProvider), session.householdId);
});

final shoppingRepositoryProvider =
    FutureProvider<ShoppingRepository>((ref) async {
  final session = await ref.watch(sessionProvider.future);
  if (session == null) throw StateError('Not signed in');
  return ShoppingRepository(ref.watch(firestoreProvider), session.householdId);
});
