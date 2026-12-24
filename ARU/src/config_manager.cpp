#include "config_manager.h"
#include "config.h"
#include "utils.h"
#include "identity_manager.h"
#include <Preferences.h>
#include <ArduinoJson.h>

static Preferences sPrefs;
static DeviceConfig sCurrentConfig;

// Default BLE advertisement name when no researcher display name is configured.
static const char *DEFAULT_BLE_NAME_PREFIX = "Aviora_ARU";

// ---------------- DEVICE IDENTIFICATION ----------------
String getPermanentDeviceId() {
  String id = IdentityManager::getAssignedAruId();
  if (id.length() > 0) {
    return id;
  }
  return String(ARU_ID);
}

bool setPermanentDeviceId(const String &newId) {
  return IdentityManager::setIdentity(IdentityManager::getHardwareUid(),
                                      IdentityManager::getOrganizationId().length() > 0 ? IdentityManager::getOrganizationId() : "ORG001",
                                      newId,
                                      IdentityManager::getAssignedBaseId().length() > 0 ? IdentityManager::getAssignedBaseId() : "BASE001");
}

String getBleDeviceName() {
  String displayName = IdentityManager::getDisplayName();
  if (displayName.length() > 0) return displayName;
  return String(DEFAULT_BLE_NAME_PREFIX);
}

bool setBleDeviceName(const String &newName) {
  return IdentityManager::setDisplayName(newName);
}

// ---------------- DEFAULT CONFIGURATION BUILDER ----------------
static void buildDefaultConfig(DeviceConfig &cfg) {
  cfg.version = 1;
  cfg.enabled = true;
  cfg.recordingDurationSec = 10;
  cfg.sampleRateHz = AUDIO_SAMPLE_RATE;
  cfg.playbackEnabled = true;
  cfg.playbackDurationSec = 10;
  cfg.playbackRepetitions = 2;
  cfg.playbackVolume = 100;
  strncpy(cfg.playbackFile, "/call/owl_call.wav", sizeof(cfg.playbackFile) - 1);
  cfg.playbackFile[sizeof(cfg.playbackFile) - 1] = '\0';

  // Duty windows are supplied by the organization during BLE provisioning.
  cfg.duty1 = {false, 0, 0, 0, 0};
  cfg.duty2 = {false, 0, 0, 0, 0};
  cfg.duty3 = {false, 0, 0, 0, 0};
  cfg.filterEnabled = false;
  cfg.filterHighPassHz = 0;
  cfg.filterLowPassHz = 0;
  cfg.filterGain = 1;
}

// ---------------- VALIDATION ----------------
static inline bool validTime(int hour, int minute) {
  return (hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59);
}

static bool validateDuty(const DutyWindow &duty, const char *label, String *outReason) {
  if (!duty.enabled) return true;
  if (!validTime(duty.startHour, duty.startMinute)) {
    if (outReason) *outReason = String(label) + " start time invalid";
    return false;
  }
  if (!validTime(duty.endHour, duty.endMinute)) {
    if (outReason) *outReason = String(label) + " end time invalid";
    return false;
  }
  return true;
}

static bool isSupportedSampleRate(uint32_t sampleRate) {
  return sampleRate == 16000 || sampleRate == 32000 ||
         sampleRate == 44100 || sampleRate == 48000;
}

