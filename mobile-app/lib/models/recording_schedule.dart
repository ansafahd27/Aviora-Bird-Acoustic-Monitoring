class RecordingSchedule {
  const RecordingSchedule({
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
    required this.enabled,
  });

  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
  final bool enabled;

  String get formatted =>
      '${_pad(startHour)}:${_pad(startMinute)} – ${_pad(endHour)}:${_pad(endMinute)}';

  static String _pad(int value) => value.toString().padLeft(2, '0');

  Map<String, dynamic> toJson() => {
        'startHour': startHour,
        'startMinute': startMinute,
        'endHour': endHour,
        'endMinute': endMinute,
        'enabled': enabled,
      };

  factory RecordingSchedule.fromJson(Map<String, dynamic> json) {
    return RecordingSchedule(
      startHour: json['startHour'] as int? ?? 5,
      startMinute: json['startMinute'] as int? ?? 0,
      endHour: json['endHour'] as int? ?? 10,
      endMinute: json['endMinute'] as int? ?? 0,
      enabled: json['enabled'] as bool? ?? true,
    );
  }

  static const defaultSchedule = RecordingSchedule(
    startHour: 5,
    startMinute: 0,
    endHour: 10,
    endMinute: 0,
    enabled: true,
  );
}
