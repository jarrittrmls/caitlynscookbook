import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router.dart';
import '../../../core/theme.dart';
import '../../../core/units/quantity_format.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/recipe_photo.dart';
import '../../recipes/data/recipes_providers.dart';
import '../../recipes/domain/recipe.dart';
import '../data/share_service.dart';

/// Where a share link opens: the recipe as it was shared, with
/// "Save to my cookbook" (or "Open my copy" once it's saved).
class SharedRecipeScreen extends ConsumerStatefulWidget {
  const SharedRecipeScreen({super.key, required this.shareId});

  final String shareId;

  @override
  ConsumerState<SharedRecipeScreen> createState() => _SharedRecipeScreenState();
}

class _SharedRecipeScreenState extends ConsumerState<SharedRecipeScreen> {
  var _saving = false;

  void _close() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.recipes);
    }
  }

  /// The copy already in this household: saved from this link before, or
  /// the original if this household shared it.
  Recipe? _existingCopy(List<Recipe> recipes) {
    for (final r in recipes) {
      if (r.sharedFrom?.shareId == widget.shareId || r.shareId == widget.shareId) return r;
    }
    return null;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final id = await ref.read(shareServiceProvider).save(widget.shareId);
      if (!mounted) return;
      showMessage(context, 'Saved to your cookbook.');
      context.go(Routes.recipe(id));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, e is ShareFailure ? e.message : friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shared = ref.watch(sharedRecipeProvider(widget.shareId));
    final recipes = ref.watch(recipesProvider);
    final copy = recipes.hasValue ? _existingCopy(recipes.requireValue) : null;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: _close,
        ),
        title: const Text('Shared recipe'),
      ),
      body: AsyncView<SharedRecipe?>(
        value: shared,
        onRetry: () => ref.invalidate(sharedRecipeProvider(widget.shareId)),
        data: (s) => s == null
            ? EmptyState(
                icon: Icons.link_off,
                title: 'No longer shared',
                message: 'Whoever sent this link has stopped sharing the recipe.',
                actionLabel: 'Go to my recipes',
                onAction: () => context.go(Routes.recipes),
              )
            : _SharedBody(shared: s),
      ),
      bottomNavigationBar: !shared.hasValue || shared.requireValue == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: copy != null
                    ? FilledButton.icon(
                        onPressed: () => context.go(Routes.recipe(copy.id)),
                        icon: const Icon(Icons.menu_book_outlined),
                        label: const Text('Open my copy'),
                      )
                    : FilledButton.icon(
                        onPressed: _saving || !recipes.hasValue ? null : _save,
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.bookmark_add_outlined),
                        label: Text(_saving ? 'Saving…' : 'Save to my cookbook'),
                      ),
              ),
            ),
    );
  }
}

class _SharedBody extends StatelessWidget {
  const _SharedBody({required this.shared});

  final SharedRecipe shared;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final r = shared.recipe;
    final facts = [
      if (r.servings != null) 'Serves ${formatDecimal(r.servings!)}',
      if (r.totalMinutes != null) '${r.totalMinutes} min',
      if (r.sourceName != null) 'From ${r.sourceName}',
    ];

    final ingredientRows = <Widget>[];
    String? section;
    for (final i in r.ingredients) {
      if (i.section != null && i.section != section) {
        section = i.section;
        ingredientRows.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: Text(section!, style: const TextStyle(fontWeight: FontWeight.w800)),
        ));
      }
      final amount = i.displayAmount();
      ingredientRows.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Text.rich(TextSpan(children: [
          if (amount.isNotEmpty)
            TextSpan(text: '$amount ', style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: i.description),
        ])),
      ));
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        AspectRatio(
          aspectRatio: 16 / 10,
          child: RecipePhoto(url: r.photoUrl ?? r.thumbUrl, seed: shared.shareId),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.title,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                'Shared by ${shared.sharedByName}',
                style: const TextStyle(color: AppColors.brown, fontWeight: FontWeight.w700),
              ),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(facts.join(' · '), style: TextStyle(color: muted)),
              ],
              if (r.description != null) ...[
                const SizedBox(height: 12),
                Text(r.description!),
              ],
              if (ingredientRows.isNotEmpty) ...[
                const SizedBox(height: 20),
                const SectionLabel('Ingredients'),
                ...ingredientRows,
              ],
              if (r.steps.isNotEmpty) ...[
                const SizedBox(height: 20),
                const SectionLabel('Steps'),
                for (final (n, step) in r.steps.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${n + 1}',
                            style: const TextStyle(color: AppColors.brown, fontWeight: FontWeight.w900),
                          ),
                        ),
                        Expanded(child: Text(step.text)),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
