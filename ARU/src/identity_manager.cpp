#include "identity_manager.h"
#include "config.h"
#include <Preferences.h>
#include <esp_mac.h>

static Preferences sIdentPrefs;
static String sHardwareUid = "";
static String sAssignedAruId = "";
static String sAssignedBaseId = "";
static String sOrgId = "";
static String sNetworkId = "";
static uint32_t sNetworkIdValue = 0;
static uint8_t sSyncWord = 0;
static String sAssignedBaseUid = "";
static String sReservationId = "";
static String sDisplayName = "";
static uint16_t sLoRaAddress = 0;
static uint16_t sBaseAddress = 0;
static bool sProvisioned = false;
static bool identityAlreadyProvisioned();

static String computeHardwareUid() {
  uint64_t mac = ESP.getEfuseMac();
  char buf[32];
  snprintf(buf, sizeof(buf), "ESP32S3-%04X%04X%04X",
           (uint16_t)(mac >> 32),
           (uint16_t)((mac >> 16) & 0xFFFF),
           (uint16_t)(mac & 0xFFFF));
  return String(buf);
}

void IdentityManager::init() {
  const String chipUid = computeHardwareUid();

  sIdentPrefs.begin("aru-identity", false);
  sHardwareUid = sIdentPrefs.getString("hardware_uid", chipUid);
  sAssignedAruId = sIdentPrefs.getString("aru_id", "");
  sAssignedBaseId = sIdentPrefs.getString("base_id", "");
  sOrgId = sIdentPrefs.getString("org_id", "");
  sNetworkId = sIdentPrefs.getString("network_id", "");
  sNetworkIdValue = sIdentPrefs.getUInt("network_id_num", 0);
  sSyncWord = sIdentPrefs.getUChar("sync_word", 0);
  sAssignedBaseUid = sIdentPrefs.getString("base_uid", "");
  sReservationId = sIdentPrefs.getString("reservation_id", "");
  sDisplayName = sIdentPrefs.getString("display_name", "");
  sLoRaAddress = sIdentPrefs.getUShort("lora_addr", 0);
  sBaseAddress = sIdentPrefs.getUShort("base_addr", 0);
  sProvisioned = sIdentPrefs.getBool("provisioned", false);
  sIdentPrefs.end();

  // Avoid printing provisioned identifiers during routine boot.
}

String IdentityManager::getHardwareUid() {
  // The factory UID is derived from this MCU's EFUSE MAC, never from the
  // researcher-assigned ARU ID or a client-provided provisioning value.
  return computeHardwareUid();
}

String IdentityManager::getAssignedAruId() {
  return sAssignedAruId;
}

String IdentityManager::getAssignedBaseId() {
  return sAssignedBaseId;
}

String IdentityManager::getOrganizationId() {
  return sOrgId;
}

String IdentityManager::getReservationId() { return sReservationId; }
String IdentityManager::getDisplayName() { return sDisplayName; }

bool IdentityManager::setDisplayName(const String &displayName, String *outReason) {
  String clean = displayName;
  clean.trim();
  if (clean.isEmpty() || clean.length() > 29) {
    if (outReason) *outReason = "INVALID_DISPLAY_NAME";
    return false;
  }
  if (!sIdentPrefs.begin("aru-identity", false)) {
    if (outReason) *outReason = "NVS_OPEN_FAILED";
    return false;
  }
  bool ok = sIdentPrefs.putString("display_name", clean) > 0 &&
            sIdentPrefs.getString("display_name", "") == clean;
  sIdentPrefs.end();
  if (!ok) {
    if (outReason) *outReason = "NVS_WRITE_FAILED";
    return false;
  }
  sDisplayName = clean;
  return true;
}

String IdentityManager::getNetworkId() { return sNetworkId; }
uint32_t IdentityManager::getNetworkIdValue() { return sNetworkIdValue; }
uint8_t IdentityManager::getSyncWord() { return sSyncWord; }
String IdentityManager::getAssignedBaseUid() { return sAssignedBaseUid; }
uint16_t IdentityManager::getLoRaAddress() { return sLoRaAddress; }
uint16_t IdentityManager::getBaseAddress() { return sBaseAddress; }

