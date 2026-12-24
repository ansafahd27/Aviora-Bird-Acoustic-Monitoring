#include "lora_protocol.h"
#include "config.h"

namespace Aviora {

static bool parseStrictUint(const String &text, uint32_t &value) {
  if (text.length() == 0) return false;
  uint64_t acc = 0;
  for (size_t i = 0; i < text.length(); i++) {
    if (text[i] < '0' || text[i] > '9') return false;
    acc = acc * 10ULL + (uint32_t)(text[i] - '0');
    if (acc > 4294967295ULL) return false;
  }
  value = (uint32_t)acc;
  return true;
}

static LoRaMsgType strToMsgType(const String &t) {
  if (t == "STATUS") return LoRaMsgType::STATUS;
  if (t == "ALIVE")  return LoRaMsgType::ALIVE;
  if (t == "EMG")    return LoRaMsgType::EMG;
  if (t == "ACK")    return LoRaMsgType::ACK;
  if (t == "CFG")    return LoRaMsgType::CFG;
  return LoRaMsgType::UNKNOWN;
}

LoRaMsgType parseLoRaMessageType(const String &raw) {
  int start = 0;
  while (start < (int)raw.length()) {
    int sep = raw.indexOf('|', start);
    String token = (sep < 0) ? raw.substring(start) : raw.substring(start, sep);
    int colon = token.indexOf(':');
    if (colon > 0) {
      String key = token.substring(0, colon);
      key.trim();
      if (key == "T") {
        String val = token.substring(colon + 1);
        val.trim();
        return strToMsgType(val);
      }
    }
    if (sep < 0) break;
    start = sep + 1;
  }
  return LoRaMsgType::UNKNOWN;
}

bool parseLoRaTelemetry(const String &raw, LoRaTelemetryMsg &out) {
  out = LoRaTelemetryMsg();
  int start = 0;
  while (start < (int)raw.length()) {
    int sep = raw.indexOf('|', start);
    String token = (sep < 0) ? raw.substring(start) : raw.substring(start, sep);
    int colon = token.indexOf(':');
    if (colon > 0) {
      String key = token.substring(0, colon);
      String val = token.substring(colon + 1);
      key.trim();
      val.trim();

      if (key == "N") {
        uint32_t value = 0;
        if (parseStrictUint(val, value) && value > 0) {
          out.networkId = value;
          out.hasNetworkId = true;
        }
      } else if (key == "T") {
        out.type = strToMsgType(val);
      } else if (key == "S") {
        uint32_t value = 0;
        if (parseStrictUint(val, value) && value >= LORA_ADDR_ARU_MIN && value <= LORA_ADDR_ARU_MAX) {
          out.srcAddr = (uint16_t)value;
          out.hasSrc = true;
        }
      } else if (key == "D") {
        uint32_t value = 0;
        if (parseStrictUint(val, value) && value >= LORA_ADDR_BASE_MIN && value <= LORA_ADDR_BASE_MAX) {
          out.dstAddr = (uint16_t)value;
          out.hasDst = true;
        }
      } else if (key == "Q") {
        uint32_t value = 0;
        if (parseStrictUint(val, value) && value > 0) {
          out.seq = value;
          out.hasSeq = true;
        }
      } else if (key == "B") {
        out.batteryPct = val.toInt();
      } else if (key == "BV") {
        out.batteryMv = val.toInt();
      } else if (key == "SD") {
        out.sdFreePct = val.toInt();
      } else if (key == "SDB") {
        out.sdFreeBytes = strtoull(val.c_str(), nullptr, 10);
      } else if (key == "LN") {
        out.latScaled = (int32_t)strtol(val.c_str(), nullptr, 10);
      } else if (key == "LT") {
        out.lonScaled = (int32_t)strtol(val.c_str(), nullptr, 10);
      } else if (key == "GPS") {
        out.gpsValid = (val.toInt() == 1);
      } else if (key == "GA") {
        out.gpsAgeSec = (uint32_t)strtoul(val.c_str(), nullptr, 10);
      } else if (key == "RTC") {
        out.rtcMs = strtoull(val.c_str(), nullptr, 10);
      } else if (key == "M") {
        out.mode = val;
      } else if (key == "REC") {
        out.recording = (val.toInt() == 1);
      } else if (key == "ERR") {
        out.errFlags = (uint32_t)strtoul(val.c_str(), nullptr, 10);
      } else if (key == "ER") {
        out.emgReason = val;
      } else if (key == "CV") {
        out.configVersion = val.toInt();
      }
    }
    if (sep < 0) break;
    start = sep + 1;
  }

  if (out.type != LoRaMsgType::STATUS &&
      out.type != LoRaMsgType::ALIVE &&
      out.type != LoRaMsgType::EMG) {
    return false;
  }
  return out.hasSrc && out.hasDst && out.hasSeq;
}

bool parseLoRaAck(const String &raw, LoRaAckMsg &out) {
  out = LoRaAckMsg();
  LoRaMsgType t = LoRaMsgType::UNKNOWN;
  bool hasAq = false;

  int start = 0;
  while (start < (int)raw.length()) {
    int sep = raw.indexOf('|', start);
    String token = (sep < 0) ? raw.substring(start) : raw.substring(start, sep);
    int colon = token.indexOf(':');
    if (colon > 0) {
      String key = token.substring(0, colon);
      String val = token.substring(colon + 1);
      key.trim();
      val.trim();

      if (key == "N") { uint32_t v = 0; if (parseStrictUint(val, v) && v > 0) { out.networkId = v; out.hasNetworkId = true; } }
      else if (key == "T") t = strToMsgType(val);
      else if (key == "S") { uint32_t v = 0; if (parseStrictUint(val, v)) out.srcAddr = (uint16_t)v; }
      else if (key == "D") { uint32_t v = 0; if (parseStrictUint(val, v)) out.dstAddr = (uint16_t)v; }
      else if (key == "Q") { uint32_t v = 0; if (parseStrictUint(val, v)) out.seq = v; }
      else if (key == "AQ") { uint32_t v = 0; if (parseStrictUint(val, v)) { out.ackSeq = v; hasAq = true; } }
      else if (key == "R") out.result = val;
    }
    if (sep < 0) break;
    start = sep + 1;
  }

  out.valid = (t == LoRaMsgType::ACK && out.srcAddr > 0 && out.dstAddr > 0 && hasAq);
  return out.valid;
}

String encodeLoRaAck(uint16_t srcAddr, uint16_t dstAddr, uint32_t seq, uint32_t ackSeq, const String &result, uint32_t networkId) {
  String pkt = (networkId > 0 ? ("N:" + String(networkId) + "|") : String("")) +
               "T:ACK|S:" + String(srcAddr) +
               "|D:" + String(dstAddr) +
               "|Q:" + String(seq) +
               "|AQ:" + String(ackSeq) +
               "|R:" + result;
  return pkt;
}

static String encodeDuty(const DutyWindow &d) {
  return String(d.enabled ? 1 : 0) + "," +
         String(d.startHour) + "," +
         String(d.startMinute) + "," +
         String(d.endHour) + "," +
         String(d.endMinute);
}

String encodeLoRaCfg(uint16_t srcAddr, uint16_t dstAddr, uint32_t seq, const AruConfigPayload &cfg, uint32_t networkId) {
  String pkt = (networkId > 0 ? ("N:" + String(networkId) + "|") : String("")) +
               "T:CFG|S:" + String(srcAddr) +
               "|D:" + String(dstAddr) +
               "|Q:" + String(seq) +
               "|CV:" + String(cfg.configVersion) +
               "|CID:" + cfg.configId +
               "|D1:" + encodeDuty(cfg.d1) +
               "|D2:" + encodeDuty(cfg.d2) +
               "|D3:" + encodeDuty(cfg.d3) +
               "|RD:" + String(cfg.recordingDurationSec) +
               "|SR:" + String(cfg.sampleRateHz) +
               "|PB:" + String(cfg.playbackEnabled ? 1 : 0) + "," +
                        String(cfg.playbackDurationSec) + "," +
                        String(cfg.playbackRepetitions) + "," +
                        String(cfg.playbackVolume) +
               "|F:" + (cfg.filter.enabled
                         ? ("1," + String(cfg.filter.highPassHz) + "," +
                            String(cfg.filter.lowPassHz) + "," +
                            String(cfg.filter.gainMultiplier))
                         : String("0,0,0,1"));
  return pkt;
}

bool validateAruConfig(const AruConfigPayload &cfg, String &errorOut) {
  if (cfg.configVersion <= 0) {
    errorOut = "Invalid configVersion";
    return false;
  }
  if (cfg.sampleRateHz <= 0) {
    errorOut = "Invalid sampleRateHz";
    return false;
  }
  if (cfg.filter.enabled) {
    if (cfg.filter.highPassHz <= 0 ||
        cfg.filter.highPassHz >= cfg.filter.lowPassHz ||
        cfg.filter.lowPassHz >= (cfg.sampleRateHz / 2)) {
      errorOut = "Filter cutoffs must satisfy 0 < highPassHz < lowPassHz < sampleRateHz/2";
      return false;
    }
    if (cfg.filter.gainMultiplier != 1 &&
        cfg.filter.gainMultiplier != 2 &&
        cfg.filter.gainMultiplier != 4) {
      errorOut = "Filter gainMultiplier must be 1, 2, or 4";
      return false;
    }
  }
  return true;
}

}  // namespace Aviora
