#include "lora_manager.h"
#include "power_rtc.h"
#include "sd_manager.h"
#include "gps_manager.h"
#include "audio_manager.h"
#include "identity_manager.h"
#include "power_rtc.h"
#include <Preferences.h>

SPIClass loraSPI(HSPI);
bool loraReady = false;
DeviceState currentState = STATE_HEARTBEAT;
static uint32_t txSequence = 0;
static uint32_t nextSequence() {
  Preferences p; p.begin("lora", false);
  txSequence = p.getUInt("seq", 0) + 1;
  if (txSequence == 0) txSequence = 1;
  p.putUInt("seq", txSequence); p.end();
  return txSequence;
}

static bool validIdentity() {
  return IdentityManager::isProvisioned() && IdentityManager::getLoRaAddress() != 0 &&
         IdentityManager::getBaseAddress() != 0;
}

bool loraInit() {
  if (!validIdentity()) return false;
  power3V3(true); delay(100);
  pinMode(LORA_RST, OUTPUT); digitalWrite(LORA_RST, LOW); delay(250); digitalWrite(LORA_RST, HIGH); delay(50);
  loraSPI.begin(LORA_SCK, LORA_MISO, LORA_MOSI, LORA_CS);
  LoRa.setPins(LORA_CS, LORA_RST, LORA_DIO0); LoRa.setSPI(loraSPI);
  if (!LoRa.begin(433E6)) return false;
  LoRa.setSyncWord(IdentityManager::getSyncWord()); LoRa.setTxPower(17); LoRa.setSpreadingFactor(9);
  LoRa.setSignalBandwidth(125E3); LoRa.setCodingRate4(5); LoRa.enableCrc(); LoRa.receive();
  return true;
}

void powerDownNetwork() {
  if (loraReady) { LoRa.sleep(); loraSPI.end(); }
  digitalWrite(LORA_CS, LOW); digitalWrite(LORA_RST, LOW); power3V3(false); loraReady = false;
}

static bool sendPacket(const String &packet) {
  if (!loraReady || packet.length() > 240) return false;
  LoRa.idle(); LoRa.beginPacket(); LoRa.print(packet);
  bool ok = LoRa.endPacket() == 1; LoRa.receive(); return ok;
}

static String stateString() {
  if (currentState == STATE_EMERGENCY) return "EMG";
  if (currentState == STATE_ACTIVE) return "REC";
  return "ALIVE";
}

static String makeStatus(const char *type, uint32_t &seq) {
  const uint16_t src = IdentityManager::getLoRaAddress(), dst = IdentityManager::getBaseAddress();
  seq = nextSequence();
  float lat=0, lon=0; bool have = getLastKnownLocation(lat, lon);
  uint32_t gpsAge=getLastKnownLocationAgeSeconds();
  float bv = readBatteryVoltage(); int battery = bv > 0 ? calculateBatteryPercent(bv) : -1;
  uint8_t sdPct = calculateSDFreePercent();
  uint64_t freeBytes = sdReady ? (uint64_t)SD.totalBytes() - SD.usedBytes() : 0;
  DateTime now = rtc.now();
  String p = "N:" + String(IdentityManager::getNetworkIdValue()) + "|T:" + String(type) + "|S:" + String(src) + "|D:" + String(dst) + "|Q:" + String(seq) +
    "|B:" + String(battery) + "|BV:" + String(bv > 0 ? (int)(bv*1000) : -1) +
    "|SD:" + String(sdReady ? sdPct : -1) + "|SDB:" + String((unsigned long long)freeBytes) +
    "|LN:" + String(have ? (int32_t)(lat*1000000.0f) : 0) + "|LT:" + String(have ? (int32_t)(lon*1000000.0f) : 0) +
    "|GPS:" + String(have ? 1 : 0) + "|GA:" + String(gpsAge==UINT32_MAX ? -1 : (long)gpsAge) + "|RTC:" + String((uint64_t)now.unixtime()*1000ULL) +
    "|M:" + stateString() + "|REC:" + String(isAudioRecording()?1:0) +
    "|ERR:" + String((!sdReady ? 1 : 0) | (!ina219Ready ? 2 : 0) | (!rtcReady ? 4 : 0) | (audioHardwareFault ? 8 : 0)) +
    "|CV:" + String(config.version);
  if (strcmp(type,"EMG")==0) {
    String reason = battery >= 0 && battery < 20 ? "LOW_BATTERY" :
                    ((!sdReady || !ina219Ready || !rtcReady || audioHardwareFault) ? "HARDWARE" : "LOW_SD");
    p += "|ER:" + reason;
  }
  return p;
}

static bool waitForAck(uint32_t acknowledged, uint32_t timeoutMs);

