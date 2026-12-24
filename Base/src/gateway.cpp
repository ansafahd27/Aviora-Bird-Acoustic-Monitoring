#include "gateway.h"
#include <time.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <ArduinoJson.h>
#include "addons/TokenHelper.h"
#include "addons/RTDBHelper.h"
#include "provisioning.h"
#include "lora_protocol.h"
#include "aru_registry.h"
#include "sd_storage.h"

namespace Aviora {

// ============================================================
// OBJECTS & GLOBALS
// ============================================================
static FirebaseData fbdo;
static FirebaseAuth auth;
static FirebaseConfig fbConfig;
static WebServer dashboardServer(80);

static unsigned long lastFirebasePoll = 0;
static unsigned long lastHeartbeatTime = 0;
static const unsigned long FIREBASE_HEARTBEAT_INTERVAL = 30000; // 30 seconds status refresh
static unsigned long lastAuthRetryMs = 0;
static unsigned long authBackoffMs = 5000;
static const unsigned long AUTH_BACKOFF_MAX_MS = 60000;

static bool configPendingTransmission = false;
static bool waitingForConfigAck = false;
static String pendingCommandId = "";
static String pendingCommandVersion = "";
static String pendingConfigPacket = "";
static String pendingTargetAruId = "";
static unsigned long configSentTimestamp = 0;
static uint8_t configRetryCount = 0;
static const uint8_t MAX_CONFIG_RETRIES = 3;
static const unsigned long CONFIG_ACK_TIMEOUT_MS = 25000; // 25s timeout waiting for ARU ACK

static bool sdReady = false;
static bool loraReady = false;
static bool inaReady = false;
static bool timeReady = false;

// Organization and device metadata from NVS
static SavedConfig activeConfig;
static AruRegistry aruRegistry;
static uint32_t txSeqCounter = 1;
static uint64_t lastSyncEpochMs = 0;
static bool firebaseStarted = false;
static bool previousWifiConnected = false;

static uint64_t epochMs() {
  time_t now = time(nullptr);
  if (now < 100000) return 0;
  return (uint64_t)now * 1000ULL;
}

// Dashboard counters & metrics
static volatile uint32_t rxPacketCount = 0;
static volatile uint32_t rxDroppedCount = 0;
static uint32_t txPacketCount = 0;
static uint32_t firebaseCommandCount = 0;
static uint32_t firebaseStateUpdateCount = 0;
static String lastIncomingPacket = "";
static String lastOutgoingPacket = "";
static String lastFirebaseCommand = "";
static String lastFirebaseEvent = "";
static int lastRSSI = 0;
static float lastSNR = 0.0f;
static String lastStatusState = "--";
static String lastStatusARU = "--";
static int lastBatteryPercent = -1;
static int lastSDFreePercent = -1;

struct RxItem {
  char packet[RX_PACKET_MAX + 1];
  int16_t rssi;
  float snr;
};

static volatile RxItem rxQueue[RX_QUEUE_SIZE];
static volatile uint8_t rxHead = 0;
static volatile uint8_t rxTail = 0;

static DeviceConfig currentConfig;

#define INA219_REG_CONFIG 0x00
#define INA219_REG_BUSV   0x02
#define INA219_CONFIG_DEFAULT 0x399F

// Deduplication state
static String lastProcessedCommandId = "";
static String lastProcessedCommandResult = "";

// Forward declarations
static void auditLog(const String &direction, const String &source, const String &packet, int rssi = 0, float snr = 0.0f);
static bool sendLoRaPacket(const String &packet, const String &auditSource = "LORA_TX");

// ============================================================
// CRC-16/MODBUS
// ============================================================
static uint16_t crc16_modbus(const String &data) {
  uint16_t crc = 0xFFFF;
  for (size_t i = 0; i < data.length(); i++) {
    crc ^= (uint8_t)data[i];
    for (uint8_t j = 0; j < 8; j++) {
      if (crc & 0x0001) crc = (crc >> 1) ^ 0xA001;
      else crc >>= 1;
    }
  }
  return crc;
}

static String crcToHex(uint16_t crc) {
  char buffer[5];
  snprintf(buffer, sizeof(buffer), "%04X", crc);
  return String(buffer);
}

static String addCRC(const String &packetWithoutCRC) {
  return packetWithoutCRC + "|" + crcToHex(crc16_modbus(packetWithoutCRC));
}

static bool verifyCRC(const String &packet, String &payloadOut, String &receivedOut) {
  int last = packet.lastIndexOf('|');
  if (last <= 0) return false;
  payloadOut = packet.substring(0, last);
  receivedOut = packet.substring(last + 1);
  receivedOut.trim();
  if (receivedOut.length() != 4) return false;
  String expected = crcToHex(crc16_modbus(payloadOut));
  return receivedOut.equalsIgnoreCase(expected);
}

// ============================================================
// UTILITIES
// ============================================================
static String jsonEscape(String s) {
  s.replace("\\", "\\\\");
  s.replace("\"", "\\\"");
  s.replace("\r", "\\r");
  s.replace("\n", "\\n");
  return s;
}

static int splitFields(const String &packet, String fields[], int maxFields) {
  int count = 0;
  int start = 0;
  for (int i = 0; i <= packet.length() && count < maxFields; i++) {
    if (i == packet.length() || packet[i] == '|') {
      fields[count++] = packet.substring(start, i);
      start = i + 1;
    }
  }
  return count;
}

static String cleanTimeString(String value) {
  value.trim();
  value.replace("`", "");
  value.replace("'", "");
  value.replace("\"", "");
  value.trim();
  int colon = value.indexOf(':');
  if (colon < 0) return "00:00";
  int hour = value.substring(0, colon).toInt();
  int minute = value.substring(colon + 1).toInt();
  if (hour < 0 || hour > 23) hour = 0;
  if (minute < 0 || minute > 59) minute = 0;
  char b[6];
  snprintf(b, sizeof(b), "%02d:%02d", hour, minute);
  return String(b);
}

static bool parseTime(const String &timeString, int &hour, int &minute) {
  String clean = cleanTimeString(timeString);
  int colon = clean.indexOf(':');
  if (colon < 0) return false;
  hour = clean.substring(0, colon).toInt();
  minute = clean.substring(colon + 1).toInt();
  return hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59;
}

static String gatewayDateTime(bool compact = false) {
  struct tm timeinfo;
  if (!getLocalTime(&timeinfo, 100)) {
    return "TIME_UNSYNCED";
  }

  char buf[32];
  if (compact) {
    strftime(buf, sizeof(buf), "%Y%m%d_%H%M%S", &timeinfo);
  } else {
    strftime(buf, sizeof(buf), "%Y-%m-%d %H:%M:%S", &timeinfo);
  }
  return String(buf);
}

static String firebaseStatusName(const String &code) {
  if (code == "ACT") return "Active";
  if (code == "HB")  return "Heartbeat";
  if (code == "EMG") return "Emergency";
  return code;
}

static void setupTime() {
  configTime(19800, 0, "pool.ntp.org", "time.nist.gov", "time.google.com");
  struct tm timeinfo;
  Serial.print("[TIME] Synchronizing Sri Lanka time");
  for (int i = 0; i < 20; i++) {
    if (getLocalTime(&timeinfo, 500)) {
      timeReady = true;
      Serial.println();
      Serial.print("[TIME] READY: ");
      Serial.println(gatewayDateTime());
      return;
    }
    Serial.print('.');
    delay(250);
  }
  Serial.println();
  Serial.println("[TIME] NTP sync not available; timestamps will show TIME_UNSYNCED");
}

// ============================================================
// INA219 BATTERY MONITOR
// ============================================================
static void ina219Write16(uint8_t reg, uint16_t value) {
  Wire.beginTransmission(INA219_ADDR);
  Wire.write(reg);
  Wire.write((value >> 8) & 0xFF);
  Wire.write(value & 0xFF);
  inaReady = (Wire.endTransmission() == 0);
}

static bool ina219Read16(uint8_t reg, uint16_t &value) {
  Wire.beginTransmission(INA219_ADDR);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(INA219_ADDR, (uint8_t)2) != 2) return false;
  value = ((uint16_t)Wire.read() << 8) | Wire.read();
  return true;
}

static void setupINA219() {
  Wire.begin(INA219_SDA, INA219_SCL);
  Wire.setClock(100000);
  Wire.beginTransmission(INA219_ADDR);
  if (Wire.endTransmission() != 0) {
    Serial.println("[INA219] NOT FOUND at 0x40");
    inaReady = false;
    return;
  }
  ina219Write16(INA219_REG_CONFIG, INA219_CONFIG_DEFAULT);
  inaReady = true;
  Serial.println("[INA219] Base battery monitor ready | SDA=21 SCL=22");
}

static float readBaseBatteryVoltage() {
  uint16_t raw;
  if (!inaReady || !ina219Read16(INA219_REG_BUSV, raw)) return 0.0f;
  return (float)(raw >> 3) * 0.004f;
}

static int batteryPercentFromVoltage(float voltage) {
  if (voltage <= 0.0f) return -1;
  int pct = (int)(((voltage - 3.30f) / (4.20f - 3.30f)) * 100.0f);
  return constrain(pct, 0, 100);
}

static int readBaseBatteryPercent() {
  return batteryPercentFromVoltage(readBaseBatteryVoltage());
}

static int lastKnownSDFreePercent = -1;

static int readBaseSDFreePercent() {
  if (!sdReady) return -1;
  digitalWrite(LORA_SS, HIGH);
  uint64_t total = SD.totalBytes();
  uint64_t used = SD.usedBytes();
  if (total == 0 || used > total) return lastKnownSDFreePercent;
  lastKnownSDFreePercent = (int)(((total - used) * 100ULL) / total);
  return lastKnownSDFreePercent;
}

