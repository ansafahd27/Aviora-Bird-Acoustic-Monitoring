#include "sd_storage.h"
#include <ArduinoJson.h>
#include <SD.h>
#include "config.h"

namespace Aviora {

static const char* kQueueFile = "/telemetry_queue.jsonl";
static const char* kQueueTmpFile = "/telemetry_queue.tmp";

bool enqueueTelemetrySD(const QueuedTelemetry &item) {
  digitalWrite(LORA_SS, HIGH);
  File f = SD.open(kQueueFile, FILE_WRITE);
  if (!f) {
    digitalWrite(SD_CS, HIGH);
    return false;
  }

  JsonDocument doc;
  doc["aruId"] = item.aruDeviceId;
  doc["src"] = item.srcAddr;
  doc["seq"] = item.seq;
  doc["type"] = item.msgType;
  doc["ts"] = item.receivedMs;
  doc["b"] = item.batteryPct;
  doc["bv"] = item.batteryMv;
  doc["sd"] = item.sdFreePct;
  doc["sdb"] = item.sdFreeBytes;
  doc["lat"] = item.latitude;
  doc["lon"] = item.longitude;
  doc["gps"] = item.gpsValid;
  doc["ga"] = item.gpsAgeSec;
  doc["rtc"] = item.rtcMs;
  doc["m"] = item.mode;
  doc["rec"] = item.recording;
  doc["err"] = item.errFlags;
  if (item.emgReason.length() > 0) doc["er"] = item.emgReason;
  doc["cv"] = item.configVersion;
  doc["rssi"] = item.rssi;
  doc["snr"] = item.snr;

  serializeJson(doc, f);
  f.println();
  f.flush();
  f.close();
  digitalWrite(SD_CS, HIGH);
  return true;
}

size_t peekTelemetryQueueSD(std::vector<QueuedTelemetry> &out, size_t maxCount) {
  out.clear();
  digitalWrite(LORA_SS, HIGH);
  if (!SD.exists(kQueueFile)) {
    digitalWrite(SD_CS, HIGH);
    return 0;
  }
  File f = SD.open(kQueueFile, FILE_READ);
  if (!f) {
    digitalWrite(SD_CS, HIGH);
    return 0;
  }

  while (f.available() && out.size() < maxCount) {
    String line = f.readStringUntil('\n');
    line.trim();
    if (line.isEmpty()) continue;

    JsonDocument doc;
    if (deserializeJson(doc, line) != DeserializationError::Ok) continue;

    QueuedTelemetry item;
    item.aruDeviceId = doc["aruId"] | "";
    item.srcAddr = doc["src"] | 0;
    item.seq = doc["seq"] | 0;
    item.msgType = doc["type"] | "STATUS";
    item.receivedMs = doc["ts"] | 0ULL;
    item.batteryPct = doc["b"] | -1;
    item.batteryMv = doc["bv"] | -1;
    item.sdFreePct = doc["sd"] | -1;
    item.sdFreeBytes = doc["sdb"] | 0ULL;
    item.latitude = doc["lat"] | 0.0;
    item.longitude = doc["lon"] | 0.0;
    item.gpsValid = doc["gps"] | false;
    item.gpsAgeSec = doc["ga"] | 0;
    item.rtcMs = doc["rtc"] | 0ULL;
    item.mode = doc["m"] | "";
    item.recording = doc["rec"] | false;
    item.errFlags = doc["err"] | 0;
    item.emgReason = doc["er"] | "";
    item.configVersion = doc["cv"] | -1;
    item.rssi = doc["rssi"] | 0;
    item.snr = doc["snr"] | 0.0f;
    out.push_back(item);
  }
  f.close();
  digitalWrite(SD_CS, HIGH);
  return out.size();
}

bool popTelemetryQueueSD(size_t count) {
  if (count == 0) return true;
  digitalWrite(LORA_SS, HIGH);
  if (!SD.exists(kQueueFile)) {
    digitalWrite(SD_CS, HIGH);
    return true;
  }

  File in = SD.open(kQueueFile, FILE_READ);
  if (!in) {
    digitalWrite(SD_CS, HIGH);
    return false;
  }

  SD.remove(kQueueTmpFile);
  File out = SD.open(kQueueTmpFile, FILE_WRITE);
  if (!out) {
    in.close();
    digitalWrite(SD_CS, HIGH);
    return false;
  }

  size_t skipped = 0;
  size_t kept = 0;
  while (in.available()) {
    String line = in.readStringUntil('\n');
    line.trim();
    if (line.isEmpty()) continue;
    if (skipped < count) {
      skipped++;
      continue;
    }
    out.println(line);
    kept++;
  }
  in.close();
  out.flush();
  out.close();

  SD.remove(kQueueFile);
  if (kept > 0) {
    SD.rename(kQueueTmpFile, kQueueFile);
  } else {
    SD.remove(kQueueTmpFile);
  }
  digitalWrite(SD_CS, HIGH);
  return true;
}

size_t getTelemetryQueueCountSD() {
  digitalWrite(LORA_SS, HIGH);
  if (!SD.exists(kQueueFile)) {
    digitalWrite(SD_CS, HIGH);
    return 0;
  }
  File f = SD.open(kQueueFile, FILE_READ);
  if (!f) {
    digitalWrite(SD_CS, HIGH);
    return 0;
  }
  size_t count = 0;
  while (f.available()) {
    String line = f.readStringUntil('\n');
    line.trim();
    if (!line.isEmpty()) count++;
  }
  f.close();
  digitalWrite(SD_CS, HIGH);
  return count;
}

}  // namespace Aviora
