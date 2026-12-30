#include "audio_manager.h"
#include "sd_manager.h"
#include "power_rtc.h"
#include "ble_service.h"
#include "identity_manager.h"
#include <esp_dsp.h>

I2SClass i2s;
bool audioHardwareFault = false;
static volatile bool sAudioPlaying = false;
static volatile bool sAudioRecording = false;
static volatile bool sStopRequested = false;

// Butterworth Q factor (1 / sqrt(2)) for maximally flat passband.
static constexpr float BUTTERWORTH_Q = 0.70710678f;

// Two cascaded 2nd-order Butterworth sections using ESP-DSP: HPF followed by LPF.
struct EspDspBandPass {
  float hpfCoeffs[5];
  float lpfCoeffs[5];
  float hpfDelay[2];
  float lpfDelay[2];

  bool init(float highPassHz, float lowPassHz, float sampleRate) {
    if (sampleRate <= 0.0f) return false;
    const float fHpf = highPassHz / sampleRate;
    const float fLpf = lowPassHz / sampleRate;
    if (fHpf <= 0.0f || fLpf >= 0.5f || fHpf >= fLpf) return false;

    hpfDelay[0] = hpfDelay[1] = 0.0f;
    lpfDelay[0] = lpfDelay[1] = 0.0f;

    if (dsps_biquad_gen_hpf_f32(hpfCoeffs, fHpf, BUTTERWORTH_Q) != ESP_OK) return false;
    if (dsps_biquad_gen_lpf_f32(lpfCoeffs, fLpf, BUTTERWORTH_Q) != ESP_OK) return false;
    return true;
  }

  void process(float *samples, int len) {
    dsps_biquad_f32(samples, samples, len, hpfCoeffs, hpfDelay);
    dsps_biquad_f32(samples, samples, len, lpfCoeffs, lpfDelay);
  }
};

bool isAudioPlaying() {
  return sAudioPlaying;
}

bool isAudioRecording() {
  return sAudioRecording;
}

void stopPlayback() {
  if (sAudioPlaying) {
    sStopRequested = true;
    Serial0.println("[Audio] Stop playback requested.");
  }
}

static bool readLE16(File &f, uint16_t &value) {
  uint8_t b[2];
  if (f.read(b, 2) != 2) return false;
  value = (uint16_t)b[0] | ((uint16_t)b[1] << 8);
  return true;
}

static bool readLE32(File &f, uint32_t &value) {
  uint8_t b[4];
  if (f.read(b, 4) != 4) return false;
  value = (uint32_t)b[0] | ((uint32_t)b[1] << 8) | ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
  return true;
}

static bool wavParseHeader(File &f, uint32_t &sampleRate, uint16_t &bitsPerSample, uint16_t &channels, uint32_t &dataStart, uint32_t &dataSize) {
  char tag[4];
  uint32_t riffSize;
  f.seek(0);
  if (f.read((uint8_t *)tag, 4) != 4 || memcmp(tag, "RIFF", 4) != 0 || !readLE32(f, riffSize) || f.read((uint8_t *)tag, 4) != 4 || memcmp(tag, "WAVE", 4) != 0) return false;

  bool fmtFound = false, dataFound = false;
  uint16_t audioFormat = 0;
  while (f.position() + 8 <= f.size()) {
    char chunkId[4];
    uint32_t chunkSize;
    if (f.read((uint8_t *)chunkId, 4) != 4 || !readLE32(f, chunkSize)) return false;
    uint32_t chunkDataStart = f.position();

    if (memcmp(chunkId, "fmt ", 4) == 0) {
      if (chunkSize < 16 || !readLE16(f, audioFormat) || !readLE16(f, channels) || !readLE32(f, sampleRate)) return false;
      uint32_t byteRate;
      uint16_t blockAlign;
      if (!readLE32(f, byteRate) || !readLE16(f, blockAlign) || !readLE16(f, bitsPerSample)) return false;
      fmtFound = true;
    } else if (memcmp(chunkId, "data", 4) == 0) {
      dataStart = chunkDataStart;
      dataSize = chunkSize;
      dataFound = true;
      break;
    }
    uint32_t next = chunkDataStart + chunkSize + (chunkSize & 1U);
    if (next > f.size()) return false;
    f.seek(next);
  }
  if (!fmtFound || !dataFound || audioFormat != 1 || channels < 1 || channels > 2 || sampleRate == 0 || bitsPerSample != 16) return false;
  f.seek(dataStart);
  return true;
}

