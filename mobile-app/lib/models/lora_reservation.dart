enum LoraReservationStatus {
  reserved,
  bound,
  provisioned,
  failedRetryable,
  released;

  String get wireValue => switch (this) {
    LoraReservationStatus.reserved => 'RESERVED',
    LoraReservationStatus.bound => 'BOUND',
    LoraReservationStatus.provisioned => 'PROVISIONED',
    LoraReservationStatus.failedRetryable => 'FAILED_RETRYABLE',
    LoraReservationStatus.released => 'RELEASED',
  };

  static LoraReservationStatus fromWire(String? value) {
    return switch ((value ?? '').toUpperCase()) {
      'BOUND' => LoraReservationStatus.bound,
      'PROVISIONED' => LoraReservationStatus.provisioned,
      'FAILED_RETRYABLE' => LoraReservationStatus.failedRetryable,
      'RELEASED' => LoraReservationStatus.released,
      _ => LoraReservationStatus.reserved,
    };
  }
}

class LoraReservation {
  const LoraReservation({
    required this.reservationId,
    required this.requestId,
    required this.organizationId,
    required this.networkId,
    required this.deviceType,
    required this.loraAddress,
    required this.status,
    required this.createdAt,
    this.hardwareUid,
    this.deviceId,
  });

  final String reservationId;
  final String requestId;
  final String organizationId;
  final String networkId;
  final String deviceType; // 'BASE' or 'ARU'
  final int loraAddress;
  final LoraReservationStatus status;
  final int createdAt;
  final String? hardwareUid;
  final String? deviceId;

  bool get isBase => deviceType.toUpperCase() == 'BASE';

  LoraReservation copyWith({
    LoraReservationStatus? status,
    String? hardwareUid,
    String? deviceId,
  }) {
    return LoraReservation(
      reservationId: reservationId,
      requestId: requestId,
      organizationId: organizationId,
      networkId: networkId,
      deviceType: deviceType,
      loraAddress: loraAddress,
      status: status ?? this.status,
      createdAt: createdAt,
      hardwareUid: hardwareUid ?? this.hardwareUid,
      deviceId: deviceId ?? this.deviceId,
    );
  }

  Map<String, dynamic> toJson() => {
    'reservationId': reservationId,
    'requestId': requestId,
    'organizationId': organizationId,
    'networkId': networkId,
    'deviceType': deviceType,
    'loraAddress': loraAddress,
    'status': status.wireValue,
    'createdAt': createdAt,
    if (hardwareUid != null) 'hardwareUid': hardwareUid,
    if (deviceId != null) 'deviceId': deviceId,
  };

  factory LoraReservation.fromJson(Map<String, dynamic> json) {
    return LoraReservation(
      reservationId: (json['reservationId'] ?? '').toString(),
      requestId: (json['requestId'] ?? '').toString(),
      organizationId: (json['organizationId'] ?? '').toString(),
      networkId: (json['networkId'] ?? 'default').toString(),
      deviceType: (json['deviceType'] ?? 'ARU').toString().toUpperCase(),
      loraAddress: (json['loraAddress'] as num?)?.toInt() ?? 0,
      status: LoraReservationStatus.fromWire(json['status']?.toString()),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      hardwareUid: json['hardwareUid']?.toString(),
      deviceId: json['deviceId']?.toString(),
    );
  }
}
