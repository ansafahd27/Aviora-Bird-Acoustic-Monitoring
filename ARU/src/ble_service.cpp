#include "ble_service.h"
#include "config.h"
#include "config_manager.h"
#include "identity_manager.h"
#include "sd_manager.h"
#include "lora_manager.h"
#include "audio_manager.h"
#include "power_rtc.h"
#include "gps_manager.h"
#include "utils.h"
#include <SPI.h>
#include <SD.h>
#include <Preferences.h>
#include <ArduinoJson.h>
#include <NimBLEDevice.h>
#include <esp_timer.h>
#include <mbedtls/md.h>
#include <mbedtls/pkcs5.h>

static const char *SERVICE_UUID = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E";
static const char *RX_UUID      = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E";
static const char *TX_UUID      = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E";

static constexpr size_t MAX_COMMAND_BYTES = 500;
// With MTU 185, max payload is 181. 4 bytes offset + 176 bytes data = 180 bytes per packet
static constexpr size_t FILE_CHUNK_BYTES = 176;
static constexpr uint32_t BLE_NOTIFY_YIELD_INTERVAL = 8;
static constexpr uint32_t PBKDF2_ITERATIONS = 5000;
static constexpr size_t SALT_BYTES = 16;
static constexpr size_t HASH_BYTES = 32;

static NimBLEServer *gServer = nullptr;
static NimBLECharacteristic *gTx = nullptr;
static NimBLECharacteristic *gRx = nullptr;

static Preferences gPrefs;
static String gBleDeviceName;
static volatile bool gBleConnected = false;
static volatile bool gDisconnectPending = false;
static volatile bool gAdvertising = false;
static bool gAuthenticated = false;
static volatile bool gFileTransferActive = false;
static uint32_t gAdvertisingStartedAt = 0;
static uint32_t gLastLedToggle = 0;
static bool gLedPhase = false;
static esp_timer_handle_t gLedTimer = nullptr;
static bool gLedTimerActive = false;

// Active file upload state
static struct {
  bool inProgress = false;
  String targetFilename = "";
  String tempPath = "";
  uint32_t expectedSize = 0;
  uint32_t receivedBytes = 0;
  File tempFile;
} gUploadState;

static bool gButtonWasDown = false;
static bool gButtonTriggered = false;
static uint32_t gButtonDownAt = 0;

struct BleCommandMessage {
  char payload[MAX_COMMAND_BYTES + 1];
};
static QueueHandle_t gCommandQueue = nullptr;
static String gRxJsonBuffer;

static const char *PROVISIONING_BLE_NAME = "Aviora-ARU";

static void setLeds(bool red, bool green) {
  digitalWrite(PIN_LED_RED, red ? HIGH : LOW);
  digitalWrite(PIN_LED_GREEN, green ? HIGH : LOW);
}

void updateLeds() {
  const uint32_t now = millis();
  if (now - gLastLedToggle >= LED_BLINK_MS) {
    gLastLedToggle = now;
    gLedPhase = !gLedPhase;
  }

  if (gBleConnected || gAdvertising) {
    // Green blinks throughout BLE activity; red also blinks while advertising.
    digitalWrite(PIN_LED_RED, (!gBleConnected && gAdvertising && gLedPhase) ? HIGH : LOW);
    digitalWrite(PIN_LED_GREEN, gLedPhase ? HIGH : LOW);
  } else {
    setLeds(false, false);
  }
}

static void ledTimerCallback(void *) {
  updateLeds();
}

// Sends complete text or JSON response as a single BLE notification
static void notifyRaw(const String &message) {
  if (!gBleConnected || gTx == nullptr) return;
  gTx->setValue((uint8_t *)message.c_str(), message.length());
  gTx->notify();
  delay(10);
}

// Newline-framed JSON can be reconstructed by the BLE client even when it spans
// several notifications. Each notification stays within the negotiated ATT MTU.
static void notifyJsonLine(String message) {
  if (!gBleConnected || gTx == nullptr || gServer == nullptr) return;
  if (!message.endsWith("\n")) message += '\n';
  const std::vector<uint16_t> peers = gServer->getPeerDevices();
  if (peers.empty()) return;
  const uint16_t connHandle = peers[0];
  const uint16_t mtu = gServer->getPeerMTU(connHandle);
  const size_t maxChunk = min((size_t)512, (size_t)(mtu > 3 ? mtu - 3 : 20));
  for (size_t offset = 0; offset < message.length(); offset += maxChunk) {
    const size_t chunkLength = min(maxChunk, message.length() - offset);
    if (!gTx->notify((const uint8_t *)message.c_str() + offset, chunkLength, connHandle)) {
      Serial0.println("[BLE] JSON notification send failed.");
      return;
    }
    delay(10);
  }
}

// Default BLE password per specification
static const char* DEFAULT_BLE_PASSWORD = "Aviora2026";
static String gBlePassword = DEFAULT_BLE_PASSWORD;

void loadBlePassword() {
  gPrefs.begin("security", false);
#ifdef FORCE_RESET_BLE_PASSWORD
  gPrefs.remove("ble_password");
  Serial0.println("[SECURITY] FORCE_RESET_BLE_PASSWORD: Resetting BLE password to default.");
#endif
  gBlePassword = gPrefs.getString("ble_password", DEFAULT_BLE_PASSWORD);
  gPrefs.end();
}

static bool savePassword(const String &password) {
  if (password.length() < 4 || password.length() > 64) return false;

  // Persist password atomically using a temp key and verification check
  gPrefs.begin("security", false);
  gPrefs.putString("temp_pwd", password);
  String readBack = gPrefs.getString("temp_pwd", "");
  if (readBack != password) {
    gPrefs.remove("temp_pwd");
    gPrefs.end();
    Serial0.println("[SECURITY] Atomic password write verification failed.");
    return false;
  }

  // Commit to real key
  gPrefs.putString("ble_password", password);
  String finalCheck = gPrefs.getString("ble_password", "");
  gPrefs.remove("temp_pwd");
  gPrefs.end();

  if (finalCheck == password) {
    gBlePassword = password;
    Serial0.println("[SECURITY] Password persisted to NVS successfully.");
    return true;
  }
  return false;
}

static bool verifyPassword(const String &password) {
  // Case-sensitive comparison with NVS-stored password
  return (password == gBlePassword);
}

static void initializePassword() {
  loadBlePassword();
}

static String jsonString(JsonDocument &doc, const char *key) {
  if (doc[key].is<const char *>()) return String(doc[key].as<const char *>());
  return String();
}

static String jsonFirstString(JsonDocument &doc, const char *first,
                              const char *second, const char *third = nullptr) {
  String value = jsonString(doc, first);
  if (value.isEmpty()) value = jsonString(doc, second);
  if (value.isEmpty() && third) value = jsonString(doc, third);
  return value;
}

static bool hasKey(JsonObjectConst object, const char *key) {
  return !object[key].isUnbound();
}

static bool isSafeSdPath(const String &path) {
  if (!path.startsWith("/")) return false;
  if (path.indexOf("..") >= 0) return false;
  if (path.indexOf('\\') >= 0) return false;
  return path.length() <= 120;
}

static void startAdvertisingWindow(const char *reason) {
  if (gBleConnected) return;
  NimBLEAdvertising *advertising = NimBLEDevice::getAdvertising();
  advertising->stop();
  advertising->start();
  gAdvertising = true;
  gAdvertisingStartedAt = millis();
  gLedPhase = false;
  Serial0.printf("[BLE] Advertising started (%s), 20-second window\n", reason);
}

static void stopAdvertisingWindow() {
  NimBLEDevice::getAdvertising()->stop();
  gAdvertising = false;
  setLeds(false, false);
}

