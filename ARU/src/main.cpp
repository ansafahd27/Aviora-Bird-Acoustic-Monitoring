#include <Arduino.h>
#include "config.h"
#include "types.h"
#include "identity_manager.h"
#include "config_manager.h"
#include "power_rtc.h"
#include "sd_manager.h"
#include "lora_manager.h"
#include "audio_manager.h"
#include "gps_manager.h"
#include "scheduler.h"
#include "ble_service.h"

void setup() {
  Serial0.begin(115200);
  delay(1000);

  // Initialize Dynamic Identity Manager
  IdentityManager::init();

  // Initialize MOSFET power rails
  pinMode(POWER_5V_GATE, OUTPUT);
  pinMode(POWER_3V3_GATE, OUTPUT);
  power5V(false);
  power3V3(false);

  // Chip selects default HIGH
  pinMode(SD_CS, OUTPUT);
  digitalWrite(SD_CS, HIGH);
  pinMode(LORA_CS, OUTPUT);
  digitalWrite(LORA_CS, HIGH);

  // Initialize Core Peripherals
  rtcInit();
  if (!ina219Init()) {
    Serial0.println("[INA219] Init failed");
  }

  configInit();
  sdInit();
  loraReady = loraInit();

  // Initialize BLE Service & Diagnostics
  setupBle();

  rtc.clearAlarm(1);

  // Check if button is held at boot, if unprovisioned, or if we should run an active duty cycle
  pinMode(PIN_PAIR_BUTTON, INPUT_PULLUP);
  if (!IdentityManager::isProvisioned()) {
    startBleAdvertising();
  } else if (digitalRead(PIN_PAIR_BUTTON) == LOW) {
    Serial0.println("[BOOT] Button held. Opening BLE service window...");
    updatePairButton();
  } else {
    // Run normal scheduled cycle (Playback / Recording / LoRa Status / Sleep)
    runAAMCycle();
  }
}

void loop() {
  static unsigned long idleSince = 0;

  // Service BLE requests and pairing button
  handleBleLoop();

  // If BLE was active and has now completely closed (both disconnected and 20s advertising expired)
  static bool wasBleActive = false;
  if (isBleActive()) {
    wasBleActive = true;
  } else if (wasBleActive) {
    wasBleActive = false;
    runAAMCycle();
    return;
  }

  // If BLE is idle (not advertising, not connected), allow scheduler to put device to sleep
  if (!isBleActive()) {
    if (idleSince == 0) idleSince = millis();
    if (millis() - idleSince > 5000) {
      idleSince = 0;
      scheduleNextWake();
    }
  } else {
    idleSince = 0;
  }

  delay(1);
}