bool validateConfiguration(const DeviceConfig &candidate, String *outReason) {
  if (candidate.recordingDurationSec < 1 || candidate.recordingDurationSec > 3600) {
    if (outReason) *outReason = "RECORD_SEC out of range [1-3600]";
    return false;
  }
  if (!isSupportedSampleRate(candidate.sampleRateHz)) {
    if (outReason) *outReason = "SAMPLE_RATE must be 16000, 32000, 44100, or 48000";
    return false;
  }
  if (candidate.filterGain != 1 && candidate.filterGain != 2 && candidate.filterGain != 4) {
    if (outReason) *outReason = "FILTER_GAIN must be 1, 2, or 4";
    return false;
  }
  const bool hasFilterCutoff = candidate.filterHighPassHz != 0 || candidate.filterLowPassHz != 0;
  if (hasFilterCutoff && !(candidate.filterHighPassHz > 0 &&
      candidate.filterHighPassHz < candidate.filterLowPassHz &&
      candidate.filterLowPassHz < candidate.sampleRateHz / 2)) {
    if (outReason) *outReason = "Filter cutoffs require 0 < HPF < LPF < sampleRate/2";
    return false;
  }
  if (candidate.playbackDurationSec > 3600) {
    if (outReason) *outReason = "PLAY_SEC out of range [0-3600]";
    return false;
  }
  if (candidate.playbackRepetitions > 10) {
    if (outReason) *outReason = "PLAY_REP out of range [0-10]";
    return false;
  }
  if (candidate.playbackVolume > 100) {
    if (outReason) *outReason = "PLAY_VOL out of range [0-100]";
    return false;
  }
  if (strlen(candidate.playbackFile) > 0 && candidate.playbackFile[0] != '/') {
    if (outReason) *outReason = "PLAY_FILE must start with /";
    return false;
  }

  if (!validateDuty(candidate.duty1, "D1", outReason)) return false;
  if (!validateDuty(candidate.duty2, "D2", outReason)) return false;
  if (!validateDuty(candidate.duty3, "D3", outReason)) return false;

  return true;
}

// ---------------- NVS PERSISTENCE ----------------
bool saveConfigurationToNVS() {
  if (!sPrefs.begin("config", false)) return false;
  bool ok = true;
  ok &= sPrefs.putUInt("version", sCurrentConfig.version) > 0;
  ok &= sPrefs.putBool("enabled", sCurrentConfig.enabled) > 0;
  ok &= sPrefs.putUInt("recordSec", sCurrentConfig.recordingDurationSec) > 0;
  ok &= sPrefs.putUInt("sampleRate", sCurrentConfig.sampleRateHz) > 0;
  ok &= sPrefs.putBool("playEn", sCurrentConfig.playbackEnabled) > 0;
  ok &= sPrefs.putUInt("playSec", sCurrentConfig.playbackDurationSec) > 0;
  ok &= sPrefs.putUInt("playRep", sCurrentConfig.playbackRepetitions) > 0;
  ok &= sPrefs.putUInt("playVol", sCurrentConfig.playbackVolume) > 0;
  ok &= sPrefs.putString("playFile", sCurrentConfig.playbackFile) > 0;
  ok &= sPrefs.putBool("filterEn", sCurrentConfig.filterEnabled) > 0;
  ok &= sPrefs.putUShort("filterHP", sCurrentConfig.filterHighPassHz) > 0;
  ok &= sPrefs.putUShort("filterLP", sCurrentConfig.filterLowPassHz) > 0;
  ok &= sPrefs.putUChar("filterGain", sCurrentConfig.filterGain) > 0;

  ok &= sPrefs.putBool("d1en", sCurrentConfig.duty1.enabled) > 0;
  ok &= sPrefs.putUChar("d1sh", sCurrentConfig.duty1.startHour) > 0;
  ok &= sPrefs.putUChar("d1sm", sCurrentConfig.duty1.startMinute) > 0;
  ok &= sPrefs.putUChar("d1eh", sCurrentConfig.duty1.endHour) > 0;
  ok &= sPrefs.putUChar("d1em", sCurrentConfig.duty1.endMinute) > 0;

  ok &= sPrefs.putBool("d2en", sCurrentConfig.duty2.enabled) > 0;
  ok &= sPrefs.putUChar("d2sh", sCurrentConfig.duty2.startHour) > 0;
  ok &= sPrefs.putUChar("d2sm", sCurrentConfig.duty2.startMinute) > 0;
  ok &= sPrefs.putUChar("d2eh", sCurrentConfig.duty2.endHour) > 0;
  ok &= sPrefs.putUChar("d2em", sCurrentConfig.duty2.endMinute) > 0;

  ok &= sPrefs.putBool("d3en", sCurrentConfig.duty3.enabled) > 0;
  ok &= sPrefs.putUChar("d3sh", sCurrentConfig.duty3.startHour) > 0;
  ok &= sPrefs.putUChar("d3sm", sCurrentConfig.duty3.startMinute) > 0;
  ok &= sPrefs.putUChar("d3eh", sCurrentConfig.duty3.endHour) > 0;
  ok &= sPrefs.putUChar("d3em", sCurrentConfig.duty3.endMinute) > 0;
  sPrefs.end();

  Serial0.printf("[NVS] Configuration %s. Version: %lu\n", ok ? "persisted" : "write FAILED", (unsigned long)sCurrentConfig.version);
  return ok;
}

