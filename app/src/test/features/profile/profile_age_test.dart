import 'package:dvizzh_app/features/profile/presentation/profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Profile age counts local days including registration and uses Russian plurals', () {
    final joined = DateTime(2024, 2, 28, 23, 59).toUtc();
    for (final entry in const {
      1: 'день',
      2: 'дня',
      5: 'дней',
      11: 'дней',
      14: 'дней',
      21: 'день',
      22: 'дня',
      111: 'дней',
    }.entries) {
      final now = DateTime(2024, 2, 27 + entry.key, 23, 59);
      expect(
        profileAgeLabel(joined, now),
        'На движ уже ${entry.key} ${entry.value}',
      );
    }
    expect(profileAgeLabel(joined, DateTime(2024, 2, 29)), 'На движ уже 2 дня');
  });
}
