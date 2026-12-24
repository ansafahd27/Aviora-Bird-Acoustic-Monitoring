#pragma once
#include <Arduino.h>

inline uint16_t crc16(const String &data) {
  uint16_t crc = 0xFFFF;
  for (uint16_t i = 0; i < data.length(); i++) {
    crc ^= (uint8_t)data[i];
    for (uint8_t j = 0; j < 8; j++) {
      if (crc & 0x0001) crc = (crc >> 1) ^ 0xA001;
      else crc >>= 1;
    }
  }
  return crc;
}

inline String crcHex(const String &payload) {
  uint16_t crc = crc16(payload);
  char buffer[5];
  snprintf(buffer, sizeof(buffer), "%04X", crc);
  return String(buffer);
}

inline bool verifyPacketCRC(const String &packet, String logContext = "RX") {
  int last = packet.lastIndexOf('|');
  if (last < 0) {
    Serial0.println("[" + logContext + "] CRC field missing.");
    return false;
  }

  String payload = packet.substring(0, last);
  String received = packet.substring(last + 1);
  received.trim();

  String expected = crcHex(payload);
  if (!received.equalsIgnoreCase(expected)) {
    Serial0.println("[" + logContext + "] CRC mismatch. Expected: " + expected + " Received: " + received);
    return false;
  }
  return true;
}

inline int splitFields(const String &packet, String fields[], int maxFields) {
  int count = 0;
  int start = 0;
  while (count < maxFields - 1) {
    int pos = packet.indexOf('|', start);
    if (pos < 0) break;
    fields[count++] = packet.substring(start, pos);
    start = pos + 1;
  }
  if (count < maxFields) fields[count++] = packet.substring(start);
  return count;
}
