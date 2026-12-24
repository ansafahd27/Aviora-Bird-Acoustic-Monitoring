/// GATT UUIDs, protocol opcodes and firmware capability flags for the
/// Aviora ARU.
///
/// The prototype firmware currently exposes exactly one readable test
/// characteristic. Every other UUID below is the planned contract; the app
/// must check [FirmwareCapabilities] before claiming a command succeeded.
class BleConstants {
  const BleConstants._();

  // ---------------------------------------------------------------------------
  // Firmware v1.2.0 NUS (Nordic UART Service) BLE Specification
  // ---------------------------------------------------------------------------

  /// Aviora ARU v1.2.0 Nordic UART Service UUID.
  static const nusServiceUuid = '6E400001-B5A3-F393-E0A9-E50E24DCCA9E';

  /// RX Characteristic UUID (Central writes commands to peripheral).
  static const nusRxCharacteristicUuid = '6E400002-B5A3-F393-E0A9-E50E24DCCA9E';

  /// TX Characteristic UUID (Peripheral notifies responses to central).
  static const nusTxCharacteristicUuid = '6E400003-B5A3-F393-E0A9-E50E24DCCA9E';

  /// Advertised device name for v1.2.0
  static const nusDeviceName = 'Aviora-ARU';

  /// Target MTU to request so firmware JSON status/config responses fit.
  static const preferredMtu = 512;

  // ---------------------------------------------------------------------------
  // Firmware v1.0 Production BLE Specification (Backwards compatibility)
  // ---------------------------------------------------------------------------

  /// Aviora ARU GATT service UUID.
  static const aruServiceUuid = '8f6d0001-7c5a-4d2e-9b31-6a76696f7261';

  /// Device Info (read-only) characteristic UUID. Expected format: `AVIORA|ARU001|AAM_ARU|1.0.0`
  static const deviceInfoCharacteristicUuid =
      '8f6d0002-7c5a-4d2e-9b31-6a76696f7261';

  /// Command (write) characteristic UUID. Text-based commands like `GET`, `SET|...`
  static const commandCharacteristicUuid =
      '8f6d0003-7c5a-4d2e-9b31-6a76696f7261';

  /// Status (read, notify) characteristic UUID. Semicolon-separated key/value status string.
  static const statusCharacteristicUuid =
      '8f6d0004-7c5a-4d2e-9b31-6a76696f7261';

  /// Advertised device name.
  static const targetDeviceName = 'AVIORA-ARU001';

  /// Devices advertising this name prefix are treated as ARUs.
  static const targetDevicePrefix = 'AVIORA';

  /// Legacy prototype UUIDs kept for fallback and backwards compatibility
  static const legacyAruServiceUuid = '12345678-1234-1234-1234-123456789001';
  static const legacyTestCharacteristicUuid =
      '12345678-1234-1234-1234-123456789002';
  static const expectedTestResponse = 'AVIORA ARU001 BLE TEST';

  /// Default BLE advertising / pairing window.
  static const scanTimeout = Duration(seconds: 20);

  // ---------------------------------------------------------------------------
  // Protocol opcodes and text commands
  // ---------------------------------------------------------------------------

  static const cmdGet = 'GET';
  static const cmdFetchGps = 'FETCH_GPS';
  static String cmdTime(int epochSeconds) => 'TIME|$epochSeconds';
  static String cmdRecordSec(int seconds) => 'SET|RECORD_SEC|$seconds';
  static String cmdSampleRate(int sampleRateHz) =>
      'SET|SAMPLE_RATE|$sampleRateHz';
  static String cmdPlayEnabled(bool enabled) =>
      'SET|PLAY_ENABLED|${enabled ? 1 : 0}';
  static String cmdPlaySec(int seconds) => 'SET|PLAY_SEC|$seconds';
  static String cmdPlayRep(int reps) => 'SET|PLAY_REP|$reps';
  static String cmdPlayVol(int volume) => 'SET|PLAY_VOL|$volume';
  static String cmdDutyWindow(
    String window,
    bool enabled,
    int startH,
    int startM,
    int endH,
    int endM,
  ) => 'SET|$window|${enabled ? 1 : 0}|$startH|$startM|$endH|$endM';
  static const responseCharacteristicUuid =
      '12345678-1234-1234-1234-123456789006';

  /// Packetised binary channel used for SD-card file transfer.
  static const dataCharacteristicUuid = '12345678-1234-1234-1234-123456789007';

  /// Challenge-response authentication characteristics.
  static const authChallengeCharacteristicUuid =
      '12345678-1234-1234-1234-123456789008';
  static const authResponseCharacteristicUuid =
      '12345678-1234-1234-1234-123456789009';

  // ---------------------------------------------------------------------------
  // Command opcodes (command channel payload byte 0)
  // ---------------------------------------------------------------------------

