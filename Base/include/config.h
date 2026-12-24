#pragma once

// ============================================================
// DYNAMIC HARDWARE DEVICE IDENTITY
// ============================================================
// Generates a hardware-unique ID from the ESP32 MAC address (e.g., BASE_7016139C)
inline String getHardwareBaseId() {
  uint64_t chipId = ESP.getEfuseMac();
  uint32_t lower32 = (uint32_t)(chipId & 0xFFFFFFFF);
  char buf[32];
  snprintf(buf, sizeof(buf), "BASE_%08lX", (unsigned long)lower32);
  return String(buf);
}

// Global accessor for current runtime Base ID
extern String gCurrentBaseId;
inline const String& getBaseId() {
  return gCurrentBaseId;
}

#define AVIORA_DEVICE_NAME      "Aviora Base"
#define AVIORA_FIRMWARE_VERSION "2.0.0"

// LoRa Address Ranges (Master Engineering Instructions)
#define LORA_ADDR_BROADCAST     0x0000
#define LORA_ADDR_BASE_MIN      0x0001
#define LORA_ADDR_BASE_MAX      0x00FF
#define LORA_ADDR_ARU_MIN       0x0100
#define LORA_ADDR_ARU_MAX       0x7FFF

// ============================================================
// PROVISIONING ACCESS POINT (AP)
// ============================================================
// SSID is dynamically generated using the Base ID: "Aviora-" + Base ID
#define AVIORA_AP_SSID_PREFIX  "Aviora-"
#define AVIORA_AP_IP           "192.168.4.1"

// ============================================================
// FIREBASE PROJECT CONFIGURATION (Defaults)
// ============================================================
// Fallback defaults if not supplied in the Wi-Fi AP dashboard
#ifndef AVIORA_DATABASE_URL
#define AVIORA_DATABASE_URL    ""
#endif

#ifndef AVIORA_API_KEY
#define AVIORA_API_KEY         ""
#endif

// ============================================================
// HARDWARE PIN DEFINITIONS (SPI, LoRa, SD, INA219)
// ============================================================
// Shared SPI Bus
#define SPI_SCK   18
#define SPI_MISO  19
#define SPI_MOSI  23

// LoRa SX1278 RA-02 Pins & RF Parameters
#define LORA_SS          5
#define LORA_RST         14
#define LORA_DIO0        26
#define LORA_FREQUENCY   433E6
#define LORA_SF          7
#define LORA_BW          125E3
#define LORA_CR          5
#define LORA_SYNC_WORD   0xA5
#define LORA_PREAMBLE    8

// SD Card SPI CS
#define SD_CS            13
#define SD_INIT_SPEED_HZ 4000000UL

// Base Battery Monitor INA219 (I2C)
#define INA219_SDA       21
#define INA219_SCL       22
#define INA219_ADDR      0x40

// ============================================================
// TIMING & BUFFER DEFINITIONS
// ============================================================
#define FIREBASE_POLL_INTERVAL 60000UL
#define AUDIT_MAX_LINE         420
#define RX_QUEUE_SIZE          8
#define RX_PACKET_MAX          255

#define AVIORA_DEFAULT_AP_PASSWORD "birdmonitor"