// ---------------- STATUS RESPONSE ----------------
static void sendStatusResponse() {
  DateTime now = rtc.now();
  float volts = readBatteryVoltage();
  int battery = calculateBatteryPercent(volts);
  const bool sdMounted = isSDMounted();
  int sdFree = sdMounted ? calculateSDFreePercent() : 0;
  float lat = 0.0, lon = 0.0;
  bool gpsAvail = getLastKnownLocation(lat, lon);

  JsonDocument doc;
  doc["cmd"] = "STATUS";
  doc["id"] = getPermanentDeviceId();
  doc["bid"] = IdentityManager::getAssignedBaseId();
  doc["uid"] = IdentityManager::getHardwareUid();
  doc["la"] = IdentityManager::getLoRaAddress();
  doc["st"] = (currentState == STATE_ACTIVE ? "ACT" : (currentState == STATE_EMERGENCY ? "EMG" : "ALIVE"));
  doc["bp"] = battery;
  doc["bv"] = serialized(String(volts, 2));
  doc["sd"] = sdFree;
  doc["sdm"] = sdMounted;
  doc["lt"] = gpsAvail ? lat : 0;
  doc["ln"] = gpsAvail ? lon : 0;
  doc["ga"] = gpsAvail;
  doc["rtc"] = now.unixtime();
  doc["cv"] = config.version;
  doc["err"] = (!sdReady ? 1 : 0) | (!ina219Ready ? 2 : 0) | (!rtcReady ? 4 : 0) | (audioHardwareFault ? 8 : 0);
  doc["rs"] = isAudioRecording();
  doc["ps"] = isAudioPlaying();
  doc["rSec"] = config.recordingDurationSec;
  doc["sr"] = config.sampleRateHz > 0 ? config.sampleRateHz : AUDIO_SAMPLE_RATE;
  doc["pSec"] = config.playbackDurationSec;
  doc["pRep"] = config.playbackRepetitions;
  doc["pVol"] = config.playbackVolume;
  doc["pEn"] = config.playbackEnabled;
  doc["pFile"] = config.playbackFile;
  doc["fEn"] = config.filterEnabled;
  doc["hp"] = config.filterHighPassHz;
  doc["lp"] = config.filterLowPassHz;
  doc["gn"] = config.filterGain;

  JsonArray d1 = doc["D1"].to<JsonArray>();
  d1.add(config.duty1.enabled ? 1 : 0); d1.add(config.duty1.startHour); d1.add(config.duty1.startMinute); d1.add(config.duty1.endHour); d1.add(config.duty1.endMinute);
  JsonArray d2 = doc["D2"].to<JsonArray>();
  d2.add(config.duty2.enabled ? 1 : 0); d2.add(config.duty2.startHour); d2.add(config.duty2.startMinute); d2.add(config.duty2.endHour); d2.add(config.duty2.endMinute);
  JsonArray d3 = doc["D3"].to<JsonArray>();
  d3.add(config.duty3.enabled ? 1 : 0); d3.add(config.duty3.startHour); d3.add(config.duty3.startMinute); d3.add(config.duty3.endHour); d3.add(config.duty3.endMinute);

  String jsonOut;
  serializeJson(doc, jsonOut);
  notifyJsonLine(jsonOut);
  Serial0.println("[BLE TX] Status JSON sent: " + jsonOut);
}

static uint32_t countRecordings(const char* dirPath = "/") {
  if (!sdReady) return 0;
  File dir = SD.open(dirPath);
  if (!dir || !dir.isDirectory()) {
    if (dir) dir.close();
    return 0;
  }
  uint32_t count = 0;
  File entry = dir.openNextFile();
  while (entry) {
    if (!entry.isDirectory()) {
      String name = String(entry.name());
      name.toLowerCase();
      if (name.endsWith(".wav")) count++;
    }
    entry.close();
    entry = dir.openNextFile();
  }
  dir.close();
  return count;
}

static void sendSdStatus() {
  if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }

  JsonDocument doc;
  doc["cmd"] = "SD_STATUS";

  if (!sdReady) {
    doc["status"] = "NOT_MOUNTED";
    doc["mounted"] = false;
    doc["total_bytes"] = 0;
    doc["used_bytes"] = 0;
    doc["recording_count"] = 0;
  } else {
    uint64_t total = SD.totalBytes();
    uint64_t used = SD.usedBytes();
    uint64_t freeBytes = (total >= used) ? (total - used) : 0;
    uint32_t recCount = countRecordings("/");

    doc["status"] = "OK";
    doc["mounted"] = true;
    doc["total_bytes"] = total;
    doc["used_bytes"] = used;
    doc["free_bytes"] = freeBytes;
    doc["recording_count"] = recCount;
  }

  String out;
  serializeJson(doc, out);
  notifyRaw(out);
  Serial0.println("[BLE TX] " + out);
}

static void listDirectory(const String &path) {
  if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
  if (!sdReady || !isSafeSdPath(path)) { notifyRaw("SD_UNAVAILABLE"); return; }

  File dir = SD.open(path.c_str());
  if (!dir || !dir.isDirectory()) {
    if (dir) dir.close();
    notifyRaw("DIRECTORY_NOT_FOUND");
    return;
  }

  notifyRaw("FILE_LIST_START");

  File entry = dir.openNextFile();
  while (entry) {
    String name = String(entry.name());
    bool isDir = entry.isDirectory();
    uint64_t size = isDir ? 0 : entry.size();

    // Required protocol format: FILE_ENTRY:filename.wav,size,0
    String entryLine = "FILE_ENTRY:" + name + "," + String(size) + "," + (isDir ? "1" : "0");
    notifyRaw(entryLine);

    entry.close();
    entry = dir.openNextFile();
    yield();
  }
  dir.close();
  notifyRaw("FILE_LIST_END");
}

static void downloadFile(const String &path, const String &transferId = "") {
  (void)transferId;
  if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
  if (!sdReady || !isSafeSdPath(path)) { notifyRaw("DOWNLOAD_FAILED"); return; }

  File file = SD.open(path.c_str(), FILE_READ);
  if (!file || file.isDirectory()) {
    if (file) file.close();
    notifyRaw("DOWNLOAD_FAILED");
    return;
  }

  gFileTransferActive = true;
  const uint32_t fileSize = (uint32_t)file.size();

  // Standard protocol: FILE_START:<size>
  notifyRaw("FILE_START:" + String(fileSize));
  delay(30);

  uint8_t packet[4 + FILE_CHUNK_BYTES];
  uint32_t offset = 0;
  uint32_t packetsSinceYield = 0;

  while (offset < fileSize && gBleConnected) {
    size_t toRead = min((size_t)FILE_CHUNK_BYTES, (size_t)(fileSize - offset));
    size_t count = file.read(packet + 4, toRead);
    if (count == 0) break;

    // 4-byte little-endian offset + audio bytes
    packet[0] = (uint8_t)(offset & 0xFF);
    packet[1] = (uint8_t)((offset >> 8) & 0xFF);
    packet[2] = (uint8_t)((offset >> 16) & 0xFF);
    packet[3] = (uint8_t)((offset >> 24) & 0xFF);

    gTx->setValue(packet, count + 4);
    gTx->notify();
    offset += count;

    delay(12);

    if (++packetsSinceYield >= BLE_NOTIFY_YIELD_INTERVAL) {
      packetsSinceYield = 0;
      yield();
    }
  }

  file.close();
  gFileTransferActive = false;

  if (gBleConnected) {
    // Send FILE_END immediately after the last chunk
    notifyRaw("FILE_END");
  }
}

