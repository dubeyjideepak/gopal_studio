import 'package:flutter_test/flutter_test.dart';
import 'package:gopal_studio_pro/shared/models/wedding_vault_models.dart';

void main() {
  test('VaultWeddingModel defaults originalDownloadLocked to false (unlocked)', () {
    final model = VaultWeddingModel.fromJson({
      'id': 'w-1',
      'slug': 'rohit-priya',
      'coupleTitle': 'Rohit & Priya',
      'eventDate': '14 Dec 2026',
      'albumQuota': 250,
      'createdAt': '2026-12-31T10:00:00Z',
    });

    expect(model.originalDownloadLocked, isFalse);
    expect(model.albumQuota, equals(250));
    expect(model.slug, equals('rohit-priya'));
  });

  test('formatVaultBytes formats B, KB, MB, GB cleanly', () {
    expect(formatVaultBytes(0), equals('0 B'));
    expect(formatVaultBytes(2048), equals('2 KB'));
    expect(formatVaultBytes(5 * 1024 * 1024), equals('5.00 MB'));
    expect(formatVaultBytes(3 * 1024 * 1024 * 1024), equals('3.00 GB'));
  });
}
