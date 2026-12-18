import 'package:flutter/material.dart';

import '../../../core/widgets/common.dart';

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const TabPage(
      title: 'Plan',
      child: EmptyState(
        icon: Icons.calendar_month_outlined,
        title: 'Your week will show here',
        message: 'Coming soon: plan breakfast, lunch, dinner and snacks for '
            'each day, then send the week to your shopping list.',
      ),
    );
  }
}
