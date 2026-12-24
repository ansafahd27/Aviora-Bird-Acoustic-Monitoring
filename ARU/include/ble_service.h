#pragma once
#include <Arduino.h>

void setupBle();
void startBleAdvertising();
void updatePairButton();
void updateAdvertisingWindow();
void updateLeds();
void handleBleLoop();
bool isBleActive();
bool isBleConnected();
bool isFileTransferActive();
