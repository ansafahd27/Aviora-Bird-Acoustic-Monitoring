#include "gps_manager.h"
#include "power_rtc.h"
#include "lora_manager.h"

TinyGPSPlus gps;
HardwareSerial gpsSerial(1);

static float g_lastLat = 0.0, g_lastLon = 0.0;

void loadLastKnownLocation() {
  Preferences p;
  p.begin("gps", true);
  g_lastLat = p.getFloat("lat", 0.0);
  g_lastLon = p.getFloat("lon", 0.0);
  p.end();
}

bool getLastKnownLocation(float &latOut, float &lonOut) {
  if (g_lastLat == 0.0 && g_lastLon == 0.0) {
    loadLastKnownLocation();
  }
  latOut = g_lastLat;
  lonOut = g_lastLon;
  return (latOut != 0.0 || lonOut != 0.0);
}

uint32_t getLastKnownLocationAgeSeconds() {
  Preferences p; p.begin("gps", true); uint32_t fixedAt=p.getUInt("lastFix", 0); p.end();
  uint32_t now=rtc.now().unixtime();
  return fixedAt != 0 && now >= fixedAt ? now-fixedAt : UINT32_MAX;
}

void saveLastKnownLocation(float lat, float lon) {
  Preferences p;
  p.begin("gps", false);
  p.putFloat("lat", lat);
  p.putFloat("lon", lon);
  p.putUInt("lastFix", rtc.now().unixtime());
  p.end();
}

bool readGPSFix(float &latOut, float &lonOut, unsigned long timeoutMs, bool force) {
  if (!force) {
    Preferences p;
    p.begin("gps", true);
    uint32_t lastFix = p.getUInt("lastFix", 0);
    p.end();
    uint32_t nowEpoch = rtc.now().unixtime();
    if (lastFix != 0 && nowEpoch >= lastFix && (nowEpoch - lastFix) < GPS_FIX_INTERVAL_SEC) {
      Serial0.printf("[GPS] Skipping fix (last fix %lu sec ago, interval %lu sec). Using cached location.\n",
                     (unsigned long)(nowEpoch - lastFix), (unsigned long)GPS_FIX_INTERVAL_SEC);
      return getLastKnownLocation(latOut, lonOut);
    }
  }

  // GPS and SX1278 share the switched 3.3 V rail. Shut LoRa down before
  // powering GPS, then cut the shared rail as soon as the fix window ends.
  if (loraReady) powerDownNetwork();
  power3V3(true);
  delay(100);
  gpsSerial.begin(GPS_BAUD, SERIAL_8N1, GPS_RX, GPS_TX);
  unsigned long start = millis();
  bool gotFix = false;
  Serial0.printf("[GPS] Starting GPS fix search (timeout %lu ms)...\n", timeoutMs);
  while (millis() - start < timeoutMs) {
    while (gpsSerial.available()) {
      if (gps.encode(gpsSerial.read()) && gps.location.isValid() && gps.location.isUpdated()) {
        latOut = gps.location.lat();
        lonOut = gps.location.lng();
        gotFix = true;
      }
    }
    if (gotFix) {
      Serial0.printf("[GPS] Location fix acquired in %lu ms! Cutting window early.\n", millis() - start);
      break;
    }
    delay(10);
  }
  gpsSerial.end();
  power3V3(false);
  if (gotFix) {
    saveLastKnownLocation(latOut, lonOut);
    // If GPS has valid date and time, sync DS3231 RTC
    if (gps.date.isValid() && gps.time.isValid() && gps.date.year() >= 2024) {
      DateTime gpsDt(
        gps.date.year(), gps.date.month(), gps.date.day(),
        gps.time.hour(), gps.time.minute(), gps.time.second()
      );
      DateTime localDt(gpsDt.unixtime() + LOCAL_TIME_OFFSET_SEC);
      rtc.adjust(localDt);
      Serial0.printf("[GPS] RTC synced from GPS satellite time: %04d-%02d-%02d %02d:%02d:%02d UTC\n",
                     gpsDt.year(), gpsDt.month(), gpsDt.day(),
                     gpsDt.hour(), gpsDt.minute(), gpsDt.second());
    }
  } else {
    Serial0.printf("[GPS] Fix timeout reached (%lu ms). Using last known location.\n", timeoutMs);
    loadLastKnownLocation();
    latOut = g_lastLat;
    lonOut = g_lastLon;
  }
  return gotFix;
}