bool playWAV(const char *path, uint8_t volumePercent) {
  if (sAudioPlaying || sAudioRecording) {
    Serial0.println("[Playback] Busy (already playing or recording).");
    return false;
  }

  File f = SD.open(path, FILE_READ);
  if (!f) {
    Serial0.println(String("[Playback] File not found: ") + path);
    return false;
  }
  
  uint32_t sampleRate = 0, dataStart = 0, dataSize = 0;
  uint16_t bitsPerSample = 0, channels = 0;
  if (!wavParseHeader(f, sampleRate, bitsPerSample, channels, dataStart, dataSize)) {
    Serial0.println("[Playback] Invalid WAV");
    f.close();
    return false;
  }

  power5V(true);
  delay(100);

  i2s.setPins(I2S_BCLK, I2S_WS, I2S_SPK, -1, -1);
  if (!i2s.begin(I2S_MODE_STD, sampleRate, I2S_DATA_BIT_WIDTH_16BIT, I2S_SLOT_MODE_STEREO)) {
    audioHardwareFault = true;
    f.close();
    return false;
  }
  
  sAudioPlaying = true;

  // PLL Lock Fix: MAX98357A lock sequence
  int16_t stereoBuf[256 * 2]; 
  memset(stereoBuf, 0, sizeof(stereoBuf));
  for(int j=0; j<10; j++) {
      i2s.write((uint8_t *)stereoBuf, sizeof(stereoBuf));
  }

  f.seek(dataStart);
  const float gain = constrain((int)volumePercent, 0, 100) / 100.0f;
  int16_t inputBuf[256];
  uint32_t remaining = dataSize;
  const uint32_t bytesPerFrame = (uint32_t)channels * 2U;
  bool success = true;

  while (remaining >= bytesPerFrame && !sStopRequested) {
    // Keep servicing BLE so an authenticated STOP_PLAYBACK can interrupt playback.
    handleBleLoop();
    uint32_t bytesToRead = min((uint32_t)sizeof(inputBuf), remaining);
    bytesToRead -= bytesToRead % bytesPerFrame;
    if (bytesToRead == 0) break;
    size_t bytesRead = f.read((uint8_t *)inputBuf, bytesToRead);
    if (bytesRead != bytesToRead) { success = false; break; }
    size_t frames = bytesRead / bytesPerFrame;
    
    for (size_t i = 0; i < frames; i++) {
      int32_t sample = (channels == 1) ? inputBuf[i] : (inputBuf[2 * i] + inputBuf[2 * i + 1]) / 2;
      const float output = constrain((float)sample * gain, -32768.0f, 32767.0f);
      int16_t scaled = (int16_t)output;
      stereoBuf[i * 2]     = scaled;
      stereoBuf[i * 2 + 1] = scaled;
    }
    
    size_t bytesToWrite = frames * 2 * sizeof(int16_t);
    if (i2s.write((uint8_t *)stereoBuf, bytesToWrite) != bytesToWrite) { audioHardwareFault = true; success = false; break; }
    remaining -= bytesRead;
  }

  if (sStopRequested) {
    Serial0.println("[Playback] Playback stopped by request.");
    success = false;
  }

  i2s.end();
  f.close();
  sAudioPlaying = false;
  sStopRequested = false;
  return success;
}

void performPlayback() {
  if (isBleActive()) return;
  if (!config.playbackEnabled || config.playbackRepetitions == 0) return;
  Serial0.println("\n[AAM] PLAYBACK");
  Serial0.printf("File: %s  Volume: %d%%\n", config.playbackFile, config.playbackVolume);
  
  power5V(true);
  delay(200); 
  if (!playWAV(config.playbackFile, config.playbackVolume)) {
    if (!isBleActive()) {
      Serial0.println("[Playback] Error - Falling back to silent timing.");
      delay(config.playbackDurationSec * 1000UL);
    }
  }
}

static void wavWriteHeader(File &f, uint32_t sampleRate, uint16_t bitsPerSample, uint16_t channels, uint32_t dataBytes) {
  uint32_t byteRate = sampleRate * channels * bitsPerSample / 8;
  uint16_t blockAlign = channels * bitsPerSample / 8;
  uint32_t chunkSize = 36 + dataBytes;
  f.seek(0);
  f.write((const uint8_t*)"RIFF", 4);
  f.write((const uint8_t*)&chunkSize, 4);
  f.write((const uint8_t*)"WAVE", 4);
  f.write((const uint8_t*)"fmt ", 4);
  uint32_t subchunk1 = 16;
  f.write((const uint8_t*)&subchunk1, 4);
  uint16_t audioFmt = 1;
  f.write((const uint8_t*)&audioFmt, 2);
  f.write((const uint8_t*)&channels, 2);
  f.write((const uint8_t*)&sampleRate, 4);
  f.write((const uint8_t*)&byteRate, 4);
  f.write((const uint8_t*)&blockAlign, 2);
  f.write((const uint8_t*)&bitsPerSample, 2);
  f.write((const uint8_t*)"data", 4);
  f.write((const uint8_t*)&dataBytes, 4);
}

