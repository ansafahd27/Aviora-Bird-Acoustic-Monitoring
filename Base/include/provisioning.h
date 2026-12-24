#pragma once

#include <Arduino.h>

namespace Aviora {

enum class ProvisioningState {
  Unprovisioned,
  ApProvisioning,
  ConfigSaved,
  WifiConnecting,
  WifiConnected,
  FirebaseAuthentication,
  DeviceEnrollment,
  Registering,
  Provisioned,
  WifiError,
  FirebaseError,
  RegistrationError
};

struct SavedConfig {
  String hardwareUid;
  String baseId;
  String organizationId;
  String networkId;
  uint32_t loraNetworkId = 0;
  uint8_t syncWord = 0x31;
  String deviceCredential;
  String authBackendUrl;
  String baseName;
  uint16_t loraAddress;
  String wifiSsid;
  String wifiPassword;
  String firebaseDatabaseUrl;
  String firebaseApiKey;
  String locationName;
  float latitude;
  float longitude;
  String firmwareVersion;
  bool isConfigured;
};

void beginProvisioning();
void handleProvisioning();
ProvisioningState getProvisioningState();
void setProvisioningState(ProvisioningState newState);
const char* provisioningStateToString(ProvisioningState state);
bool loadSavedConfig(SavedConfig &cfg);
bool saveLoraAddressToNvs(uint16_t loraAddress);
bool saveNetworkConfigToNvs(uint32_t loraNetworkId, uint8_t syncWord);
void clearProvisioningNvs();
void resetProvisioning();

}  // namespace Aviora


