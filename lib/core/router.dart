import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/ui/sign_in_screen.dart';
import '../features/people/ui/people_screen.dart';
import '../features/plan/ui/plan_screen.dart';
import '../features/recipes/ui/cook_mode_screen.dart';
import '../features/recipes/ui/recipe_detail_screen.dart';
import '../features/recipes/ui/recipe_editor_screen.dart';
import '../features/recipes/ui/recipes_screen.dart';
import '../features/sharing/ui/shared_recipe_screen.dart';
import '../features/shopping/ui/shopping_screen.dart';
import 'firebase_providers.dart';
import 'widgets/app_shell.dart';

abstract final class Routes {
  static const signIn = '/sign-in';
  static const plan = '/plan';
  static const recipes = '/recipes';
  static const shopping = '/shopping';
  static const people = '/people';

  static const newRecipe = '/recipes/new';
  static String recipe(String id) => '/recipes/$id';
  static String editRecipe(String id) => '/recipes/$id/edit';
  static String cook(String id) => '/recipes/$id/cook';

  /// Where a share link (https://caitlyns-cookbook.web.app/r/<id>) opens.
  static String shared(String shareId) => '/r/$shareId';
}

/// Screens pushed with this key cover the bottom tabs (editor, cook mode).
final rootNavigatorKey = GlobalKey<NavigatorState>();

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(firebaseAuthProvider);
  final refresh = _StreamListenable(auth.authStateChanges());
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: Routes.plan,
    refreshListenable: refresh,
    redirect: (context, state) {
      final signedIn = auth.currentUser != null;
      final onSignIn = state.matchedLocation == Routes.signIn;
      if (!signedIn && !onSignIn) {
        // A share link opened while signed out comes back after sign-in.
        final opening = state.uri.path;
        return opening.startsWith('/r/')
            ? Uri(path: Routes.signIn, queryParameters: {'from': opening}).toString()
            : Routes.signIn;
      }
      if (signedIn && onSignIn) {
        final from = state.uri.queryParameters['from'];
        return (from != null && from.startsWith('/r/')) ? from : Routes.plan;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.signIn,
        builder: (context, state) => const SignInScreen(),
      ),
      GoRoute(
        path: '/r/:shareId',
        builder: (context, state) =>
            SharedRecipeScreen(shareId: state.pathParameters['shareId']!),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.plan,
              builder: (context, state) => const PlanScreen(),
              routes: [
                // A recipe opened from the plan stays on the Plan tab.
                GoRoute(
                  path: 'recipe/:id',
                  builder: (context, state) =>
                      RecipeDetailScreen(id: state.pathParameters['id']!),
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.recipes,
              builder: (context, state) => const RecipesScreen(),
              routes: [
                GoRoute(
                  path: 'new',
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (context, state) => const RecipeEditorScreen(),
                ),
                GoRoute(
                  path: ':id',
                  builder: (context, state) =>
                      RecipeDetailScreen(id: state.pathParameters['id']!),
                  routes: [
                    GoRoute(
                      path: 'edit',
                      parentNavigatorKey: rootNavigatorKey,
                      builder: (context, state) => RecipeEditorScreen(
                        id: state.pathParameters['id'],
                      ),
                    ),
                    GoRoute(
                      path: 'cook',
                      parentNavigatorKey: rootNavigatorKey,
                      builder: (context, state) =>
                          CookModeScreen(id: state.pathParameters['id']!),
                    ),
                  ],
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.shopping,
              builder: (context, state) => const ShoppingScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: Routes.people,
              builder: (context, state) => const PeopleScreen(),
            ),
          ]),
        ],
      ),
    ],
  );
});

/// Lets go_router re-run its redirect whenever the user signs in or out.
class _StreamListenable extends ChangeNotifier {
  _StreamListenable(Stream<Object?> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }

  late final StreamSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