// ============================================================
// SD CARD LOGGING (status.txt, commands.txt, log.txt)
// ============================================================
static void appendSD(const char *filename, const String &line) {
  if (!sdReady) return;
  digitalWrite(LORA_SS, HIGH);
  File f = SD.open(filename, FILE_WRITE); // FILE_WRITE in Arduino SD appends to existing file or creates if absent
  if (f) {
    f.println(line);
    f.flush();
    f.close();
  }
  digitalWrite(SD_CS, HIGH);
  digitalWrite(LORA_SS, HIGH);
}

// Log general system operations, connectivity, and radio traffic to log.txt
static void auditLog(const String &direction, const String &source, const String &packet, int rssi, float snr) {
  String line = "[" + gatewayDateTime() + "][" + direction + "][" + source + "] " + packet;
  if (rssi != 0 || snr != 0.0f) {
    line += " (RSSI=" + String(rssi) + " SNR=" + String(snr, 2) + ")";
  }
  if (line.length() > AUDIT_MAX_LINE) line = line.substring(0, AUDIT_MAX_LINE);

  Serial.println("[LOG] " + line);
  appendSD("/log.txt", line);
}

// Log incoming ARU status packets to status.txt
static void logSDStatus(const String &packet) {
  String line = "[" + gatewayDateTime() + "] " + packet;
  appendSD("/status.txt", line);
}

// Log command lifecycle (PENDING, TRANSMITTED, EXECUTED, FAILED) to commands.txt
static void logSDCommand(const String &commandId, const String &targetAru, const String &type, const String &status, const String &details) {
  char buf[256];
  snprintf(buf, sizeof(buf), "[%s] CMD=%s | ARU=%s | TYPE=%s | STATUS=%s | %s",
           gatewayDateTime().c_str(),
           commandId.c_str(),
           targetAru.c_str(),
           type.c_str(),
           status.c_str(),
           details.c_str());
  appendSD("/commands.txt", String(buf));
}

static void logSDError(const String &module, const String &errorMsg) {
  String line = "[ERROR][" + module + "] " + errorMsg;
  Serial.println(line);
  auditLog("ERROR", module, errorMsg, 0, 0.0f);
}

static void setupSD() {
  Serial.println("\n[SD] Initializing...");
  pinMode(SD_CS, OUTPUT);
  digitalWrite(SD_CS, HIGH);
  pinMode(LORA_SS, OUTPUT);
  digitalWrite(LORA_SS, HIGH);
  SPI.end();
  delay(100);
  SPI.begin(SPI_SCK, SPI_MISO, SPI_MOSI);
  delay(150);

  if (!SD.begin(SD_CS, SPI, SD_INIT_SPEED_HZ)) {
    Serial.println("[SD] 4MHz failed, retrying 1MHz...");
    if (!SD.begin(SD_CS, SPI, 1000000UL)) {
      Serial.println("[SD] FAILED");
      sdReady = false;
      return;
    }
  }
  digitalWrite(SD_CS, HIGH);
  if (SD.cardType() == CARD_NONE) {
    Serial.println("[SD] No card detected");
    sdReady = false;
    return;
  }

  // Initialize log.txt
  digitalWrite(LORA_SS, HIGH);
  File f = SD.open("/log.txt", FILE_WRITE);
  if (!f) {
    Serial.println("[SD] log.txt open test failed");
    sdReady = false;
    return;
  }
  f.printf("[%s][SYSTEM][BOOT] BASE_READY | BaseID=%s\n", gatewayDateTime().c_str(), getBaseId().c_str());
  f.flush();
  f.close();
  digitalWrite(SD_CS, HIGH);
  digitalWrite(LORA_SS, HIGH);

  sdReady = true;
  Serial.printf("[SD] READY | Free=%d%%\n", readBaseSDFreePercent());
}

// ============================================================
// FIREBASE HELPERS & PARSING
// ============================================================
static int readFirebaseInt(FirebaseJson &json, const String &path, int defaultValue) {
  FirebaseJsonData data;
  if (json.get(data, path) && data.success) {
    if (data.typeNum == FirebaseJson::JSON_INT) return data.intValue;
    if (data.typeNum == FirebaseJson::JSON_DOUBLE) return (int)data.doubleValue;
    if (data.typeNum == FirebaseJson::JSON_BOOL) return data.boolValue ? 1 : 0;
    if (data.typeNum == FirebaseJson::JSON_STRING) return data.stringValue.toInt();
  }
  return defaultValue;
}

static bool readFirebaseBool(FirebaseJson &json, const String &path, bool defaultValue) {
  FirebaseJsonData data;
  if (json.get(data, path) && data.success) {
    if (data.typeNum == FirebaseJson::JSON_BOOL) return data.boolValue;
    if (data.typeNum == FirebaseJson::JSON_INT) return data.intValue != 0;
    if (data.typeNum == FirebaseJson::JSON_STRING) {
      String v = data.stringValue; v.toLowerCase();
      if (v == "true" || v == "1") return true;
      if (v == "false" || v == "0") return false;
    }
  }
  return defaultValue;
}

static String readFirebaseString(FirebaseJson &json, const String &path, const String &defaultValue) {
  FirebaseJsonData data;
  if (json.get(data, path) && data.success) {
    if (data.typeNum == FirebaseJson::JSON_STRING) return data.stringValue;
    if (data.typeNum == FirebaseJson::JSON_INT) return String(data.intValue);
    if (data.typeNum == FirebaseJson::JSON_DOUBLE) return String(data.doubleValue);
  }
  return defaultValue;
}

static void readDuty(FirebaseJson &json, const String &dutyName, DutyConfig &duty) {
  String base = "configuration/" + dutyName;
  duty.enabled = readFirebaseBool(json, base + "Enabled", false);
  duty.startText = cleanTimeString(readFirebaseString(json, base + "Start", "00:00"));
  duty.endText = cleanTimeString(readFirebaseString(json, base + "End", "00:00"));
  parseTime(duty.startText, duty.startHour, duty.startMinute);
  parseTime(duty.endText, duty.endHour, duty.endMinute);
}

// ============================================================
// LoRa RX INTERRUPT QUEUE
// ============================================================
static void IRAM_ATTR onLoRaReceive(int packetSize) {
  if (packetSize <= 0) return;

  uint8_t nextHead = (rxHead + 1) % RX_QUEUE_SIZE;
  if (nextHead == rxTail) {
  rxDroppedCount = rxDroppedCount + 1;
    while (LoRa.available()) LoRa.read();
    return;
  }

  RxItem &item = (RxItem&)rxQueue[rxHead];
  int len = 0;
  while (LoRa.available() && len < RX_PACKET_MAX) {
    item.packet[len++] = (char)LoRa.read();
  }
  item.packet[len] = '\0';
  item.rssi = (int16_t)LoRa.packetRssi();
  item.snr = LoRa.packetSnr();
  rxHead = nextHead;
  rxPacketCount = rxPacketCount + 1;
}

static bool popRxPacket(String &packet, int &rssi, float &snr) {
  noInterrupts();
  if (rxTail == rxHead) {
    interrupts();
    return false;
  }
  RxItem local;
  memcpy(&local, (const void*)&rxQueue[rxTail], sizeof(RxItem));
  rxTail = (rxTail + 1) % RX_QUEUE_SIZE;
  interrupts();

  packet = String(local.packet);
  rssi = local.rssi;
  snr = local.snr;
  return true;
}

// ============================================================
// LoRa DRIVER
// ============================================================
static void setupLoRa() {
  Serial.println("\n[LoRa] Initializing...");
  pinMode(SD_CS, OUTPUT); digitalWrite(SD_CS, HIGH);
  pinMode(LORA_SS, OUTPUT); digitalWrite(LORA_SS, HIGH);
  LoRa.setPins(LORA_SS, LORA_RST, LORA_DIO0);

  if (!LoRa.begin(LORA_FREQUENCY)) {
    Serial.println("[LoRa] BEGIN FAILED");
    loraReady = false;
    return;
  }
  LoRa.setSpreadingFactor(LORA_SF);
  LoRa.setSignalBandwidth(LORA_BW);
  LoRa.setCodingRate4(LORA_CR);
  LoRa.setSyncWord(activeConfig.syncWord);
  LoRa.setPreambleLength(LORA_PREAMBLE);
  LoRa.enableCrc();
  LoRa.onReceive(onLoRaReceive);
  loraReady = true;
  LoRa.receive();
  Serial.println("[LoRa] READY | 433MHz | SF7 | BW125kHz | SWCRC=MODBUS/A001");
}

static bool sendLoRaPacket(const String &packet, const String &auditSource) {
  if (!loraReady) return false;

  digitalWrite(SD_CS, HIGH);
  Serial.println("\n[LoRa TX] " + packet);
  LoRa.idle();
  int result = LoRa.beginPacket();
  if (result != 1) {
    Serial.println("[LoRa] beginPacket FAILED");
    LoRa.receive();
    return false;
  }
  LoRa.print(packet);
  result = LoRa.endPacket();
  LoRa.receive();

  if (result != 1) {
    Serial.println("[LoRa] TX FAILED");
    auditLog("OUT_FAIL", auditSource, packet);
    return false;
  }

  txPacketCount++;
  lastOutgoingPacket = packet;
  auditLog("OUT", auditSource, packet);
  return true;
}

static void sendStatusACK(uint16_t dstAddr, uint32_t ackSeq) {
  delay(50); // Allow ARU radio to switch from TX to RX mode
  String pkt = encodeLoRaAck(activeConfig.loraAddress, dstAddr, txSeqCounter++, ackSeq, "OK", activeConfig.loraNetworkId);
  sendLoRaPacket(pkt);
}

// ============================================================
// FIREBASE COMMAND / STATE
// ============================================================
struct PendingCmdState {
  bool pending = false;
  String state;
  String message;
  String aruId;
  String cmdId;
};
static PendingCmdState pendingCmdState;

