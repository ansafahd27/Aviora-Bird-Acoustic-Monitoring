import 'duty_cycle.dart';

/// A complete duty-cycle configuration for one ARU.
///
/// [version] is the configuration revision reported by the firmware (or the
/// locally saved revision while offline). [appliedVersion] is what the device
/// last confirmed, which is what lets the UI distinguish saved configuration
/// from pending changes.
class DutyCycleConfiguration {
  const DutyCycleConfiguration({
    required this.cycles,
    this.version = 1,
    this.appliedVersion,
    this.updatedAt,
    this.isDemo = false,
  });

  final List<DutyCycle> cycles;
  final int version;

  /// Revision confirmed as applied on the device. Null when unknown.
  final int? appliedVersion;

  final DateTime? updatedAt;
  final bool isDemo;

  bool get isEmpty => cycles.isEmpty;

  List<DutyCycle> get enabledCycles =>
      cycles.where((cycle) => cycle.enabled).toList();

  int get enabledCount => enabledCycles.length;

  /// True when the device has already confirmed the current revision.
  bool get isApplied => appliedVersion != null && appliedVersion == version;

  bool get hasPendingChanges => appliedVersion != null && !isApplied;

  /// Total programmed minutes per week across all enabled windows.
  int get weeklyMinutes =>
      enabledCycles.fold(0, (sum, cycle) => sum + cycle.totalWeeklyMinutes);

  DutyCycle? get activeCycleNow {
    final now = DateTime.now();
    for (final cycle in enabledCycles) {
      if (cycle.isActiveAt(now)) return cycle;
    }
    return null;
  }

  DutyCycle? cycleById(String id) {
    for (final cycle in cycles) {
      if (cycle.id == id) return cycle;
    }
    return null;
  }

  /// Windows with zero length or no selected days.
  List<DutyCycle> get invalidCycles =>
      cycles.where((cycle) => !cycle.isValid).toList();

  /// Pairs of enabled windows that record at the same time.
  List<DutyCycleOverlap> get overlaps {
    final result = <DutyCycleOverlap>[];
    for (var i = 0; i < cycles.length; i++) {
      for (var j = i + 1; j < cycles.length; j++) {
        final a = cycles[i];
        final b = cycles[j];
        if (!a.enabled || !b.enabled) continue;
        if (a.overlapsWith(b)) {
          result.add(DutyCycleOverlap(first: a, second: b));
        }
      }
    }
    return result;
  }

  bool get hasConflicts => overlaps.isNotEmpty;

  /// Structural equality ignoring version/date metadata, used to detect
  /// unsaved edits in the editor.
  bool hasSameScheduleAs(DutyCycleConfiguration other) {
    if (cycles.length != other.cycles.length) return false;
    for (var i = 0; i < cycles.length; i++) {
      final a = cycles[i];
      final b = other.cycles[i];
      final sameDays =
          a.days.length == b.days.length && a.days.containsAll(b.days);
      if (a.id != b.id ||
          a.label != b.label ||
          a.startMinutes != b.startMinutes ||
          a.endMinutes != b.endMinutes ||
          a.enabled != b.enabled ||
          !sameDays) {
        return false;
      }
    }
    return true;
  }

  DutyCycleConfiguration copyWith({
    List<DutyCycle>? cycles,
    int? version,
    int? appliedVersion,
    DateTime? updatedAt,
    bool? isDemo,
  }) {
    return DutyCycleConfiguration(
      cycles: cycles ?? this.cycles,
      version: version ?? this.version,
      appliedVersion: appliedVersion ?? this.appliedVersion,
      updatedAt: updatedAt ?? this.updatedAt,
      isDemo: isDemo ?? this.isDemo,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'updatedAt': updatedAt?.toIso8601String(),
    'cycles': cycles.map((cycle) => cycle.toJson()).toList(),
  };

  factory DutyCycleConfiguration.fromJson(Map<String, dynamic> json) {
    final rawCycles = json['cycles'];
    final cycles = rawCycles is List
        ? rawCycles
              .whereType<Map>()
              .map(
                (item) => DutyCycle.fromJson(Map<String, dynamic>.from(item)),
              )
              .toList()
        : <DutyCycle>[];

    return DutyCycleConfiguration(
      cycles: cycles,
      version: (json['version'] as num?)?.toInt() ?? 1,
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? ''),
    );
  }
}

/// Two duty cycles that record at the same time on at least one day.
class DutyCycleOverlap {
  const DutyCycleOverlap({required this.first, required this.second});

  final DutyCycle first;
  final DutyCycle second;

  String get description =>
      '${first.label} (${first.formattedRange}) overlaps '
      '${second.label} (${second.formattedRange})';
}
