import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/features/household/data/household_service.dart';

void main() {
  test('invite codes are 6 easy-to-read characters', () {
    final random = Random(1);
    for (var i = 0; i < 200; i++) {
      expect(HouseholdService.newCode(random), matches(RegExp(r'^[A-HJ-NP-Z2-9]{6}$')));
    }
    final invite = HouseholdInvite(code: 'ABC234', expiresAt: DateTime(2026, 12, 25));
    expect(invite.display, 'ABC 234');
  });
}
