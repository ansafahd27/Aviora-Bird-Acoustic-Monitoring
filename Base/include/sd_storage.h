#pragma once

#include <Arduino.h>
#include <vector>
#include "lora_protocol.h"

namespace Aviora {

struct QueuedTelemetry {
  String aruDeviceId;
  uint16_t srcAddr;
  uint32_t seq;
  String msgType;       // STATUS, ALIVE, EMG
  uint64_t receivedMs;  // Unix epoch ms
  int batteryPct;
  int batteryMv;
  int sdFreePct;
  uint64_t sdFreeBytes;
  double latitude;
  double longitude;
  bool gpsValid;
  uint32_t gpsAgeSec;
  uint64_t rtcMs;
  String mode;
  bool recording;
  uint32_t errFlags;
  String emgReason;
  int configVersion;
  int rssi;
  float snr;
};

// Append a telemetry record to /telemetry_queue.jsonl
bool enqueueTelemetrySD(const QueuedTelemetry &item);

// Read up to maxCount records from the front of /telemetry_queue.jsonl
size_t peekTelemetryQueueSD(std::vector<QueuedTelemetry> &out, size_t maxCount);

// Remove the first `count` records from /telemetry_queue.jsonl after successful sync
bool popTelemetryQueueSD(size_t count);

// Return approximate number of queued records
size_t getTelemetryQueueCountSD();

}  // namespace Aviora
