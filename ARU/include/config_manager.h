#pragma once
#include <Arduino.h>
#include "types.h"

// ---------------- PERMANENT DEVICE IDENTIFICATION ----------------
String getPermanentDeviceId();
bool setPermanentDeviceId(const String &newId);
String getBleDeviceName();
bool setBleDeviceName(const String &newName);

// ---------------- CONFIGURATION MANAGEMENT ----------------
// Loads active configuration from NVS. If uninitialized/invalid, loads defaults.
void configInit();

// Gets the active shared configuration (read-only reference)
const DeviceConfig& getActiveConfig();

// Macro to access active configuration safely across all translation units
#ifndef config
#define config (getActiveConfig())
#endif

// Validates a full DeviceConfig struct
bool validateConfiguration(const DeviceConfig &candidate, String *outReason = nullptr);

// Applies a validated configuration, saves to NVS, and increments version
bool applyFullConfiguration(const DeviceConfig &newConfig, String *outReason = nullptr);

// Sets individual parameter (used by BLE individual updates or JSON).
// Returns true on successful validation & persistence.
// outReason returns error string if invalid; outVal returns string representation of committed value.
bool setConfigurationParameter(const String &key, const String &value, String *outReason = nullptr, String *outVal = nullptr);

// Returns JSON string of full configuration (for BLE GET_CONFIG / app interface)
String getConfigurationJson();

// Saves active configuration to NVS
bool saveConfigurationToNVS();
