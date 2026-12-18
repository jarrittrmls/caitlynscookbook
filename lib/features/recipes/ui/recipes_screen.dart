import 'package:flutter/material.dart';

import '../../../core/widgets/common.dart';

class RecipesScreen extends StatelessWidget {
  const RecipesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const TabPage(
      title: 'Recipes',
      child: EmptyState(
        icon: Icons.menu_book_outlined,
        title: 'Your recipes will show here',
        message: 'Coming soon: search, collections, and adding a recipe from '
            'a link in one tap.',
      ),
    );
  }
}
