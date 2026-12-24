import 'package:flutter_test/flutter_test.dart';
import 'package:bird_monitoring_app/core/utils/password_hasher.dart';

void main() {
  test('PasswordHasher generates 16-byte hex salt and hashes correctly', () async {
    final saltHex = PasswordHasher.generateSaltHex();
    expect(saltHex.length, 32); // 16 bytes = 32 hex chars

    const password = 'TestSecurePassword123!';
    final hash1 = await PasswordHasher.hashPassword(
      password: password,
      saltHex: saltHex,
      iterations: 120000,
    );

    expect(hash1.length, 64); // 32 bytes = 64 hex chars

    final isValid = await PasswordHasher.verifyPassword(
      password: password,
      storedSaltHex: saltHex,
      storedHashHex: hash1,
      algorithm: 'PBKDF2-HMAC-SHA256',
      iterations: 120000,
    );
    expect(isValid, isTrue);

    final isWrongValid = await PasswordHasher.verifyPassword(
      password: 'WrongPassword!',
      storedSaltHex: saltHex,
      storedHashHex: hash1,
      algorithm: 'PBKDF2-HMAC-SHA256',
      iterations: 120000,
    );
    expect(isWrongValid, isFalse);
  });
}
