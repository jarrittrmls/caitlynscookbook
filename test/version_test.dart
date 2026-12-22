import 'package:flutter_test/flutter_test.dart';
import 'package:meals_app/core/version_gate.dart';

void main() {
  test('config/app reads with safe defaults', () {
    expect(const AppConfig().minBuild, 0);
    final c = AppConfig.fromJson({
      'minBuild': 5,
      'androidUrl': 'https://play.google.com/store/apps/details?id=com.youngers.caitlynscookbook',
    });
    expect(c.minBuild, 5);
    expect(c.iosUrl, isNull);
    expect(AppConfig.fromJson({'minBuild': 'oops'}).minBuild, 0);
  });
}
