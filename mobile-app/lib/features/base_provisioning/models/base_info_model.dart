/// Model representing the response from Base Station:
/// `GET http://192.168.4.1/api/info` and `GET http://192.168.4.1/api/status`
class BaseInfoModel {
  const BaseInfoModel({
    required this.baseId,
    this.deviceName = 'Aviora Base',
    this.firmwareVersion = '1.0.0',
    this.provisioningState = 'UNPROVISIONED',
    this.networkMode = 'AP',
    this.wifiConnected = false,
    this.firebaseAuthenticated = false,
    this.registered = false,
    this.hardwareStatus,
    this.errorMessage,
    this.rawResponse,
  });

  final String baseId;
  final String deviceName;
  final String firmwareVersion;
  final String provisioningState;
  final String networkMode;
  final bool wifiConnected;
  final bool firebaseAuthenticated;
  final bool registered;
  final String? hardwareStatus;
  final String? errorMessage;
  final Map<String, dynamic>? rawResponse;

  String get deviceUid {
    for (final value in [
      rawResponse?['deviceUid'],
      rawResponse?['hardwareUid'],
      baseId,
    ]) {
      final uid = value?.toString().trim() ?? '';
      if (uid.isNotEmpty) return uid;
    }
    return '';
  }

  bool get isProvisioned =>
      rawResponse?['provisioned'] == true ||
      provisioningState.toUpperCase() == 'PROVISIONED' ||
      registered;

  bool get isErrorState => provisioningState.toUpperCase().contains('ERROR');

  factory BaseInfoModel.fromJson(Map<String, dynamic> json) {
    return BaseInfoModel(
      baseId:
          (json['baseId'] ??
                  json['id'] ??
                  json['deviceUid'] ??
                  json['hardwareUid'] ??
                  '')
              .toString()
              .trim()
              .toUpperCase(),
      deviceName: (json['deviceName'] ?? json['name'] ?? 'Aviora Base')
          .toString(),
      firmwareVersion: (json['firmwareVersion'] ?? json['version'] ?? '1.0.0')
          .toString(),
      provisioningState:
          (json['provisioningState'] ?? json['state'] ?? 'UNPROVISIONED')
              .toString(),
      networkMode: (json['networkMode'] ?? json['mode'] ?? 'AP').toString(),
      wifiConnected: json['wifiConnected'] == true,
      firebaseAuthenticated: json['firebaseAuthenticated'] == true,
      registered: json['registered'] == true,
      hardwareStatus: json['hardwareStatus']?.toString(),
      errorMessage: (json['error'] ?? json['errorMessage'] ?? json['message'])
          ?.toString(),
      rawResponse: json,
    );
  }

  BaseInfoModel copyWith({
    String? baseId,
    String? deviceName,
    String? firmwareVersion,
    String? provisioningState,
    String? networkMode,
    bool? wifiConnected,
    bool? firebaseAuthenticated,
    bool? registered,
    String? hardwareStatus,
    String? errorMessage,
    Map<String, dynamic>? rawResponse,
  }) {
    return BaseInfoModel(
      baseId: baseId ?? this.baseId,
      deviceName: deviceName ?? this.deviceName,
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      provisioningState: provisioningState ?? this.provisioningState,
      networkMode: networkMode ?? this.networkMode,
      wifiConnected: wifiConnected ?? this.wifiConnected,
      firebaseAuthenticated:
          firebaseAuthenticated ?? this.firebaseAuthenticated,
      registered: registered ?? this.registered,
      hardwareStatus: hardwareStatus ?? this.hardwareStatus,
      errorMessage: errorMessage ?? this.errorMessage,
      rawResponse: rawResponse ?? this.rawResponse,
    );
  }
}