void sendStatus() {
  if (!validIdentity() || !loraReady) return;
  const char *type = currentState == STATE_HEARTBEAT ? "ALIVE" :
                     (currentState == STATE_EMERGENCY ? "EMG" : "STATUS");
  uint32_t seq = 0;
  String packet = makeStatus(type, seq);
  const uint8_t maxAttempts = currentState == STATE_EMERGENCY ? 2 : 3;
  bool acknowledged = false;
  for (uint8_t attempt = 1; attempt <= maxAttempts; ++attempt) {
    delay(esp_random() % 1500);
    if (!sendPacket(packet)) continue;
    Serial0.printf("[LoRa TX] %s (attempt %u/%u)\n", packet.c_str(), attempt, maxAttempts);
    if (sdReady) {
      File f = SD.open("/status_log.txt", FILE_APPEND);
      if (f) { f.println(packet); f.close(); }
    }
  }
}

static bool field(const String &packet, const char *key, String &out) {
  String needle = String(key) + ":"; int at = packet.indexOf(needle);
  if (at < 0 || (at > 0 && packet[at-1] != '|')) return false;
  at += needle.length(); int end = packet.indexOf('|', at);
  out = end < 0 ? packet.substring(at) : packet.substring(at, end); return !out.isEmpty();
}
static bool hasField(const String &packet, const char *key) {
  const String needle = String("|") + key + ":";
  return packet.startsWith(String(key) + ":") || packet.indexOf(needle) >= 0;
}
static bool numberField(const String &p, const char *key, long &v) {
  String s; if (!field(p,key,s)) return false;
  char *end=nullptr; v=strtol(s.c_str(),&end,10); return end && *end=='\0';
}
static bool networkMatches(const String &packet) {
  String value;
  if (!field(packet, "N", value)) return false;
  char *end = nullptr;
  unsigned long parsed = strtoul(value.c_str(), &end, 10);
  return end && *end == '\0' && parsed > 0 &&
         (uint32_t)parsed == IdentityManager::getNetworkIdValue();
}
static bool csvValues(const String &s, long *values, size_t expected) {
  size_t start=0;
  for(size_t i=0;i<expected;i++) {
    int comma=s.indexOf(',',start); String part=(comma<0)?s.substring(start):s.substring(start,comma);
    if(part.isEmpty() || (i+1<expected && comma<0) || (i+1==expected && comma>=0)) return false;
    char *end=nullptr; values[i]=strtol(part.c_str(),&end,10);
    if(!end || *end!='\0') return false;
    start=comma<0?s.length():comma+1;
  }
  return true;
}
static void sendAck(uint32_t acknowledged) {
  String p="N:"+String(IdentityManager::getNetworkIdValue())+"|T:ACK|S:"+String(IdentityManager::getLoRaAddress())+"|D:"+String(IdentityManager::getBaseAddress())+
    "|Q:"+String(nextSequence())+"|AQ:"+String(acknowledged)+"|R:OK";
  sendPacket(p);
}

static bool waitForAck(uint32_t acknowledged, uint32_t timeoutMs) {
  const unsigned long started = millis();
  while (millis() - started < timeoutMs) {
    const int size = LoRa.parsePacket();
    if (size <= 0) { delay(10); continue; }
    if (size > 240) { while (LoRa.available()) LoRa.read(); continue; }
    String packet;
    while (LoRa.available()) packet += (char)LoRa.read();
    Serial0.println("[LoRa RX] " + packet);
    String type;
    long src, dst, seq;
    if (!networkMatches(packet) || !field(packet, "T", type) || !numberField(packet, "S", src) ||
        !numberField(packet, "D", dst) || !numberField(packet, "Q", seq) ||
        dst != IdentityManager::getLoRaAddress() || src != IdentityManager::getBaseAddress()) {
      LoRa.receive();
      continue;
    }
    if (type == "ACK") {
      long acked;
      if (numberField(packet, "AQ", acked) && (uint32_t)acked == acknowledged) return true;
    } else if (type == "CFG") {
      applyConfigurationPacket(packet);
    }
    LoRa.receive();
  }
  return false;
}