static void updateCommandState(const String &state, const String &message, const String &aruId, const String &cmdId = "") {
  if (xPortGetCoreID() != 0) {
    pendingCmdState.state = state;
    pendingCmdState.message = message;
    pendingCmdState.aruId = aruId;
    pendingCmdState.cmdId = cmdId;
    pendingCmdState.pending = true;
    return;
  }
  if (!Firebase.ready()) return;

  // 1. Update under /commands/{aruId} (individual target ARU node)
  String basePath = "/aviora/organizations/" + activeConfig.organizationId + "/bases/" + getBaseId() + "/commands/" + aruId;
  FirebaseJson current;
  current.set("status", state);
  current.set("lastMessage", message);
  current.set("lastMessageAt", gatewayDateTime());

  Firebase.updateNode(fbdo, basePath, current);

  // 2. Also update under /commands/current if it matches the active command
  String currentPath = "/aviora/organizations/" + activeConfig.organizationId + "/bases/" + getBaseId() + "/commands/current";
  FirebaseJson currentCmd;
  currentCmd.set("status", state);
  currentCmd.set("executionResult", message);
  currentCmd.set("updatedAt", gatewayDateTime());
  if (state == "EXECUTED" || state == "APPLIED" || state == "SUCCESS") {
    currentCmd.set("executedAt", gatewayDateTime());
  }
  Firebase.updateNode(fbdo, currentPath, currentCmd);

  // 3. If command ID is known, also record under command history: /commands/history/{cmdId}
  String activeId = cmdId.length() ? cmdId : pendingCommandId;
  if (activeId.length() > 0) {
    String historyPath = "/aviora/organizations/" + activeConfig.organizationId + "/bases/" + getBaseId() + "/commands/history/" + activeId;
    FirebaseJson hist;
    hist.set("status", state);
    hist.set("result", message);
    hist.set("targetAruId", aruId);
    hist.set("completedAt", gatewayDateTime());
    Firebase.updateNode(fbdo, historyPath, hist);
  }

  firebaseStateUpdateCount++;
  lastFirebaseEvent = state + ": " + message;
  auditLog("OUT", "FIREBASE_STATE", basePath + " | status=" + state + " | " + message);

  if (state == "EXECUTED" || state == "FAILED") {
    lastProcessedCommandId = activeId;
    lastProcessedCommandResult = state;
  }
}

static void clearPendingConfiguration() {
  configPendingTransmission = false;
  waitingForConfigAck = false;
  pendingCommandId = "";
  pendingCommandVersion = "";
  pendingConfigPacket = "";
  pendingTargetAruId = "";
  configSentTimestamp = 0;
  configRetryCount = 0;
}

static bool sendPendingCFG() {
  if (!configPendingTransmission || waitingForConfigAck) return false;
  Serial.printf("[LoRa] Sending CFG packet for %s (attempt %d/%d)\n",
                pendingTargetAruId.c_str(), configRetryCount + 1, MAX_CONFIG_RETRIES);
  if (sendLoRaPacket(pendingConfigPacket)) {
    waitingForConfigAck = true;
    configSentTimestamp = millis();
    updateCommandState("SENT", "CFG transmitted to ARU (attempt " + String(configRetryCount + 1) + ")", pendingTargetAruId);
    return true;
  }
  return false;
}

static void checkCommandAckTimeout() {
  if (!waitingForConfigAck) return;

  if (millis() - configSentTimestamp >= CONFIG_ACK_TIMEOUT_MS) {
    configRetryCount++;
    waitingForConfigAck = false;
    // CFG is application-confirmed only by a later telemetry configVersion.
    // Do not mark the command FAILED or clear it on this receive timeout.
    logSDCommand(pendingCommandId, pendingTargetAruId, "CONFIG_UPDATE", "AWAITING_APPLICATION",
                 "Receive timeout after attempt " + String(configRetryCount));
    auditLog("TIMEOUT", "CFG_RESPONSE", "Target=" + pendingTargetAruId + " | Cmd=" + pendingCommandId);
    updateCommandState("SENT", "CFG awaiting ARU application confirmation", pendingTargetAruId, pendingCommandId);
  }
}

static void pollFirebaseForCommand() {
  if (!Firebase.ready()) return;

  String path = "/aviora/organizations/" + activeConfig.organizationId + "/bases/" + getBaseId() + "/commands";
  fbdo.clear();
  FirebaseJson json;
  if (!Firebase.getJSON(fbdo, path)) {
    // If commands node does not exist yet (or is empty), it is completely normal (no pending commands)
    String err = fbdo.errorReason();
    fbdo.clear();
    Serial.printf("[Firebase] pollCommands(%s) -> ERR: %s\n", path.c_str(), err.c_str());
    if (err.indexOf("path not exist") < 0 && err.indexOf("null") < 0 && err.indexOf("timed out") < 0) {
      auditLog("IN_FAIL", "FIREBASE", path + " | READ_FAIL=" + err);
    }
    return;
  }
  if (fbdo.dataType() == "null") {
    Serial.printf("[Firebase] pollCommands(%s) -> null\n", path.c_str());
    return;
  }
  json = fbdo.to<FirebaseJson>();

  String cmdPrefix = "current/";
  String commandId = readFirebaseString(json, "current/commandId", "");
  if (commandId.isEmpty()) {
    commandId = readFirebaseString(json, "commandId", "");
    if (!commandId.isEmpty()) {
      cmdPrefix = "";
    } else {
      // Iterate over child command nodes (e.g. commands/<cmdKey>/...) and pick the latest PENDING CONFIG_UPDATE
      size_t count = json.iteratorBegin();
      double bestTs = -1.0;
      String bestKey = "";
      String bestCmdId = "";
      for (size_t i = 0; i < count; i++) {
        int typeInt = 0;
        String key, value;
        json.iteratorGet(i, typeInt, key, value);
        if (key.isEmpty()) continue;
        String pfx = key + "/";
        String st = readFirebaseString(json, pfx + "status", ""); st.trim(); st.toUpperCase();
        String tp = readFirebaseString(json, pfx + "type", "");
        String rawCmd = readFirebaseString(json, pfx + "command", "");
        bool isCng = (tp == "CONFIG_UPDATE") || (rawCmd.indexOf("|CNG|") > 0);
        if (st == "PENDING" && isCng) {
          double ts = (double)readFirebaseInt(json, pfx + "createdAt", 0);
          if (ts == 0) ts = (double)readFirebaseInt(json, pfx + "timestamp", 0);
          if (ts == 0) ts = (double)readFirebaseInt(json, pfx + "version", 0);
          if (bestKey.isEmpty() || ts >= bestTs) {
            bestTs = ts;
            bestKey = key;
            bestCmdId = readFirebaseString(json, pfx + "commandId", key);
          }
        }
      }
      if (!bestKey.isEmpty()) {
        // Mark any older PENDING CONFIG_UPDATE commands as SUPERSEDED
        for (size_t i = 0; i < count; i++) {
          int typeInt = 0;
          String key, value;
          json.iteratorGet(i, typeInt, key, value);
          if (key.isEmpty() || key == bestKey) continue;
          String pfx = key + "/";
          String st = readFirebaseString(json, pfx + "status", ""); st.trim(); st.toUpperCase();
          String tp = readFirebaseString(json, pfx + "type", "");
          String rawCmd = readFirebaseString(json, pfx + "command", "");
          bool isCng = (tp == "CONFIG_UPDATE") || (rawCmd.indexOf("|CNG|") > 0);
          if (st == "PENDING" && isCng) {
            Firebase.setString(fbdo, path + "/" + key + "/status", "SKIPPED");
          }
        }
        cmdPrefix = bestKey + "/";
        commandId = bestCmdId;
      }
      json.iteratorEnd();
    }
  }
  String status = readFirebaseString(json, cmdPrefix + "status", ""); status.trim(); status.toUpperCase();
  String type = readFirebaseString(json, cmdPrefix + "type", "");
  String rawCmd = readFirebaseString(json, cmdPrefix + "command", "");
  int cngIdx = rawCmd.indexOf("|CNG|");
  if (type.isEmpty() && cngIdx > 0) {
    type = "CONFIG_UPDATE";
  }
  int version = readFirebaseInt(json, cmdPrefix + "version", 0);
  String targetAruId = readFirebaseString(json, cmdPrefix + "targetAruId", "");
  if (targetAruId.isEmpty()) {
    targetAruId = readFirebaseString(json, cmdPrefix + "aruId", "");
  }
  if (targetAruId.isEmpty() && cngIdx > 0) {
    targetAruId = rawCmd.substring(0, cngIdx);
    targetAruId.trim();
  }

  // Deduplication check: if this command was already completed, echo the cached result immediately
  if (commandId.length() > 0 && commandId == lastProcessedCommandId && status == "PENDING") {
    Serial.printf("[Firebase] Duplicate command %s detected -> echoing result: %s\n",
                  commandId.c_str(), lastProcessedCommandResult.c_str());
    updateCommandState(lastProcessedCommandResult, "Duplicate command, previous result retained", targetAruId, commandId);
    return;
  }

  if (commandId.length() == 0 || type != "CONFIG_UPDATE" || status != "PENDING") {
    Serial.printf("[Firebase] pollCommands: id='%s' type='%s' status='%s' (ignored)\n",
                  commandId.c_str(), type.c_str(), status.c_str());
    return;
  }
  if (configPendingTransmission && pendingCommandId == commandId) return;

  String destinationAru = targetAruId.length() ? targetAruId : "ARU001";
  String auditPacket = "commandId=" + commandId + "|version=" + String(version) + "|type=" + type + "|target=" + destinationAru;
  firebaseCommandCount++;
  lastFirebaseCommand = auditPacket;
  auditLog("IN", "FIREBASE_CMD", auditPacket);

  AruConfigPayload cfgPayload;
  if (cngIdx > 0) {
    String jsonStr = rawCmd.substring(cngIdx + 5);
    jsonStr.trim();
    if (jsonStr.indexOf("\\\"") >= 0) {
      jsonStr.replace("\\\"", "\"");
    }
    JsonDocument cmdDoc;
    DeserializationError derr = deserializeJson(cmdDoc, jsonStr);
    if (derr != DeserializationError::Ok) {
      Serial.printf("[Firebase] Invalid CNG JSON in command %s (%s): %s\n",
                    commandId.c_str(), derr.c_str(), jsonStr.c_str());
      return;
    }
    cfgPayload.configVersion = cmdDoc["configVersion"] | (version > 0 ? version : 1);
    cfgPayload.configId = String((const char*)(cmdDoc["configId"] | commandId.c_str()));
    cfgPayload.playbackDurationSec = cmdDoc["playbackDurationSec"] | 20;
    cfgPayload.recordingDurationSec = cmdDoc["recordingDurationSec"] | 10;
    cfgPayload.sampleRateHz = cmdDoc["sampleRateHz"] | 32000;
    cfgPayload.playbackEnabled = cmdDoc["playbackEnabled"] | true;
    cfgPayload.playbackRepetitions = cmdDoc["playbackRepetitions"] | 1;
    cfgPayload.playbackVolume = cmdDoc["playbackVolume"] | 50;

    auto readJsonDuty = [&](const char* k, DutyWindow &dw) {
      if (cmdDoc[k].is<JsonObject>()) {
        dw.enabled = cmdDoc[k]["enabled"] | false;
        dw.startHour = cmdDoc[k]["startHour"] | 0;
        dw.startMinute = cmdDoc["startMinute"] | 0;
        dw.endHour = cmdDoc[k]["endHour"] | 0;
        dw.endMinute = cmdDoc[k]["endMinute"] | 0;
      }
    };
    readJsonDuty("duty1", cfgPayload.d1);
    readJsonDuty("duty2", cfgPayload.d2);
    readJsonDuty("duty3", cfgPayload.d3);

    cfgPayload.filter.enabled = cmdDoc["filterEnabled"] | false;
    cfgPayload.filter.highPassHz = cmdDoc["highPassHz"] | 400;
    cfgPayload.filter.lowPassHz = cmdDoc["lowPassHz"] | 800;
    cfgPayload.filter.gainMultiplier = cmdDoc["gainMultiplier"] | 1;
  } else {
    cfgPayload.configVersion = version;
    cfgPayload.configId = readFirebaseString(json, cmdPrefix + "configId", commandId);
    cfgPayload.playbackDurationSec = readFirebaseInt(json, cmdPrefix + "configuration/playbackDurationSec", 20);
    cfgPayload.recordingDurationSec = readFirebaseInt(json, cmdPrefix + "configuration/recordingDurationSec", 10);
    cfgPayload.sampleRateHz = readFirebaseInt(json, cmdPrefix + "configuration/sampleRateHz", 32000);
    cfgPayload.playbackEnabled = readFirebaseBool(json, cmdPrefix + "configuration/playbackEnabled", true);
    cfgPayload.playbackRepetitions = readFirebaseInt(json, cmdPrefix + "configuration/playbackRepetitions", 1);
    cfgPayload.playbackVolume = readFirebaseInt(json, cmdPrefix + "configuration/playbackVolume", 50);

    DutyConfig d1, d2, d3;
    readDuty(json, cmdPrefix + "duty1", d1);
    readDuty(json, cmdPrefix + "duty2", d2);
    readDuty(json, cmdPrefix + "duty3", d3);
    cfgPayload.d1 = {d1.enabled, d1.startHour, d1.startMinute, d1.endHour, d1.endMinute};
    cfgPayload.d2 = {d2.enabled, d2.startHour, d2.startMinute, d2.endHour, d2.endMinute};
    cfgPayload.d3 = {d3.enabled, d3.startHour, d3.startMinute, d3.endHour, d3.endMinute};

    cfgPayload.filter.enabled = readFirebaseBool(json, cmdPrefix + "configuration/filterEnabled", false);
    cfgPayload.filter.highPassHz = readFirebaseInt(json, cmdPrefix + "configuration/highPassHz", 400);
    cfgPayload.filter.lowPassHz = readFirebaseInt(json, cmdPrefix + "configuration/lowPassHz", 800);
    cfgPayload.filter.gainMultiplier = readFirebaseInt(json, cmdPrefix + "configuration/gainMultiplier", 1);
  }

    String err;
    if (!validateAruConfig(cfgPayload, err)) {
      updateCommandState("FAILED", "Invalid configuration: " + err, destinationAru, commandId);
      logSDCommand(commandId, destinationAru, type, "FAILED", err);
      return;
    }

    if (aruRegistry.setPendingConfig(destinationAru, commandId, cfgPayload)) {
      aruRegistry.savePendingConfigsToSD();
      AruEntry *aru = aruRegistry.findByDeviceId(destinationAru);
      if (aru && activeConfig.loraAddress > 0) {
        pendingConfigPacket = encodeLoRaCfg(activeConfig.loraAddress, aru->loraAddress, txSeqCounter++, cfgPayload, activeConfig.loraNetworkId);
      }
    }

  pendingCommandId = commandId;
  pendingCommandVersion = String(version);
  pendingTargetAruId = destinationAru;
  configPendingTransmission = true;
  waitingForConfigAck = false;
  configRetryCount = 0;

  logSDCommand(commandId, destinationAru, type, "PENDING", pendingConfigPacket);
  auditLog("OUTBOUND_CACHE", "COMMAND_CACHE", pendingConfigPacket);
  Serial.printf("[Firebase] PENDING command %s cached for %s; will transmit upon next STATUS\n",
                commandId.c_str(), destinationAru.c_str());
}