void configInit() {
  buildDefaultConfig(sCurrentConfig);

  sPrefs.begin("config", true);
  uint32_t nvsVersion = sPrefs.getUInt("version", 0);

  if (nvsVersion > 0) {
    DeviceConfig loaded = sCurrentConfig;
    bool migrated = false;
    loaded.version = nvsVersion;
    loaded.enabled = sPrefs.getBool("enabled", loaded.enabled);
    loaded.recordingDurationSec = sPrefs.getUInt("recordSec", loaded.recordingDurationSec);
    loaded.sampleRateHz = sPrefs.getUInt("sampleRate", AUDIO_SAMPLE_RATE);
    loaded.playbackEnabled = sPrefs.getBool("playEn", loaded.playbackEnabled);
    loaded.playbackDurationSec = sPrefs.getUInt("playSec", loaded.playbackDurationSec);
    loaded.playbackRepetitions = sPrefs.getUInt("playRep", loaded.playbackRepetitions);
    loaded.playbackVolume = sPrefs.getUInt("playVol", loaded.playbackVolume);
    loaded.filterEnabled = sPrefs.getBool("filterEn", loaded.filterEnabled);
    loaded.filterHighPassHz = sPrefs.getUShort("filterHP", loaded.filterHighPassHz);
    loaded.filterLowPassHz = sPrefs.getUShort("filterLP", loaded.filterLowPassHz);
    loaded.filterGain = sPrefs.getUChar("filterGain", loaded.filterGain);

    String f = sPrefs.getString("playFile", loaded.playbackFile);
    if (!f.startsWith("/") || f == "/owl_call.wav") f = "/call/owl_call.wav";
    strncpy(loaded.playbackFile, f.c_str(), sizeof(loaded.playbackFile) - 1);
    loaded.playbackFile[sizeof(loaded.playbackFile) - 1] = '\0';

    loaded.duty1.enabled = sPrefs.getBool("d1en", loaded.duty1.enabled);
    loaded.duty1.startHour = sPrefs.getUChar("d1sh", loaded.duty1.startHour);
    loaded.duty1.startMinute = sPrefs.getUChar("d1sm", loaded.duty1.startMinute);
    loaded.duty1.endHour = sPrefs.getUChar("d1eh", loaded.duty1.endHour);
    loaded.duty1.endMinute = sPrefs.getUChar("d1em", loaded.duty1.endMinute);

    loaded.duty2.enabled = sPrefs.getBool("d2en", loaded.duty2.enabled);
    loaded.duty2.startHour = sPrefs.getUChar("d2sh", loaded.duty2.startHour);
    loaded.duty2.startMinute = sPrefs.getUChar("d2sm", loaded.duty2.startMinute);
    loaded.duty2.endHour = sPrefs.getUChar("d2eh", loaded.duty2.endHour);
    loaded.duty2.endMinute = sPrefs.getUChar("d2em", loaded.duty2.endMinute);

    loaded.duty3.enabled = sPrefs.getBool("d3en", loaded.duty3.enabled);
    loaded.duty3.startHour = sPrefs.getUChar("d3sh", loaded.duty3.startHour);
    loaded.duty3.startMinute = sPrefs.getUChar("d3sm", loaded.duty3.startMinute);
    loaded.duty3.endHour = sPrefs.getUChar("d3eh", loaded.duty3.endHour);
    loaded.duty3.endMinute = sPrefs.getUChar("d3em", loaded.duty3.endMinute);

    // Old firmware wrote demonstration schedules as defaults. They are not
    // organization provisioning, so remove only those exact untouched values.
    if (loaded.duty1.enabled && loaded.duty1.startHour == 13 && loaded.duty1.startMinute == 0 && loaded.duty1.endHour == 20 && loaded.duty1.endMinute == 0 &&
        loaded.duty2.enabled && loaded.duty2.startHour == 3 && loaded.duty2.startMinute == 0 && loaded.duty2.endHour == 5 && loaded.duty2.endMinute == 0 &&
        loaded.duty3.enabled && loaded.duty3.startHour == 8 && loaded.duty3.startMinute == 0 && loaded.duty3.endHour == 10 && loaded.duty3.endMinute == 0) {
      loaded.duty1.enabled = loaded.duty2.enabled = loaded.duty3.enabled = false;
      migrated = true;
    }

    sPrefs.end();

    if (!isSupportedSampleRate(loaded.sampleRateHz)) {
      loaded.sampleRateHz = AUDIO_SAMPLE_RATE;
      migrated = true;
    }
    // 400/800 Hz were legacy defaults, not explicit filter configuration.
    if (!loaded.filterEnabled && loaded.filterHighPassHz == 400 && loaded.filterLowPassHz == 800) {
      loaded.filterHighPassHz = 0;
      loaded.filterLowPassHz = 0;
      migrated = true;
    }
    if (loaded.filterEnabled && loaded.filterHighPassHz == 0 && loaded.filterLowPassHz == 0) {
      loaded.filterEnabled = false;
      migrated = true;
    }
    if ((loaded.filterHighPassHz != 0 || loaded.filterLowPassHz != 0) &&
        !(loaded.filterHighPassHz > 0 && loaded.filterHighPassHz < loaded.filterLowPassHz &&
          loaded.filterLowPassHz < loaded.sampleRateHz / 2)) {
      loaded.filterEnabled = false;
      loaded.filterHighPassHz = 0;
      loaded.filterLowPassHz = 0;
      migrated = true;
    }

    String reason;
    if (validateConfiguration(loaded, &reason)) {
      sCurrentConfig = loaded;
      if (migrated) (void)saveConfigurationToNVS();
    } else {
      Serial0.printf("[NVS] WARNING: Stored configuration failed validation (%s). Resetting to defaults.\n", reason.c_str());
      (void)saveConfigurationToNVS();
    }
  } else {
    sPrefs.end();
    Serial0.println("[NVS] First boot / NVS empty. Provisioning default configuration.");
    (void)saveConfigurationToNVS();
  }
}