// ---------------- COMMAND PROCESSOR (TEXT + JSON) ----------------
static void processCommand(String payload) {
  payload.trim();
  if (payload.length() == 0) return;
  Serial0.println("[BLE RX] " + payload);

  // 1. Text commands / Legacy status queries
  if (payload == "GET") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    sendStatusResponse();
    return;
  }

  if (payload == "GET_CONFIG") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    notifyRaw(getConfigurationJson());
    return;
  }

  // Plain-text AUTH support: AUTH|<password>
  if (payload.startsWith("AUTH|")) {
    String password = payload.substring(5);
    password.trim();
    gAuthenticated = verifyPassword(password);
    if (gAuthenticated) {
      notifyRaw("AUTH_OK");
      Serial0.println("[BLE] Client authenticated via text command.");
    } else {
      notifyRaw("AUTH_FAILED");
      Serial0.println("[BLE] Authentication failed.");
    }
    return;
  }

  // Exact Configuration commands: TIME|<epoch>
  if (payload.startsWith("TIME|")) {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    uint32_t epoch = (uint32_t)payload.substring(5).toInt();
    if (epoch > 1700000000UL) {
      rtc.adjust(DateTime(epoch + LOCAL_TIME_OFFSET_SEC));
      Serial0.printf("[RTC] Synced to epoch: %lu\n", (unsigned long)epoch);
      JsonDocument timeResp;
      timeResp["cmd"] = "TIME";
      timeResp["status"] = "OK";
      timeResp["rtcTime"] = epoch;
      String resp;
      serializeJson(timeResp, resp);
      notifyJsonLine(resp);
    } else {
      notifyRaw("PARAM_UPDATED:TIME:FAILED:INVALID_TIME");
    }
    return;
  }

  // SET|<KEY>|<VALUE>
  if (payload.startsWith("SET|")) {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }

    String f[8];
    int n = splitFields(payload, f, 8);
    if (n >= 3) {
      String key = f[1];
      String val = f[2];
      // For duty cycles with comma or pipe arguments
      if (key.startsWith("D") && n == 7) {
        val = f[2] + "," + f[3] + "," + f[4] + "," + f[5] + "," + f[6];
      }

      String reason;
      String committedVal;
      bool ok = setConfigurationParameter(key, val, &reason, &committedVal);
      if (ok) {
        String resp = "PARAM_UPDATED:" + key + ":SUCCESS:" + committedVal;
        notifyRaw(resp);
        Serial0.println("[BLE TX] " + resp);
      } else {
        String resp = "PARAM_UPDATED:" + key + ":FAILED:" + reason;
        notifyRaw(resp);
        Serial0.println("[BLE TX] " + resp);
      }
      return;
    }
  }

  // 2. JSON command parser
  JsonDocument doc;
  DeserializationError error = deserializeJson(doc, payload);
  if (error) {
    notifyRaw("UNKNOWN_COMMAND");
    return;
  }

  String cmd = jsonString(doc, "cmd");

  // 3. Authentication
  if (cmd == "AUTH") {
    String password = jsonString(doc, "password");
    gAuthenticated = verifyPassword(password);

    JsonDocument authResp;
    authResp["cmd"] = "AUTH";
    authResp["status"] = gAuthenticated ? "OK" : "FAILED";
    String authStr;
    serializeJson(authResp, authStr);
    notifyRaw(authStr);

    if (gAuthenticated) {
      Serial0.println("[BLE] Client authenticated: " + authStr);
    } else {
      Serial0.println("[BLE] Authentication failed.");
    }
    return;
  }

  // 3b. JSON Time Synchronization: {"cmd":"TIME", "rtcTime":1795448480} or {"cmd":"TIME", "time":1795448480}
  if (cmd == "TIME" || cmd == "SET_TIME") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    uint32_t epoch = 0;
    if (doc["rtcTime"].is<uint32_t>()) epoch = doc["rtcTime"].as<uint32_t>();
    else if (doc["time"].is<uint32_t>()) epoch = doc["time"].as<uint32_t>();
    else if (doc["epoch"].is<uint32_t>()) epoch = doc["epoch"].as<uint32_t>();
    else if (doc["rtcTime"].is<int>()) epoch = (uint32_t)doc["rtcTime"].as<int>();

    JsonDocument timeResp;
      timeResp["cmd"] = "TIME";
    if (epoch > 1700000000UL) {
      rtc.adjust(DateTime(epoch + LOCAL_TIME_OFFSET_SEC));
      Serial0.printf("[RTC] Synced to epoch via JSON: %lu\n", (unsigned long)epoch);
      timeResp["status"] = "OK";
      timeResp["rtcTime"] = epoch;
      String respStr;
      serializeJson(timeResp, respStr);
      notifyJsonLine(respStr);
      Serial0.println("[BLE TX] " + respStr);
    } else {
      timeResp["status"] = "INVALID_TIME";
      String respStr;
      serializeJson(timeResp, respStr);
      notifyRaw(respStr);
      Serial0.println("[BLE TX] " + respStr);
    }
    return;
  }

  // One-shot identity/network registration. Existing provisioned data is locked
  // until an authenticated RESET_IDENTITY with explicit confirmation.
  if (cmd == "PROVISION") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String requestId = jsonString(doc, "requestId");
    JsonVariantConst addressField = doc["loraAddress"];
    if (addressField.isNull()) addressField = doc["aruAddress"];
    const bool integerAddress = addressField.is<int>() || addressField.is<unsigned int>();
    const long address = integerAddress ? addressField.as<long>() : -1;
    const long baseAddress = doc["baseAddress"] | 0L;
    const long syncWord = doc["syncWord"] | 0L;
    String baseId = jsonString(doc, "baseId");
    String baseUid = jsonString(doc, "baseUid");
    String reason;
    bool ok = false;
    if (integerAddress && address >= 256 && address <= 32767 &&
        baseAddress >= 1 && baseAddress <= 255 && syncWord >= 1 && syncWord <= 255 &&
        !baseId.isEmpty() && !baseUid.isEmpty()) {
      ok = IdentityManager::provision(
          jsonFirstString(doc, "deviceUid", "hardwareUid", "uid"), jsonString(doc, "deviceId"),
          jsonString(doc, "organizationId"), jsonString(doc, "networkId"),
          (uint16_t)address, jsonString(doc, "reservationId"),
          jsonString(doc, "displayName"), baseId, (uint16_t)baseAddress,
          baseUid, (uint8_t)syncWord, &reason);
    } else {
      reason = "INVALID_PROVISIONING_DATA";
    }

    JsonDocument respDoc;
    respDoc["cmd"] = "PROVISION_RESP";
    respDoc["requestId"] = requestId;
    respDoc["status"] = ok ? "SUCCESS" : "FAILED";
    if (ok) {
      respDoc["hardwareUid"] = IdentityManager::getHardwareUid();
      respDoc["loraAddress"] = IdentityManager::getLoRaAddress();
      respDoc["aruAddress"] = IdentityManager::getLoRaAddress();
      respDoc["deviceId"] = IdentityManager::getAssignedAruId();
      respDoc["organizationId"] = IdentityManager::getOrganizationId();
      respDoc["networkId"] = IdentityManager::getNetworkId();
      respDoc["syncWord"] = IdentityManager::getSyncWord();
      respDoc["baseId"] = IdentityManager::getAssignedBaseId();
      respDoc["baseAddress"] = IdentityManager::getBaseAddress();
      respDoc["reservationId"] = IdentityManager::getReservationId();
      respDoc["displayName"] = IdentityManager::getDisplayName();
      respDoc["identityProvisioned"] = true;
      respDoc["networkAssigned"] = IdentityManager::isProvisioned();
      gBleDeviceName = PROVISIONING_BLE_NAME;
      NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
      if (adv) adv->setName(gBleDeviceName.c_str());
    } else {
      respDoc["error"] = reason;
    }
    String respStr;
    serializeJson(respDoc, respStr);
    notifyJsonLine(respStr);
    Serial0.println("[BLE TX] PROVISION result: " + respStr);
    return;
  }

  if (cmd == "RESET_IDENTITY") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    JsonDocument respDoc;
    respDoc["cmd"] = "RESET_IDENTITY_RESP";
    respDoc["requestId"] = jsonString(doc, "requestId");
    const bool confirmed = doc["confirmReset"].is<bool>() && doc["confirmReset"].as<bool>();
    const bool ok = confirmed && IdentityManager::clearIdentity();
    respDoc["status"] = ok ? "RESET" : "FAILED";
    if (!confirmed) respDoc["error"] = "EXPLICIT_CONFIRMATION_REQUIRED";
    else if (!ok) respDoc["error"] = "NVS_CLEAR_FAILED";
    String respStr;
    serializeJson(respDoc, respStr);
    notifyJsonLine(respStr);
    gAuthenticated = false;
    return;
  }

  // 4. SET_IDENTITY Provisioning:
  // {"cmd":"SET_IDENTITY", "requestId":"ID001", "deviceUid":"...", "organizationId":"ORG001", "aruId":"ARU001", "baseId":"BASE001"}
  if (cmd == "SET_IDENTITY") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }

    String reqId = jsonString(doc, "requestId");
    String hwUid = jsonFirstString(doc, "deviceUid", "hardwareUid", "uid");
    String orgId = jsonString(doc, "organizationId");
    String aruId = jsonString(doc, "aruId");
    String baseId = jsonString(doc, "baseId");
    String displayName = jsonString(doc, "displayName");

    String reason;
    bool ok = IdentityManager::setIdentity(hwUid, orgId, aruId, baseId, &reason, displayName);

    JsonDocument respDoc;
    respDoc["type"] = "IDENTITY_RESULT";
    respDoc["requestId"] = reqId;
    respDoc["status"] = ok ? "SUCCESS" : "FAILED";
    if (ok) {
      respDoc["aruId"] = IdentityManager::getAssignedAruId();
      respDoc["deviceId"] = IdentityManager::getAssignedAruId();
      respDoc["baseId"] = IdentityManager::getAssignedBaseId();
      respDoc["organizationId"] = IdentityManager::getOrganizationId();
      respDoc["hardwareUid"] = IdentityManager::getHardwareUid();
      respDoc["displayName"] = IdentityManager::getDisplayName();
      respDoc["bleName"] = getBleDeviceName();
      respDoc["provisioned"] = IdentityManager::isProvisioned();

      // Use the researcher-visible name, keeping it separate from the ARU ID.
      gBleDeviceName = PROVISIONING_BLE_NAME;
      NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
      if (adv) {
        adv->setName(gBleDeviceName.c_str());
      }
    } else {
      respDoc["error"] = reason;
    }

    String respStr;
    serializeJson(respDoc, respStr);
    notifyRaw(respStr);
    Serial0.println("[BLE TX] SET_IDENTITY result: " + respStr);
    return;
  }

  // Legacy completion path for installations provisioned before all radio fields were required.
  if (cmd == "SET_ASSIGNMENT") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String reqId = jsonString(doc, "requestId");
    String reason;
    const long aruAddressValue = doc["aruAddress"] | 0L;
    const long baseAddressValue = doc["baseAddress"] | 0L;
    const long syncWordValue = doc["syncWord"] | 0L;
    bool ok = false;
    if (aruAddressValue >= 0 && aruAddressValue <= 0xFFFF &&
        baseAddressValue >= 0 && baseAddressValue <= 0xFFFF && syncWordValue > 0 && syncWordValue <= 0xFF) {
      ok = IdentityManager::setNetworkAssignment(
          jsonString(doc, "networkId"), (uint16_t)aruAddressValue,
          jsonString(doc, "baseUid"), jsonString(doc, "baseId"),
          (uint16_t)baseAddressValue, (uint8_t)syncWordValue, &reason);
    } else {
      reason = "INVALID_NETWORK_ASSIGNMENT";
    }

    JsonDocument respDoc;
    respDoc["cmd"] = "SET_ASSIGNMENT_RESP";
    respDoc["requestId"] = reqId;
    respDoc["status"] = ok ? "OK" : "FAILED";
    respDoc["provisioned"] = IdentityManager::isProvisioned();
    if (ok) {
      respDoc["networkId"] = IdentityManager::getNetworkId();
      respDoc["aruAddress"] = IdentityManager::getLoRaAddress();
      respDoc["baseUid"] = IdentityManager::getAssignedBaseUid();
      respDoc["baseId"] = IdentityManager::getAssignedBaseId();
      respDoc["baseAddress"] = IdentityManager::getBaseAddress();
      respDoc["syncWord"] = IdentityManager::getSyncWord();
    } else {
      respDoc["error"] = reason;
    }
    String respStr;
    serializeJson(respDoc, respStr);
    notifyRaw(respStr);
    Serial0.println("[BLE TX] SET_ASSIGNMENT result: " + respStr);
    return;
  }

  // 5. Device Information: GET_INFO
  if (cmd == "GET_INFO") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }

    JsonDocument infoDoc;
    infoDoc["cmd"] = "GET_INFO";
    infoDoc["hardwareUid"] = IdentityManager::getHardwareUid();
    infoDoc["aruId"] = IdentityManager::getAssignedAruId();
    infoDoc["deviceId"] = IdentityManager::getAssignedAruId();
    infoDoc["baseId"] = IdentityManager::getAssignedBaseId();
    infoDoc["organizationId"] = IdentityManager::getOrganizationId();
    infoDoc["networkId"] = IdentityManager::getNetworkId();
    infoDoc["reservationId"] = IdentityManager::getReservationId();
    infoDoc["displayName"] = IdentityManager::getDisplayName();
    infoDoc["baseUid"] = IdentityManager::getAssignedBaseUid();
    infoDoc["loraAddress"] = IdentityManager::getLoRaAddress();
    infoDoc["aruAddress"] = IdentityManager::getLoRaAddress();
    infoDoc["baseAddress"] = IdentityManager::getBaseAddress();
    infoDoc["syncWord"] = IdentityManager::getSyncWord();
    infoDoc["provisioned"] = IdentityManager::isProvisioned();
    infoDoc["firmwareVersion"] = "1.2.0";
    infoDoc["configVersion"] = config.version;
    infoDoc["bleName"] = getBleDeviceName();

    String infoStr;
    serializeJson(infoDoc, infoStr);
    notifyRaw(infoStr);
    Serial0.println("[BLE TX] GET_INFO sent: " + infoStr);
    return;
  }

  // 6. Audio Playback Control via Physical Speaker:
  // {"cmd":"PLAY_FILE", "file":"/call/owl_call.wav", "volume":100, "requestId":"PLAY001"}
  if (cmd == "PLAY_FILE") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }

    String reqId = jsonString(doc, "requestId");
    String file = jsonString(doc, "file");
    int vol = doc["volume"] | config.playbackVolume;
    if (file.isEmpty()) file = config.playbackFile;

    JsonDocument playResp;
    playResp["cmd"] = "PLAY_FILE_RESP";
    playResp["requestId"] = reqId;
    playResp["file"] = file;

    if (!file.startsWith("/") || file.indexOf("..") >= 0 || file.indexOf('\\') >= 0 || vol < 0 || vol > 100) {
      playResp["status"] = "INVALID_REQUEST";
    } else if (isAudioPlaying() || isAudioRecording()) {
      playResp["status"] = "DEVICE_BUSY";
    } else if (!SD.exists(file.c_str())) {
      playResp["status"] = "FILE_NOT_FOUND";
    } else {
      playResp["status"] = "STARTED";
    }

    String respStr;
    serializeJson(playResp, respStr);
    notifyRaw(respStr);
    Serial0.println("[BLE TX] " + respStr);

    if (playResp["status"] == "STARTED") {
      bool ok = playWAV(file.c_str(), vol);
      JsonDocument endResp;
      endResp["cmd"] = "PLAYBACK_STATUS";
      endResp["requestId"] = reqId;
      endResp["file"] = file;
      endResp["status"] = ok ? "COMPLETED" : "STOPPED";
      String endStr;
      serializeJson(endResp, endStr);
      notifyRaw(endStr);
      Serial0.println("[BLE TX] " + endStr);
    }
    return;
  }

  // Stop Playback: {"cmd":"STOP_PLAYBACK", "requestId":"PLAY002"}
  if (cmd == "STOP_PLAYBACK") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String reqId = jsonString(doc, "requestId");
    stopPlayback();

    JsonDocument stopResp;
    stopResp["cmd"] = "STOP_PLAYBACK_RESP";
    stopResp["requestId"] = reqId;
    stopResp["status"] = "STOPPED";
    String respStr;
    serializeJson(stopResp, respStr);
    notifyRaw(respStr);
    Serial0.println("[BLE TX] " + respStr);
    return;
  }

  // 7. Playback File Upload Preparation:
  // {"cmd":"UPLOAD_FILE", "fileName":"owl_call.wav", "fileSize":320000, "transferId":"UL001"}
  if (cmd == "UPLOAD_FILE") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }

    String fileName = jsonString(doc, "fileName");
    uint32_t fileSize = doc["fileSize"] | 0;
    String transferId = jsonString(doc, "transferId");

    JsonDocument ulResp;
    ulResp["cmd"] = "UPLOAD_RESP";
    ulResp["transferId"] = transferId;
    ulResp["fileName"] = fileName;

    if (fileName.length() == 0 || fileName.indexOf('/') >= 0 || fileName.indexOf('\\') >= 0 ||
        fileName.indexOf("..") >= 0 || fileSize == 0 ||
        (!fileName.endsWith(".wav") && !fileName.endsWith(".WAV"))) {
      ulResp["status"] = "INVALID_PARAMETERS";
    } else if (isAudioPlaying() || isAudioRecording()) {
      ulResp["status"] = "DEVICE_BUSY";
    } else {
      if (!SD.exists("/call")) SD.mkdir("/call");
      if (gUploadState.tempFile) gUploadState.tempFile.close();

      gUploadState.inProgress = true;
      gUploadState.targetFilename = fileName.startsWith("/") ? fileName : ("/call/" + fileName);
      const int lastSlash = gUploadState.targetFilename.lastIndexOf('/');
      const String targetDir = lastSlash > 0 ? gUploadState.targetFilename.substring(0, lastSlash) : String("/");
      if (targetDir != "/" && !SD.exists(targetDir.c_str()) && !SD.mkdir(targetDir.c_str())) {
        ulResp["status"] = "SD_WRITE_ERROR";
        String respStr;
        serializeJson(ulResp, respStr);
        notifyRaw(respStr);
        return;
      }
      gUploadState.tempPath = "/playback/temp_upload.tmp";
      gUploadState.expectedSize = fileSize;
      gUploadState.receivedBytes = 0;
      gFileTransferActive = true;

      if (SD.exists(gUploadState.tempPath.c_str())) SD.remove(gUploadState.tempPath.c_str());
      gUploadState.tempFile = SD.open(gUploadState.tempPath.c_str(), FILE_WRITE);

      if (gUploadState.tempFile) {
        ulResp["status"] = "UPLOAD_READY";
        ulResp["maxChunkBytes"] = FILE_CHUNK_BYTES;
      } else {
        gUploadState.inProgress = false;
        gFileTransferActive = false;
        ulResp["status"] = "SD_WRITE_ERROR";
      }
    }

    String respStr;
    serializeJson(ulResp, respStr);
    notifyRaw(respStr);
    Serial0.println("[BLE TX] UPLOAD_FILE response: " + respStr);
    return;
  }

  // 3. Password change: {"cmd":"CHANGE_PASSWORD","current":"old","new":"new"}
  if (cmd == "CHANGE_PASSWORD") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String currentPwd = jsonString(doc, "current");
    String newPwd = jsonString(doc, "new");
    if (currentPwd.length() == 0) currentPwd = jsonString(doc, "current_password");
    if (newPwd.length() == 0) newPwd = jsonString(doc, "new_password");

    // Require authenticated session, verify current, validate new password length, save atomically
    if (verifyPassword(currentPwd) && newPwd.length() >= 4 && savePassword(newPwd)) {
      // Keep the current BLE connection authenticated
      gAuthenticated = true;
      notifyRaw("PASSWORD_CHANGED_OK");
      Serial0.println("[SECURITY] Password changed successfully. Connection remains authenticated.");
    } else {
      notifyRaw("PASSWORD_CHANGE_FAILED");
      Serial0.println("[SECURITY] Password change failed.");
    }
    return;
  }

  // 4. Permanent Device ID: {"cmd":"GET_ID"}
  if (cmd == "GET_ID") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String idResp = "AVIORA|" + getPermanentDeviceId() + "|AAM_ARU|1.2.0";
    notifyRaw(idResp);
    Serial0.println("[BLE TX] " + idResp);
    return;
  }

  // Custom Device Name: {"cmd":"SET_NAME","name":"My-ARU-01"}
  if (cmd == "SET_NAME") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String newName = jsonString(doc, "name");
    if (setBleDeviceName(newName)) {
      gBleDeviceName = getBleDeviceName();
      NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
      if (adv) {
        adv->setName(gBleDeviceName.c_str());
      }
      notifyRaw("NAME_CHANGED_OK");
    } else {
      notifyRaw("NAME_CHANGE_FAILED");
    }
    return;
  }

  // Custom Device ID: {"cmd":"SET_ID","id":"ARU001"}
  if (cmd == "SET_ID") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String newId = jsonString(doc, "id");
    if (setPermanentDeviceId(newId)) {
      gBleDeviceName = getBleDeviceName();
      NimBLEAdvertising *adv = NimBLEDevice::getAdvertising();
      if (adv) adv->setName(gBleDeviceName.c_str());
      notifyRaw("ID_CHANGED_OK");
    } else {
      notifyRaw("ID_CHANGE_FAILED");
    }
    return;
  }

  // Update Base Station ID: {"cmd":"SET_BASE","requestId":"...","baseId":"BASE002"}
  if (cmd == "SET_BASE") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String reqId = jsonString(doc, "requestId");
    String newBaseId = jsonString(doc, "baseId");
    String reason;
    JsonDocument respDoc;
    respDoc["cmd"] = "SET_BASE_RESP";
    if (reqId.length() > 0) respDoc["requestId"] = reqId;
    if (IdentityManager::setBaseId(newBaseId, &reason)) {
      respDoc["status"] = "OK";
      respDoc["baseId"] = IdentityManager::getAssignedBaseId();
      String respStr;
      serializeJson(respDoc, respStr);
      notifyJsonLine(respStr);
      Serial0.println("[BLE TX] " + respStr);
    } else {
      respDoc["status"] = "ERROR";
      respDoc["baseId"] = newBaseId;
      respDoc["error"] = reason;
      String respStr;
      serializeJson(respDoc, respStr);
      notifyJsonLine(respStr);
      Serial0.println("[BLE TX] " + respStr);
    }
    return;
  }

  // 5. Unified Configuration: GET_CONFIG
  if (cmd == "GET_CONFIG") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String cfgJson = getConfigurationJson();
    notifyRaw(cfgJson);
    Serial0.println("[BLE TX] Configuration JSON sent.");
    return;
  }

  // Full / Batch JSON Configuration Update:
  // {"cmd":"SET_CONFIG", "config":{...}}
  if (cmd == "SET_CONFIG") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }

    JsonObject cfgObj = doc["config"].is<JsonObject>() ? doc["config"].as<JsonObject>() : doc.as<JsonObject>();
    DeviceConfig candidate = getActiveConfig();
    bool changed = false;
    const bool needsInitialSchedule = !config.duty1.enabled && !config.duty2.enabled && !config.duty3.enabled;
    JsonObject dutyInput = hasKey(cfgObj, "dutyWindows") && cfgObj["dutyWindows"].is<JsonObject>()
        ? cfgObj["dutyWindows"].as<JsonObject>() : cfgObj;
    const bool hasD1 = hasKey(dutyInput, "D1") || hasKey(dutyInput, "duty1");
    const bool hasD2 = hasKey(dutyInput, "D2") || hasKey(dutyInput, "duty2");
    const bool hasD3 = hasKey(dutyInput, "D3") || hasKey(dutyInput, "duty3");
    if (needsInitialSchedule && !(hasD1 && hasD2 && hasD3)) {
      JsonDocument errorDoc;
      errorDoc["cmd"] = "SET_CONFIG";
      errorDoc["status"] = "FAILED";
      errorDoc["error"] = "INITIAL_DUTY_WINDOWS_REQUIRED";
      String errorStr;
      serializeJson(errorDoc, errorStr);
      notifyJsonLine(errorStr);
      return;
    }

    if (hasKey(cfgObj, "record_sec") || hasKey(cfgObj, "recording_sec") || hasKey(cfgObj, "recordSec") || hasKey(cfgObj, "recordingDurationSec")) {
      candidate.recordingDurationSec = cfgObj["recordSec"] | cfgObj["record_sec"] | cfgObj["recording_sec"] | cfgObj["recordingDurationSec"] | candidate.recordingDurationSec;
      changed = true;
    }
    if (hasKey(cfgObj, "sampleRateHz") || hasKey(cfgObj, "sample_rate") || hasKey(cfgObj, "sampleRate")) {
      candidate.sampleRateHz = cfgObj["sampleRateHz"] | cfgObj["sample_rate"] | cfgObj["sampleRate"] | candidate.sampleRateHz;
      changed = true;
    }
    const bool filterEnabledProvided = hasKey(cfgObj, "filter_enabled") || hasKey(cfgObj, "filterEnabled") || hasKey(cfgObj, "filter_en");
    const bool filterHpfProvided = hasKey(cfgObj, "filter_high_pass_hz") || hasKey(cfgObj, "filterHighPassHz") || hasKey(cfgObj, "filter_hpf");
    const bool filterLpfProvided = hasKey(cfgObj, "filter_low_pass_hz") || hasKey(cfgObj, "filterLowPassHz") || hasKey(cfgObj, "filter_lpf");
    if (filterEnabledProvided) {
      candidate.filterEnabled = cfgObj["filter_enabled"] | cfgObj["filterEnabled"] | cfgObj["filter_en"] | candidate.filterEnabled;
      changed = true;
    }
    if (filterHpfProvided) {
      candidate.filterHighPassHz = cfgObj["filter_high_pass_hz"] | cfgObj["filterHighPassHz"] | cfgObj["filter_hpf"] | candidate.filterHighPassHz;
      changed = true;
    }
    if (filterLpfProvided) {
      candidate.filterLowPassHz = cfgObj["filter_low_pass_hz"] | cfgObj["filterLowPassHz"] | cfgObj["filter_lpf"] | candidate.filterLowPassHz;
      changed = true;
    }
    // Enabling filtering without sending cutoff values means no filter.
    if (filterEnabledProvided && candidate.filterEnabled && !filterHpfProvided && !filterLpfProvided) {
      candidate.filterEnabled = false;
    }
    if (hasKey(cfgObj, "filter_gain") || hasKey(cfgObj, "filterGain")) {
      candidate.filterGain = cfgObj["filter_gain"] | cfgObj["filterGain"] | candidate.filterGain;
      changed = true;
    }
    if (hasKey(cfgObj, "play_en") || hasKey(cfgObj, "playEnabled") || hasKey(cfgObj, "playback_enabled") || hasKey(cfgObj, "playbackEnabled")) {
      candidate.playbackEnabled = cfgObj["playEnabled"] | cfgObj["play_en"] | cfgObj["playback_enabled"] | cfgObj["playbackEnabled"] | candidate.playbackEnabled;
      changed = true;
    }
    if (hasKey(cfgObj, "play_sec") || hasKey(cfgObj, "playSec") || hasKey(cfgObj, "playback_sec") || hasKey(cfgObj, "playbackDurationSec")) {
      candidate.playbackDurationSec = cfgObj["playSec"] | cfgObj["play_sec"] | cfgObj["playback_sec"] | cfgObj["playbackDurationSec"] | candidate.playbackDurationSec;
      changed = true;
    }
    if (hasKey(cfgObj, "play_rep") || hasKey(cfgObj, "playRep") || hasKey(cfgObj, "playback_rep") || hasKey(cfgObj, "playbackRepetitions")) {
      candidate.playbackRepetitions = cfgObj["playRep"] | cfgObj["play_rep"] | cfgObj["playback_rep"] | cfgObj["playbackRepetitions"] | candidate.playbackRepetitions;
      changed = true;
    }
    if (hasKey(cfgObj, "play_vol") || hasKey(cfgObj, "playVol") || hasKey(cfgObj, "playback_vol") || hasKey(cfgObj, "playbackVolume")) {
      candidate.playbackVolume = cfgObj["playVol"] | cfgObj["play_vol"] | cfgObj["playback_vol"] | cfgObj["playbackVolume"] | candidate.playbackVolume;
      changed = true;
    }
    if (hasKey(cfgObj, "playback_file") || hasKey(cfgObj, "play_file") || hasKey(cfgObj, "playbackFile")) {
      const char *pf = cfgObj["playback_file"] | cfgObj["play_file"] | cfgObj["playbackFile"] | candidate.playbackFile;
      if (pf) {
        strncpy(candidate.playbackFile, pf, sizeof(candidate.playbackFile) - 1);
        candidate.playbackFile[sizeof(candidate.playbackFile) - 1] = '\0';
        changed = true;
      }
    }

    auto parseDutyObj = [](JsonObject dObj, DutyWindow &target) {
      if (!dObj.isNull()) {
        if (hasKey(dObj, "enabled")) target.enabled = dObj["enabled"].as<bool>();
        if (hasKey(dObj, "start_hour") || hasKey(dObj, "startHour"))
          target.startHour = dObj["start_hour"] | dObj["startHour"] | target.startHour;
        if (hasKey(dObj, "start_minute") || hasKey(dObj, "startMinute"))
          target.startMinute = dObj["start_minute"] | dObj["startMinute"] | target.startMinute;
        if (hasKey(dObj, "end_hour") || hasKey(dObj, "endHour"))
          target.endHour = dObj["end_hour"] | dObj["endHour"] | target.endHour;
        if (hasKey(dObj, "end_minute") || hasKey(dObj, "endMinute"))
          target.endMinute = dObj["end_minute"] | dObj["endMinute"] | target.endMinute;
      }
    };

    // Support both dutyWindows: { D1: {...}, D2: {...}, D3: {...} } and direct duty1/duty2/duty3
    JsonObject dutyContainer = hasKey(cfgObj, "dutyWindows") && cfgObj["dutyWindows"].is<JsonObject>()
                               ? cfgObj["dutyWindows"].as<JsonObject>()
                               : cfgObj;

    if (hasKey(dutyContainer, "D1")) { parseDutyObj(dutyContainer["D1"].as<JsonObject>(), candidate.duty1); changed = true; }
    else if (hasKey(dutyContainer, "duty1")) { parseDutyObj(dutyContainer["duty1"].as<JsonObject>(), candidate.duty1); changed = true; }

    if (hasKey(dutyContainer, "D2")) { parseDutyObj(dutyContainer["D2"].as<JsonObject>(), candidate.duty2); changed = true; }
    else if (hasKey(dutyContainer, "duty2")) { parseDutyObj(dutyContainer["duty2"].as<JsonObject>(), candidate.duty2); changed = true; }

    if (hasKey(dutyContainer, "D3")) { parseDutyObj(dutyContainer["D3"].as<JsonObject>(), candidate.duty3); changed = true; }
    else if (hasKey(dutyContainer, "duty3")) { parseDutyObj(dutyContainer["duty3"].as<JsonObject>(), candidate.duty3); changed = true; }

    String reason;
    JsonDocument respDoc;
    respDoc["cmd"] = "SET_CONFIG";

    if (changed) {
      if (candidate.filterHighPassHz == 0 && candidate.filterLowPassHz == 0) {
        candidate.filterEnabled = false;
      }
      // Validate candidate configuration before changing NVS
      if (validateConfiguration(candidate, &reason)) {
        // Increment configVersion once and save all in one transaction
        candidate.version = config.version + 1;
        if (!applyFullConfiguration(candidate, &reason)) {
          respDoc["status"] = "FAILED";
          respDoc["error"] = reason;
          String respStr;
          serializeJson(respDoc, respStr);
          notifyRaw(respStr);
          return;
        }

        respDoc["status"] = "OK";
        respDoc["configVersion"] = config.version;

        String respStr;
        serializeJson(respDoc, respStr);
        notifyRaw(respStr);
        Serial0.println("[BLE TX] SET_CONFIG OK: " + respStr);

        // Then publish the usual complete status
        sendStatusResponse();
        return;
      } else {
        respDoc["status"] = "FAILED";
        respDoc["error"] = reason;
      }
    } else {
      respDoc["status"] = "FAILED";
      respDoc["error"] = "No configuration fields recognized";
    }

    String respStr;
    serializeJson(respDoc, respStr);
    notifyRaw(respStr);
    Serial0.println("[BLE TX] SET_CONFIG Error: " + respStr);
    return;
  }

  // 6. JSON Individual or Batch Parameter Update:
  // {"cmd":"SET_PARAM", "param":"RECORD_SEC", "val":30}
  if (cmd == "SET_PARAM") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    String param = jsonString(doc, "param");
    String val = "";
    if (doc["val"].is<const char *>()) val = doc["val"].as<String>();
    else if (doc["val"].is<int>()) val = String(doc["val"].as<int>());
    else if (doc["val"].is<bool>()) val = doc["val"].as<bool>() ? "1" : "0";

    String reason;
    String committedVal;
    bool ok = setConfigurationParameter(param, val, &reason, &committedVal);

    JsonDocument respDoc;
    respDoc["cmd"] = "PARAM_UPDATE_RESP";
    respDoc["param"] = param;
    respDoc["success"] = ok;
    if (ok) {
      respDoc["value"] = committedVal;
      respDoc["version"] = config.version;
    } else {
      respDoc["error"] = reason;
    }

    String respStr;
    serializeJson(respDoc, respStr);
    notifyRaw(respStr);
    Serial0.println("[BLE TX] " + respStr);
    return;
  }

  // Explicit GPS Fetch request from Mobile App:
  // {"cmd":"FETCH_GPS"} or {"cmd":"FETCH_GPS", "timeoutSec":120}
  if (cmd == "FETCH_GPS" || payload == "FETCH_GPS") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    unsigned long timeoutMs = GPS_FIX_TIMEOUT_MS;
    if (doc["timeoutSec"].is<int>()) {
      int tSec = doc["timeoutSec"].as<int>();
      if (tSec >= 5 && tSec <= 300) timeoutMs = (unsigned long)tSec * 1000UL;
    }

    notifyRaw("{\"cmd\":\"FETCH_GPS\",\"status\":\"IN_PROGRESS\"}");
    Serial0.println("[BLE] Explicit GPS fetch requested by mobile app.");

    float lat = 0.0, lon = 0.0;
    bool fix = readGPSFix(lat, lon, timeoutMs, true);

    JsonDocument gpsDoc;
    gpsDoc["cmd"] = "GPS_DATA";
    gpsDoc["status"] = fix ? "OK" : "TIMEOUT";
    gpsDoc["gpsActive"] = fix;
    gpsDoc["latitude"] = lat;
    gpsDoc["longitude"] = lon;
    gpsDoc["rtcTime"] = rtc.now().unixtime();

    String gpsOut;
    serializeJson(gpsDoc, gpsOut);
    notifyRaw(gpsOut);
    Serial0.println("[BLE TX] GPS data sent: " + gpsOut);
    return;
  }

  // Legacy JSON GET command
  if (cmd == "GET") {
    if (!gAuthenticated) { notifyRaw("AUTH_REQUIRED"); return; }
    sendStatusResponse();
    return;
  }

  // SD-Card Status
  if (cmd == "SD_STATUS") {
    sendSdStatus();
    return;
  }

  // SD-Card File Browsing
  if (cmd == "LIST_FILES") {
    String path = jsonString(doc, "path");
    if (path.length() == 0) path = "/";
    listDirectory(path);
    return;
  }

  // File Download
  if (cmd == "DOWNLOAD_FILE") {
    String path = jsonString(doc, "path");
    if (path.length() == 0) path = jsonString(doc, "file");
    String transferId = jsonString(doc, "transferId");
    downloadFile(path, transferId);
    return;
  }

  // Disconnect
  if (cmd == "DISCONNECT") {
    gAuthenticated = false;
    notifyRaw("DISCONNECT_ACK");
    if (gServer != nullptr) {
      for (uint16_t connId : gServer->getPeerDevices()) {
        gServer->disconnect(connId);
      }
    }
    return;
  }

  notifyRaw("UNKNOWN_COMMAND");
}

