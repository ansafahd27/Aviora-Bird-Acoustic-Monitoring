#pragma once
#include <Arduino.h>

// ============================================================
// DEVICE CONFIGURATION & PIN DEFINITIONS
// ============================================================
#define ARU_ID "ARU001"

// ---------------- POWER GATES (MOSFETs) ----------------
#define POWER_5V_GATE   8
#define POWER_3V3_GATE  38

#define POWER_ON_5      HIGH
#define POWER_OFF_5     LOW

#define POWER_ON_3      LOW
#define POWER_OFF_3     HIGH

inline void power5V(bool on) { digitalWrite(POWER_5V_GATE, on ? POWER_ON_5 : POWER_OFF_5); }
inline void power3V3(bool on) { digitalWrite(POWER_3V3_GATE, on ? POWER_ON_3 : POWER_OFF_3); }

// ---------------- SD CARD (FSPI) ----------------
#define SD_CS   10
#define SD_MOSI 11
#define SD_SCK  12
#define SD_MISO 13
#define SD_SPI_HZ 20000000

// ---------------- LORA SX1278 (HSPI) ----------------
#define LORA_CS        4
#define LORA_MOSI      7
#define LORA_MISO      5
#define LORA_SCK       6
#define LORA_RST       9
#define LORA_DIO0      14

#define LORA_FREQUENCY 433E6
#define LORA_SYNC_WORD 0xA5
#define LORA_RX_WINDOW_MS 20000

// ---------------- I2C & RTC DS3231 ----------------
#define I2C_SDA 15
#define I2C_SCL 16
#define RTC_INT_PIN 20
#define ACTIVE_DUTY_SLEEP_SEC 10
#define HEARTBEAT_INTERVAL_SEC (4UL * 60UL * 60UL)
#define LOCAL_TIME_OFFSET_SEC (5L * 3600L + 30L * 60L) // UTC+5:30

// ---------------- GPS ----------------
#define GPS_RX 18   
#define GPS_TX 17   
#define GPS_BAUD 9600
#define GPS_FIX_TIMEOUT_MS 120000UL   // 2 minutes maximum window for GPS location fetch
#define GPS_FIX_INTERVAL_SEC (4UL * 60UL * 60UL) // 4 hours between automatic GPS fixes

// ---------------- I2S AUDIO (MAX98357A & INMP441) ----------------
#define I2S_BCLK 41
#define I2S_WS   42
#define I2S_MIC  2
#define I2S_SPK  1
#define AUDIO_SAMPLE_RATE 16000

// ---------------- INA219 POWER MONITOR ----------------
#define INA219_ADDR        0x40
#define INA219_REG_CONFIG  0x00
#define INA219_REG_SHUNTV  0x01
#define INA219_REG_BUSV    0x02
#define INA219_REG_CAL     0x05
#define INA219_CONFIG_DEFAULT 0x399F

// ---------------- BLE SERVICE MODE ----------------
#define PIN_PAIR_BUTTON 19 // Active LOW button to GND
#define PIN_LED_RED     39 // Active HIGH
#define PIN_LED_GREEN   40 // Active HIGH

#define PAIR_HOLD_MS    3000
#define ADV_WINDOW_MS   20000
#define LED_BLINK_MS    500
