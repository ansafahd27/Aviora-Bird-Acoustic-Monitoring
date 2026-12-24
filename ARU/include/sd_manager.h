#pragma once
#include <Arduino.h>
#include <SD.h>
#include <SPI.h>
#include "config.h"

extern SPIClass sdSPI;
extern bool sdReady;

void sdInit();
void sdEnd();
bool isSDMounted();
uint8_t calculateSDFreePercent();
