#pragma once
#include <Arduino.h>
#include <LoRa.h>
#include <SPI.h>
#include "config.h"
#include "types.h"
#include "config_manager.h"

extern SPIClass loraSPI;
extern bool loraReady;
extern DeviceState currentState;

bool loraInit();
void powerDownNetwork();
void sendStatus();
void receiveLoRaCommands();
void sendConfigACK(const String &aruId, uint32_t version);
void sendConfigNACK(const String &aruId, uint32_t version, const String &reason);
bool applyConfigurationPacket(const String &packet);
void applyCommandPacket(const String &packet);
void requestConfigFromBase();
