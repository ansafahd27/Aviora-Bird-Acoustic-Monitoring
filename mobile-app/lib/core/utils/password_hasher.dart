import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

/// Password hashing helper using PBKDF2-HMAC-SHA256 compatible with the Web Crypto API
/// implementation used by the Aviora Owner Dashboard.
///
/// Parameters:
/// - Algorithm: PBKDF2-HMAC-SHA256
/// - Iterations: 120,000
/// - Salt: 16 random bytes (encoded as lowercase hex)
/// - Derived key length: 256 bits (32 bytes, encoded as lowercase hex)
class PasswordHasher {
  static const String expectedAlgorithm = 'PBKDF2-HMAC-SHA256';
  static const int expectedIterations = 120000;
  static const int keyLengthBytes = 32; // 256 bits
  static const int saltLengthBytes = 16;

  /// Generates a cryptographically secure random 16-byte salt as a lowercase hex string.
  static String generateSaltHex() {
    final random = Random.secure();
    final bytes = List<int>.generate(saltLengthBytes, (_) => random.nextInt(256));
    return bytesToHex(bytes);
  }

  /// Converts a byte list into a lowercase hexadecimal string.
  static String bytesToHex(List<int> bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Converts a hex string into a byte list.
  static List<int> hexToBytes(String hex) {
    final cleanHex = hex.trim().replaceAll(' ', '');
    final length = cleanHex.length;
    if (length % 2 != 0) {
      throw FormatException('Hex string must have an even length');
    }
    final bytes = <int>[];
    for (var i = 0; i < length; i += 2) {
      final byteString = cleanHex.substring(i, i + 2);
      final byte = int.parse(byteString, radix: 16);
      bytes.add(byte);
    }
    return bytes;
  }

  /// Derives a PBKDF2-HMAC-SHA256 hash using the specified parameters.
  static Future<String> hashPassword({
    required String password,
    required String saltHex,
    int iterations = expectedIterations,
  }) async {
    final saltBytes = hexToBytes(saltHex);
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: keyLengthBytes * 8, // 256 bits
    );

    final secretKey = SecretKey(utf8.encode(password));
    final newSecretKey = await pbkdf2.deriveKey(
      secretKey: secretKey,
      nonce: saltBytes,
    );

    final keyBytes = await newSecretKey.extractBytes();
    return bytesToHex(keyBytes);
  }

  /// Verifies a plain password against stored salt and hash.
  static Future<bool> verifyPassword({
    required String password,
    required String storedSaltHex,
    required String storedHashHex,
    String algorithm = expectedAlgorithm,
    int iterations = expectedIterations,
  }) async {
    if (algorithm != expectedAlgorithm) {
      return false;
    }
    if (iterations != expectedIterations) {
      return false;
    }

    try {
      final computedHash = await hashPassword(
        password: password,
        saltHex: storedSaltHex,
        iterations: iterations,
      );

      // Constant-time comparison to prevent timing attacks
      return _constantTimeEquals(computedHash.toLowerCase(), storedHashHex.toLowerCase());
    } catch (_) {
      return false;
    }
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var result = 0;
    for (var i = 0; i < a.length; i++) {
      result |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return result == 0;
  }
}