static void syncAruRegistryFromFirebase() {
  if (!Firebase.ready() || activeConfig.organizationId.isEmpty()) return;
  String dbUrl = activeConfig.firebaseDatabaseUrl.length() > 0 ? activeConfig.firebaseDatabaseUrl : String(AVIORA_DATABASE_URL);
  dbUrl.replace("https://", "");
  dbUrl.replace("http://", "");
  while (dbUrl.endsWith("/")) dbUrl.remove(dbUrl.length() - 1);

  String url = "https://" + dbUrl + "/aviora/organizations/" + activeConfig.organizationId +
               "/arus.json?orderBy=%22baseId%22&equalTo=%22" + getBaseId() + "%22&auth=" + Firebase.getToken();

  WiFiClientSecure client;
  client.setInsecure();
  HTTPClient http;
  if (!http.begin(client, url)) {
    Serial.println("[Firebase] syncAruRegistry: http.begin failed");
    return;
  }
  int code = http.GET();
  String payload = http.getString();
  http.end();

  if (code != 200) {
    Serial.printf("[Firebase] syncAruRegistry -> HTTP %d: %s\n", code, payload.c_str());
    return;
  }
  if (payload == "null" || payload.length() < 2) return;

  JsonDocument doc;
  if (deserializeJson(doc, payload) != DeserializationError::Ok || !doc.is<JsonObject>()) {
    Serial.println("[Firebase] syncAruRegistry: invalid JSON");
    return;
  }
  for (JsonPair kv : doc.as<JsonObject>()) {
    if (!kv.value().is<JsonObject>()) continue;
    JsonObject aruObj = kv.value().as<JsonObject>();
    String key = kv.key().c_str();
    String assignedBase = aruObj["assignedBaseId"] | aruObj["baseId"] | "";
    uint16_t baseAddr = aruObj["baseLoraAddress"] | 0;
    if (assignedBase == getBaseId() || (activeConfig.loraAddress > 0 && baseAddr == activeConfig.loraAddress)) {
      String hwUid = aruObj["hardwareUid"] | key.c_str();
      String devId = aruObj["deviceId"] | key.c_str();
      uint16_t loraAddr = aruObj["loraAddress"] | 0;
      String netId = aruObj["networkId"] | activeConfig.networkId.c_str();
      aruRegistry.upsertAru(hwUid, devId, loraAddr, netId);
      Serial.printf("[Firebase] Synced ARU: id=%s loraAddr=%u netId=%s\n", devId.c_str(), loraAddr, netId.c_str());
    }
  }
  aruRegistry.saveRegistryToSD();
}

static void drainTelemetryQueue() {
  if (!Firebase.ready() || !sdReady || activeConfig.organizationId.isEmpty()) return;
  std::vector<QueuedTelemetry> batch;
  if (peekTelemetryQueueSD(batch, 5) == 0) return;

  size_t synced = 0;
  for (const auto &item : batch) {
    String eventId = String((unsigned long)(item.receivedMs / 1000ULL)) + "_" + String(item.seq);
    String histPath = "/aviora/telemetry/" + activeConfig.organizationId + "/" + item.aruDeviceId + "/" + eventId;
    FirebaseJson fj;
    fj.set("deviceId", item.aruDeviceId);
    fj.set("loraAddress", item.srcAddr);
    fj.set("seq", (int)item.seq);
    fj.set("type", item.msgType);
    fj.set("timestamp", (double)item.receivedMs);
    fj.set("batteryPercent", item.batteryPct);
    fj.set("batteryMv", item.batteryMv);
    fj.set("sdFreePercent", item.sdFreePct);
    fj.set("sdFreeBytes", (double)item.sdFreeBytes);
    fj.set("latitude", item.latitude);
    fj.set("longitude", item.longitude);
    fj.set("gpsValid", item.gpsValid);
    fj.set("gpsAgeSec", (int)item.gpsAgeSec);
    fj.set("rtcMs", (double)item.rtcMs);
    fj.set("mode", item.mode);
    fj.set("recording", item.recording);
    fj.set("errFlags", (int)item.errFlags);
    if (item.emgReason.length() > 0) fj.set("emgReason", item.emgReason);
    fj.set("configVersion", item.configVersion);
    fj.set("rssi", item.rssi);
    fj.set("snr", item.snr);

    fbdo.clear();
    bool histOk = Firebase.setJSON(fbdo, histPath, fj);
    if (!histOk) {
      Serial.printf("[Firebase] Telemetry write FAILED (%s): %s\n", histPath.c_str(), fbdo.errorReason().c_str());
      fbdo.clear();
    }

    String aruStatusPath = "/aviora/organizations/" + activeConfig.organizationId + "/arus/" + item.aruDeviceId + "/status";
    FirebaseJson aruSt;
    String aruState = (item.msgType == "EMG") ? "EMG" : ((item.msgType == "ALIVE") ? "ALIVE" : "ACT");
    aruSt.set("connectionStatus", "ONLINE");
    aruSt.set("state", aruState);
    aruSt.set("stateCode", aruState);
    aruSt.set("batteryPercent", item.batteryPct);
    aruSt.set("sdFreePercent", item.sdFreePct);
    aruSt.set("mode", item.mode);
    aruSt.set("recording", item.recording);
    aruSt.set("configVersion", item.configVersion);
    aruSt.set("lastSeenMs", (double)item.receivedMs);
    aruSt.set("lastCommunication", (double)item.receivedMs);
    aruSt.set("rssi", item.rssi);
    aruSt.set("snr", item.snr);
    bool statusOk = Firebase.updateNode(fbdo, aruStatusPath, aruSt);
    if (!statusOk) {
      Serial.printf("[Firebase] ARU status update FAILED (%s): %s\n", aruStatusPath.c_str(), fbdo.errorReason().c_str());
      fbdo.clear();
      if (!histOk) break;
    } else {
      Serial.printf("[Firebase] ARU status updated OK: %s\n", aruStatusPath.c_str());
    }
    synced++;
  }

  if (synced > 0) {
    popTelemetryQueueSD(synced);
    lastSyncEpochMs = epochMs();
    auditLog("OUT", "FIREBASE_SYNC", "Synced " + String(synced) + " queued telemetry records");
  }
}

