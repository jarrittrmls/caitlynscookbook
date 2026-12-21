import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/dates.dart';
import '../../../core/recipe_text.dart';
import '../../../core/router.dart';
import '../../../core/session.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/recipe_photo.dart';
import '../../plan/data/plan_providers.dart';
import '../../plan/ui/plan_sheets.dart';
import '../../sharing/data/share_service.dart';
import '../../shopping/data/shopping_providers.dart';
import '../../shopping/ui/add_to_list_sheet.dart';
import '../data/recipe_import.dart';
import '../data/recipes_providers.dart';
import '../domain/ingredient.dart';
import '../domain/recipe.dart';
import 'browser_import_screen.dart';

/// Opens a recipe's website in the phone's browser.
Future<void> openSource(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  final ok = uri != null &&
      await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showMessage(context, "Couldn't open that link.");
}

/// "allrecipes.com" from a full URL.
String siteName(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host.startsWith('www.') ? host.substring(4) : host;
}

class RecipeDetailScreen extends ConsumerStatefulWidget {
  const RecipeDetailScreen({super.key, required this.id});

  final String id;

  @override
  ConsumerState<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends ConsumerState<RecipeDetailScreen> {
  double? _servings;

  /// null = as written, true = metric, false = US.
  bool? _metric;
  final _checked = <String>{};
  var _importing = false;

  /// Shows the "next saved link" card after an import on this page.
  var _justImported = false;
  var _unitsFromProfile = false;

  Future<void> _delete(Recipe recipe) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: Text('Delete "${recipe.title}"?'),
        content: const Text(
          "This can't be undone. Meals already on the plan keep its name.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    try {
      await ref.read(recipesProvider.notifier).delete(recipe.id);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  Future<void> _addToPlan(Recipe recipe) async {
    final session = await ref.read(sessionProvider.future);
    if (session == null || !mounted) return;
    final slot = await pickDayAndSlot(
      context,
      title: 'Plan ${recipe.title}',
      mealTypes: session.household.mealTypes,
    );
    if (slot == null) return;
    final week = keyOf(weekStartFor(slot.date, session.household.weekStartsOn));
    try {
      await ref.read(planWeekProvider(week).notifier).add(
            date: keyOf(slot.date),
            mealType: slot.mealType,
            recipe: recipe,
          );
      if (mounted) {
        showMessage(context, 'Planned for ${slot.mealType.label.toLowerCase()} on ${shortDate(slot.date)}.');
      }
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  /// Sends a link to the recipe through the phone's share sheet. A recipe
  /// that is still only a saved website shares that website instead.
  Future<void> _share(Recipe recipe) async {
    final box = context.findRenderObject() as RenderBox?;
    // iPads show the share sheet as a popover and need a place to point.
    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      final String text;
      if (recipe.isLinkOnly) {
        text = '${recipe.title}: ${recipe.sourceUrl}';
      } else {
        final session = await ref.read(sessionProvider.future);
        final url = await ref.read(shareServiceProvider).createLink(recipe);
        text = shareMessage(
          sharerName: session?.user.displayName ?? 'Someone',
          title: recipe.title,
          url: url,
        );
      }
      await SharePlus.instance.share(ShareParams(text: text, sharePositionOrigin: origin));
    } catch (e) {
      if (mounted) showMessage(context, e is ShareFailure ? e.message : friendlyError(e));
    }
  }

  Future<void> _stopSharing(Recipe recipe) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: const Text('Stop sharing?'),
        content: const Text(
          "The link you sent stops working. Anyone who already saved the recipe keeps their copy.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Stop sharing')),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    try {
      await ref.read(shareServiceProvider).stopSharing(recipe);
      if (mounted) showMessage(context, 'The link is turned off.');
    } catch (e) {
      if (mounted) showMessage(context, e is ShareFailure ? e.message : friendlyError(e));
    }
  }

  /// Adds the ingredients at the servings shown on the page.
  Future<void> _addToList(Recipe recipe) async {
    final meal = ref
        .read(shoppingProvider.notifier)
        .mealForRecipe(recipe, servings: _servings);
    final n = await showAddToListSheet(context, meal: meal);
    if (n != null && n > 0 && mounted) {
      showMessage(context, 'Added $n item${n == 1 ? '' : 's'} to the shopping list.');
    }
  }

  /// Fills a saved link with the recipe from its website, then saves it.
  ///
  /// The server tries first. If the website refuses it, the page opens in
  /// the app's own browser, and the person taps Import there.
  Future<void> _import(Recipe recipe) async {
    final url = recipe.sourceUrl!;
    final photoId = recipe.photoUrl == null ? recipe.id : null;
    setState(() => _importing = true);
    try {
      ImportedRecipe? imported;
      try {
        imported = await ref.read(recipeImporterProvider).importUrl(url, recipeId: photoId);
      } on ImportFailure catch (e) {
        if (!e.browserMayWork || !mounted) rethrow;
        setState(() => _importing = false);
        imported = await openBrowserImport(context, url: url, recipeId: photoId);
      }
      if (imported == null || !mounted) return;
      setState(() => _importing = true);
      await ref.read(recipesProvider.notifier).save(imported.applyTo(recipe));
      if (!mounted) return;
      setState(() => _justImported = true);
      showMessage(
        context,
        'Imported ${imported.ingredientLines.length} ingredients and '
        '${imported.steps.length} steps.',
      );
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ImportFailure ? e.message : friendlyError(e));
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  /// The next saved link to import, going through them by title.
  Recipe? _nextLinkOnly(Recipe current) {
    final recipes = ref.read(recipesProvider);
    if (!recipes.hasValue) return null;
    final links = recipes.requireValue
        .where((r) => r.isLinkOnly && r.id != current.id)
        .toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    if (links.isEmpty) return null;
    final title = current.title.toLowerCase();
    return links.firstWhere(
      (r) => r.title.toLowerCase().compareTo(title) > 0,
      orElse: () => links.first,
    );
  }

  Widget _nextCard(Recipe recipe) {
    final next = _nextLinkOnly(recipe);
    final recipes = ref.read(recipesProvider);
    final left = recipes.hasValue
        ? recipes.requireValue.where((r) => r.isLinkOnly).length
        : 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              next == null
                  ? 'Imported. That was the last saved link.'
                  : 'Imported. $left saved link${left == 1 ? '' : 's'} left to import.',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            if (next != null) ...[
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: () => context.pushReplacement(Routes.recipe(next.id)),
                icon: const Icon(Icons.arrow_forward),
                label: Text('Next: ${next.title}', overflow: TextOverflow.ellipsis),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _toggleFavorite(Recipe recipe) async {
    try {
      await ref.read(recipesProvider.notifier).toggleFavorite(recipe);
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final recipes = ref.watch(recipesProvider);
    // Start in the units the person prefers, once.
    final session = ref.watch(sessionProvider);
    if (!_unitsFromProfile && session.hasValue) {
      _unitsFromProfile = true;
      if (session.requireValue?.user.metric ?? false) _metric = true;
    }

    return AsyncView<List<Recipe>>(
      value: recipes,
      onRetry: () => ref.invalidate(recipesProvider),
      data: (_) {
        final recipe = ref.read(recipesProvider.notifier).byId(widget.id);
        if (recipe == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              icon: Icons.search_off,
              title: 'Recipe not found',
              message: 'It may have been deleted on another phone.',
            ),
          );
        }
        return _buildRecipe(context, recipe);
      },
    );
  }

  Widget _buildRecipe(BuildContext context, Recipe recipe) {
    final theme = Theme.of(context);
    final base = recipe.servings ?? 1;
    final servings = _servings ?? base;
    final factor = servings / base;

    final meta = [
      if (recipe.prepMinutes != null)
        '${formatDuration(Duration(minutes: recipe.prepMinutes!))} prep',
      if (recipe.cookMinutes != null)
        '${formatDuration(Duration(minutes: recipe.cookMinutes!))} cook',
    ].join(' · ');

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 210,
            actions: [
              IconButton(
                tooltip: recipe.favorite ? 'Remove from favorites' : 'Add to favorites',
                icon: Icon(recipe.favorite ? Icons.favorite : Icons.favorite_border),
                color: recipe.favorite ? const Color(0xFFB3261E) : null,
                onPressed: () => _toggleFavorite(recipe),
              ),
              IconButton(
                tooltip: 'Edit recipe',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => context.push(Routes.editRecipe(recipe.id)),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) {
                  if (v == 'share') _share(recipe);
                  if (v == 'unshare') _stopSharing(recipe);
                  if (v == 'shop') _addToList(recipe);
                  if (v == 'delete') _delete(recipe);
                },
                itemBuilder: (_) => [
                  if (recipe.isLinkOnly || recipe.ingredients.isNotEmpty || recipe.steps.isNotEmpty)
                    const PopupMenuItem(value: 'share', child: Text('Share')),
                  if (recipe.shareId != null)
                    const PopupMenuItem(value: 'unshare', child: Text('Stop sharing')),
                  if (recipe.ingredients.isNotEmpty)
                    const PopupMenuItem(value: 'shop', child: Text('Add to shopping list')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete recipe')),
                ],
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: RecipePhoto(
                url: recipe.photoUrl ?? recipe.thumbUrl,
                seed: recipe.id,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            sliver: SliverList.list(
              children: [
                Text(
                  recipe.title,
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w900),
                ),
                if (recipe.sharedFrom != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      'Shared by ${recipe.sharedFrom!.name}',
                      style: TextStyle(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                if (meta.isNotEmpty || recipe.sourceUrl != null) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      if (meta.isNotEmpty && recipe.sourceUrl != null)
                        const Text('  ·  '),
                      if (recipe.sourceUrl != null)
                        InkWell(
                          onTap: () => openSource(context, recipe.sourceUrl!),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              'From ${recipe.sourceName ?? siteName(recipe.sourceUrl!)} ↗',
                              style: TextStyle(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                if (_justImported && !recipe.isLinkOnly) _nextCard(recipe),
                if (recipe.isLinkOnly) ...[
                  _LinkOnlyCard(
                    url: recipe.sourceUrl!,
                    importing: _importing,
                    onImport: () => _import(recipe),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _addToPlan(recipe),
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: const Text('Add to plan'),
                  ),
                ] else ...[
                  _Controls(
                    servings: servings,
                    hasServings: recipe.servings != null,
                    metric: _metric,
                    onServings: (v) => setState(() => _servings = v),
                    onMetric: (v) => setState(() => _metric = v),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      if (recipe.steps.isNotEmpty) ...[
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () => context.push(Routes.cook(recipe.id)),
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('Cook'),
                          ),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                          onPressed: () => _addToPlan(recipe),
                          icon: const Icon(Icons.calendar_month_outlined),
                          label: const Text('Add to plan'),
                        ),
                      ),
                    ],
                  ),
                  if (recipe.ingredients.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    _IngredientList(
                      ingredients: recipe.ingredients,
                      factor: factor,
                      metric: _metric,
                      checked: _checked,
                      onToggle: (id) => setState(() {
                        if (!_checked.remove(id)) _checked.add(id);
                      }),
                    ),
                  ],
                  if (recipe.steps.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Text(
                      'Steps',
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 8),
                    for (final (i, step) in recipe.steps.indexed)
                      _StepRow(number: i + 1, text: step.text),
                  ],
                ],
                if (recipe.notes != null) ...[
                  const SizedBox(height: 24),
                  Text(
                    'Notes',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 6),
                  Text(recipe.notes!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkOnlyCard extends StatelessWidget {
  const _LinkOnlyCard({
    required this.url,
    required this.importing,
    required this.onImport,
  });

  final String url;
  final bool importing;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This recipe is a saved link',
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          const Text(
            'Import it to keep the ingredients and steps here, use cook mode '
            'and add it to the shopping list.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: importing ? null : onImport,
            icon: importing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_outlined),
            label: Text(importing ? 'Importing…' : 'Import recipe'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => openSource(context, url),
            icon: const Icon(Icons.open_in_new),
            label: Text('Open ${siteName(url)}'),
          ),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.servings,
    required this.hasServings,
    required this.metric,
    required this.onServings,
    required this.onMetric,
  });

  final double servings;
  final bool hasServings;
  final bool? metric;
  final ValueChanged<double> onServings;
  final ValueChanged<bool?> onMetric;

  @override
  Widget build(BuildContext context) {
    final label = hasServings
        ? 'Serves ${servings.round()}'
        : 'Batch ×${servings.round()}';
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AppCard(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Fewer',
                icon: const Icon(Icons.remove),
                onPressed: servings > 1 ? () => onServings(servings - 1) : null,
              ),
              SizedBox(
                width: 84,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'More',
                icon: const Icon(Icons.add),
                onPressed: servings < 48 ? () => onServings(servings + 1) : null,
              ),
            ],
          ),
        ),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 0, label: Text('As written')),
            ButtonSegment(value: 1, label: Text('US')),
            ButtonSegment(value: 2, label: Text('Metric')),
          ],
          selected: {metric == null ? 0 : (metric! ? 2 : 1)},
          onSelectionChanged: (s) =>
              onMetric(switch (s.first) { 1 => false, 2 => true, _ => null }),
        ),
      ],
    );
  }
}

class _IngredientList extends StatelessWidget {
  const _IngredientList({
    required this.ingredients,
    required this.factor,
    required this.metric,
    required this.checked,
    required this.onToggle,
  });

  final List<Ingredient> ingredients;
  final double factor;
  final bool? metric;
  final Set<String> checked;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <Widget>[];
    String? section;
    for (final i in ingredients) {
      if (i.section != null && i.section != section) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 2),
          child: Text(
            i.section!,
            style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w900),
          ),
        ));
      }
      section = i.section;
      final done = checked.contains(i.id);
      final amount = i.displayAmount(factor: factor, metric: metric);
      rows.add(CheckboxListTile(
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        value: done,
        onChanged: (_) => onToggle(i.id),
        title: Text.rich(
          TextSpan(children: [
            if (amount.isNotEmpty)
              TextSpan(
                text: '$amount ',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            TextSpan(text: i.description),
          ]),
          style: TextStyle(
            fontSize: 15,
            decoration: done ? TextDecoration.lineThrough : null,
            color: done ? theme.colorScheme.onSurfaceVariant : null,
          ),
        ),
      ));
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Text(
              'Ingredients',
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900),
            ),
          ),
          ...rows,
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.text});

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: scheme.primary,
            child: Text(
              '$number',
              style: TextStyle(
                color: scheme.onPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 16, height: 1.45)),
          ),
        ],
      ),
    );
  }
}
