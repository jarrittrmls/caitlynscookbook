import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router.dart';
import '../../../core/widgets/common.dart';
import '../data/recipes_providers.dart';
import '../domain/recipe.dart';
import 'recipe_card.dart';

/// Which chip is selected above the grid.
sealed class _Filter {
  const _Filter();
}

class _All extends _Filter {
  const _All();
}

class _Favorites extends _Filter {
  const _Favorites();
}

class _Quick extends _Filter {
  const _Quick();
}

class _LinksOnly extends _Filter {
  const _LinksOnly();
}

class _InCollection extends _Filter {
  const _InCollection(this.id);
  final String id;
}

class RecipesScreen extends ConsumerStatefulWidget {
  const RecipesScreen({super.key});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends ConsumerState<RecipesScreen> {
  final _search = TextEditingController();
  _Filter _filter = const _All();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([
      ref.read(recipesProvider.notifier).refresh(),
      ref.read(collectionsProvider.notifier).refresh(),
    ]);
  }

  bool _matches(Recipe r, String query) {
    final passesFilter = switch (_filter) {
      _All() => true,
      _Favorites() => r.favorite,
      _Quick() => (r.totalMinutes ?? 999) <= 30,
      _LinksOnly() => r.isLinkOnly,
      _InCollection(:final id) => r.collectionIds.contains(id),
    };
    if (!passesFilter) return false;
    if (query.isEmpty) return true;
    if (r.title.toLowerCase().contains(query)) return true;
    if (r.tags.any((t) => t.toLowerCase().contains(query))) return true;
    return r.ingredients.any((i) => i.name.toLowerCase().contains(query));
  }

  @override
  Widget build(BuildContext context) {
    final recipes = ref.watch(recipesProvider);
    final collections = ref.watch(collectionsProvider);
    final collectionList =
        collections.hasValue ? collections.requireValue : <RecipeCollection>[];
    final collectionNames = {for (final c in collectionList) c.id: c.name};

    return TabPage(
      title: 'Recipes',
      trailing: FilledButton.icon(
        onPressed: () => context.push(Routes.newRecipe),
        style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
        icon: const Icon(Icons.add),
        label: const Text('Add recipe'),
      ),
      child: AsyncView<List<Recipe>>(
        value: recipes,
        onRetry: () => ref.invalidate(recipesProvider),
        data: (all) {
          if (all.isEmpty) {
            return EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'No recipes yet',
              message: 'Import one from a website, or type it in.',
              actionLabel: 'Add recipe',
              onAction: () => context.push(Routes.newRecipe),
            );
          }
          final query = _search.text.trim().toLowerCase();
          final links = all.where((r) => r.isLinkOnly).length;
          final shown = all.where((r) => _matches(r, query)).toList();
          return RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: SearchBar(
                      controller: _search,
                      hintText: 'Search recipes or ingredients',
                      leading: const Icon(Icons.search),
                      elevation: const WidgetStatePropertyAll(0),
                      trailing: [
                        if (_search.text.isNotEmpty)
                          IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(_search.clear),
                          ),
                      ],
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 56,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                      children: [
                        _chip('All', const _All()),
                        _chip('Favorites', const _Favorites()),
                        _chip('Under 30 min', const _Quick()),
                        if (links > 0 || _filter is _LinksOnly)
                          _chip('Saved links ($links)', const _LinksOnly()),
                        for (final c in collectionList)
                          _chip(c.name, _InCollection(c.id)),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
                    child: Text(
                      shown.length == all.length
                          ? '${all.length} recipes'
                          : '${shown.length} of ${all.length} recipes',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                ),
                if (shown.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyState(
                      icon: Icons.search_off,
                      title: 'No matching recipes',
                      message: 'Try another word or filter.',
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    sliver: SliverGrid.builder(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.82,
                      ),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final r = shown[i];
                        return RecipeCard(
                          recipe: r,
                          collectionName: r.collectionIds.isEmpty
                              ? null
                              : collectionNames[r.collectionIds.first],
                          onTap: () => context.push(Routes.recipe(r.id)),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _chip(String label, _Filter filter) {
    final selected = switch ((filter, _filter)) {
      (_InCollection(id: final a), _InCollection(id: final b)) => a == b,
      _ => filter.runtimeType == _filter.runtimeType,
    };
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label.trim()),
        selected: selected,
        onSelected: (_) => setState(() => _filter = filter),
      ),
    );
  }
}
