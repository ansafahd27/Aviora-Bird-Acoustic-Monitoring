#pragma once

#include <Arduino.h>

namespace Aviora {

enum class LoRaMsgType {
  UNKNOWN = 0,
  STATUS,
  ALIVE,
  EMG,
  ACK,
  CFG
};

struct LoRaTelemetryMsg {
  LoRaMsgType type = LoRaMsgType::UNKNOWN;
  uint32_t networkId = 0;    // N: numeric network ID
  uint16_t srcAddr = 0;
  uint16_t dstAddr = 0;
  uint32_t seq = 0;

  // Measurements (-1 or 0 indicates unavailable where applicable)
  int batteryPct = -1;       // B: 0-100
  int batteryMv = -1;        // BV: millivolts
  int sdFreePct = -1;        // SD: 0-100
  uint64_t sdFreeBytes = 0;  // SDB: bytes
  int32_t latScaled = 0;     // LN: decimal degrees * 1,000,000
  int32_t lonScaled = 0;     // LT: decimal degrees * 1,000,000
  bool gpsValid = false;     // GPS: 1 or 0
  uint32_t gpsAgeSec = 0;    // GA: seconds since last valid fix
  uint64_t rtcMs = 0;        // RTC: Unix epoch milliseconds
  String mode = "";          // M: REC, ALIVE, EMG
  bool recording = false;    // REC: 1 or 0
  uint32_t errFlags = 0;     // ERR: hardware error bitmask
  String emgReason = "";     // ER: emergency reason (EMG only)
  int configVersion = -1;    // CV: applied configuration version

  bool hasNetworkId = false;
  bool hasSrc = false;
  bool hasDst = false;
  bool hasSeq = false;
};

struct LoRaAckMsg {
  uint32_t networkId = 0;
  bool hasNetworkId = false;
  uint16_t srcAddr = 0;
  uint16_t dstAddr = 0;
  uint32_t seq = 0;
  uint32_t ackSeq = 0;       // AQ
  String result = "";        // R
  bool valid = false;
};

struct DutyWindow {
  bool enabled = false;
  int startHour = 0;
  int startMinute = 0;
  int endHour = 0;
  int endMinute = 0;
};

struct FilterConfig {
  bool enabled = false;
  int highPassHz = 400;
  int lowPassHz = 800;
  int gainMultiplier = 1;    // 1, 2, or 4
};

struct AruConfigPayload {
  int configVersion = 0;
  String configId = "";
  DutyWindow d1;
  DutyWindow d2;
  DutyWindow d3;
  int recordingDurationSec = 10;
  int sampleRateHz = 32000;
  bool playbackEnabled = false;
  int playbackDurationSec = 20;
  int playbackRepetitions = 1;
  int playbackVolume = 50;
  FilterConfig filter;
};

// Parse incoming pipe-separated KEY:VALUE LoRa message
LoRaMsgType parseLoRaMessageType(const String &raw);
bool parseLoRaTelemetry(const String &raw, LoRaTelemetryMsg &out);
bool parseLoRaAck(const String &raw, LoRaAckMsg &out);

// Encode outgoing pipe-separated KEY:VALUE LoRa messages
String encodeLoRaAck(uint16_t srcAddr, uint16_t dstAddr, uint32_t seq, uint32_t ackSeq, const String &result = "OK", uint32_t networkId = 0);
String encodeLoRaCfg(uint16_t srcAddr, uint16_t dstAddr, uint32_t seq, const AruConfigPayload &cfg, uint32_t networkId = 0);

// Validate filter & sample rate parameters
bool validateAruConfig(const AruConfigPayload &cfg, String &errorOut);

}  // namespace Aviora