const DeviceConfig& getActiveConfig() {
  return sCurrentConfig;
}

bool applyFullConfiguration(const DeviceConfig &newConfig, String *outReason) {
  if (!validateConfiguration(newConfig, outReason)) {
    return false;
  }
  DeviceConfig previous = sCurrentConfig;
  sCurrentConfig = newConfig;
  if (!saveConfigurationToNVS()) {
    sCurrentConfig = previous;
    if (outReason) *outReason = "NVS_WRITE_FAILED";
    return false;
  }
  return true;
}

bool setConfigurationParameter(const String &key, const String &value, String *outReason, String *outVal) {
  DeviceConfig candidate = sCurrentConfig;
  String cleanKey = key;
  cleanKey.toUpperCase();
  cleanKey.trim();

  bool recognized = true;

  if (cleanKey == "RECORD_SEC" || cleanKey == "RECORDING_DURATION" || cleanKey == "RECORD_DURATION" || cleanKey == "RECORDING_SEC") {
    candidate.recordingDurationSec = (uint32_t)value.toInt();
  } else if (cleanKey == "SAMPLE_RATE" || cleanKey == "SAMPLERATE" || cleanKey == "SAMPLE_RATE_HZ" || cleanKey == "SAMPLERATEHZ") {
    candidate.sampleRateHz = (uint32_t)value.toInt();
  } else if (cleanKey == "PLAY_ENABLED" || cleanKey == "PLAYBACK_ENABLED" || cleanKey == "PLAY_EN") {
    candidate.playbackEnabled = (value.toInt() != 0 || value.equalsIgnoreCase("true"));
  } else if (cleanKey == "PLAY_SEC" || cleanKey == "PLAYBACK_DURATION" || cleanKey == "PLAY_DURATION" || cleanKey == "PLAYBACK_SEC") {
    candidate.playbackDurationSec = (uint32_t)value.toInt();
  } else if (cleanKey == "PLAY_REP" || cleanKey == "PLAYBACK_REPETITIONS" || cleanKey == "PLAY_REPETITIONS") {
    candidate.playbackRepetitions = (uint8_t)value.toInt();
  } else if (cleanKey == "PLAY_VOL" || cleanKey == "PLAYBACK_VOLUME" || cleanKey == "PLAY_VOLUME") {
    candidate.playbackVolume = (uint8_t)value.toInt();
  } else if (cleanKey == "FILTER_ENABLED" || cleanKey == "FILTER_EN") {
    candidate.filterEnabled = (value.toInt() != 0 || value.equalsIgnoreCase("true"));
    if (candidate.filterEnabled && candidate.filterHighPassHz == 0 && candidate.filterLowPassHz == 0) {
      candidate.filterEnabled = false;
    }
  } else if (cleanKey == "FILTER_HPF" || cleanKey == "FILTER_HIGHPASS_HZ") {
    candidate.filterHighPassHz = (uint16_t)value.toInt();
  } else if (cleanKey == "FILTER_LPF" || cleanKey == "FILTER_LOWPASS_HZ") {
    candidate.filterLowPassHz = (uint16_t)value.toInt();
  } else if (cleanKey == "FILTER_GAIN") {
    candidate.filterGain = (uint8_t)value.toInt();
  } else if (cleanKey == "PLAY_FILE" || cleanKey == "PLAYBACK_FILE") {
    strncpy(candidate.playbackFile, value.c_str(), sizeof(candidate.playbackFile) - 1);
    candidate.playbackFile[sizeof(candidate.playbackFile) - 1] = '\0';
  } else if (cleanKey == "D1" || cleanKey == "D2" || cleanKey == "D3") {
    // Expected comma separated: enabled,startHour,startMin,endHour,endMin
    String sub[5];
    int count = 0;
    int start = 0;
    while (count < 5) {
      int pos = value.indexOf(',', start);
      if (pos < 0) {
        sub[count++] = value.substring(start);
        break;
      }
      sub[count++] = value.substring(start, pos);
      start = pos + 1;
    }
    if (count < 5) {
      if (outReason) *outReason = "Duty format requires: enabled,sh,sm,eh,em";
      return false;
    }
    DutyWindow d;
    d.enabled = (sub[0].toInt() != 0 || sub[0].equalsIgnoreCase("true"));
    d.startHour = (uint8_t)sub[1].toInt();
    d.startMinute = (uint8_t)sub[2].toInt();
    d.endHour = (uint8_t)sub[3].toInt();
    d.endMinute = (uint8_t)sub[4].toInt();

    if (cleanKey == "D1") candidate.duty1 = d;
    else if (cleanKey == "D2") candidate.duty2 = d;
    else if (cleanKey == "D3") candidate.duty3 = d;
  } else {
    recognized = false;
    if (outReason) *outReason = "Unknown parameter: " + cleanKey;
  }

  if (!recognized) return false;

  if (candidate.filterHighPassHz == 0 && candidate.filterLowPassHz == 0) {
    candidate.filterEnabled = false;
  }

  if (!validateConfiguration(candidate, outReason)) {
    return false;
  }

  // Parameter is valid! Commit it, increment version, and save to NVS
  candidate.version++;
  DeviceConfig previous = sCurrentConfig;
  sCurrentConfig = candidate;
  if (!saveConfigurationToNVS()) {
    sCurrentConfig = previous;
    if (outReason) *outReason = "NVS_WRITE_FAILED";
    return false;
  }

  if (outVal) {
    if (cleanKey.startsWith("D")) {
      DutyWindow d = (cleanKey == "D1") ? sCurrentConfig.duty1 : ((cleanKey == "D2") ? sCurrentConfig.duty2 : sCurrentConfig.duty3);
      *outVal = String(d.enabled ? 1 : 0) + "," + String(d.startHour) + "," + String(d.startMinute) + "," + String(d.endHour) + "," + String(d.endMinute);
    } else if (cleanKey.startsWith("RECORD_")) {
      *outVal = String(sCurrentConfig.recordingDurationSec);
    } else if (cleanKey.startsWith("SAMPLE_RATE") || cleanKey.startsWith("SAMPLERATE")) {
      *outVal = String(sCurrentConfig.sampleRateHz);
    } else if (cleanKey.startsWith("PLAY_EN") || cleanKey.startsWith("PLAYBACK_EN")) {
      *outVal = String(sCurrentConfig.playbackEnabled ? 1 : 0);
    } else if (cleanKey.startsWith("PLAY_SEC") || cleanKey.startsWith("PLAYBACK_SEC") || cleanKey.startsWith("PLAY_DUR") || cleanKey.startsWith("PLAYBACK_DUR")) {
      *outVal = String(sCurrentConfig.playbackDurationSec);
    } else if (cleanKey.startsWith("PLAY_REP") || cleanKey.startsWith("PLAYBACK_REP")) {
      *outVal = String(sCurrentConfig.playbackRepetitions);
    } else if (cleanKey.startsWith("PLAY_VOL") || cleanKey.startsWith("PLAYBACK_VOL")) {
      *outVal = String(sCurrentConfig.playbackVolume);
    } else if (cleanKey.startsWith("PLAY_FILE") || cleanKey.startsWith("PLAYBACK_FILE")) {
      *outVal = String(sCurrentConfig.playbackFile);
    } else if (cleanKey == "FILTER_ENABLED" || cleanKey == "FILTER_EN") {
      *outVal = String(sCurrentConfig.filterEnabled ? 1 : 0);
    } else if (cleanKey == "FILTER_HPF" || cleanKey == "FILTER_HIGHPASS_HZ") {
      *outVal = String(sCurrentConfig.filterHighPassHz);
    } else if (cleanKey == "FILTER_LPF" || cleanKey == "FILTER_LOWPASS_HZ") {
      *outVal = String(sCurrentConfig.filterLowPassHz);
    } else if (cleanKey == "FILTER_GAIN") {
      *outVal = String(sCurrentConfig.filterGain);
    }
  }

  Serial0.printf("[CONFIG] Updated parameter '%s' -> New version %lu\n", cleanKey.c_str(), (unsigned long)sCurrentConfig.version);
  return true;
}

