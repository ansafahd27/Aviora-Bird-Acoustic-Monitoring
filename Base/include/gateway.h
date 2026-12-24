#pragma once

#include <Arduino.h>
#include <Wire.h>
#include <SPI.h>
#include <SD.h>
#include <LoRa.h>
#include <WiFi.h>
#include <WebServer.h>
#include <FirebaseESP32.h>
#include "config.h"


namespace Aviora {

// Duty cycle configuration struct
struct DutyConfig {
  bool enabled;
  int startHour;
  int startMinute;
  int endHour;
  int endMinute;
  String startText;
  String endText;
};

// Device configuration struct
struct DeviceConfig {
  int version;
  int playbackDurationSec;
  int recordingDurationSec;
  bool playbackEnabled;
  int playbackRepetitions;
  int playbackVolume;
  DutyConfig duty1;
  DutyConfig duty2;
  DutyConfig duty3;
};

// Initializes all Base hardware subsystems (WiFi, NTP, SD, INA219, LoRa, Firebase, Dashboard)
void beginGateway();

// Main loop processor servicing WiFi, Firebase polling, and Web dashboard (Core 0)
void handleGateway();

// Dedicated LoRa packet reception and ACK timeout processor (Core 1)
void handleLoRaLoop();

}  // namespace Aviora
