#pragma once
#include <Arduino.h>

class IdentityManager {
public:
  static void init();

  static String getHardwareUid();
  static String getAssignedAruId();
  static String getAssignedBaseId();
  static String getOrganizationId();
  static String getReservationId();
  static String getDisplayName();
  static bool setDisplayName(const String &displayName, String *outReason = nullptr);
  static bool isProvisioned();
  static bool provision(const String &hardwareUid, const String &deviceId,
                        const String &organizationId, const String &networkId,
                        uint16_t loraAddress, const String &reservationId,
                        const String &displayName, const String &baseId,
                        uint16_t baseAddress, const String &baseUid,
                        uint8_t syncWord,
                        String *outReason = nullptr);

  // BLE SET_IDENTITY validator and commit
  static bool setIdentity(const String &hardwareUid, const String &orgId,
                          const String &aruId, const String &baseId,
                          String *outReason = nullptr,
                          const String &displayName = "");

  // Update only the assigned Base ID in NVS
  static bool setBaseId(const String &baseId, String *outReason = nullptr);
  static bool setNetworkAssignment(const String &networkId, uint16_t aruAddress,
                                   const String &baseUid, const String &baseId,
                                   uint16_t baseAddress, uint8_t syncWord,
                                   String *outReason = nullptr);
  static uint16_t getLoRaAddress();
  static uint16_t getBaseAddress();
  static String getNetworkId();
  static uint32_t getNetworkIdValue();
  static uint8_t getSyncWord();
  static String getAssignedBaseUid();

  // Clears assigned identity back to unprovisioned state (for admin testing/reassignment)
  static bool clearIdentity();
};
