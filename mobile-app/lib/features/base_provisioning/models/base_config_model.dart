import 'dart:convert';

import '../../../core/config/app_config.dart';

/// Configuration payload sent to ESP32 Base Station over local HTTP API:
/// `POST http://192.168.4.1/api/provision`
class BaseConfigModel {
  const BaseConfigModel({
    required this.baseId,
    required this.organizationId,
    required this.baseName,
    required this.wifiSSID,
    required this.wifiPassword,
    required this.provisioningAuthorization,
    required this.deviceUid,
    required this.deviceCredential,
    required this.syncWord,
    required this.radioSettings,
    this.backendUrl = AppConfig.apiBaseUrl,
    this.hardwareUid,
    this.loraAddress,
    this.reservationId,
    this.networkId = 'default',
    this.latitude,
    this.longitude,
    this.locationName,
  });

  final String baseId;
  final String organizationId;
  final String baseName;
  final String wifiSSID;
  final String wifiPassword;
  final String provisioningAuthorization;
  final String deviceUid;
  final String deviceCredential;
  final int syncWord;
  final Map<String, dynamic> radioSettings;
  final String backendUrl;
  final String? hardwareUid;
  final int? loraAddress;
  final String? reservationId;
  final String networkId;
  final double? latitude;
  final double? longitude;
  final String? locationName;

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'baseId': baseId.trim().toUpperCase(),
      'organizationId': organizationId.trim(),
      'orgId': organizationId.trim(),
      'baseName': baseName.trim(),
      'backendUrl': backendUrl,
      'wifiSSID': wifiSSID.trim(),
      'wifiPassword': wifiPassword,
      'networkId': networkId,
      'syncWord': syncWord,
      'provisioningAuthorization': provisioningAuthorization,
      'deviceUid': deviceUid,
      'deviceCredential': deviceCredential,
      'networkConfig': radioSettings,
      if (hardwareUid != null && hardwareUid!.isNotEmpty)
        'hardwareUid': hardwareUid!.trim(),
      if (loraAddress != null) 'loraAddress': loraAddress,
      if (reservationId != null && reservationId!.isNotEmpty)
        'reservationId': reservationId,
    };

    if (latitude != null || longitude != null || locationName != null) {
      map['location'] = <String, dynamic>{
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        if (locationName != null && locationName!.isNotEmpty)
          'name': locationName!.trim(),
      };
    }

    return map;
  }

  String toJsonString() => jsonEncode(toJson());

  factory BaseConfigModel.fromJson(Map<String, dynamic> json) {
    double? lat;
    double? lng;
    String? locName;
    final networkConfig = json['networkConfig'] is Map
        ? Map<String, dynamic>.from(json['networkConfig'] as Map)
        : <String, dynamic>{};

    if (json['location'] is Map) {
      final loc = json['location'] as Map;
      lat = loc['latitude'] != null
          ? (loc['latitude'] as num).toDouble()
          : null;
      lng = loc['longitude'] != null
          ? (loc['longitude'] as num).toDouble()
          : null;
      locName = loc['name']?.toString();
    }

    return BaseConfigModel(
      baseId: (json['baseId'] ?? '').toString(),
      organizationId: (json['organizationId'] ?? '').toString(),
      baseName: (json['baseName'] ?? '').toString(),
      wifiSSID: (json['wifiSSID'] ?? '').toString(),
      wifiPassword: (json['wifiPassword'] ?? '').toString(),
      hardwareUid: json['hardwareUid']?.toString(),
      loraAddress: (json['loraAddress'] as num?)?.toInt(),
      reservationId: json['reservationId']?.toString(),
      latitude: lat,
      longitude: lng,
      locationName: locName,
      provisioningAuthorization: (json['provisioningAuthorization'] ?? '')
          .toString(),
      deviceUid: (json['deviceUid'] ?? '').toString(),
      deviceCredential: (json['deviceCredential'] ?? '').toString(),
      syncWord:
          (json['syncWord'] as num?)?.toInt() ??
          (networkConfig['syncWord'] as num?)?.toInt() ??
          0,
      radioSettings: networkConfig,
      networkId: (json['networkId'] ?? '').toString(),
      backendUrl: (json['backendUrl'] ?? AppConfig.apiBaseUrl).toString(),
    );
  }
}
