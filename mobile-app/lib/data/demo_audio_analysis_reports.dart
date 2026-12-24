import '../models/audio_analysis_report.dart';

class DemoAudioAnalysisReports {
  const DemoAudioAnalysisReports._();

  static List<AudioAnalysisReport> samples() {
    final now = DateTime.now();
    return [
      AudioAnalysisReport(
        id: 'preview-manual-001',
        fileName: 'Recording_001.wav',
        source: AudioAnalysisSource.manualUpload,
        analyzedAt: now.subtract(const Duration(hours: 3)),
        durationSeconds: 324,
        status: AudioAnalysisReportStatus.completed,
        dominantFrequencyHz: 1240,
        rms: 0.083,
        peakAmplitude: 0.71,
        candidateWindows: const [
          AudioCandidateWindow(
            startSeconds: 38,
            durationSeconds: 4,
            dominantFrequencyHz: 1180,
            peakAmplitude: 0.71,
          ),
          AudioCandidateWindow(
            startSeconds: 126,
            durationSeconds: 3,
            dominantFrequencyHz: 1240,
            peakAmplitude: 0.63,
          ),
          AudioCandidateWindow(
            startSeconds: 251,
            durationSeconds: 5,
            dominantFrequencyHz: 1310,
            peakAmplitude: 0.58,
          ),
        ],
      ),
      AudioAnalysisReport(
        id: 'preview-aru-001',
        fileName: 'KLN_ARU_01_001.wav',
        source: AudioAnalysisSource.aruRecording,
        aruName: 'KLN_ARU_01',
        analyzedAt: now.subtract(const Duration(days: 1, hours: 2)),
        durationSeconds: 600,
        status: AudioAnalysisReportStatus.completed,
        dominantFrequencyHz: 980,
        rms: 0.067,
        peakAmplitude: 0.82,
        candidateWindows: const [
          AudioCandidateWindow(
            startSeconds: 92,
            durationSeconds: 6,
            dominantFrequencyHz: 910,
            peakAmplitude: 0.82,
          ),
          AudioCandidateWindow(
            startSeconds: 418,
            durationSeconds: 3,
            dominantFrequencyHz: 1050,
            peakAmplitude: 0.54,
          ),
        ],
      ),
      AudioAnalysisReport(
        id: 'preview-manual-002',
        fileName: 'Recording_003.wav',
        source: AudioAnalysisSource.manualUpload,
        analyzedAt: now.subtract(const Duration(minutes: 18)),
        durationSeconds: 188,
        status: AudioAnalysisReportStatus.processing,
        statusMessage: 'Signal analysis in progress',
        dominantFrequencyHz: 0,
        rms: 0,
        peakAmplitude: 0,
        candidateWindows: const [],
      ),
    ];
  }
}
