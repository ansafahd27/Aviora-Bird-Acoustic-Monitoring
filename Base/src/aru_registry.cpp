#include "aru_registry.h"
#include <ArduinoJson.h>
#include <SD.h>
#include "config.h"

namespace Aviora {

static const char* kRegistryFile = "/registry.json";
static const char* kPendingCfgFile = "/pending_cfg.json";

bool AruRegistry::loadFromSD() {
  digitalWrite(LORA_SS, HIGH);
  if (SD.exists(kRegistryFile)) {
    File f = SD.open(kRegistryFile, FILE_READ);
    if (f) {
      JsonDocument doc;
      if (deserializeJson(doc, f) == DeserializationError::Ok && doc.is<JsonArray>()) {
        entries_.clear();
        for (JsonObject obj : doc.as<JsonArray>()) {
          AruEntry e;
          e.hardwareUid = obj["hardwareUid"] | "";
          e.deviceId = obj["deviceId"] | "";
          e.loraAddress = obj["loraAddress"] | 0;
          e.networkId = obj["networkId"] | "";
          e.appliedConfigVersion = obj["appliedConfigVersion"] | -1;
          if (e.loraAddress >= LORA_ADDR_ARU_MIN && e.loraAddress <= LORA_ADDR_ARU_MAX) {
            entries_.push_back(e);
          }
        }
      }
      f.close();
    }
  }

  if (SD.exists(kPendingCfgFile)) {
    File f = SD.open(kPendingCfgFile, FILE_READ);
    if (f) {
      JsonDocument doc;
      if (deserializeJson(doc, f) == DeserializationError::Ok && doc.is<JsonArray>()) {
        for (JsonObject obj : doc.as<JsonArray>()) {
          String devId = obj["deviceId"] | "";
          AruEntry* aru = findByDeviceId(devId);
          if (aru) {
            aru->hasPendingCfg = true;
            aru->pendingCmdId = obj["cmdId"] | "";
            aru->pendingCfg.configVersion = obj["cv"] | 0;
            aru->pendingCfg.configId = obj["cid"] | "";
            aru->pendingCfg.recordingDurationSec = obj["rd"] | 10;
            aru->pendingCfg.sampleRateHz = obj["sr"] | 32000;
            aru->pendingCfg.playbackEnabled = obj["pbEn"] | false;
            aru->pendingCfg.playbackDurationSec = obj["pbDur"] | 20;
            aru->pendingCfg.playbackRepetitions = obj["pbRep"] | 1;
            aru->pendingCfg.playbackVolume = obj["pbVol"] | 50;
            aru->pendingCfg.filter.enabled = obj["fEn"] | false;
            aru->pendingCfg.filter.highPassHz = obj["fHp"] | 400;
            aru->pendingCfg.filter.lowPassHz = obj["fLp"] | 800;
            aru->pendingCfg.filter.gainMultiplier = obj["fGain"] | 1;
            aru->cfgSentCount = (uint8_t)(obj["sentCount"] | 0);
            for (int n = 1; n <= 3; n++) {
              String p = "d" + String(n);
              DutyWindow *d = (n == 1) ? &aru->pendingCfg.d1 : ((n == 2) ? &aru->pendingCfg.d2 : &aru->pendingCfg.d3);
              d->enabled = obj[p + "En"] | false;
              d->startHour = obj[p + "Sh"] | 0;
              d->startMinute = obj[p + "Sm"] | 0;
              d->endHour = obj[p + "Eh"] | 0;
              d->endMinute = obj[p + "Em"] | 0;
            }
          }
        }
      }
      f.close();
    }
  }
  digitalWrite(SD_CS, HIGH);
  return true;
}

bool AruRegistry::saveRegistryToSD() const {
  digitalWrite(LORA_SS, HIGH);
  const char* tmp = "/registry.tmp";
  SD.remove(tmp);
  File f = SD.open(tmp, FILE_WRITE);
  if (!f) {
    digitalWrite(SD_CS, HIGH);
    return false;
  }
  JsonDocument doc;
  JsonArray arr = doc.to<JsonArray>();
  for (const auto &e : entries_) {
    JsonObject obj = arr.add<JsonObject>();
    obj["hardwareUid"] = e.hardwareUid;
    obj["deviceId"] = e.deviceId;
    obj["loraAddress"] = e.loraAddress;
    obj["networkId"] = e.networkId;
    obj["appliedConfigVersion"] = e.appliedConfigVersion;
  }
  serializeJson(doc, f);
  f.flush();
  f.close();
  SD.remove(kRegistryFile);
  SD.rename(tmp, kRegistryFile);
  digitalWrite(SD_CS, HIGH);
  return true;
}

bool AruRegistry::savePendingConfigsToSD() const {
  digitalWrite(LORA_SS, HIGH);
  const char* tmp = "/pending_cfg.tmp";
  SD.remove(tmp);
  File f = SD.open(tmp, FILE_WRITE);
  if (!f) {
    digitalWrite(SD_CS, HIGH);
    return false;
  }
  JsonDocument doc;
  JsonArray arr = doc.to<JsonArray>();
  for (const auto &e : entries_) {
    if (!e.hasPendingCfg) continue;
    JsonObject obj = arr.add<JsonObject>();
    obj["deviceId"] = e.deviceId;
    obj["cmdId"] = e.pendingCmdId;
    obj["cv"] = e.pendingCfg.configVersion;
    obj["cid"] = e.pendingCfg.configId;
    obj["rd"] = e.pendingCfg.recordingDurationSec;
    obj["sr"] = e.pendingCfg.sampleRateHz;
    obj["pbEn"] = e.pendingCfg.playbackEnabled;
    obj["pbDur"] = e.pendingCfg.playbackDurationSec;
    obj["pbRep"] = e.pendingCfg.playbackRepetitions;
    obj["pbVol"] = e.pendingCfg.playbackVolume;
    obj["fEn"] = e.pendingCfg.filter.enabled;
    obj["fHp"] = e.pendingCfg.filter.highPassHz;
    obj["fLp"] = e.pendingCfg.filter.lowPassHz;
    obj["fGain"] = e.pendingCfg.filter.gainMultiplier;
    obj["sentCount"] = e.cfgSentCount;
    obj["d1En"] = e.pendingCfg.d1.enabled; obj["d1Sh"] = e.pendingCfg.d1.startHour; obj["d1Sm"] = e.pendingCfg.d1.startMinute; obj["d1Eh"] = e.pendingCfg.d1.endHour; obj["d1Em"] = e.pendingCfg.d1.endMinute;
    obj["d2En"] = e.pendingCfg.d2.enabled; obj["d2Sh"] = e.pendingCfg.d2.startHour; obj["d2Sm"] = e.pendingCfg.d2.startMinute; obj["d2Eh"] = e.pendingCfg.d2.endHour; obj["d2Em"] = e.pendingCfg.d2.endMinute;
    obj["d3En"] = e.pendingCfg.d3.enabled; obj["d3Sh"] = e.pendingCfg.d3.startHour; obj["d3Sm"] = e.pendingCfg.d3.startMinute; obj["d3Eh"] = e.pendingCfg.d3.endHour; obj["d3Em"] = e.pendingCfg.d3.endMinute;
  }
  serializeJson(doc, f);
  f.flush();
  f.close();
  SD.remove(kPendingCfgFile);
  SD.rename(tmp, kPendingCfgFile);
  digitalWrite(SD_CS, HIGH);
  return true;
}

void AruRegistry::clear() {
  entries_.clear();
}

void AruRegistry::upsertAru(const String &hardwareUid, const String &deviceId, uint16_t loraAddress, const String &networkId) {
  if (loraAddress < LORA_ADDR_ARU_MIN || loraAddress > LORA_ADDR_ARU_MAX) return;
  for (auto &e : entries_) {
    if (e.loraAddress == loraAddress || (!deviceId.isEmpty() && e.deviceId == deviceId)) {
      e.hardwareUid = hardwareUid;
      e.deviceId = deviceId;
      e.loraAddress = loraAddress;
      e.networkId = networkId;
      return;
    }
  }
  AruEntry e;
  e.hardwareUid = hardwareUid;
  e.deviceId = deviceId;
  e.loraAddress = loraAddress;
  e.networkId = networkId;
  entries_.push_back(e);
}

AruEntry* AruRegistry::findByLoraAddress(uint16_t loraAddress) {
  for (auto &e : entries_) {
    if (e.loraAddress == loraAddress) return &e;
  }
  return nullptr;
}

AruEntry* AruRegistry::findByDeviceId(const String &deviceId) {
  for (auto &e : entries_) {
    if (e.deviceId == deviceId) return &e;
  }
  return nullptr;
}

bool AruRegistry::isAuthorizedSource(uint16_t srcAddr, const String &baseNetworkId) const {
  if (srcAddr < LORA_ADDR_ARU_MIN || srcAddr > LORA_ADDR_ARU_MAX) return false;
  for (const auto &e : entries_) {
    if (e.loraAddress == srcAddr) {
      if (!baseNetworkId.isEmpty() && !e.networkId.isEmpty() && e.networkId != baseNetworkId) {
        return false;
      }
      return true;
    }
  }
  return false;
}

bool AruRegistry::isDuplicatePacket(AruEntry &aru, uint32_t seq) {
  if (aru.hasLastSeq && aru.lastSeq == seq) {
    return true;
  }
  aru.hasLastSeq = true;
  aru.lastSeq = seq;
  return false;
}

bool AruRegistry::setPendingConfig(const String &deviceId, const String &cmdId, const AruConfigPayload &cfg) {
  AruEntry* aru = findByDeviceId(deviceId);
  if (!aru) return false;
  if (aru->hasPendingCfg && aru->pendingCmdId == cmdId) return true;
  aru->hasPendingCfg = true;
  aru->pendingCmdId = cmdId;
  aru->pendingCfg = cfg;
  aru->cfgSentCount = 0;
  aru->lastCfgSentMs = 0;
  return true;
}

bool AruRegistry::clearPendingConfig(const String &deviceId) {
  AruEntry* aru = findByDeviceId(deviceId);
  if (!aru) return false;
  aru->hasPendingCfg = false;
  aru->pendingCmdId = "";
  aru->cfgSentCount = 0;
  aru->lastCfgSentMs = 0;
  return true;
}

}  // namespace Aviora
