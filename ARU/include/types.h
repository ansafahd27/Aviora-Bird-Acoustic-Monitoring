#pragma once
#include <Arduino.h>

struct DutyWindow {
  bool enabled;
  uint8_t startHour;
  uint8_t startMinute;
  uint8_t endHour;
  uint8_t endMinute;
};

struct DeviceConfig {
  uint32_t version;
  bool enabled;
  uint32_t recordingDurationSec;
  uint32_t sampleRateHz;
  bool playbackEnabled;
  uint32_t playbackDurationSec;
  uint8_t playbackRepetitions;
  uint8_t playbackVolume;
  char playbackFile[32];
  DutyWindow duty1;
  DutyWindow duty2;
  DutyWindow duty3;
  bool filterEnabled;
  uint16_t filterHighPassHz;
  uint16_t filterLowPassHz;
  uint8_t filterGain;
};

enum DeviceState {
  STATE_ACTIVE,
  STATE_HEARTBEAT,
  STATE_EMERGENCY
};