static void handleTelemetryPacket(const String &packet, int rssi, float snr) {
  LoRaTelemetryMsg msg;
  if (!parseLoRaTelemetry(packet, msg)) {
    auditLog("IN_INVALID", "LORA", packet, rssi, snr);
    return;
  }

      if (activeConfig.loraNetworkId > 0 && (!msg.hasNetworkId || msg.networkId != activeConfig.loraNetworkId)) {
    auditLog("IN_WRONG_NET", "LORA", packet, rssi, snr);
    return;
  }

  if (activeConfig.loraAddress > 0 && msg.dstAddr != activeConfig.loraAddress) {
    auditLog("IN_WRONG_DST", "LORA", packet, rssi, snr);
    return;
  }

  if (!aruRegistry.isAuthorizedSource(msg.srcAddr, activeConfig.networkId)) {
    auditLog("IN_UNAUTH", "LORA", "Unauthorized src=" + String(msg.srcAddr), rssi, snr);
    return;
  }

  AruEntry *aru = aruRegistry.findByLoraAddress(msg.srcAddr);
  if (!aru) return;

  bool isDup = aruRegistry.isDuplicatePacket(*aru, msg.seq);
  aru->lastSeenEpochMs = epochMs();
  if (msg.configVersion >= 0) {
    aru->appliedConfigVersion = msg.configVersion;
    if (aru->hasPendingCfg && msg.configVersion >= aru->pendingCfg.configVersion) {
      updateCommandState("EXECUTED", "Config v" + String(msg.configVersion) + " applied by ARU", aru->deviceId, aru->pendingCmdId);
      logSDCommand(aru->pendingCmdId, aru->deviceId, "CONFIG_UPDATE", "EXECUTED", "Confirmed via CV");
      aruRegistry.clearPendingConfig(aru->deviceId);
      aruRegistry.savePendingConfigsToSD();
    }
  }

  if (!isDup) {
    lastIncomingPacket = packet;
    lastRSSI = rssi;
    lastSNR = snr;
    lastStatusARU = aru->deviceId;
    lastStatusState = msg.mode.length() ? msg.mode : (msg.type == LoRaMsgType::EMG ? "EMG" : "REC");
    lastBatteryPercent = msg.batteryPct;
    lastSDFreePercent = msg.sdFreePct;

    auditLog("IN", "LORA_TELEMETRY", packet, rssi, snr);
    logSDStatus(packet);

    QueuedTelemetry qt;
    qt.aruDeviceId = aru->deviceId;
    qt.srcAddr = msg.srcAddr;
    qt.seq = msg.seq;
    qt.msgType = (msg.type == LoRaMsgType::ALIVE) ? "ALIVE" : (msg.type == LoRaMsgType::EMG ? "EMG" : "STATUS");
    qt.receivedMs = epochMs();
    if (qt.receivedMs == 0) qt.receivedMs = msg.rtcMs;
    qt.batteryPct = msg.batteryPct;
    qt.batteryMv = msg.batteryMv;
    qt.sdFreePct = msg.sdFreePct;
    qt.sdFreeBytes = msg.sdFreeBytes;
    qt.latitude = (double)msg.latScaled / 1000000.0;
    qt.longitude = (double)msg.lonScaled / 1000000.0;
    qt.gpsValid = msg.gpsValid;
    qt.gpsAgeSec = msg.gpsAgeSec;
    qt.rtcMs = msg.rtcMs;
    qt.mode = msg.mode;
    qt.recording = msg.recording;
    qt.errFlags = msg.errFlags;
    qt.emgReason = msg.emgReason;
    qt.configVersion = msg.configVersion;
    qt.rssi = rssi;
    qt.snr = snr;

    if (sdReady) {
      enqueueTelemetrySD(qt);
    }

    if (msg.type == LoRaMsgType::EMG && Firebase.ready() && activeConfig.organizationId.length() > 0) {
      String eventId = String((unsigned long)(qt.receivedMs / 1000ULL)) + "_" + String(msg.seq);
      String emgPath = "/aviora/organizations/" + activeConfig.organizationId +
                       "/bases/" + getBaseId() + "/emergencies/" + eventId;
      FirebaseJson emergency;
      emergency.set("deviceId", aru->deviceId);
      emergency.set("loraAddress", msg.srcAddr);
      emergency.set("timestampMs", (double)qt.receivedMs);
      emergency.set("reason", msg.emgReason);
      emergency.set("batteryPercent", msg.batteryPct);
      emergency.set("batteryMv", msg.batteryMv);
      emergency.set("sdFreePercent", msg.sdFreePct);
      emergency.set("latitude", qt.latitude);
      emergency.set("longitude", qt.longitude);
      emergency.set("errFlags", (int)msg.errFlags);
      emergency.set("configVersion", msg.configVersion);
      Firebase.setJSON(fbdo, emgPath, emergency);
    }

    if (Firebase.ready() && activeConfig.organizationId.length() > 0) {
      String aruPath = "/aviora/organizations/" + activeConfig.organizationId + "/arus/" + aru->deviceId + "/latestStatus";
      FirebaseJson aruStatus;
      aruStatus.set("deviceId", aru->deviceId);
      aruStatus.set("loraAddress", msg.srcAddr);
      aruStatus.set("appliedConfigVersion", msg.configVersion);
      aruStatus.set("batteryPercent", msg.batteryPct);
      aruStatus.set("batteryMv", msg.batteryMv);
      aruStatus.set("sdFreePercent", msg.sdFreePct);
      aruStatus.set("latitude", qt.latitude);
      aruStatus.set("longitude", qt.longitude);
      aruStatus.set("gpsValid", msg.gpsValid);
      aruStatus.set("gpsAgeSec", (int)msg.gpsAgeSec);
      aruStatus.set("rtcMs", (double)msg.rtcMs);
      aruStatus.set("lastSeenMs", (double)qt.receivedMs);
      aruStatus.set("mode", qt.mode);
      aruStatus.set("recording", msg.recording);
      aruStatus.set("errFlags", (int)msg.errFlags);
      if (msg.emgReason.length() > 0) aruStatus.set("emgReason", msg.emgReason);
      aruStatus.set("rssi", rssi);
      aruStatus.set("snr", snr);
      Firebase.setJSON(fbdo, aruPath, aruStatus);
    }
  }

  // Randomized small collision-avoidance delay before responding in ARU's 20s RX window
  delay(random(20, 80));

  if (aru->hasPendingCfg && msg.type != LoRaMsgType::EMG) {
    if (aru->cfgSentCount < MAX_CONFIG_RETRIES) {
      String cfgPkt = encodeLoRaCfg(activeConfig.loraAddress, aru->loraAddress, txSeqCounter++, aru->pendingCfg, activeConfig.loraNetworkId);
      if (sendLoRaPacket(cfgPkt)) {
        aru->cfgSentCount++;
        aru->lastCfgSentMs = millis();
        aruRegistry.savePendingConfigsToSD();
        logSDCommand(aru->pendingCmdId, aru->deviceId, "CONFIG_UPDATE", "SENT",
                     "Attempt " + String(aru->cfgSentCount) + "/" + String(MAX_CONFIG_RETRIES));
        updateCommandState("SENT", "CFG sent to " + aru->deviceId + " (attempt " +
                           String(aru->cfgSentCount) + ")", aru->deviceId, aru->pendingCmdId);
        return;
      }
    } else {
      auditLog("OUT", "CFG_BOUNDED", "Target=" + aru->deviceId + " | retry limit reached; waiting for CV");
    }
  }

  sendStatusACK(msg.srcAddr, msg.seq);
}

static void handleAckPacket(const String &packet, int rssi, float snr) {
  LoRaAckMsg ack;
  if (!parseLoRaAck(packet, ack)) {
    auditLog("IN_INVALID", "LORA_ACK", packet, rssi, snr);
    return;
  }
  if (activeConfig.loraNetworkId > 0 && (!ack.hasNetworkId || ack.networkId != activeConfig.loraNetworkId)) {
    auditLog("IN_WRONG_NET", "LORA_ACK", packet, rssi, snr);
    return;
  }
  if (activeConfig.loraAddress > 0 && ack.dstAddr != activeConfig.loraAddress) return;
  if (!aruRegistry.isAuthorizedSource(ack.srcAddr, activeConfig.networkId)) return;

  auditLog("IN", "LORA_ACK", packet, rssi, snr);
  lastIncomingPacket = packet;
  lastRSSI = rssi;
  lastSNR = snr;
}

