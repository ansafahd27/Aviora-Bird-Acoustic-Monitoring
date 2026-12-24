import 'ble_constants.dart';

/// Logical operations the app can request from an ARU.
///
/// Kept separate from the wire [opcode] so the UI never depends on byte
/// values and so LoRa/Base-Station transports can implement the same actions.
enum AruAction {
  readDutyCycle,
  writeDutyCycle,
  readRecordingConfig,
  writeRecordingConfig,
  setRecordingEnabled,
  selectPlaybackFile,
  startPlayback,
  stopPlayback,
  setPlaybackVolume,
  startSpeakerTest,
  stopSpeakerTest,
  readDeviceInfo,
  readDeviceStatus,
  requestRecordingList,
  requestFileMetadata,
  requestFilePreview,
  requestFileTransfer,
  cancelTransfer,
  deleteAruFile,
  uploadAudioFile,
}

extension AruActionOpcode on AruAction {
  int get opcode => switch (this) {
    AruAction.readDutyCycle => BleConstants.opReadDutyCycle,
    AruAction.writeDutyCycle => BleConstants.opWriteDutyCycle,
    AruAction.readRecordingConfig => BleConstants.opReadRecordingConfig,
    AruAction.writeRecordingConfig => BleConstants.opWriteRecordingConfig,
    AruAction.setRecordingEnabled => BleConstants.opSetRecordingEnabled,
    AruAction.selectPlaybackFile => BleConstants.opSelectPlaybackFile,
    AruAction.startPlayback => BleConstants.opStartPlayback,
    AruAction.stopPlayback => BleConstants.opStopPlayback,
    AruAction.setPlaybackVolume => BleConstants.opSetPlaybackVolume,
    AruAction.startSpeakerTest => BleConstants.opStartSpeakerTest,
    AruAction.stopSpeakerTest => BleConstants.opStopSpeakerTest,
    AruAction.readDeviceInfo => BleConstants.opReadDeviceInfo,
    AruAction.readDeviceStatus => BleConstants.opReadDeviceStatus,
    AruAction.requestRecordingList => BleConstants.opRequestRecordingList,
    AruAction.requestFileMetadata => BleConstants.opRequestFileMetadata,
    AruAction.requestFilePreview => BleConstants.opRequestPreview,
    AruAction.requestFileTransfer => BleConstants.opRequestFileTransfer,
    AruAction.cancelTransfer => BleConstants.opCancelTransfer,
    AruAction.deleteAruFile => BleConstants.opDeleteAruFile,
    AruAction.uploadAudioFile => BleConstants.opUploadAudioFile,
  };

  /// True when the prototype firmware has no characteristic for this action.
  bool get requiresFutureFirmware => switch (this) {
    AruAction.readDutyCycle ||
    AruAction.writeDutyCycle ||
    AruAction.readRecordingConfig ||
    AruAction.writeRecordingConfig ||
    AruAction.setRecordingEnabled ||
    AruAction.selectPlaybackFile ||
    AruAction.startPlayback ||
    AruAction.stopPlayback ||
    AruAction.setPlaybackVolume ||
    AruAction.startSpeakerTest ||
    AruAction.stopSpeakerTest ||
    AruAction.readDeviceInfo ||
    AruAction.requestRecordingList ||
    AruAction.requestFileMetadata ||
    AruAction.requestFilePreview ||
    AruAction.requestFileTransfer ||
    AruAction.cancelTransfer ||
    AruAction.deleteAruFile ||
    AruAction.uploadAudioFile => true,
    AruAction.readDeviceStatus => false,
  };
}

/// Outcome of an [AruCommand].
enum AruCommandStatus {
  queued,

  /// Written to the GATT characteristic, no response yet.
  sent,

  /// Device confirmed receipt; work may still be in progress.
  acknowledged,

  /// Device reported the operation finished.
  completed,

  failed,

  /// Firmware has no characteristic for this action yet.
  unsupported,

  timedOut,
}

extension AruCommandStatusLabel on AruCommandStatus {
  String get label => switch (this) {
    AruCommandStatus.queued => 'Queued',
    AruCommandStatus.sent => 'Command sent',
    AruCommandStatus.acknowledged => 'Acknowledged',
    AruCommandStatus.completed => 'Completed',
    AruCommandStatus.failed => 'Failed',
    AruCommandStatus.unsupported => 'Pending firmware support',
    AruCommandStatus.timedOut => 'No response',
  };

  bool get isSuccess =>
      this == AruCommandStatus.acknowledged ||
      this == AruCommandStatus.completed;

  bool get isFailure =>
      this == AruCommandStatus.failed ||
      this == AruCommandStatus.unsupported ||
      this == AruCommandStatus.timedOut;
}

/// Payload-framed command: byte 0 is the opcode, the rest is action specific.
class AruCommand {
  const AruCommand({required this.action, this.payload = const []});

  final AruAction action;
  final List<int> payload;

  /// Encoded bytes written to the command characteristic.
  List<int> encode() => [action.opcode, ...payload];

  /// Largest frame the app will build for a single command.
  static const maxFrameBytes = 512;

  bool get isOversized => encode().length > maxFrameBytes;
}

/// Result of a command, including the device's own wording when available.
class AruCommandResult {
  const AruCommandResult({
    required this.action,
    required this.status,
    this.message,
    this.data,
  });

  final AruAction action;
  final AruCommandStatus status;

  /// Device text or an app-side explanation of the outcome.
  final String? message;

  /// Decoded response body for read commands.
  final Map<String, dynamic>? data;

  bool get isSuccess => status.isSuccess;
  bool get isUnsupported => status == AruCommandStatus.unsupported;

  factory AruCommandResult.unsupported(AruAction action) {
    return AruCommandResult(
      action: action,
      status: AruCommandStatus.unsupported,
      message:
          'This action needs a GATT characteristic the current ARU firmware '
          'does not expose yet.',
    );
  }

  factory AruCommandResult.failure(AruAction action, String message) {
    return AruCommandResult(
      action: action,
      status: AruCommandStatus.failed,
      message: message,
    );
  }

  factory AruCommandResult.timeout(AruAction action) {
    return AruCommandResult(
      action: action,
      status: AruCommandStatus.timedOut,
      message: 'The ARU did not answer in time. Check the link and retry.',
    );
  }
}

/// Transport abstraction so BLE today and Base Station / LoRa later can drive
/// the same services without UI churn.
abstract class AruCommandTransport {
  /// Capabilities of the connected firmware.
  FirmwareCapabilities get capabilities;

  /// Send one command and await its outcome.
  Future<AruCommandResult> send(AruCommand command);

  /// Whether a live, authenticated link is available for commands.
  bool get isReady;
}