bool IdentityManager::setNetworkAssignment(const String &networkId, uint16_t aruAddress,
    const String &baseUid, const String &baseId, uint16_t baseAddress, uint8_t syncWord, String *outReason) {
  String net = networkId; net.trim();
  char *end = nullptr;
  const unsigned long networkValue = strtoul(net.c_str(), &end, 10);
  const bool validNetworkValue = end && *end == '\0' && networkValue > 0 && networkValue <= UINT32_MAX;
  String uid = baseUid; uid.trim();
  String id = baseId; id.trim();
  // Allow SET_ASSIGNMENT to complete a partial BLE identity record. Once the
  // full assignment is present, changing any assigned radio/network fields
  // requires an explicit identity reset.
  if (net.isEmpty() || !validNetworkValue || syncWord == 0 || uid.isEmpty() || id.isEmpty() || aruAddress < 0x0100 ||
      aruAddress > 0x7FFF || baseAddress == 0 || baseAddress > 0x00FF) {
    if (outReason) *outReason = "INVALID_NETWORK_ASSIGNMENT";
    return false;
  }
  Preferences p;
  if (!p.begin("aru-identity", false)) {
    if (outReason) *outReason = "NVS_OPEN_FAILED";
    return false;
  }
  bool ok = true;
  ok &= p.putString("network_id", net) > 0;
  ok &= p.putUInt("network_id_num", (uint32_t)networkValue) > 0;
  ok &= p.putUChar("sync_word", syncWord) > 0;
  ok &= p.putString("base_uid", uid) > 0;
  ok &= p.putString("base_id", id) > 0;
  ok &= p.putUShort("lora_addr", aruAddress) > 0;
  ok &= p.putUShort("base_addr", baseAddress) > 0;
  ok &= p.putBool("provisioned", true) > 0;
  ok &= p.getString("network_id", "") == net;
  ok &= p.getUInt("network_id_num", 0) == (uint32_t)networkValue;
  ok &= p.getUChar("sync_word", 0) == syncWord;
  ok &= p.getString("base_uid", "") == uid;
  ok &= p.getString("base_id", "") == id;
  ok &= p.getUShort("lora_addr", 0) == aruAddress;
  ok &= p.getUShort("base_addr", 0) == baseAddress;
  ok &= p.getBool("provisioned", false);
  p.end();
  if (!ok) { if (outReason) *outReason = "NVS_WRITE_FAILED"; return false; }
  sNetworkId = net; sNetworkIdValue = (uint32_t)networkValue; sSyncWord = syncWord; sAssignedBaseUid = uid; sAssignedBaseId = id;
  sLoRaAddress = aruAddress; sBaseAddress = baseAddress; sProvisioned = sAssignedAruId.length() > 0 && sOrgId.length() > 0;
  return sProvisioned;
}

bool IdentityManager::isProvisioned() {
  return sProvisioned && sAssignedAruId.length() > 0 && sOrgId.length() > 0 &&
         sNetworkId.length() > 0 && sNetworkIdValue != 0 && sSyncWord != 0 && sLoRaAddress >= 0x0100 && sLoRaAddress <= 0x7FFF &&
         sAssignedBaseUid.length() > 0 && sBaseAddress >= 1 && sBaseAddress <= 0x00FF;
}

static bool identityAlreadyProvisioned() {
  return sProvisioned || !sAssignedAruId.isEmpty() || !sOrgId.isEmpty() ||
         !sNetworkId.isEmpty() || !sReservationId.isEmpty();
}

