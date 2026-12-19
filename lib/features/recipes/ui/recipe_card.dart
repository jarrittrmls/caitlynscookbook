import 'package:material_ui/material_ui.dart';

import '../../../core/recipe_text.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/recipe_photo.dart';
import '../domain/recipe.dart';

/// A recipe tile in the grid: photo area, title, and one line of detail.
class RecipeCard extends StatelessWidget {
  const RecipeCard({
    super.key,
    required this.recipe,
    required this.onTap,
    this.collectionName,
  });

  final Recipe recipe;
  final String? collectionName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final minutes = recipe.totalMinutes;
    final meta = [
      if (minutes != null && minutes > 0)
        formatDuration(Duration(minutes: minutes)),
      if (collectionName != null) collectionName!.trim(),
      if (recipe.isLinkOnly && collectionName == null) 'Saved link',
    ].join(' · ');

    return Semantics(
      button: true,
      label: recipe.title,
      child: AppCard(
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RecipePhoto(url: recipe.listPhotoUrl, seed: recipe.id),
                    if (recipe.isLinkOnly)
                      const Positioned(
                        left: 8,
                        bottom: 8,
                        child: _Badge(icon: Icons.link, label: 'Link'),
                      ),
                    if (recipe.favorite)
                      const Positioned(
                        top: 8,
                        right: 8,
                        child: _FavoriteDot(),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700, height: 1.25),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF5C2800)),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF5C2800),
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoriteDot extends StatelessWidget {
  const _FavoriteDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 28,
      decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
      child: const Icon(Icons.favorite, size: 16, color: Color(0xFFB3261E)),
    );
  }
}
