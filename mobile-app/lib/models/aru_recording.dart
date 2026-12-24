import '../core/utils/formatters.dart';
import 'recording_config.dart';

/// Upload state of a recording on its way to Firebase Storage.
enum UploadStatus { notUploaded, queued, uploading, uploaded, failed }

extension UploadStatusLabel on UploadStatus {
  String get label => switch (this) {
    UploadStatus.notUploaded => 'On device only',
    UploadStatus.queued => 'Upload queued',
    UploadStatus.uploading => 'Uploading',
    UploadStatus.uploaded => 'Backed up',
    UploadStatus.failed => 'Upload failed',
  };
}

/// A recording captured by an ARU.
///
/// The same type represents three distinct categories that the UI must never
/// mix: files on the ARU SD card ([source] = [RecordingSource.sdCard]),
/// files already backed up to the cloud, and files downloaded to this phone.
class AruRecording {
  const AruRecording({
    required this.fileName,
    required this.aruId,
    required this.recordedAt,
    required this.durationSeconds,
    required this.sizeBytes,
    this.container = AudioContainer.wav,
    this.uploadStatus = UploadStatus.notUploaded,
    this.source = RecordingSource.sdCard,
    this.localPath,
    this.isDemo = false,
  });

  final String fileName;
  final String aruId;
  final DateTime recordedAt;
  final int durationSeconds;
  final int sizeBytes;
  final AudioContainer container;
  final UploadStatus uploadStatus;
  final RecordingSource source;

  /// Absolute path once the file exists on the phone.
  final String? localPath;

  final bool isDemo;

  /// Stable identity: ARU plus filename is unique per capture.
  String get id => '$aruId/$fileName';

  bool get isOnDevice => source == RecordingSource.sdCard;

  bool get isDownloaded => localPath != null;

  bool get isBackedUp => uploadStatus == UploadStatus.uploaded;

  String get durationLabel => Formatters.clock(durationSeconds);

  String get sizeLabel => Formatters.bytes(sizeBytes);

  String get recordedAtLabel => Formatters.dateTime(recordedAt);

  AruRecording copyWith({
    String? fileName,
    String? aruId,
    DateTime? recordedAt,
    int? durationSeconds,
    int? sizeBytes,
    AudioContainer? container,
    UploadStatus? uploadStatus,
    RecordingSource? source,
    String? localPath,
    bool? isDemo,
  }) {
    return AruRecording(
      fileName: fileName ?? this.fileName,
      aruId: aruId ?? this.aruId,
      recordedAt: recordedAt ?? this.recordedAt,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      container: container ?? this.container,
      uploadStatus: uploadStatus ?? this.uploadStatus,
      source: source ?? this.source,
      localPath: localPath ?? this.localPath,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  /// Sort newest first.
  static int newestFirst(AruRecording a, AruRecording b) =>
      b.recordedAt.compareTo(a.recordedAt);
}

/// Where a recording currently lives.
enum RecordingSource { sdCard, cloud, local }

extension RecordingSourceLabel on RecordingSource {
  String get label => switch (this) {
    RecordingSource.sdCard => 'ARU SD card',
    RecordingSource.cloud => 'Cloud',
    RecordingSource.local => 'On this phone',
  };
}