bool applyConfigurationPacket(const String &packet) {
  String type; long src,dst,seq,ver;
  if (!networkMatches(packet) || !field(packet,"T",type)||type!="CFG" || !numberField(packet,"S",src)||!numberField(packet,"D",dst)||
      !numberField(packet,"Q",seq)||!numberField(packet,"CV",ver) || seq <= 0 || ver <= 0) return false;
  if (src != IdentityManager::getBaseAddress() || dst != IdentityManager::getLoRaAddress()) return false;
  Preferences received;
  if (!received.begin("cfg-rx", true)) return false;
  const uint32_t lastSource = received.getUInt("source", 0);
  const uint32_t lastSequence = received.getUInt("sequence", 0);
  received.end();
  if (ver < (long)config.version) return false;
  DeviceConfig candidate=config; candidate.version=ver;
  String v;
  long duty[5];
  bool hasConfigField = false;
  if (hasField(packet,"D1")) { if(!field(packet,"D1",v)||!csvValues(v,duty,5)||duty[0]<0||duty[0]>1||duty[1]<0||duty[1]>23||duty[2]<0||duty[2]>59||duty[3]<0||duty[3]>23||duty[4]<0||duty[4]>59)return false; candidate.duty1={(bool)duty[0],(uint8_t)duty[1],(uint8_t)duty[2],(uint8_t)duty[3],(uint8_t)duty[4]}; hasConfigField=true; }
  if (hasField(packet,"D2")) { if(!field(packet,"D2",v)||!csvValues(v,duty,5)||duty[0]<0||duty[0]>1||duty[1]<0||duty[1]>23||duty[2]<0||duty[2]>59||duty[3]<0||duty[3]>23||duty[4]<0||duty[4]>59)return false; candidate.duty2={(bool)duty[0],(uint8_t)duty[1],(uint8_t)duty[2],(uint8_t)duty[3],(uint8_t)duty[4]}; hasConfigField=true; }
  if (hasField(packet,"D3")) { if(!field(packet,"D3",v)||!csvValues(v,duty,5)||duty[0]<0||duty[0]>1||duty[1]<0||duty[1]>23||duty[2]<0||duty[2]>59||duty[3]<0||duty[3]>23||duty[4]<0||duty[4]>59)return false; candidate.duty3={(bool)duty[0],(uint8_t)duty[1],(uint8_t)duty[2],(uint8_t)duty[3],(uint8_t)duty[4]}; hasConfigField=true; }
  long n;
  if(hasField(packet,"RD")) { if(!numberField(packet,"RD",n))return false; candidate.recordingDurationSec=n; hasConfigField=true; }
  if(hasField(packet,"SR")) { if(!numberField(packet,"SR",n))return false; candidate.sampleRateHz=n; hasConfigField=true; }
  long values[4];
  if(hasField(packet,"PB")) { if(!field(packet,"PB",v)||!csvValues(v,values,4)||values[0]<0||values[0]>1||values[1]<0||values[1]>3600||values[2]<0||values[2]>10||values[3]<0||values[3]>100)return false; candidate.playbackEnabled=values[0]!=0; candidate.playbackDurationSec=values[1]; candidate.playbackRepetitions=values[2]; candidate.playbackVolume=values[3]; hasConfigField=true; }
  if(hasField(packet,"F")) { if(!field(packet,"F",v)||!csvValues(v,values,4)||values[0]<0||values[0]>1||values[1]<0||values[1]>65535||values[2]<0||values[2]>65535)return false; candidate.filterEnabled=values[0]!=0&&values[1]!=0&&values[2]!=0; candidate.filterHighPassHz=values[1]; candidate.filterLowPassHz=values[2]; if(values[3]!=1&&values[3]!=2&&values[3]!=4)return false; candidate.filterGain=values[3]; hasConfigField=true; }
  if (!hasConfigField) return false;
  if (ver == (long)config.version) {
    if ((uint32_t)src != lastSource || (uint32_t)seq != lastSequence || !validateConfiguration(candidate)) return false;
    sendAck((uint32_t)seq);
    return true;
  }
  if(!applyFullConfiguration(candidate)) return false;
  if (!received.begin("cfg-rx", false)) return false;
  const bool recorded = received.putUInt("source", (uint32_t)src) > 0 &&
                        received.putUInt("sequence", (uint32_t)seq) > 0;
  received.end();
  if (!recorded) return false;
  sendAck(seq); return true;
}

void receiveLoRaCommands() {
  if(!loraReady || !validIdentity()) return;
  unsigned long start=millis(); uint32_t lastSource=0,lastSeq=0;
  LoRa.receive();
  Serial0.printf("[LoRa] RX window started (%lus listening)...\n", (unsigned long)(LORA_RX_WINDOW_MS / 1000UL));
  while(millis()-start<LORA_RX_WINDOW_MS) {
    int size=LoRa.parsePacket(); if(!size){delay(10);continue;}
    if(size>240){while(LoRa.available())LoRa.read();continue;}
    String p; while(LoRa.available()) p+=(char)LoRa.read();
    Serial0.println("[LoRa RX] " + p);
    String t; long src,dst,q;
    if(!networkMatches(p)||!field(p,"T",t)||!numberField(p,"S",src)||!numberField(p,"D",dst)||!numberField(p,"Q",q)||
       dst!=IdentityManager::getLoRaAddress()||src!=IdentityManager::getBaseAddress()) { LoRa.receive(); continue; }
    if(t=="ACK") { long aq; if(numberField(p,"AQ",aq)) Serial0.printf("[LoRa] ACK for sequence %ld\n",aq); }
    else if(t=="CFG") {
      if((uint32_t)src==lastSource&&(uint32_t)q==lastSeq) sendAck(q);
      else if(applyConfigurationPacket(p)){lastSource=src;lastSeq=q;}
    }
    LoRa.receive();
  }
}

void sendConfigACK(const String &, uint32_t) { }
void sendConfigNACK(const String &, uint32_t, const String &) { }
void applyCommandPacket(const String &) { }
void requestConfigFromBase() { }
