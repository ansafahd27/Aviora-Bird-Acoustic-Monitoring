import '../core/utils/formatters.dart';

/// Health of the ARU microSD card.
enum SdCardState { ok, lowSpace, notMounted, error, unknown }

extension SdCardStateLabel on SdCardState {
  String get label => switch (this) {
    SdCardState.ok => 'Healthy',
    SdCardState.lowSpace => 'Low space',
    SdCardState.notMounted => 'Not mounted',
    SdCardState.error => 'Card error',
    SdCardState.unknown => 'Unknown',
  };

  bool get hasWarning =>
      this == SdCardState.lowSpace ||
      this == SdCardState.notMounted ||
      this == SdCardState.error;
}

/// Capacity report for the microSD card inside an ARU.
class SdCardInfo {
  const SdCardInfo({
    required this.totalBytes,
    required this.usedBytes,
    required this.recordingCount,
    this.state = SdCardState.ok,
    this.isDemo = false,
    this.isAvailable = true,
  });

  final int totalBytes;
  final int usedBytes;
  final int recordingCount;
  final SdCardState state;
  final bool isDemo;
  final bool isAvailable;

  int get freeBytes => (totalBytes - usedBytes).clamp(0, totalBytes);

  double get usedFraction =>
      totalBytes == 0 ? 0 : (usedBytes / totalBytes).clamp(0.0, 1.0);

  int get freePercent =>
      totalBytes == 0 ? 0 : ((freeBytes / totalBytes) * 100).round();

  int get usedPercent =>
      totalBytes == 0 ? 0 : ((usedBytes / totalBytes) * 100).round();

  String get totalLabel => Formatters.bytes(totalBytes);

  String get usedLabel => Formatters.bytes(usedBytes);

  String get freeLabel => Formatters.bytes(freeBytes);

  SdCardInfo copyWith({
    int? totalBytes,
    int? usedBytes,
    int? recordingCount,
    SdCardState? state,
    bool? isDemo,
    bool? isAvailable,
  }) {
    return SdCardInfo(
      totalBytes: totalBytes ?? this.totalBytes,
      usedBytes: usedBytes ?? this.usedBytes,
      recordingCount: recordingCount ?? this.recordingCount,
      state: state ?? this.state,
      isDemo: isDemo ?? this.isDemo,
      isAvailable: isAvailable ?? this.isAvailable,
    );
  }

  factory SdCardInfo.fromJson(Map<String, dynamic> json) {
    // Expected keys could be total_bytes, used_bytes, free_bytes, capacity, or in MB/KB
    int? asInt(dynamic value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString().trim() ?? '');
    }

    bool? asBool(dynamic value) {
      if (value is bool) return value;
      final normalized = value?.toString().trim().toLowerCase();
      if (normalized == 'true' ||
          normalized == '1' ||
          normalized == 'ok' ||
          normalized == 'mounted') {
        return true;
      }
      if (normalized == 'false' ||
          normalized == '0' ||
          normalized == 'error' ||
          normalized == 'not_mounted') {
        return false;
      }
      return null;
    }

    int total = 0;
    int used = 0;
    int free = 0;

    if (json.containsKey('total_bytes')) {
      total = asInt(json['total_bytes']) ?? 0;
    } else if (json.containsKey('total_mb')) {
      total = (asInt(json['total_mb']) ?? 0) * 1024 * 1024;
    } else if (json.containsKey('total_kb')) {
      total = (asInt(json['total_kb']) ?? 0) * 1024;
    } else if (json.containsKey('total')) {
      total = asInt(json['total']) ?? 0;
    } else if (json.containsKey('capacity')) {
      total = asInt(json['capacity']) ?? 0;
    }

    if (json.containsKey('used_bytes')) {
      used = asInt(json['used_bytes']) ?? 0;
    } else if (json.containsKey('used_mb')) {
      used = (asInt(json['used_mb']) ?? 0) * 1024 * 1024;
    } else if (json.containsKey('used_kb')) {
      used = (asInt(json['used_kb']) ?? 0) * 1024;
    } else if (json.containsKey('used')) {
      used = asInt(json['used']) ?? 0;
    }

    if (json.containsKey('free_bytes')) {
      free = asInt(json['free_bytes']) ?? 0;
      if (total > 0 && used == 0 && free > 0) {
        used = (total - free).clamp(0, total);
      }
    } else if (json.containsKey('free')) {
      free = asInt(json['free']) ?? 0;
      if (total > 0 && used == 0 && free > 0) {
        used = (total - free).clamp(0, total);
      }
    } else if (json.containsKey('free_mb')) {
      free = (asInt(json['free_mb']) ?? 0) * 1024 * 1024;
      if (total > 0 && used == 0 && free > 0) {
        used = (total - free).clamp(0, total);
      }
    }

    final bool mounted =
        asBool(json['mounted']) ??
        asBool(json['available']) ??
        (json['status'] == 'OK' || json['status'] == 'ok' || total > 0);

    final count =
        asInt(json['recording_count']) ??
        asInt(json['file_count']) ??
        asInt(json['files']) ??
        0;

    return SdCardInfo(
      totalBytes: total,
      usedBytes: used,
      recordingCount: count,
      state: mounted
          ? (total > 0 && (used / total) > 0.95
                ? SdCardState.lowSpace
                : SdCardState.ok)
          : SdCardState.notMounted,
      isAvailable: mounted,
      isDemo: false,
    );
  }

  static const empty = SdCardInfo(
    totalBytes: 0,
    usedBytes: 0,
    recordingCount: 0,
    state: SdCardState.unknown,
    isAvailable: false,
  );
}