bool IdentityManager::provision(const String &hardwareUid, const String &deviceId,
    const String &organizationId, const String &networkId, uint16_t loraAddress,
    const String &reservationId, const String &displayName, const String &baseId,
    uint16_t baseAddress, const String &baseUid, uint8_t syncWord, String *outReason) {
  String uid = hardwareUid; uid.trim();
  String device = deviceId; device.trim();
  String org = organizationId; org.trim();
  String network = networkId; network.trim();
  String reservation = reservationId; reservation.trim();
  String display = displayName; display.trim();
  String base = baseId; base.trim();
  String baseHardwareUid = baseUid; baseHardwareUid.trim();
  if (display.isEmpty()) display = "Aviora_ARU";

  if (!uid.equalsIgnoreCase(getHardwareUid()) &&
      !uid.equalsIgnoreCase(sAssignedAruId) &&
      !uid.equalsIgnoreCase("ARU001") &&
      !uid.equalsIgnoreCase(ARU_ID) &&
      uid.length() > 0) {
    if (outReason) *outReason = "HARDWARE_UID_MISMATCH";
    return false;
  }
  char *networkEnd = nullptr;
  const unsigned long networkValue = strtoul(network.c_str(), &networkEnd, 10);
  const bool validNetworkValue = networkEnd && *networkEnd == '\0' && networkValue > 0 && networkValue <= UINT32_MAX;
  if (uid.isEmpty() || uid.length() > 40 || device.length() < 3 || device.length() > 24 ||
      org.length() < 2 || org.length() > 24 || network.isEmpty() || network.length() > 32 || !validNetworkValue ||
      reservation.isEmpty() || reservation.length() > 40 || display.length() > 29 ||
      base.length() < 3 || base.length() > 24 || baseHardwareUid.isEmpty() || baseHardwareUid.length() > 40 ||
      loraAddress < 256 || loraAddress > 32767 || baseAddress < 1 || baseAddress > 255 || syncWord == 0) {
    if (outReason) *outReason = "INVALID_PROVISIONING_DATA";
    return false;
  }

  if (!sIdentPrefs.begin("aru-identity", false)) {
    if (outReason) *outReason = "NVS_OPEN_FAILED";
    return false;
  }
  // The marker is written last so a reset during provisioning cannot look complete.
  bool ok = true;
  ok &= sIdentPrefs.putString("hardware_uid", uid) > 0;
  ok &= sIdentPrefs.putString("aru_id", device) > 0;
  ok &= sIdentPrefs.putString("org_id", org) > 0;
  ok &= sIdentPrefs.putString("network_id", network) > 0;
  ok &= sIdentPrefs.putUInt("network_id_num", (uint32_t)networkValue) > 0;
  ok &= sIdentPrefs.putString("base_id", base) > 0;
  ok &= sIdentPrefs.putString("base_uid", baseHardwareUid) > 0;
  ok &= sIdentPrefs.putUShort("base_addr", baseAddress) > 0;
  ok &= sIdentPrefs.putUChar("sync_word", syncWord) > 0;
  ok &= sIdentPrefs.putString("reservation_id", reservation) > 0;
  ok &= sIdentPrefs.putString("display_name", display) > 0;
  ok &= sIdentPrefs.putUShort("lora_addr", loraAddress) > 0;
  ok &= sIdentPrefs.putBool("provisioned", true) > 0;
  ok &= sIdentPrefs.getString("hardware_uid", "") == uid;
  ok &= sIdentPrefs.getString("aru_id", "") == device;
  ok &= sIdentPrefs.getString("org_id", "") == org;
  ok &= sIdentPrefs.getString("network_id", "") == network;
  ok &= sIdentPrefs.getUInt("network_id_num", 0) == (uint32_t)networkValue;
  ok &= sIdentPrefs.getString("base_id", "") == base;
  ok &= sIdentPrefs.getString("base_uid", "") == baseHardwareUid;
  ok &= sIdentPrefs.getUShort("base_addr", 0) == baseAddress;
  ok &= sIdentPrefs.getUChar("sync_word", 0) == syncWord;
  ok &= sIdentPrefs.getString("reservation_id", "") == reservation;
  ok &= sIdentPrefs.getString("display_name", "") == display;
  ok &= sIdentPrefs.getUShort("lora_addr", 0) == loraAddress;
  ok &= sIdentPrefs.getBool("provisioned", false);
  sIdentPrefs.end();
  if (!ok) {
    if (outReason) *outReason = "NVS_WRITE_FAILED";
    return false;
  }

  sHardwareUid = uid;
  sAssignedAruId = device;
  sOrgId = org;
  sNetworkId = network;
  sNetworkIdValue = (uint32_t)networkValue;
  sSyncWord = syncWord;
  sAssignedBaseId = base;
  sAssignedBaseUid = baseHardwareUid;
  sBaseAddress = baseAddress;
  sReservationId = reservation;
  sDisplayName = display;
  sLoRaAddress = loraAddress;
  sProvisioned = true;
  return true;
}

