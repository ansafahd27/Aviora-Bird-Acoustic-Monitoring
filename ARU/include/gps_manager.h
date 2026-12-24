#pragma once
#include <Arduino.h>
#include <TinyGPS++.h>
#include <Preferences.h>
#include "config.h"

extern TinyGPSPlus gps;
extern HardwareSerial gpsSerial;

bool readGPSFix(float &latOut, float &lonOut, unsigned long timeoutMs = GPS_FIX_TIMEOUT_MS, bool force = false);
bool getLastKnownLocation(float &latOut, float &lonOut);
uint32_t getLastKnownLocationAgeSeconds();
void loadLastKnownLocation();
void saveLastKnownLocation(float lat, float lon);
