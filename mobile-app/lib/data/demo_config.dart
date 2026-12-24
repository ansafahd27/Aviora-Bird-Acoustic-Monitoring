import '../models/duty_cycle.dart';
import '../models/duty_cycle_configuration.dart';
import '../models/recording_config.dart';
import '../models/recording_status.dart';
import '../models/sd_card_info.dart';

/// Bundled demo configuration and telemetry values.
///
/// Everything here is explicitly demo data: the current firmware and Base
/// Station uplink do not expose duty-cycle, recording or SD metadata yet, so
/// the UI labels these figures as demonstration values.
class DemoConfig {
  const DemoConfig._();

  static const _everyDay = DutyCycle.allWeekdays;

  /// Default operating schedule from the field deployment.
  ///
  /// Duty Cycle 01 Evening   17:00 → 22:00
  /// Duty Cycle 02 Predawn   03:00 → 05:00
  /// Duty Cycle 03 Morning   08:00 → 11:00
  static List<DutyCycle> dutyCycles() => [
    DutyCycle(
      id: 'dc-01',
      label: 'Duty Cycle 01 · Evening',
      startMinutes: 17 * 60,
      endMinutes: 22 * 60,
      days: _everyDay,
      isDemo: true,
    ),
    DutyCycle(
      id: 'dc-02',
      label: 'Duty Cycle 02 · Predawn',
      startMinutes: 3 * 60,
      endMinutes: 5 * 60,
      days: _everyDay,
      isDemo: true,
    ),
    DutyCycle(
      id: 'dc-03',
      label: 'Duty Cycle 03 · Morning',
      startMinutes: 8 * 60,
      endMinutes: 11 * 60,
      days: _everyDay,
      isDemo: true,
    ),
  ];

  static DutyCycleConfiguration dutyCycleConfiguration() {
    final cycles = dutyCycles();
    return DutyCycleConfiguration(
      cycles: cycles,
      version: 4,
      appliedVersion: 4,
      updatedAt: DateTime.now().subtract(const Duration(days: 6)),
      isDemo: true,
    );
  }

  static RecordingConfig recordingConfig() {
    return const RecordingConfig(
      enabled: true,
      durationSeconds: 60,
      intervalSeconds: 30,
      sampleRateHz: 32000,
      preset: RecordingPreset.medium,
      isDemo: true,
    );
  }

  static RecordingStatus recordingStatus({bool isOnline = true}) {
    final now = DateTime.now();
    if (!isOnline) {
      return const RecordingStatus(state: RecordingState.unknown, isDemo: true);
    }
    return RecordingStatus(
      state: RecordingState.scheduled,
      lastRecordingAt: now.subtract(const Duration(hours: 2, minutes: 12)),
      lastRecordingDurationSeconds: 60,
      totalRecordings: 412,
      remainingStorageBytes: 17 * 1024 * 1024 * 1024,
      sdCardAvailable: true,
      isDemo: true,
    );
  }

  static SdCardInfo sdCardInfo({double usedFraction = 0.46}) {
    const total = 32 * 1024 * 1024 * 1024;
    return SdCardInfo(
      totalBytes: total,
      usedBytes: (total * usedFraction).round(),
      recordingCount: 412,
      state: usedFraction > 0.92 ? SdCardState.lowSpace : SdCardState.ok,
      isDemo: true,
    );
  }
}
