#include "scheduler.h"
#include "power_rtc.h"
#include "sd_manager.h"
#include "lora_manager.h"
#include "audio_manager.h"
#include "ble_service.h"
#include "config_manager.h"
#include "identity_manager.h"
#include "gps_manager.h"

static void preparePowerGatesForDeepSleep() {
  // Match the board's gate polarity: GPIO 8 LOW turns 5 V off, while
  // GPIO 38 HIGH turns the 3.3 V rail off. Hold both levels during sleep.
  pinMode(POWER_5V_GATE, OUTPUT);
  pinMode(POWER_3V3_GATE, OUTPUT);
  power5V(false);
  power3V3(false);
  gpio_hold_en((gpio_num_t)POWER_5V_GATE);
  gpio_hold_en((gpio_num_t)POWER_3V3_GATE);
  gpio_deep_sleep_hold_en();
}

int minutesOfDay(uint8_t hour, uint8_t minute) {
  return (hour * 60 + minute);
}

bool dutyActive(const DutyWindow &duty, int nowMinutes) {
  if (!duty.enabled) return false;
  int start = minutesOfDay(duty.startHour, duty.startMinute);
  int end = minutesOfDay(duty.endHour, duty.endMinute);
  if (start < end) return (nowMinutes >= start && nowMinutes < end);
  else if (start > end) return (nowMinutes >= start || nowMinutes < end);
  return false; 
}

int currentDuty(const DateTime &now) {
  int current = now.hour() * 60 + now.minute();
  if (dutyActive(config.duty1, current)) return 1;
  if (dutyActive(config.duty2, current)) return 2;
  if (dutyActive(config.duty3, current)) return 3;
  return 0;
}

DateTime calculateNextDutyStart(const DateTime &now) {
  uint32_t bestEpoch = (now + TimeSpan(7, 0, 0, 0)).unixtime();
  bool found = false;
  DutyWindow duties[3] = { config.duty1, config.duty2, config.duty3 };
  for (int d = 0; d < 3; d++) {
    if (!duties[d].enabled) continue;
    DateTime today(now.year(), now.month(), now.day(), duties[d].startHour, duties[d].startMinute, 0);
    uint32_t candidateEpoch = today.unixtime();
    if (candidateEpoch <= now.unixtime()) candidateEpoch += 24UL * 60 * 60;
    if (!found || candidateEpoch < bestEpoch) { bestEpoch = candidateEpoch; found = true; }
  }
  return DateTime(bestEpoch);
}

DateTime calculateNextWakeEvent(const DateTime &now) {
  if (currentDuty(now) > 0) return now + TimeSpan(ACTIVE_DUTY_SLEEP_SEC);
  DateTime nextDuty = calculateNextDutyStart(now);
  uint32_t lastHb = loadLastHeartbeatEpoch();
  uint32_t nextHbEpoch = (lastHb == 0) ? now.unixtime() + HEARTBEAT_INTERVAL_SEC : lastHb + HEARTBEAT_INTERVAL_SEC;
  if (nextHbEpoch <= now.unixtime()) nextHbEpoch = now.unixtime() + 60;
  DateTime nextHb(nextHbEpoch);
  return (nextHb < nextDuty) ? nextHb : nextDuty;
}

void scheduleNextWake() {
  // If user is currently using BLE or active file transfer, do NOT sleep!
  if (isBleActive() || isFileTransferActive()) {
    return;
  }
  if (!rtcReady) {
    Serial0.println("[Scheduler] RTC unavailable; refusing RTC-based deep sleep.");
    return;
  }

  DateTime now = rtc.now();
  DateTime next = calculateNextWakeEvent(now);
  Serial0.println("\n[Scheduler] Current time: " + String(now.timestamp()));
  if (currentDuty(now) > 0) Serial0.println("[Scheduler] Duty ACTIVE. Next cycle at: " + String(next.timestamp()));
  else Serial0.println("[Scheduler] Duty INACTIVE. Next wake at: " + String(next.timestamp()));

  rtc.disableAlarm(1);
  rtc.clearAlarm(1);
  rtc.setAlarm1(next, DS3231_A1_Date);
  esp_sleep_enable_ext0_wakeup((gpio_num_t)RTC_INT_PIN, 0);
  preparePowerGatesForDeepSleep();
  Serial0.println("[Power] Entering deep sleep...");
  delay(100);
  esp_deep_sleep_start();
}

bool emergencyCondition(int &batteryPercent, int &sdPercent) {
  float batteryVoltage = readBatteryVoltage();
  batteryPercent = calculateBatteryPercent(batteryVoltage);
  sdPercent = calculateSDFreePercent();
  return ((batteryPercent >= 0 && batteryPercent < 20) ||
          (sdReady && sdPercent < 5) || !sdReady || !ina219Ready || !rtcReady || audioHardwareFault);
}

void scheduleEmergencyWake() {
  if (isBleActive() || isFileTransferActive()) {
    return;
  }
  if (!rtcReady) {
    Serial0.println("[Emergency] RTC unavailable; staying awake rather than scheduling an invalid wake alarm.");
    return;
  }

  DateTime now = rtc.now();
  uint32_t lastEmergency = loadLastEmergencyEpoch();

  uint32_t nextEpoch;
  if (lastEmergency == 0) {
    nextEpoch = now.unixtime() + HEARTBEAT_INTERVAL_SEC;
  } else {
    nextEpoch = lastEmergency + HEARTBEAT_INTERVAL_SEC;
    if (nextEpoch <= now.unixtime()) {
      nextEpoch = now.unixtime() + HEARTBEAT_INTERVAL_SEC;
    }
  }

  DateTime next(nextEpoch);
  Serial0.println("[Emergency] Duty process disabled.");
  Serial0.println("[Emergency] Next EMG check/transmission: " + String(next.timestamp()));

  rtc.disableAlarm(1);
  rtc.clearAlarm(1);
  rtc.setAlarm1(next, DS3231_A1_Date);

  esp_sleep_enable_ext0_wakeup((gpio_num_t)RTC_INT_PIN, 0);
  preparePowerGatesForDeepSleep();
  Serial0.println("[Power] Entering deep sleep...");
  delay(100);
  esp_deep_sleep_start();
}