static void processQueuedLoRa() {
  String packet;
  int rssi;
  float snr;
  while (popRxPacket(packet, rssi, snr)) {
    packet.trim();
    if (!packet.length()) continue;

    Serial.printf("[LoRa RX] RSSI=%d SNR=%.2f | %s\n", rssi, snr, packet.c_str());

    LoRaMsgType type = parseLoRaMessageType(packet);
    if (type == LoRaMsgType::STATUS || type == LoRaMsgType::ALIVE || type == LoRaMsgType::EMG) {
      handleTelemetryPacket(packet, rssi, snr);
    } else if (type == LoRaMsgType::ACK) {
      handleAckPacket(packet, rssi, snr);
    } else {
      auditLog("IN_UNKNOWN", "LORA", packet, rssi, snr);
    }
  }
}

// ============================================================
// DASHBOARD
// ============================================================
static const char DASHBOARD_HTML[] PROGMEM = R"HTML(
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Bird Monitoring Gateway</title>
<style>
body{font-family:Arial,sans-serif;background:#0d1117;color:#e6edf3;margin:0;padding:18px}h1{font-size:24px;margin:0 0 6px}h2{font-size:16px;color:#8b949e;margin:0 0 10px}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(190px,1fr));gap:12px}.card{background:#161b22;border:1px solid #30363d;border-radius:12px;padding:14px}.value{font-size:24px;font-weight:bold;margin-top:6px}.small{font-size:12px;color:#8b949e;word-break:break-word}.ok{color:#3fb950}.warn{color:#d29922}.bad{color:#f85149}pre{white-space:pre-wrap;word-break:break-word;font-size:12px;max-height:180px;overflow:auto;background:#0d1117;padding:10px;border-radius:8px}.bar{height:8px;background:#30363d;border-radius:5px;overflow:hidden;margin-top:8px}.bar i{display:block;height:100%;background:#58a6ff}.mono{font-family:monospace}</style></head>
<body><h1>Bird Acoustic Monitoring Gateway</h1><h2>Live ESP32 Gateway Dashboard</h2>
<div class="grid">
<div class="card"><div>Gateway</div><div id="gw" class="value">Loading...</div><div id="ip" class="small"></div></div>
<div class="card"><div>Base Battery</div><div id="bat" class="value">--</div><div id="batv" class="small"></div><div class="bar"><i id="batbar" style="width:0%"></i></div></div>
<div class="card"><div>Base SD Free</div><div id="sd" class="value">--</div><div class="bar"><i id="sdbar" style="width:0%"></i></div></div>
<div class="card"><div>Last ARU Status</div><div id="state" class="value">--</div><div id="aru" class="small"></div></div>
<div class="card"><div>LoRa Packets</div><div id="rx" class="value">0</div><div id="tx" class="small">TX: 0</div></div>
<div class="card"><div>Signal</div><div id="rssi" class="value">--</div><div id="snr" class="small"></div></div>
</div>
<div class="grid" style="margin-top:12px">
<div class="card"><h2>Last Incoming LoRa</h2><pre id="incoming">--</pre></div>
<div class="card"><h2>Last Outgoing LoRa</h2><pre id="outgoing">--</pre></div>
<div class="card"><h2>Last Firebase Command</h2><pre id="command">--</pre></div>
<div class="card"><h2>Last Firebase Event</h2><pre id="event">--</pre></div>
</div>
<script>
async function update(){try{let r=await fetch('/api/status');let d=await r.json();
let g=document.getElementById('gw');g.textContent=d.gateway;
g.className='value '+(d.lora?'ok':'bad');
document.getElementById('ip').textContent='STA: '+d.staIP;
document.getElementById('bat').textContent=d.battery<0?'--':d.battery+'%';
document.getElementById('batv').textContent=d.batteryVoltage.toFixed(2)+' V';
document.getElementById('batbar').style.width=Math.max(0,d.battery)+'%';
document.getElementById('sd').textContent=d.sdFree<0?'--':d.sdFree+'%';
document.getElementById('sdbar').style.width=Math.max(0,d.sdFree)+'%';
document.getElementById('state').textContent=d.state;
document.getElementById('aru').textContent=d.aru;
document.getElementById('rx').textContent=d.rx+' (dropped '+d.dropped+')';
document.getElementById('tx').textContent='TX: '+d.tx;
document.getElementById('rssi').textContent=d.rssi+' dBm';
document.getElementById('snr').textContent='SNR: '+d.snr.toFixed(2)+' dB';
document.getElementById('incoming').textContent=d.incoming||'--';
document.getElementById('outgoing').textContent=d.outgoing||'--';
document.getElementById('command').textContent=d.command||'--';
document.getElementById('event').textContent=d.event||'--';
}catch(e){document.getElementById('gw').textContent='Dashboard offline';}}
update();setInterval(update,1500);
</script></body></html>
)HTML";

static void handleRoot() { dashboardServer.send_P(200, "text/html", DASHBOARD_HTML); }

static void handleApiStatus() {
  int baseBat = readBaseBatteryPercent();
  float baseV = readBaseBatteryVoltage();
  int baseSD = readBaseSDFreePercent();

  String json = "{";
  json += "\"gateway\":\"" + String(loraReady ? "ONLINE" : "LORA ERROR") + "\",";
  json += "\"lora\":" + String(loraReady ? "true" : "false") + ",";
  json += "\"wifi\":" + String(WiFi.status() == WL_CONNECTED ? "true" : "false") + ",";
  json += "\"firebase\":" + String(Firebase.ready() ? "true" : "false") + ",";
  json += "\"sd\":" + String(sdReady ? "true" : "false") + ",";
  json += "\"ina\":" + String(inaReady ? "true" : "false") + ",";
  json += "\"staIP\":\"" + WiFi.localIP().toString() + "\",";
  json += "\"battery\":" + String(baseBat) + ",";
  json += "\"batteryVoltage\":" + String(baseV, 3) + ",";
  json += "\"sdFree\":" + String(baseSD) + ",";
  json += "\"state\":\"" + jsonEscape(firebaseStatusName(lastStatusState)) + "\",";
  json += "\"stateCode\":\"" + jsonEscape(lastStatusState) + "\",";
  json += "\"aru\":\"" + jsonEscape(lastStatusARU) + "\",";
  json += "\"rx\":" + String(rxPacketCount) + ",";
  json += "\"dropped\":" + String(rxDroppedCount) + ",";
  json += "\"tx\":" + String(txPacketCount) + ",";
  json += "\"rssi\":" + String(lastRSSI) + ",";
  json += "\"snr\":" + String(lastSNR, 2) + ",";
  json += "\"incoming\":\"" + jsonEscape(lastIncomingPacket) + "\",";
  json += "\"outgoing\":\"" + jsonEscape(lastOutgoingPacket) + "\",";
  json += "\"command\":\"" + jsonEscape(lastFirebaseCommand) + "\",";
  json += "\"event\":\"" + jsonEscape(lastFirebaseEvent) + "\"}";
  dashboardServer.send(200, "application/json", json);
}

static void setupDashboardServer() {
  dashboardServer.on("/", HTTP_GET, handleRoot);
  dashboardServer.on("/api/status", HTTP_GET, handleApiStatus);
  dashboardServer.begin();
}

static bool setupWiFiSTA() {
  if (activeConfig.wifiSsid.length() == 0) return false;

  Serial.printf("[WIFI] Connecting to '%s' (password length: %d)...\n",
                activeConfig.wifiSsid.c_str(), activeConfig.wifiPassword.length());
  setProvisioningState(ProvisioningState::WifiConnecting);

  // Disconnect, set persistent false and station mode cleanly
  WiFi.disconnect(true);
  delay(100);
  WiFi.mode(WIFI_STA);
  WiFi.persistent(false);
  WiFi.setAutoReconnect(true);

  WiFi.begin(activeConfig.wifiSsid.c_str(), activeConfig.wifiPassword.c_str());

  unsigned long start = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - start < 25000UL) {
    delay(500);
    Serial.print('.');
  }
  Serial.println();

  if (WiFi.status() == WL_CONNECTED) {
    setProvisioningState(ProvisioningState::WifiConnected);
    Serial.println("[WIFI] Connected!");
    Serial.print("[WIFI] IP: "); Serial.println(WiFi.localIP());
    Serial.printf("[WIFI] RSSI: %d dBm\n", WiFi.RSSI());
    return true;
  }

  setProvisioningState(ProvisioningState::WifiError);
  Serial.printf("[WIFI] Connection failed. Status code: %d\n", (int)WiFi.status());
  switch (WiFi.status()) {
    case WL_NO_SSID_AVAIL:
      Serial.println("[WIFI] Reason: SSID not found. (Check if router is 2.4GHz! ESP32 cannot connect to 5GHz)");
      break;
    case WL_CONNECT_FAILED:
      Serial.println("[WIFI] Reason: Connect failed (likely incorrect password or rejected).");
      break;
    case WL_DISCONNECTED:
      Serial.println("[WIFI] Reason: Disconnected / Timeout.");
      break;
    default:
      break;
  }
  return false;
}

