import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// A recipe's photo, cached on the phone after the first load. Falls back to
/// the tinted placeholder when there is no photo or it can't load.
class RecipePhoto extends StatelessWidget {
  const RecipePhoto({super.key, required this.url, required this.seed, this.size});

  final String? url;

  /// Picks the placeholder tint, so each recipe keeps its colour.
  final String seed;

  /// Square size for small thumbnails; null fills the parent.
  final double? size;

  @override
  Widget build(BuildContext context) {
    final placeholder = PhotoPlaceholder(seed: seed, size: size);
    final u = url;
    if (u == null || u.isEmpty) return placeholder;
    final image = CachedNetworkImage(
      imageUrl: u,
      fit: BoxFit.cover,
      width: size,
      height: size,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (context, _) => placeholder,
      errorWidget: (context, url, error) => placeholder,
    );
    if (size == null) return image;
    return ClipRRect(borderRadius: BorderRadius.circular(9), child: image);
  }
}