class ServerCallbacks final : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer *server, NimBLEConnInfo &connInfo) override {
    (void)server; (void)connInfo;
    gBleConnected = true;
    gDisconnectPending = false;
    gAdvertising = false;
    gAuthenticated = false;
    if (gCommandQueue != nullptr) {
      xQueueReset(gCommandQueue);
    }
    gRxJsonBuffer = "";
    Serial0.println("[BLE] Client connected. Awaiting authentication...");
  }

  void onDisconnect(NimBLEServer *server, NimBLEConnInfo &connInfo, int reason) override {
    (void)server; (void)connInfo;
    Serial0.printf("[BLE] Client disconnected. Reason=%d\n", reason);
    gBleConnected = false;
    gAuthenticated = false;
    gFileTransferActive = false;

    if (gUploadState.inProgress) {
      if (gUploadState.tempFile) gUploadState.tempFile.close();
      if (SD.exists(gUploadState.tempPath.c_str())) SD.remove(gUploadState.tempPath.c_str());
      gUploadState.inProgress = false;
      gUploadState.targetFilename = "";
      gUploadState.tempPath = "";
      gUploadState.expectedSize = 0;
      gUploadState.receivedBytes = 0;
      Serial0.println("[Upload] Disconnected during upload. Temp file discarded.");
    }

    digitalWrite(PIN_LED_GREEN, LOW);
    digitalWrite(PIN_LED_RED, LOW);
    if (gCommandQueue != nullptr) {
      xQueueReset(gCommandQueue);
    }
    gRxJsonBuffer = "";
    gDisconnectPending = true;
  }
};