void runAAMCycle() {
  if (!rtcReady) {
    Serial0.println("[Scheduler] RTC unavailable; scheduled recording/LoRa cycle skipped.");
    return;
  }
  DateTime now = rtc.now();

  int batteryPercent = 0;
  int sdPercent = 0;

  if (emergencyCondition(batteryPercent, sdPercent)) {
    currentState = STATE_EMERGENCY;
    uint32_t lastEmergency = loadLastEmergencyEpoch();
    bool emergencyDue = (lastEmergency == 0) || (now.unixtime() - lastEmergency >= HEARTBEAT_INTERVAL_SEC);

    Serial0.printf("[Emergency] Battery=%d%% SD Free=%d%%\n", batteryPercent, sdPercent);

    if (emergencyDue) {
      Serial0.println("[Emergency] EMG transmission due.");
      loraReady = loraInit();
      if (loraReady) {
        String reason = batteryPercent >= 0 && batteryPercent < 20 ? "LOW_BATTERY" :
                        (!sdReady || !ina219Ready || !rtcReady || audioHardwareFault ? "HARDWARE" : "LOW_SD");
        if (sdReady) {
          File ev = SD.open("/emergency.log", FILE_APPEND);
          if (ev) { ev.printf("%lu,%s,%d,%d\n", (unsigned long)now.unixtime(), reason.c_str(), batteryPercent, sdPercent); ev.close(); }
          else Serial0.printf("[Emergency] Could not persist event: %s\n", reason.c_str());
        } else Serial0.printf("[Emergency] SD unavailable; event not persisted: %s\n", reason.c_str());
        sendStatus();
        receiveLoRaCommands();
      if (rtcReady) saveLastEmergencyEpoch(rtc.now().unixtime());
      } else {
        Serial0.println("[Emergency] LoRa unavailable. EMG will be retried later.");
      }
    } else {
      uint32_t remaining = (lastEmergency + HEARTBEAT_INTERVAL_SEC > now.unixtime())
        ? (lastEmergency + HEARTBEAT_INTERVAL_SEC - now.unixtime())
        : HEARTBEAT_INTERVAL_SEC;
      Serial0.printf("[Emergency] EMG not due yet. Next in %lu sec.\n", (unsigned long)remaining);
    }

    power5V(false);
    powerDownNetwork();
    scheduleEmergencyWake();
    return;
  }

  int duty = currentDuty(now);

  if (duty == 0) {
    uint32_t lastHb = loadLastHeartbeatEpoch();
    if (lastHb != 0 && now.unixtime() - lastHb < HEARTBEAT_INTERVAL_SEC) {
      Serial0.println("[Scheduler] No active duty, heartbeat not due.");
      Serial0.println("[Scheduler] Listening for BLE pairing button for 10s...");

      // User grace window: wait 10 seconds checking BLE button before going to deep sleep!
      unsigned long waitStart = millis();
      while (millis() - waitStart < 10000UL) {
        handleBleLoop();
        if (isBleActive()) {
          Serial0.println("[Scheduler] BLE activated by user during non-duty window.");
          return; // Stay awake in main loop for BLE interaction!
        }
        delay(1);
      }

      power5V(false);
      powerDownNetwork();
      scheduleNextWake();
      return;
    }

    Serial0.println("[Scheduler] Sending HEARTBEAT.");
    currentState = STATE_HEARTBEAT;

    float gpsLat=0, gpsLon=0;
    readGPSFix(gpsLat, gpsLon, GPS_FIX_TIMEOUT_MS, true);

    loraReady = loraInit();
    sendStatus();
    if (loraReady) {
      // Also ask Base if there is an updated configuration pending
      receiveLoRaCommands();
    }

    saveLastHeartbeatEpoch(rtc.now().unixtime());

    power5V(false);
    powerDownNetwork();
    scheduleNextWake();
    return;
  }

  // Active Duty
  Serial0.printf("[Scheduler] Duty %d\n", duty);
  powerDownNetwork();

  if (config.playbackEnabled && config.playbackRepetitions > 0) {
    for (int i = 0; i < config.playbackRepetitions; i++) {
      if (isBleActive()) {
        Serial0.println("[Scheduler] Duty cycle paused for BLE.");
        return;
      }
      performPlayback();
    }
  }

  if (isBleActive()) {
    Serial0.println("[Scheduler] Duty cycle paused for BLE.");
    return;
  }

  performRecording(duty);
  if (isBleActive()) {
    Serial0.println("[Scheduler] Duty cycle paused for BLE.");
    return;
  }

  currentState = STATE_ACTIVE;

  Serial0.println("\n[Network] Waking up LoRa/GPS...");
  loraReady = loraInit();
  sendStatus();
  if (loraReady) {
    receiveLoRaCommands();
  }

  power5V(false);
  sdEnd();
  powerDownNetwork();
  scheduleNextWake();
}
