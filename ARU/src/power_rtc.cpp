#include "power_rtc.h"

RTC_DS3231 rtc;
Preferences prefs;
bool rtcReady = false;
bool ina219Ready = false;

void rtcInit() {
  rtcReady = false;
  Wire.begin(I2C_SDA, I2C_SCL);
  if (!rtc.begin()) { Serial0.println("[RTC] DS3231 NOT FOUND"); return; }

  DateTime buildTime(F(__DATE__), F(__TIME__));
  DateTime now = rtc.now();

  // Check if build timestamp is newer than stored RTC time (indicates fresh flash/firmware upload)
  // or if the RTC lost power
  if (rtc.lostPower() || now.unixtime() < buildTime.unixtime()) {
    Serial0.println("[RTC] Flash upload or power loss detected - updating RTC to build time...");
    rtc.adjust(buildTime);
  }

  rtcReady = true;
  pinMode(RTC_INT_PIN, INPUT_PULLUP);
}

static bool ina219WriteReg(uint8_t reg, uint16_t value) {
  Wire.beginTransmission(INA219_ADDR);
  Wire.write(reg);
  Wire.write((value >> 8) & 0xFF);
  Wire.write(value & 0xFF);
  return Wire.endTransmission() == 0;
}

static bool ina219ReadReg(uint8_t reg, uint16_t &value) {
  Wire.beginTransmission(INA219_ADDR);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom((int)INA219_ADDR, 2) != 2) return false;
  value = (Wire.read() << 8) | Wire.read();
  return true;
}

bool ina219Init() {
  ina219Ready = false;
  Wire.beginTransmission(INA219_ADDR);
  byte error = Wire.endTransmission();
  if (error != 0) {
    Serial0.printf("[INA219] Device not responding at I2C address 0x%02X (error=%d). Check I2C pullups/wiring.\n", INA219_ADDR, error);
    return false;
  }
  ina219Ready = ina219WriteReg(INA219_REG_CONFIG, INA219_CONFIG_DEFAULT);
  return ina219Ready;
}

float readBatteryVoltage() {
  uint16_t raw;
  if (!ina219ReadReg(INA219_REG_BUSV, raw)) {
    ina219Ready = false;
    Serial0.println("[INA219] Failed to read BUSV register!");
    return 0.0;
  }
  ina219Ready = true;
  float v = (raw >> 3) * 0.004f;
  return v;
}

int calculateBatteryPercent(float voltage) {
  if (voltage <= 0) return -1;
  return constrain(map((int)(voltage * 100), 330, 420, 0, 100), 0, 100);
}

uint32_t loadLastHeartbeatEpoch() {
  prefs.begin("hb", true);
  uint32_t v = prefs.getUInt("last", 0);
  prefs.end();
  return v;
}

void saveLastHeartbeatEpoch(uint32_t epoch) {
  prefs.begin("hb", false);
  prefs.putUInt("last", epoch);
  prefs.end();
}

uint32_t loadLastEmergencyEpoch() {
  prefs.begin("emg", true);
  uint32_t v = prefs.getUInt("last", 0);
  prefs.end();
  return v;
}

void saveLastEmergencyEpoch(uint32_t epoch) {
  prefs.begin("emg", false);
  prefs.putUInt("last", epoch);
  prefs.end();
}