class RxCallbacks final : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic *characteristic, NimBLEConnInfo &connInfo) override {
    (void)connInfo;
    String received = characteristic->getValue();
    if (received.length() == 0) return;

    // Binary upload chunk handler:
    // When an upload is in progress and packet is binary or starts with chunk marker
    if (gUploadState.inProgress && gUploadState.tempFile) {
      // If client sends JSON abort:
      if (received.startsWith("{\"cmd\":\"ABORT_UPLOAD\"") || received.startsWith("ABORT_UPLOAD")) {
        gUploadState.tempFile.close();
        SD.remove(gUploadState.tempPath.c_str());
        gUploadState.inProgress = false;
        gFileTransferActive = false;
        notifyRaw("{\"cmd\":\"UPLOAD_ABORTED\"}");
        return;
      }

      // Check if this write is the finalization or data chunk
      const uint8_t *bytes = (const uint8_t *)received.c_str();
      size_t len = received.length();

      // Check if it's a binary chunk (offset 4 bytes + payload)
      if (len > 4 && len <= (FILE_CHUNK_BYTES + 4)) {
        uint32_t chunkOffset = (uint32_t)bytes[0] | ((uint32_t)bytes[1] << 8) | ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24);
        const uint8_t *chunkData = bytes + 4;
        size_t chunkLen = len - 4;

        if (chunkOffset > gUploadState.expectedSize || (chunkOffset + chunkLen) > gUploadState.expectedSize) {
          Serial0.println("[Upload] Chunk offset out of bounds; ignoring.");
          return;
        }

        gUploadState.tempFile.seek(chunkOffset);
        gUploadState.tempFile.write(chunkData, chunkLen);
        gUploadState.receivedBytes = max(gUploadState.receivedBytes, chunkOffset + (uint32_t)chunkLen);

        // Check if upload is complete
        if (gUploadState.receivedBytes >= gUploadState.expectedSize) {
          gUploadState.tempFile.flush();
          gUploadState.tempFile.close();

          // Validate WAV integrity & format before replacing target file
          File checkF = SD.open(gUploadState.tempPath.c_str(), FILE_READ);
          bool validWav = false;
          if (checkF) {
            char tag[4];
            if (checkF.read((uint8_t *)tag, 4) == 4 && memcmp(tag, "RIFF", 4) == 0) {
              checkF.seek(8);
              if (checkF.read((uint8_t *)tag, 4) == 4 && memcmp(tag, "WAVE", 4) == 0) {
                validWav = true;
              }
            }
            checkF.close();
          }

          JsonDocument compDoc;
          compDoc["cmd"] = "UPLOAD_STATUS";
          compDoc["fileName"] = gUploadState.targetFilename;

          if (validWav) {
            // Safe rename / replace
            if (SD.exists(gUploadState.targetFilename.c_str())) {
              SD.remove(gUploadState.targetFilename.c_str());
            }
            // SD.rename is supported on esp32 SD library, fallback copy if needed
            bool renamed = SD.rename(gUploadState.tempPath.c_str(), gUploadState.targetFilename.c_str());
            if (!renamed) {
              // Copy over
              File src = SD.open(gUploadState.tempPath.c_str(), FILE_READ);
              File dst = SD.open(gUploadState.targetFilename.c_str(), FILE_WRITE);
              if (src && dst) {
                uint8_t buf[256];
                while (src.available()) {
                  size_t r = src.read(buf, sizeof(buf));
                  dst.write(buf, r);
                }
                renamed = true;
              }
              if (src) src.close();
              if (dst) dst.close();
              SD.remove(gUploadState.tempPath.c_str());
            }

            compDoc["status"] = renamed ? "UPLOAD_COMPLETE" : "RENAME_FAILED";
            compDoc["size"] = gUploadState.receivedBytes;
            Serial0.printf("[Upload] SUCCESS: %s stored (%lu bytes)\n", gUploadState.targetFilename.c_str(), (unsigned long)gUploadState.receivedBytes);
          } else {
            SD.remove(gUploadState.tempPath.c_str());
            compDoc["status"] = "INVALID_WAV_FORMAT";
            Serial0.println("[Upload] REJECTED: Corrupt or non-WAV upload.");
          }

          gUploadState.inProgress = false;
          gFileTransferActive = false;
          String compStr;
          serializeJson(compDoc, compStr);
          notifyRaw(compStr);
          return;
        }

        // Send periodic chunk progress notification
        return;
      }
    }

    // A long JSON command may arrive as multiple GATT writes. Keep appending
    // JSON fragments until its outer object is complete, then queue once.
    if (gRxJsonBuffer.length() > 0 || received.startsWith("{")) {
      if (gRxJsonBuffer.length() == 0) gRxJsonBuffer.reserve(MAX_COMMAND_BYTES);
      if (gRxJsonBuffer.length() + received.length() > MAX_COMMAND_BYTES) {
        Serial0.println("[BLE] Fragmented JSON command exceeds command limit; discarded.");
        gRxJsonBuffer = "";
        return;
      }
      gRxJsonBuffer += received;

      int depth = 0;
      bool inString = false;
      bool escaped = false;
      for (size_t i = 0; i < gRxJsonBuffer.length(); ++i) {
        const char c = gRxJsonBuffer[i];
        if (inString) {
          if (escaped) escaped = false;
          else if (c == '\\') escaped = true;
          else if (c == '"') inString = false;
        } else if (c == '"') {
          inString = true;
        } else if (c == '{') {
          ++depth;
        } else if (c == '}') {
          if (--depth < 0) {
            Serial0.println("[BLE] Malformed fragmented JSON; discarded.");
            gRxJsonBuffer = "";
            return;
          }
        }
      }
      if (depth != 0 || inString) return;

      received = gRxJsonBuffer;
      gRxJsonBuffer = "";
    }

    if (received.length() > MAX_COMMAND_BYTES) {
      Serial0.println("[BLE] Command exceeds command limit; discarded.");
      return;
    }

    BleCommandMessage message{};
    memcpy(message.payload, received.c_str(), received.length());
    message.payload[received.length()] = '\0';

    if (gCommandQueue != nullptr) {
        if (xQueueSend(gCommandQueue, &message, 0) != pdTRUE) {
          Serial0.println("[BLE] Command queue full; command dropped.");
        }
    }
  }
};