static void setupFirebase() {
  setProvisioningState(ProvisioningState::FirebaseAuthentication);
  Serial.println("[Firebase] Initializing anonymous authentication...");
  Serial.printf("[Firebase] Free Heap before auth: %lu bytes\n", (unsigned long)ESP.getFreeHeap());

  String dbUrl = activeConfig.firebaseDatabaseUrl.length() > 0 ? activeConfig.firebaseDatabaseUrl : String(AVIORA_DATABASE_URL);
  String apiKey = activeConfig.firebaseApiKey.length() > 0 ? activeConfig.firebaseApiKey : String(AVIORA_API_KEY);

  // Clean URL if user pasted with https:// or trailing slashes
  dbUrl.replace("https://", "");
  dbUrl.replace("http://", "");
  while (dbUrl.endsWith("/")) {
    dbUrl.remove(dbUrl.length() - 1);
  }

  Serial.printf("[Firebase] Target DB: %s\n", dbUrl.c_str());

  fbConfig.api_key = apiKey;
  fbConfig.database_url = dbUrl;

  // Set BearSSL buffers and timeout to prevent SSL internals timeout during TLS handshake
  fbdo.setBSSLBufferSize(8192, 1024);
  fbdo.setResponseSize(2048);
  fbConfig.timeout.socketConnection = 20 * 1000;
  fbConfig.timeout.sslHandshake = 30 * 1000;
  fbConfig.timeout.serverResponse = 20 * 1000;
  fbConfig.timeout.rtdbKeepAlive = 15 * 1000;
  fbConfig.timeout.rtdbStreamReconnect = 10 * 1000;

  fbConfig.token_status_callback = tokenStatusCallback;

  if (activeConfig.deviceCredential.length() > 0 && activeConfig.authBackendUrl.length() > 0) {
    Serial.println("[Firebase] Authenticating via /auth/base/token...");
    String tokenEndpoint = activeConfig.authBackendUrl;
    while (tokenEndpoint.endsWith("/")) {
      tokenEndpoint.remove(tokenEndpoint.length() - 1);
    }
    if (!tokenEndpoint.endsWith("/auth/base/token")) {
      tokenEndpoint += "/auth/base/token";
    }

    WiFiClientSecure client;
    client.setInsecure();
    HTTPClient http;
    if (!http.begin(client, tokenEndpoint)) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.println("[Firebase] Failed to begin /auth/base/token request");
      return;
    }
    http.addHeader("Content-Type", "application/json");
    http.addHeader("ngrok-skip-browser-warning", "true");
    JsonDocument authReq;
    authReq["baseId"] = getBaseId();
    authReq["deviceSecret"] = activeConfig.deviceCredential;
    authReq["deviceUid"] = activeConfig.hardwareUid;
    authReq["orgId"] = activeConfig.organizationId;
    authReq["deviceCredential"] = activeConfig.deviceCredential;
    String reqBody;
    serializeJson(authReq, reqBody);

    int code = http.POST(reqBody);
    String respBody = http.getString();
    http.end();

    if (code < 200 || code >= 300) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.printf("[Firebase] /auth/base/token (%s) FAILED (%d: %s): %s\n",
                    tokenEndpoint.c_str(), code, http.errorToString(code).c_str(), respBody.c_str());
      return;
    }

    JsonDocument authResp;
    if (deserializeJson(authResp, respBody) != DeserializationError::Ok) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.println("[Firebase] Invalid JSON from /auth/base/token");
      return;
    }
    String customToken = authResp["customToken"] | authResp["token"] | "";
    if (customToken.isEmpty()) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.println("[Firebase] Missing customToken in /auth/base/token response");
      return;
    }

    // Exchange Custom Token for Firebase ID + Refresh tokens
    String exchangeUrl = "https://identitytoolkit.googleapis.com/v1/accounts:signInWithCustomToken?key=" + apiKey;
    if (!http.begin(client, exchangeUrl)) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.println("[Firebase] Failed to begin signInWithCustomToken request");
      return;
    }
    http.addHeader("Content-Type", "application/json");
    JsonDocument exReq;
    exReq["token"] = customToken;
    exReq["returnSecureToken"] = true;
    String exBody;
    serializeJson(exReq, exBody);

    int exCode = http.POST(exBody);
    String exResp = http.getString();
    http.end();

    if (exCode < 200 || exCode >= 300) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.printf("[Firebase] signInWithCustomToken FAILED (%d): %s\n", exCode, exResp.c_str());
      return;
    }

    JsonDocument exJson;
    if (deserializeJson(exJson, exResp) != DeserializationError::Ok) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.println("[Firebase] Invalid JSON from signInWithCustomToken");
      return;
    }
    String idToken = exJson["idToken"] | "";
    String refreshToken = exJson["refreshToken"] | "";
    size_t expiresIn = (size_t)(exJson["expiresIn"] | 3600);
    if (idToken.isEmpty() || refreshToken.isEmpty()) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.println("[Firebase] Missing idToken/refreshToken");
      return;
    }

    Firebase.setIdToken(&fbConfig, idToken.c_str(), expiresIn, refreshToken.c_str());
    Serial.println("[Firebase] Device custom token authentication successful");
  } else {
    if (!Firebase.signUp(&fbConfig, &auth, "", "")) {
      setProvisioningState(ProvisioningState::FirebaseError);
      Serial.print("[Firebase] Anonymous authentication FAILED: ");
      Serial.println(fbConfig.signer.signupError.message.c_str());
      return;
    }
    Serial.println("[Firebase] Anonymous authentication successful");
  }
  Firebase.begin(&fbConfig, &auth);
  Firebase.reconnectWiFi(true);

  // Wait for token and connection to be completely ready
  Serial.println("[Firebase] Awaiting token readiness...");
  unsigned long tokenStart = millis();
  while (!Firebase.ready() && millis() - tokenStart < 15000UL) {
    delay(200);
    Serial.print('.');
  }
  Serial.println();

  if (!Firebase.ready()) {
    Serial.println("[Firebase] Token not ready within timeout!");
  } else {
    Serial.println("[Firebase] Connection and Token READY!");
  }

  setProvisioningState(ProvisioningState::DeviceEnrollment);

  // Register Base operational metadata under its assigned organization
  if (activeConfig.organizationId.length() > 0) {
    setProvisioningState(ProvisioningState::Registering);

    // Verify organization existence: check both with and without /aviora/ prefix
    String prefix = "";
    bool orgExists = false;

    // Check with /aviora/ prefix first (scoped to networkConfig or bases/<baseId>, not parent org)
    String pathWithPrefix = "/aviora/organizations/" + activeConfig.organizationId + "/networkConfig";
    Serial.printf("[Firebase] Checking organization validity: %s\n", pathWithPrefix.c_str());
    if (Firebase.getJSON(fbdo, pathWithPrefix) && fbdo.dataType() != "null") {
      orgExists = true;
      prefix = "/aviora";
      Serial.println("[Firebase] Found networkConfig under /aviora/ prefix");
    } else {
      String baseScopedPath = "/aviora/organizations/" + activeConfig.organizationId + "/bases/" + getBaseId();
      if (Firebase.getJSON(fbdo, baseScopedPath) && fbdo.dataType() != "null") {
        orgExists = true;
        prefix = "/aviora";
        Serial.println("[Firebase] Found base node under /aviora/ prefix");
      } else {
        // Fallback check root /organizations/<orgId>/networkConfig
        String pathWithoutPrefix = "/organizations/" + activeConfig.organizationId + "/networkConfig";
        Serial.printf("[Firebase] Trying root path: %s\n", pathWithoutPrefix.c_str());
        if (Firebase.getJSON(fbdo, pathWithoutPrefix) && fbdo.dataType() != "null") {
          orgExists = true;
          prefix = "";
          Serial.println("[Firebase] Found networkConfig under root / prefix");
        }
      }
    }

    if (!orgExists) {
      Serial.printf("[Firebase] getJSON check error: %s\n", fbdo.errorReason().c_str());
      Serial.printf("[Firebase] ERROR: Organization ID '%s' does not exist in database!\n",
                    activeConfig.organizationId.c_str());
      logSDError("FB_REG", "Organization not found: " + activeConfig.organizationId);
      setProvisioningState(ProvisioningState::RegistrationError);
      auditLog("REG_FAIL", "ORG_NOT_FOUND", activeConfig.organizationId);
    } else {
      Serial.printf("[Firebase] Organization '%s' verified! Registering Base %s...\n",
                    activeConfig.organizationId.c_str(), getBaseId().c_str());

      String basePath = prefix + "/organizations/" + activeConfig.organizationId + "/bases/" + getBaseId();

      // Check if already registered to preserve createdAt
      String detailsPath = basePath + "/details";
      uint64_t createdAtMs = epochMs();
      uint32_t createdAt = createdAtMs > 0 ? (uint32_t)(createdAtMs / 1000ULL) : (uint32_t)time(nullptr);
      if (Firebase.getJSON(fbdo, detailsPath + "/createdAt")) {
        if (fbdo.dataType() == "int" || fbdo.dataType() == "uint") {
          createdAt = (uint32_t)fbdo.intData();
        }
      }

      // 0. Load organization's LoRa networkId & syncWord from Firebase
      String orgNetPath = prefix + "/organizations/" + activeConfig.organizationId + "/network";
      if (Firebase.getJSON(fbdo, orgNetPath)) {
        FirebaseJson &netJson = fbdo.jsonObject();
        uint32_t fbNetId = (uint32_t)readFirebaseInt(netJson, "networkId", activeConfig.loraNetworkId);
        uint8_t fbSyncWord = (uint8_t)readFirebaseInt(netJson, "syncWord", activeConfig.syncWord);
        if (fbNetId != activeConfig.loraNetworkId || fbSyncWord != activeConfig.syncWord) {
          activeConfig.loraNetworkId = fbNetId;
          activeConfig.syncWord = fbSyncWord;
          saveNetworkConfigToNvs(activeConfig.loraNetworkId, activeConfig.syncWord);
          if (loraReady) {
            LoRa.setSyncWord(activeConfig.syncWord);
          }
          Serial.printf("[Firebase] Loaded org network config: networkId=%lu syncWord=0x%02X\n",
                        (unsigned long)activeConfig.loraNetworkId, activeConfig.syncWord);
        }
      }

      // 1. details/
      FirebaseJson details;
      details.set("baseId", getBaseId());
      if (activeConfig.baseName.length() > 0) {
        details.set("baseName", activeConfig.baseName);
        details.set("displayName", activeConfig.baseName);
      }
      details.set("hardwareUid", activeConfig.hardwareUid);
      details.set("networkId", activeConfig.networkId);
      details.set("loraAddress", activeConfig.loraAddress);
      details.set("firmwareVersion", AVIORA_FIRMWARE_VERSION);
      if (activeConfig.locationName.length() > 0) {
        details.set("locationName", activeConfig.locationName);
      }
      details.set("createdAt", createdAt);
      details.set("createdAtMs", (double)createdAtMs);
      details.set("lastSeenMs", (double)epochMs());
      if (!Firebase.updateNode(fbdo, detailsPath, details)) {
        Serial.printf("[Firebase] Failed to write details: %s\n", fbdo.errorReason().c_str());
        logSDError("FB_WRITE", "details write failed: " + fbdo.errorReason());
      } else {
        Serial.println("[Firebase] details written OK");
      }

      // 2. status/
      String statusPath = basePath + "/status";
      FirebaseJson status;
      status.set("baseId", getBaseId());
      status.set("organizationId", activeConfig.organizationId);
      status.set("connectionStatus", "ONLINE");
      status.set("state", "ACT");
      status.set("isOnline", true);
      status.set("wifiStatus", "CONNECTED");
      status.set("firebaseStatus", "AUTHENTICATED");
      status.set("loraStatus", loraReady ? "READY" : "ERROR");
      status.set("registrationStatus", "REGISTERED");
      status.set("lastSeen", (uint32_t)time(nullptr));
      status.set("lastSeenMs", (double)epochMs());
      status.set("lastSeenFormatted", gatewayDateTime());
      status.set("wifiRSSI", WiFi.RSSI());
      status.set("ipAddress", WiFi.localIP().toString());
      status.set("batteryPercent", readBaseBatteryPercent());
      status.set("sdCardFreePercent", readBaseSDFreePercent());
      if (!Firebase.updateNode(fbdo, statusPath, status)) {
        Serial.printf("[Firebase] Failed to write status: %s\n", fbdo.errorReason().c_str());
        logSDError("FB_WRITE", "status write failed: " + fbdo.errorReason());
      } else {
        Serial.println("[Firebase] status written OK");
      }

      // 3. location/
      String locPath = basePath + "/location";
      FirebaseJson loc;
      if (activeConfig.locationName.length() > 0) {
        loc.set("name", activeConfig.locationName);
      }
      loc.set("latitude", activeConfig.latitude);
      loc.set("longitude", activeConfig.longitude);
      if (!Firebase.updateNode(fbdo, locPath, loc)) {
        Serial.printf("[Firebase] Failed to write location: %s\n", fbdo.errorReason().c_str());
        logSDError("FB_WRITE", "location write failed: " + fbdo.errorReason());
      } else {
        Serial.println("[Firebase] location written OK");
      }

      // 4. lastSeen / createdAt roots
      Firebase.setInt(fbdo, basePath + "/lastSeen", (uint32_t)time(nullptr));
      Firebase.setDouble(fbdo, basePath + "/lastSeenMs", (double)epochMs());
      Firebase.setInt(fbdo, basePath + "/createdAt", createdAt);

      // 5. Update central Device Registry: <prefix>/deviceRegistry/bases/<baseId>/
      String registryPath = prefix + "/deviceRegistry/bases/" + getBaseId();
      FirebaseJson registry;
      registry.set("baseId", getBaseId());
      if (activeConfig.baseName.length() > 0) {
        registry.set("baseName", activeConfig.baseName);
        registry.set("displayName", activeConfig.baseName);
      }
      registry.set("organizationId", activeConfig.organizationId);
      registry.set("firmwareVersion", AVIORA_FIRMWARE_VERSION);
      if (activeConfig.locationName.length() > 0) {
        registry.set("locationName", activeConfig.locationName);
      }
      registry.set("latitude", activeConfig.latitude);
      registry.set("longitude", activeConfig.longitude);
      registry.set("status", "ONLINE");
      registry.set("lastEnrolled", (uint32_t)time(nullptr));
      Firebase.updateNode(fbdo, registryPath, registry);

      setProvisioningState(ProvisioningState::Provisioned);
      Serial.printf("[STATE] PROVISIONED & REGISTERED successfully under %s\n", basePath.c_str());
    }
  }
}

