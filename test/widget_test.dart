import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/core/widgets/common.dart';

void main() {
  testWidgets('EmptyState shows its text and runs its action', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EmptyState(
            icon: Icons.menu_book_outlined,
            title: 'No recipes yet',
            message: 'Import one from a link',
            actionLabel: 'Add recipe',
            onAction: () => tapped = true,
          ),
        ),
      ),
    );

    expect(find.text('No recipes yet'), findsOneWidget);
    expect(find.text('Import one from a link'), findsOneWidget);
    await tester.tap(find.text('Add recipe'));
    expect(tapped, isTrue);
  });
}
