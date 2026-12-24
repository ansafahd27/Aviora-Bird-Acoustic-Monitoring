#include "sd_manager.h"

SPIClass sdSPI(FSPI);
bool sdReady = false;

void sdInit() {
  power5V(true);
  delay(1200); 

  pinMode(SD_CS, OUTPUT); 
  digitalWrite(SD_CS, HIGH);
  pinMode(SD_MISO, INPUT_PULLUP);

  sdSPI.begin(SD_SCK, SD_MISO, SD_MOSI, SD_CS);
  delay(100);

  // Send dummy clock cycles with CS HIGH so SD card switches to SPI mode cleanly
  for (int i = 0; i < 10; i++) {
    sdSPI.transfer(0xFF);
  }
  digitalWrite(SD_CS, HIGH);
  delay(50);

  // Try a faster clock first so sequential audio playback has enough read
  // bandwidth. Fall back to slower clocks for cards or wiring that need it.
  if (!SD.begin(SD_CS, sdSPI, SD_SPI_HZ)) {
    Serial0.println("[SD] 20MHz init failed; power-cycling and retrying at 1MHz.");
    SD.end();
    sdSPI.end();
    digitalWrite(SD_CS, LOW);
    power5V(false);
    delay(250);
    power5V(true);
    delay(500);
    digitalWrite(SD_CS, HIGH);
    sdSPI.begin(SD_SCK, SD_MISO, SD_MOSI, SD_CS);
    for (int i = 0; i < 10; i++) sdSPI.transfer(0xFF);
    if (!SD.begin(SD_CS, sdSPI, 1000000)) {
      Serial0.println("[SD] 1MHz init failed; retrying at 400kHz.");
      SD.end();
      delay(200);
      if (!SD.begin(SD_CS, sdSPI, 400000)) {
        Serial0.println("[SD] CRITICAL: SD Initialization FAILED permanently."); 
        Serial0.println("[SD] Check: 1) Card formatted as FAT32 (not exFAT)? 2) Pull-up resistors present? 3) Power wiring?");
        sdReady = false; 
        return; 
      }
    }
  }
  
  sdReady = true; 

  // Maintain required directory structure for recordings and call playback.
  if (!SD.exists("/recordings")) SD.mkdir("/recordings");
  if (!SD.exists("/call")) SD.mkdir("/call");

  File test = SD.open("/aru_wake_test.txt", FILE_WRITE);
  if (test) {
    test.println("ARU wake cycle verified successfully.");
    test.close();
  } else {
    Serial0.println("[SD] WARNING: Card mounted READ-ONLY or write test failed.");
  }
}

bool isSDMounted() {
  return sdReady && SD.cardType() != CARD_NONE && SD.totalBytes() > 0;
}

uint8_t calculateSDFreePercent() {
  if (!isSDMounted()) return 0;
  uint64_t total = SD.totalBytes();
  if (total == 0) return 0;
  uint64_t used = SD.usedBytes();
  if (used > total) return 0;
  return (uint8_t)(((total - used) * 100) / total);
}

void sdEnd() {
  if (sdReady) {
    SD.end();
    sdSPI.end();
    sdReady = false;
  }
  pinMode(SD_CS, OUTPUT);   digitalWrite(SD_CS, LOW);
  pinMode(SD_MOSI, OUTPUT); digitalWrite(SD_MOSI, LOW);
  pinMode(SD_SCK, OUTPUT);  digitalWrite(SD_SCK, LOW);
  pinMode(SD_MISO, INPUT);
}
