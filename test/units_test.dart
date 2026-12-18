import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/core/units/quantity_format.dart';
import 'package:meals_app/core/units/units.dart';

void main() {
  group('matchUnitWord', () {
    test('finds units however they are written', () {
      expect(matchUnitWord('Tbsp.')?.code, 'tbsp');
      expect(matchUnitWord('T')?.code, 'tbsp');
      expect(matchUnitWord('t')?.code, 'tsp');
      expect(matchUnitWord('cups')?.code, 'cup');
      expect(matchUnitWord('Pounds')?.code, 'lb');
      expect(matchUnitWord('flour'), isNull);
    });
  });

  group('convert', () {
    test('within a dimension', () {
      expect(convert(3, unitByCode('tsp')!, unitByCode('tbsp')!),
          closeTo(1, 0.001));
      expect(convert(1, unitByCode('lb')!, unitByCode('oz')!),
          closeTo(16, 0.001));
    });

    test('across dimensions is impossible', () {
      expect(convert(1, unitByCode('cup')!, unitByCode('g')!), isNull);
      expect(convert(1, unitByCode('clove')!, unitByCode('tsp')!), isNull);
    });
  });

  group('bestUnitFor', () {
    test('US volume', () {
      final r = bestUnitFor(45, Dimension.volume, metric: false);
      expect(r.unit.code, 'tbsp');
      expect(r.quantity, closeTo(3.04, 0.01));
    });

    test('metric mass', () {
      final r = bestUnitFor(1500, Dimension.mass, metric: true);
      expect(r.unit.code, 'kg');
      expect(r.quantity, closeTo(1.5, 0.0001));
    });
  });

  group('formatting', () {
    test('formatQuantity uses kitchen fractions', () {
      expect(formatQuantity(1.5), '1½');
      expect(formatQuantity(0.333), '⅓');
      expect(formatQuantity(2), '2');
      expect(formatQuantity(0.75), '¾');
      expect(formatQuantity(2.66), '2⅔');
      expect(formatQuantity(12.4), '12');
      expect(formatQuantity(1.2), '1.2');
    });

    test('formatAmount pluralises units', () {
      expect(formatRange(1, 2), '1–2');
      expect(formatAmount(2, null, 'clove'), '2 cloves');
      expect(formatAmount(1, null, 'clove'), '1 clove');
      expect(formatAmount(0.5, null, 'cup'), '½ cup');
      expect(formatAmount(null, null, 'pinch'), 'pinch');
      expect(formatAmount(3, null, null), '3');
    });
  });
}
