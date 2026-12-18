import 'package:flutter/material.dart';

import '../../../core/widgets/common.dart';

class ShoppingScreen extends StatelessWidget {
  const ShoppingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const TabPage(
      title: 'Shopping',
      child: EmptyState(
        icon: Icons.shopping_cart_outlined,
        title: 'Your shopping list will show here',
        message: 'Coming soon: one list for the whole household, with the '
            "week's ingredients combined and sorted by aisle.",
      ),
    );
  }
}