void setupBle() {
  gpio_reset_pin((gpio_num_t)PIN_PAIR_BUTTON);
  pinMode(PIN_PAIR_BUTTON, INPUT_PULLUP);
  gpio_reset_pin((gpio_num_t)PIN_LED_RED);
  gpio_reset_pin((gpio_num_t)PIN_LED_GREEN);
  pinMode(PIN_LED_RED, OUTPUT);
  pinMode(PIN_LED_GREEN, OUTPUT);
  setLeds(false, false);

  esp_timer_create_args_t ledTimerArgs = {};
  ledTimerArgs.callback = &ledTimerCallback;
  ledTimerArgs.name = "ble_led";
  if (esp_timer_create(&ledTimerArgs, &gLedTimer) == ESP_OK &&
      esp_timer_start_periodic(gLedTimer, 50 * 1000) == ESP_OK) {
    gLedTimerActive = true;
  } else {
    Serial0.println("[BLE] LED timer unavailable; using main-loop LED updates.");
  }

  gCommandQueue = xQueueCreate(16, sizeof(BleCommandMessage));
  initializePassword();
  getPermanentDeviceId();
  gBleDeviceName = IdentityManager::isProvisioned() ? getBleDeviceName() : PROVISIONING_BLE_NAME;

  NimBLEDevice::init(gBleDeviceName.c_str());
  NimBLEDevice::setMTU(512);

  gServer = NimBLEDevice::createServer();
  gServer->setCallbacks(new ServerCallbacks());

  NimBLEService *service = gServer->createService(SERVICE_UUID);
  gTx = service->createCharacteristic(TX_UUID, NIMBLE_PROPERTY::NOTIFY);
  gRx = service->createCharacteristic(RX_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  gRx->setCallbacks(new RxCallbacks());

  gServer->start();

  NimBLEAdvertising *advertising = NimBLEDevice::getAdvertising();
  advertising->addServiceUUID(SERVICE_UUID);
  advertising->setName(gBleDeviceName.c_str());
  advertising->enableScanResponse(true);
  advertising->setMinInterval(32); // 20ms
  advertising->setMaxInterval(64); // 40ms
  advertising->stop();
  gAdvertising = false;
}

void updatePairButton() {
  const bool down = (digitalRead(PIN_PAIR_BUTTON) == LOW);
  const uint32_t now = millis();

  if (down && !gButtonWasDown) {
    gButtonDownAt = now;
    gButtonTriggered = false;
    Serial0.println("[BTN] Pair button pressed (LOW).");
  }

  if (down && !gButtonTriggered && (now - gButtonDownAt >= PAIR_HOLD_MS)) {
    gButtonTriggered = true;
    Serial0.println("[BTN] Hold threshold reached — starting BLE advertising.");
    if (!gBleConnected) startAdvertisingWindow("physical button");
  }

  // Factory reset: hold button for 10+ seconds
  if (down && gButtonTriggered && (now - gButtonDownAt >= 10000UL)) {
    Serial0.println("[SECURITY] Button held 10s — resetting BLE password to default.");
    gPrefs.begin("security", false);
    gPrefs.remove("ble_password");
    gPrefs.end();
    gBlePassword = DEFAULT_BLE_PASSWORD;
    // Blink both LEDs to confirm reset
    for (int i = 0; i < 6; i++) {
      setLeds(i % 2 == 0, i % 2 != 0);
      delay(200);
    }
    setLeds(false, false);
    gButtonTriggered = false; // prevent re-trigger
    gButtonDownAt = now;      // reset timer
  }

  if (!down && gButtonWasDown) {
    gButtonDownAt = 0;
    gButtonTriggered = false;
    Serial0.println("[BTN] Pair button released (HIGH).");
  }
  gButtonWasDown = down;
}

void updateAdvertisingWindow() {
  if (gDisconnectPending) {
    gDisconnectPending = false;
    startAdvertisingWindow("client disconnected");
  }

  if (gAdvertising && !gBleConnected && (millis() - gAdvertisingStartedAt >= ADV_WINDOW_MS)) {
    stopAdvertisingWindow();
  }
}

void handleBleLoop() {
  updatePairButton();
  updateAdvertisingWindow();
  if (!gLedTimerActive) updateLeds();

  BleCommandMessage message;
  if (gCommandQueue != nullptr) {
    while (xQueueReceive(gCommandQueue, &message, 0) == pdTRUE) {
      processCommand(String(message.payload));
      if (!gBleConnected) break;
    }
  }
}

bool isBleActive() {
  return gBleConnected || gAdvertising || gFileTransferActive;
}

bool isBleConnected() {
  return gBleConnected;
}

bool isFileTransferActive() {
  return gFileTransferActive;
}

void startBleAdvertising() {
  startAdvertisingWindow("provisioning/command");
}
