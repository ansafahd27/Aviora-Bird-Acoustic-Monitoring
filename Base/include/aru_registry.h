#pragma once

#include <Arduino.h>
#include <vector>
#include "lora_protocol.h"

namespace Aviora {

struct AruEntry {
  String hardwareUid;
  String deviceId;
  uint16_t loraAddress = 0;
  String networkId;

  // Runtime state
  bool hasLastSeq = false;
  uint32_t lastSeq = 0;
  int appliedConfigVersion = -1;
  uint64_t lastSeenEpochMs = 0;

  // Per-ARU pending configuration
  bool hasPendingCfg = false;
  String pendingCmdId;
  AruConfigPayload pendingCfg;
  uint8_t cfgSentCount = 0;
  unsigned long lastCfgSentMs = 0;
};

class AruRegistry {
public:
  // Load cached registry and pending configs from SD
  bool loadFromSD();
  bool saveRegistryToSD() const;
  bool savePendingConfigsToSD() const;

  // Replace/update registry from Firebase
  void clear();
  void upsertAru(const String &hardwareUid, const String &deviceId, uint16_t loraAddress, const String &networkId);

  // Lookup
  AruEntry* findByLoraAddress(uint16_t loraAddress);
  AruEntry* findByDeviceId(const String &deviceId);
  const std::vector<AruEntry>& entries() const { return entries_; }

  // Validation & deduplication
  bool isAuthorizedSource(uint16_t srcAddr, const String &baseNetworkId) const;
  bool isDuplicatePacket(AruEntry &aru, uint32_t seq);

  // Pending configuration management
  bool setPendingConfig(const String &deviceId, const String &cmdId, const AruConfigPayload &cfg);
  bool clearPendingConfig(const String &deviceId);

private:
  std::vector<AruEntry> entries_;
};

}  // namespace Aviora