String getConfigurationJson() {
  JsonDocument doc;
  doc["cmd"] = "CONFIG";
  doc["id"] = getPermanentDeviceId();
  doc["version"] = sCurrentConfig.version;
  doc["enabled"] = sCurrentConfig.enabled;
  doc["recording_sec"] = sCurrentConfig.recordingDurationSec;
  doc["recordSec"] = sCurrentConfig.recordingDurationSec;
  doc["sampleRateHz"] = sCurrentConfig.sampleRateHz;
  doc["playback_enabled"] = sCurrentConfig.playbackEnabled;
  doc["playEnabled"] = sCurrentConfig.playbackEnabled;
  doc["playback_sec"] = sCurrentConfig.playbackDurationSec;
  doc["playSec"] = sCurrentConfig.playbackDurationSec;
  doc["playback_rep"] = sCurrentConfig.playbackRepetitions;
  doc["playRep"] = sCurrentConfig.playbackRepetitions;
  doc["playback_vol"] = sCurrentConfig.playbackVolume;
  doc["playVol"] = sCurrentConfig.playbackVolume;
  doc["playback_file"] = sCurrentConfig.playbackFile;
  doc["filter_enabled"] = sCurrentConfig.filterEnabled;
  doc["filter_high_pass_hz"] = sCurrentConfig.filterHighPassHz;
  doc["filter_low_pass_hz"] = sCurrentConfig.filterLowPassHz;
  doc["filter_gain"] = sCurrentConfig.filterGain;

  JsonObject d1 = doc["duty1"].to<JsonObject>();
  d1["enabled"] = sCurrentConfig.duty1.enabled;
  d1["start_hour"] = sCurrentConfig.duty1.startHour;
  d1["start_minute"] = sCurrentConfig.duty1.startMinute;
  d1["end_hour"] = sCurrentConfig.duty1.endHour;
  d1["end_minute"] = sCurrentConfig.duty1.endMinute;

  JsonObject d2 = doc["duty2"].to<JsonObject>();
  d2["enabled"] = sCurrentConfig.duty2.enabled;
  d2["start_hour"] = sCurrentConfig.duty2.startHour;
  d2["start_minute"] = sCurrentConfig.duty2.startMinute;
  d2["end_hour"] = sCurrentConfig.duty2.endHour;
  d2["end_minute"] = sCurrentConfig.duty2.endMinute;

  JsonObject d3 = doc["duty3"].to<JsonObject>();
  d3["enabled"] = sCurrentConfig.duty3.enabled;
  d3["start_hour"] = sCurrentConfig.duty3.startHour;
  d3["start_minute"] = sCurrentConfig.duty3.startMinute;
  d3["end_hour"] = sCurrentConfig.duty3.endHour;
  d3["end_minute"] = sCurrentConfig.duty3.endMinute;

  String output;
  serializeJson(doc, output);
  return output;
}