  static const opReadDutyCycle = 0x10;
  static const opWriteDutyCycle = 0x11;
  static const opReadRecordingConfig = 0x12;
  static const opWriteRecordingConfig = 0x13;
  static const opSetRecordingEnabled = 0x14;
  static const opSelectPlaybackFile = 0x20;
  static const opStartPlayback = 0x21;
  static const opStopPlayback = 0x22;
  static const opSetPlaybackVolume = 0x23;
  static const opStartSpeakerTest = 0x30;
  static const opStopSpeakerTest = 0x31;
  static const opReadDeviceInfo = 0x40;
  static const opReadDeviceStatus = 0x41;
  static const opRequestRecordingList = 0x50;
  static const opRequestFileMetadata = 0x51;
  static const opRequestPreview = 0x52;
  static const opRequestFileTransfer = 0x53;
  static const opCancelTransfer = 0x54;
  static const opDeleteAruFile = 0x55;
  static const opUploadAudioFile = 0x56;

  // ---------------------------------------------------------------------------
  // Legacy control values kept for backwards compatibility
  // ---------------------------------------------------------------------------

  static const recordStart = 0x01;
  static const recordStop = 0x00;

  static const commandReboot = 0x01;
  static const commandSync = 0x02;

  // ---------------------------------------------------------------------------
  // Transfer tuning
  // ---------------------------------------------------------------------------

  /// Chunk size used before MTU negotiation.
  static const defaultChunkSize = 180;

  /// Hard cap so a hostile payload cannot grow the request unboundedly.
  static const maxChunkSize = 509;

  /// Per-chunk acknowledgement timeout.
  static const chunkAckTimeout = Duration(seconds: 4);

  /// A whole transfer that makes no progress for this long is abandoned.
  static const transferStallTimeout = Duration(seconds: 30);
}

/// Which capabilities the connected firmware actually implements.
///
/// Kept as an explicit value object so the UI can render "pending firmware
/// integration" instead of silently pretending a command worked.
class FirmwareCapabilities {
  const FirmwareCapabilities({
    this.dutyCycleRead = false,
    this.dutyCycleWrite = false,
    this.recordingConfig = false,
    this.recordingToggle = false,
    this.birdCallPlayback = false,
    this.speakerTest = false,
    this.sdFileList = false,
    this.filePreview = false,
    this.fileTransfer = false,
    this.fileUpload = false,
    this.deviceInfo = false,
    this.deviceStatus = false,
    this.challengeResponseAuth = false,
    this.firmwareVersion,
  });

  final bool dutyCycleRead;
  final bool dutyCycleWrite;
  final bool recordingConfig;
  final bool recordingToggle;
  final bool birdCallPlayback;
  final bool speakerTest;
  final bool sdFileList;
  final bool filePreview;
  final bool fileTransfer;
  final bool fileUpload;
  final bool deviceInfo;
  final bool deviceStatus;
  final bool challengeResponseAuth;
  final String? firmwareVersion;

  /// What the shipping prototype firmware supports today: only the readable
  /// verification characteristic.
  static const prototype = FirmwareCapabilities();

  bool get hasAnyControl =>
      dutyCycleWrite ||
      recordingConfig ||
      recordingToggle ||
      birdCallPlayback ||
      speakerTest;

  bool get hasAnyTransfer => sdFileList || filePreview || fileTransfer;

  FirmwareCapabilities copyWith({
    bool? dutyCycleRead,
    bool? dutyCycleWrite,
    bool? recordingConfig,
    bool? recordingToggle,
    bool? birdCallPlayback,
    bool? speakerTest,
    bool? sdFileList,
    bool? filePreview,
    bool? fileTransfer,
    bool? fileUpload,
    bool? deviceInfo,
    bool? deviceStatus,
    bool? challengeResponseAuth,
    String? firmwareVersion,
  }) {
    return FirmwareCapabilities(
      dutyCycleRead: dutyCycleRead ?? this.dutyCycleRead,
      dutyCycleWrite: dutyCycleWrite ?? this.dutyCycleWrite,
      recordingConfig: recordingConfig ?? this.recordingConfig,
      recordingToggle: recordingToggle ?? this.recordingToggle,
      birdCallPlayback: birdCallPlayback ?? this.birdCallPlayback,
      speakerTest: speakerTest ?? this.speakerTest,
      sdFileList: sdFileList ?? this.sdFileList,
      filePreview: filePreview ?? this.filePreview,
      fileTransfer: fileTransfer ?? this.fileTransfer,
      fileUpload: fileUpload ?? this.fileUpload,
      deviceInfo: deviceInfo ?? this.deviceInfo,
      deviceStatus: deviceStatus ?? this.deviceStatus,
      challengeResponseAuth:
          challengeResponseAuth ?? this.challengeResponseAuth,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
    );
  }
}
