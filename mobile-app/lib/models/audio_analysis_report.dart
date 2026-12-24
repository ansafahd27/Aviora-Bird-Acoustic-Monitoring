enum AudioAnalysisReportStatus { processing, completed, failed }

enum AudioAnalysisSource { manualUpload, aruRecording }

extension AudioAnalysisSourceLabel on AudioAnalysisSource {
  String get label => switch (this) {
    AudioAnalysisSource.manualUpload => 'Manual upload',
    AudioAnalysisSource.aruRecording => 'ARU recording',
  };
}

class AudioCandidateWindow {
  const AudioCandidateWindow({
    required this.startSeconds,
    required this.durationSeconds,
    required this.dominantFrequencyHz,
    required this.peakAmplitude,
  });

  final int startSeconds;
  final int durationSeconds;
  final int dominantFrequencyHz;
  final double peakAmplitude;
}

class AudioAnalysisReport {
  const AudioAnalysisReport({
    required this.id,
    required this.fileName,
    required this.source,
    required this.analyzedAt,
    required this.durationSeconds,
    required this.status,
    required this.candidateWindows,
    required this.dominantFrequencyHz,
    required this.rms,
    required this.peakAmplitude,
    this.aruName,
    this.statusMessage,
  });

  final String id;
  final String fileName;
  final AudioAnalysisSource source;
  final String? aruName;
  final DateTime analyzedAt;
  final int durationSeconds;
  final AudioAnalysisReportStatus status;
  final List<AudioCandidateWindow> candidateWindows;
  final int dominantFrequencyHz;
  final double rms;
  final double peakAmplitude;
  final String? statusMessage;

  int get candidateCount => candidateWindows.length;
}
