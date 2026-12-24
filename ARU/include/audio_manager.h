#pragma once
#include <Arduino.h>
#include <SD.h>
#include <RTClib.h>
#include <ESP_I2S.h>
#include "config.h"
#include "types.h"
#include "config_manager.h"

extern I2SClass i2s;
extern bool audioHardwareFault;

bool playWAV(const char *path, uint8_t volumePercent);
void stopPlayback();
bool isAudioPlaying();
bool isAudioRecording();
void performPlayback();
bool recordWAV(const String &path, uint16_t durationSec, int dutyNumber);
void performRecording(int dutyNumber);
String generateRecordingFilename(const DateTime &now, int dutyNumber);