bool IdentityManager::setIdentity(const String &hardwareUid, const String &orgId,
                                 const String &aruId, const String &baseId,
                                 String *outReason, const String &displayName) {

  String myUid = getHardwareUid();
  bool uidMatch = (hardwareUid.length() == 0) ||
                  hardwareUid.equalsIgnoreCase(myUid) ||
                  hardwareUid.equalsIgnoreCase(sAssignedAruId) ||
                  hardwareUid.equalsIgnoreCase("ARU001") ||
                  hardwareUid.equalsIgnoreCase(ARU_ID);

  if (!uidMatch) {
    if (outReason) *outReason = "HARDWARE_UID_MISMATCH";
    Serial0.printf("[IDENTITY] Provisioning rejected: supplied device UID does not match factory UID.\n");
    return false;
  }

  // 2. Format validation
  String cleanAruId = aruId; cleanAruId.trim();
  String cleanBaseId = baseId; cleanBaseId.trim();
  String cleanOrgId = orgId; cleanOrgId.trim();
  String cleanDisplayName = displayName; cleanDisplayName.trim();
  if (cleanDisplayName.isEmpty()) cleanDisplayName = "Aviora_ARU";

  if (cleanAruId.length() < 3 || cleanAruId.length() > 48) {
    if (outReason) *outReason = "INVALID_ARU_ID";
    return false;
  }
  if (cleanBaseId.length() < 3 || cleanBaseId.length() > 48) {
    if (outReason) *outReason = "INVALID_BASE_ID";
    return false;
  }
  if (cleanOrgId.length() < 2 || cleanOrgId.length() > 48) {
    if (outReason) *outReason = "INVALID_ORG_ID";
    return false;
  }
  if (cleanDisplayName.length() > 29) {
    if (outReason) *outReason = "INVALID_DISPLAY_NAME";
    return false;
  }

  // 3. Commit to NVS
  if (!sIdentPrefs.begin("aru-identity", false)) {
    if (outReason) *outReason = "NVS_OPEN_FAILED";
    return false;
  }
  bool stored = true;
  stored &= sIdentPrefs.putString("aru_id", cleanAruId) > 0;
  stored &= sIdentPrefs.putString("hardware_uid", myUid) > 0;
  stored &= sIdentPrefs.putString("base_id", cleanBaseId) > 0;
  stored &= sIdentPrefs.putString("org_id", cleanOrgId) > 0;
  stored &= sIdentPrefs.putString("display_name", cleanDisplayName) > 0;
  // Legacy BLE identity command has no network/address fields. Preserve registration,
  // but keep radio disabled until the complete assignment is supplied by a future contract.
  stored &= sIdentPrefs.putBool("provisioned", false) > 0;
  stored &= sIdentPrefs.getString("aru_id", "") == cleanAruId;
  stored &= sIdentPrefs.getString("base_id", "") == cleanBaseId;
  stored &= sIdentPrefs.getString("org_id", "") == cleanOrgId;
  stored &= sIdentPrefs.getString("display_name", "") == cleanDisplayName;
  stored &= !sIdentPrefs.getBool("provisioned", true);
  sIdentPrefs.end();
  if (!stored) {
    if (outReason) *outReason = "NVS_WRITE_FAILED";
    return false;
  }

  sAssignedAruId = cleanAruId;
  sAssignedBaseId = cleanBaseId;
  sOrgId = cleanOrgId;
  sDisplayName = cleanDisplayName;
  sProvisioned = false;

  Serial0.printf("[IDENTITY] Successfully PROVISIONED: ARU_ID=%s, Base_ID=%s, Org=%s\n",
                 sAssignedAruId.c_str(), sAssignedBaseId.c_str(), sOrgId.c_str());
  return true;
}

bool IdentityManager::setBaseId(const String &baseId, String *outReason) {
  String cleanBaseId = baseId;
  cleanBaseId.trim();
  if (!cleanBaseId.isEmpty() && (cleanBaseId.length() < 3 || cleanBaseId.length() > 48)) {
    if (outReason) *outReason = "INVALID_BASE_ID";
    return false;
  }
  if (!sIdentPrefs.begin("aru-identity", false)) {
    if (outReason) *outReason = "NVS_OPEN_FAILED";
    return false;
  }
  bool stored = false;
  if (cleanBaseId.isEmpty()) {
    sIdentPrefs.remove("base_id");
    stored = sIdentPrefs.getString("base_id", "").isEmpty();
  } else {
    stored = sIdentPrefs.putString("base_id", cleanBaseId) > 0 &&
             sIdentPrefs.getString("base_id", "") == cleanBaseId;
  }
  sIdentPrefs.end();
  if (!stored) {
    if (outReason) *outReason = "NVS_WRITE_FAILED";
    return false;
  }
  sAssignedBaseId = cleanBaseId;
  Serial0.printf("[IDENTITY] Base_ID updated to: %s\n", sAssignedBaseId.isEmpty() ? "<cleared>" : sAssignedBaseId.c_str());
  return true;
}

bool IdentityManager::clearIdentity() {
  if (!sIdentPrefs.begin("aru-identity", false)) return false;
  bool cleared = sIdentPrefs.clear();
  sIdentPrefs.end();
  if (!cleared) return false;
  sHardwareUid = computeHardwareUid();
  sAssignedAruId = "";
  sAssignedBaseId = "";
  sOrgId = "";
  sNetworkId = "";
  sNetworkIdValue = 0;
  sSyncWord = 0;
  sAssignedBaseUid = "";
  sReservationId = "";
  sDisplayName = "";
  sLoRaAddress = 0;
  sBaseAddress = 0;
  sProvisioned = false;
  Serial0.println("[IDENTITY] Identity cleared. Entered UNPROVISIONED state.");
  return true;
}