String generateRecordingFilename(const DateTime &now, int dutyNumber) {
  (void)dutyNumber;
  String assignedId = IdentityManager::getAssignedAruId();
  if (assignedId.length() == 0) {
    assignedId = "ARU001";
  }
  char fname[64];
  snprintf(fname, sizeof(fname), "/recordings/%s_%04d%02d%02d_%02d%02d%02d.WAV",
           assignedId.c_str(), now.year(), now.month(), now.day(),
           now.hour(), now.minute(), now.second());
  return String(fname);
}

static String buildRecordingFilename(const DateTime &now, int duty) {
  return generateRecordingFilename(now, duty);
}

bool recordWAV(const String &path, uint16_t durationSec, int dutyNumber) {
  if (sAudioPlaying || sAudioRecording) {
    Serial0.println("[Recording] Busy (already playing or recording).");
    return false;
  }

  // Ensure directories exist
  if (!SD.exists("/recordings")) {
    SD.mkdir("/recordings");
  }

  power5V(true);
  delay(100);

  uint32_t sRate = config.sampleRateHz > 0 ? config.sampleRateHz : AUDIO_SAMPLE_RATE;
  i2s.setPins(I2S_BCLK, I2S_WS, -1, I2S_MIC, -1);
  if (!i2s.begin(I2S_MODE_STD, sRate, I2S_DATA_BIT_WIDTH_32BIT, I2S_SLOT_MODE_MONO)) {
    audioHardwareFault = true;
    return false;
  }
  File f = SD.open(path.c_str(), FILE_WRITE);
  if (!f) { i2s.end(); return false; }
  
  sAudioRecording = true;
  uint8_t blankHeader[44] = {0};
  f.write(blankHeader, 44);
  int32_t rawBuf[256];
  float filtBuf[256];
  int16_t outBuf[256];
  EspDspBandPass bpf{};
  const bool filterOn = config.filterEnabled &&
      bpf.init((float)config.filterHighPassHz, (float)config.filterLowPassHz, (float)sRate);
  const float filterGain = (float)config.filterGain;
  uint32_t dataBytes = 0;
  unsigned long endMillis = millis() + (unsigned long)durationSec * 1000UL;

  while (millis() < endMillis) {
    // Check BLE button & handle BLE events during audio recording
    handleBleLoop();
    if (isBleActive()) {
      Serial0.println("[Recording] BLE activated — stopping recording early.");
      break;
    }

    size_t bytesRead = i2s.readBytes((char*)rawBuf, sizeof(rawBuf));
    size_t samples = bytesRead / 4;
    if (filterOn) {
      for (size_t i = 0; i < samples; i++) {
        filtBuf[i] = (float)(rawBuf[i] >> 14);
      }
      bpf.process(filtBuf, (int)samples);
      for (size_t i = 0; i < samples; i++) {
        outBuf[i] = (int16_t)constrain(filtBuf[i] * filterGain, -32768.0f, 32767.0f);
      }
    } else {
      for (size_t i = 0; i < samples; i++) {
        outBuf[i] = (int16_t)constrain((float)(rawBuf[i] >> 14), -32768.0f, 32767.0f);
      }
    }
    f.write((const uint8_t*)outBuf, samples * 2);
    dataBytes += samples * 2;
  }
  wavWriteHeader(f, sRate, 16, 1, dataBytes);
  f.close();
  i2s.end();
  sAudioRecording = false;

  File meta = SD.open("/recordings.csv", FILE_APPEND);
  if (meta) {
    DateTime now = rtc.now();
    meta.printf("%04d-%02d-%02dT%02d:%02d:%02d,%d,%u,%lu,%s\n", now.year(), now.month(), now.day(), now.hour(), now.minute(), now.second(), dutyNumber, durationSec, (unsigned long)config.version, path.c_str());
    meta.close();
  }
  return true;
}

void performRecording(int dutyNumber) {
  if (isBleActive()) return;
  Serial0.printf("\n[AAM] RECORDING\nDuration: %lu sec\n", (unsigned long)config.recordingDurationSec);
  power5V(true);
  delay(50);
  DateTime now = rtc.now();
  String path = buildRecordingFilename(now, dutyNumber);
  if (!recordWAV(path, config.recordingDurationSec, dutyNumber)) {
    Serial0.println("[Recording] FAILED");
  } else {
    Serial0.println("[AAM] Recording complete: " + path);
  }
}
