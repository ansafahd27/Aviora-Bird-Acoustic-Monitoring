#pragma once
#include <Arduino.h>
#include <Wire.h>
#include <RTClib.h>
#include <Preferences.h>
#include "config.h"

extern RTC_DS3231 rtc;
extern Preferences prefs;
extern bool rtcReady;
extern bool ina219Ready;

void rtcInit();
bool ina219Init();
float readBatteryVoltage();
int calculateBatteryPercent(float voltage);

uint32_t loadLastHeartbeatEpoch();
void saveLastHeartbeatEpoch(uint32_t epoch);
uint32_t loadLastEmergencyEpoch();
void saveLastEmergencyEpoch(uint32_t epoch);