// ============================================================
// PUBLIC API
// ============================================================
void beginGateway() {
  Serial.println("\n================================================");
  Serial.println("       BIRD ACOUSTIC MONITORING BASE");
  Serial.println("================================================");

  // Load configuration from NVS
  if (loadSavedConfig(activeConfig)) {
    Serial.printf("[CONFIG] Loaded organization: %s | Base Name: %s\n",
                  activeConfig.organizationId.c_str(), activeConfig.baseName.c_str());
    setupWiFiSTA();
  }

  setupTime();
  setupSD();
  if (sdReady) {
    aruRegistry.loadFromSD();
  }
  setupINA219();
  setupLoRa();
  setupDashboardServer();

  if (WiFi.status() == WL_CONNECTED) {
    setupFirebase();
    firebaseStarted = true;
    syncAruRegistryFromFirebase();
    pollFirebaseForCommand();
    drainTelemetryQueue();
    lastFirebasePoll = millis();
  }

  if (loraReady) LoRa.receive();
  Serial.println("[BASE] SYSTEM READY");
  auditLog("SYSTEM", "BOOT", "BASE_READY");
}

static unsigned long lastWifiRetryMs = 0;
static const unsigned long WIFI_RETRY_INTERVAL_MS = 60000; // 1 minute between Wi-Fi reconnect attempts

void handleLoRaLoop() {
  processQueuedLoRa();
  checkCommandAckTimeout();
}

void handleGateway() {
  dashboardServer.handleClient();
  if (pendingCmdState.pending && Firebase.ready()) {
    pendingCmdState.pending = false;
    updateCommandState(pendingCmdState.state, pendingCmdState.message, pendingCmdState.aruId, pendingCmdState.cmdId);
  }

  if (WiFi.status() == WL_CONNECTED) {
    if (!previousWifiConnected) {
      previousWifiConnected = true;
      if (!firebaseStarted) {
        lastAuthRetryMs = millis();
        authBackoffMs = 5000;
        setupFirebase();
        firebaseStarted = Firebase.ready();
      }
    } else if (!Firebase.ready() && (millis() - lastAuthRetryMs >= authBackoffMs)) {
      lastAuthRetryMs = millis();
      setupFirebase();
      if (Firebase.ready()) {
        firebaseStarted = true;
        authBackoffMs = 5000;
      } else {
        authBackoffMs = min(authBackoffMs * 2, AUTH_BACKOFF_MAX_MS);
      }
    }
        syncAruRegistryFromFirebase();
        pollFirebaseForCommand();
        drainTelemetryQueue();
    // Poll for pending commands from Firebase and drain offline queue
    if (millis() - lastFirebasePoll >= FIREBASE_POLL_INTERVAL) {
      lastFirebasePoll = millis();
      syncAruRegistryFromFirebase();
      pollFirebaseForCommand();
      drainTelemetryQueue();
    }

    // Periodic heartbeat: updates status & lastSeen in Firebase without overwriting other nodes
    if (millis() - lastHeartbeatTime >= FIREBASE_HEARTBEAT_INTERVAL) {
      lastHeartbeatTime = millis();
      if (Firebase.ready() && activeConfig.organizationId.length() > 0) {
        String basePath = "/aviora/organizations/" + activeConfig.organizationId + "/bases/" + getBaseId();
        FirebaseJson heartbeat;
        heartbeat.set("connectionStatus", "ONLINE");
        heartbeat.set("state", "ACT");
        heartbeat.set("isOnline", true);
        heartbeat.set("wifiStatus", "CONNECTED");
        heartbeat.set("firebaseStatus", "AUTHENTICATED");
        heartbeat.set("loraStatus", loraReady ? "READY" : "ERROR");
        heartbeat.set("registrationStatus", "REGISTERED");
        heartbeat.set("lastSeen", (uint32_t)time(nullptr));
        heartbeat.set("lastSeenMs", (double)epochMs());
        heartbeat.set("lastSeenFormatted", gatewayDateTime());
        heartbeat.set("wifiRSSI", WiFi.RSSI());
        int battPct = readBaseBatteryPercent();
        int sdFreePct = readBaseSDFreePercent();
        Serial.printf("[BASE] Heartbeat | Battery: %d%% | SD: %s (%d%% free)\n",
                      battPct, sdReady ? "READY" : "NOT READY", sdFreePct);
        heartbeat.set("batteryPercent", battPct);
        heartbeat.set("sdCardFreePercent", sdFreePct);
        fbdo.clear();
        Firebase.updateNode(fbdo, basePath + "/status", heartbeat);
        Firebase.setInt(fbdo, basePath + "/lastSeen", (uint32_t)time(nullptr));
        Firebase.setDouble(fbdo, basePath + "/lastSeenMs", (double)epochMs());

        uint64_t nowMs = epochMs();
        int connectedAruCount = 0;
        for (const auto &entry : aruRegistry.entries()) {
          if (entry.lastSeenEpochMs > 0 &&
              (nowMs == 0 || (nowMs >= entry.lastSeenEpochMs && (nowMs - entry.lastSeenEpochMs) <= 300000ULL))) {
            connectedAruCount++;
          }
        }
        Firebase.setInt(fbdo, basePath + "/connectedAruCount", connectedAruCount);

        if (Firebase.getBool(fbdo, basePath + "/status/resetRequested") && fbdo.boolData()) {
          Serial.println("[Firebase] Remote resetRequested=true -> clearing NVS and restarting into AP mode");
          logSDError("SYSTEM", "Remote factory reset requested via Firebase");
          clearProvisioningNvs();
          delay(500);
          ESP.restart();
        }
      }
    }
  } else {
    previousWifiConnected = false;
    if (millis() - lastWifiRetryMs >= WIFI_RETRY_INTERVAL_MS) {
      lastWifiRetryMs = millis();
      Serial.println("[WIFI] Disconnected; attempting reconnect (next retry in 60s)...");
      WiFi.begin(activeConfig.wifiSsid.c_str(), activeConfig.wifiPassword.c_str());
    }
  }
}

}  // namespace Aviora
