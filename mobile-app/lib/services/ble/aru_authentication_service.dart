import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_constants.dart';

/// Outcome of an ARU provisioning authentication attempt.
enum AruAuthOutcome {
  /// Challenge-response exchange completed and the device accepted the proof.
  authenticated,

  /// The device rejected the proof (wrong password).
  incorrectPassword,

  /// The firmware has no authentication characteristic yet.
  unsupportedByFirmware,

  /// The device did not answer inside the allotted window.
  timedOut,

  /// Link dropped or an unexpected BLE error occurred.
  transportError,
}

extension AruAuthOutcomeLabel on AruAuthOutcome {
  String get label => switch (this) {
    AruAuthOutcome.authenticated => 'Device authenticated',
    AruAuthOutcome.incorrectPassword => 'Incorrect device password',
    AruAuthOutcome.unsupportedByFirmware => 'Pending firmware integration',
    AruAuthOutcome.timedOut => 'Authentication timed out',
    AruAuthOutcome.transportError => 'Connection problem',
  };

  String get guidance => switch (this) {
    AruAuthOutcome.authenticated =>
      'The ARU accepted the provisioning credential.',
    AruAuthOutcome.incorrectPassword =>
      'Re-enter the device password printed on the ARU label. A BLE link on '
          'its own does not prove who the device is.',
    AruAuthOutcome.unsupportedByFirmware =>
      'The current ARU firmware exposes no challenge-response characteristic, '
          'so a password cannot be verified over BLE yet. Provisioning stays '
          'pending until the firmware authentication update ships.',
    AruAuthOutcome.timedOut =>
      'No response from the device. Move closer and retry.',
    AruAuthOutcome.transportError =>
      'The BLE link failed during authentication. Reconnect and retry.',
  };
}

/// Result of an authentication attempt.
class AruAuthResult {
  const AruAuthResult({required this.outcome, this.message});

  final AruAuthOutcome outcome;
  final String? message;

  bool get isAuthenticated => outcome == AruAuthOutcome.authenticated;

  bool get isUnsupported => outcome == AruAuthOutcome.unsupportedByFirmware;

  bool get isRetryable =>
      outcome == AruAuthOutcome.incorrectPassword ||
      outcome == AruAuthOutcome.timedOut ||
      outcome == AruAuthOutcome.transportError;
}

/// Contract for provisioning authentication.
///
/// Implementations must never hardcode a device password, read a password
/// back out of a characteristic, or put the password on the wire in plaintext.
abstract class AruAuthenticationService {
  /// True when the connected firmware exposes the challenge-response
  /// characteristics required for a real exchange.
  bool get supportsChallengeResponse;

  /// Run the authentication exchange with the user-supplied device password.
  Future<AruAuthResult> authenticate({
    required String devicePassword,
    Duration timeout = const Duration(seconds: 12),
  });
}

/// BLE-backed challenge-response implementation.
///
/// The exchange is:
/// 1. the app reads a per-session random challenge from the device,
/// 2. the app derives HMAC-SHA256(password, challenge || aruId) locally,
/// 3. only the derived proof is written to the response characteristic,
/// 4. the device returns accept or reject.
///
/// The raw password never leaves the phone. Until the firmware ships the two
/// characteristics this class reports unsupportedByFirmware and the UI says
/// so plainly.
class BleAuthenticationService implements AruAuthenticationService {
  BleAuthenticationService({required BluetoothDevice device})
      : _device = device; // ignore: prefer_initializing_formals

  final BluetoothDevice _device;

  BluetoothCharacteristic? _challengeCharacteristic;
  BluetoothCharacteristic? _responseCharacteristic;

  @override
  bool get supportsChallengeResponse =>
      _challengeCharacteristic != null && _responseCharacteristic != null;

  /// Locate the authentication characteristics inside the discovered
  /// services. Returns false when the firmware does not provide them.
  bool discoverCapabilities(List<BluetoothService> services) {
    _challengeCharacteristic = null;
    _responseCharacteristic = null;

    for (final service in services) {
      for (final characteristic in service.characteristics) {
        final uuid = characteristic.uuid.str.toLowerCase();
        if (uuid == BleConstants.authChallengeCharacteristicUuid) {
          _challengeCharacteristic = characteristic;
        } else if (uuid == BleConstants.authResponseCharacteristicUuid) {
          _responseCharacteristic = characteristic;
        }
      }
    }

    return supportsChallengeResponse;
  }

  @override
  Future<AruAuthResult> authenticate({
    required String devicePassword,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final challenge = _challengeCharacteristic;
    final response = _responseCharacteristic;

    if (challenge == null || response == null) {
      return const AruAuthResult(outcome: AruAuthOutcome.unsupportedByFirmware);
    }

    if (devicePassword.trim().isEmpty) {
      return const AruAuthResult(
        outcome: AruAuthOutcome.incorrectPassword,
        message: 'Enter the device password before connecting.',
      );
    }

    try {
      final rawChallenge = await challenge.read().timeout(timeout);

      if (rawChallenge.isEmpty) {
        return const AruAuthResult(
          outcome: AruAuthOutcome.transportError,
          message: 'The device returned an empty challenge.',
        );
      }

      final proof = _computeProof(
        password: devicePassword,
        challenge: rawChallenge,
        deviceId: _device.remoteId.str,
      );

      await response.write(proof, withoutResponse: false).timeout(timeout);

      final verdict = await response.read().timeout(timeout);
      final accepted = verdict.isNotEmpty && verdict.first == 0x01;

      return AruAuthResult(
        outcome: accepted
            ? AruAuthOutcome.authenticated
            : AruAuthOutcome.incorrectPassword,
      );
    } on TimeoutException {
      return const AruAuthResult(outcome: AruAuthOutcome.timedOut);
    } catch (error) {
      debugPrint('BLE auth error: $error');
      return AruAuthResult(
        outcome: AruAuthOutcome.transportError,
        message: '$error',
      );
    }
  }

  /// HMAC-SHA256 over challenge plus device id, keyed by the device password.
  ///
  /// The device stores its own credential per unit; nothing here is a shared
  /// default and no secret is compiled into the app.
  List<int> _computeProof({
    required String password,
    required List<int> challenge,
    required String deviceId,
  }) {
    final key = utf8.encode(password);
    final message = <int>[...challenge, ...utf8.encode(deviceId)];
    return Hmac(sha256, key).convert(message).bytes;
  }
}

/// Authentication service used while the firmware has no credential
/// characteristics. It never reports success.
class PendingFirmwareAuthService implements AruAuthenticationService {
  const PendingFirmwareAuthService();

  @override
  bool get supportsChallengeResponse => false;

  @override
  Future<AruAuthResult> authenticate({
    required String devicePassword,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    return const AruAuthResult(
      outcome: AruAuthOutcome.unsupportedByFirmware,
      message:
          'Device password verification needs the challenge-response '
          'characteristics planned for the next ARU firmware release.',
    );
  }
}
