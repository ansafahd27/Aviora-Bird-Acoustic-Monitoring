#include "provisioning.h"

#include <ArduinoJson.h>
#include <Preferences.h>
#include <WebServer.h>
#include <WiFi.h>

#include "config.h"

namespace {

constexpr char kPreferencesNamespace[] = "aviora";
constexpr char kProvisionedKey[] = "provisioned";
constexpr char kHardwareUidKey[] = "hardware_uid";
constexpr char kBaseIdKey[] = "base_id";
constexpr char kOrganizationIdKey[] = "org_id";
constexpr char kNetworkIdKey[] = "net_id";
constexpr char kLoraNetworkIdKey[] = "lora_net_id";
constexpr char kSyncWordKey[] = "sync_word";
constexpr char kDeviceCredKey[] = "dev_cred";
constexpr char kAuthBackendUrlKey[] = "auth_url";
constexpr char kLoraAddrKey[] = "lora_addr";
constexpr char kBaseNameKey[] = "base_name";
constexpr char kWifiSsidKey[] = "wifi_ssid";
constexpr char kWifiPasswordKey[] = "wifi_password";
constexpr char kFirebaseDbUrlKey[] = "fb_db_url";
constexpr char kFirebaseApiKeyKey[] = "fb_api_key";
constexpr char kLocationNameKey[] = "loc_name";
constexpr char kLatitudeKey[] = "latitude";
constexpr char kLongitudeKey[] = "longitude";
constexpr char kFirmwareVersionKey[] = "fw_version";

WebServer server(80);
Preferences preferences;
Aviora::ProvisioningState provisioningState = Aviora::ProvisioningState::Unprovisioned;

void sendJson(int statusCode, JsonDocument& document) {
  String response;
  serializeJson(document, response);
  server.send(statusCode, "application/json", response);
}

static const char PROVISION_PAGE_HTML[] PROGMEM = R"HTML(
<!doctype html>
<html>
<head>
  <meta name="viewport" content="width=device-width,initial-scale=1">
  <title>Aviora Base Station Setup</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial, sans-serif; background: #0d1117; color: #e6edf3; margin: 0; padding: 20px; }
    .container { max-width: 520px; margin: 0 auto; background: #161b22; border: 1px solid #30363d; border-radius: 12px; padding: 24px; box-shadow: 0 8px 24px rgba(0,0,0,0.5); }
    h1 { font-size: 20px; margin: 0 0 6px; color: #58a6ff; }
    p.subtitle { font-size: 13px; color: #8b949e; margin: 0 0 20px; }
    .badge { display: inline-block; padding: 3px 8px; border-radius: 6px; background: #21262d; border: 1px solid #30363d; font-size: 12px; font-family: monospace; color: #7ee787; margin-bottom: 16px; }
    .section-title { font-size: 14px; font-weight: bold; color: #58a6ff; margin: 20px 0 10px; border-bottom: 1px solid #21262d; padding-bottom: 4px; }
    .form-group { margin-bottom: 14px; text-align: left; }
    label { display: block; font-size: 13px; font-weight: 600; margin-bottom: 6px; color: #c9d1d9; }
    label span.opt { font-weight: normal; font-size: 11px; color: #8b949e; }
    input[type="text"], input[type="password"], input[type="number"] {
      width: 100%; box-sizing: border-box; padding: 10px 12px; background: #0d1117; border: 1px solid #30363d; border-radius: 6px; color: #fff; font-size: 14px;
    }
    input:focus { border-color: #58a6ff; outline: none; }
    .row { display: flex; gap: 10px; }
    .row .form-group { flex: 1; }
    button {
      width: 100%; padding: 12px; background: #238636; color: #fff; border: none; border-radius: 6px; font-size: 15px; font-weight: bold; cursor: pointer; margin-top: 15px;
    }
    button:hover { background: #2ea043; }
    #msg { margin-top: 16px; padding: 12px; border-radius: 6px; font-size: 13px; display: none; word-break: break-word; }
    .success { background: rgba(56, 139, 253, 0.15); border: 1px solid #388bfd; color: #58a6ff; }
    .error { background: rgba(248, 81, 73, 0.15); border: 1px solid #f85149; color: #ff7b72; }
  </style>
</head>
<body>
  <div class="container">
    <h1>Aviora Base Station</h1>
    <p class="subtitle">Initial Wi-Fi, Firebase & Location Setup</p>
    <div class="badge">DEVICE: <span id="baseIdDisplay">...</span></div>

    <form id="setupForm">
      <div class="section-title">1. Organization & Device Identity</div>
      <div class="form-group">
        <label>Organization ID</label>
        <input type="text" id="organizationId" placeholder="e.g. ORG001" required>
      </div>

      <div class="form-group">
        <label>Network ID <span class="opt">(Defaults to Organization ID if blank)</span></label>
        <input type="text" id="networkId" placeholder="e.g. NET001">
      </div>

      <div class="form-group">
        <label>Base Display Name</label>
        <input type="text" id="baseName" placeholder="e.g. Aviora Field Base 01" required>
      </div>

      <div class="form-group">
        <label>LoRa Address <span class="opt">(Optional, 1-255; auto-allocated if blank)</span></label>
        <input type="number" id="loraAddress" min="1" max="255" placeholder="e.g. 1">
      </div>

      <div class="section-title">2. Organization Wi-Fi</div>
      <div class="form-group">
        <label>Wi-Fi SSID</label>
        <input type="text" id="wifiSSID" placeholder="Network Name" required>
      </div>

      <div class="form-group">
        <label>Wi-Fi Password</label>
        <input type="password" id="wifiPassword" placeholder="Network Password" required>
      </div>

      <div class="section-title">3. Firebase Configuration <span class="opt">(Defaults loaded if left blank)</span></div>
      <div class="form-group">
        <label>Firebase Database Host / URL <span class="opt">(Without https://)</span></label>
        <input type="text" id="firebaseDbUrl" placeholder="aviora-db-default-rtdb.asia-southeast1.firebasedatabase.app">
      </div>

      <div class="form-group">
        <label>Firebase Web API Key</label>
        <input type="text" id="firebaseApiKey" placeholder="AIzaSy...">
      </div>

      <div class="section-title">4. Base Location</div>
      <div class="form-group">
        <label>Location Name <span class="opt">(e.g. Sinharaja Rainforest Sector B)</span></label>
        <input type="text" id="locationName" placeholder="Deployment Location Name">
      </div>

      <div class="row">
        <div class="form-group">
          <label>Latitude <span class="opt">(Optional)</span></label>
          <input type="number" step="any" id="latitude" placeholder="e.g. 7.2542">
        </div>
        <div class="form-group">
          <label>Longitude <span class="opt">(Optional)</span></label>
          <input type="number" step="any" id="longitude" placeholder="e.g. 80.5975">
        </div>
      </div>

      <button type="submit" id="saveBtn">Save & Connect Base</button>
    </form>

    <div id="msg"></div>
  </div>

  <script>
    let currentBaseId = "BASE001";

    async function loadInfo() {
      try {
        let res = await fetch('/api/info');
        let data = await res.json();
        if (data.baseId) {
          currentBaseId = data.baseId;
          document.getElementById('baseIdDisplay').textContent = currentBaseId + " (" + (data.provisioningState || "READY") + ")";
        }
        if (data.defaultDatabaseUrl && !document.getElementById('firebaseDbUrl').value) {
          document.getElementById('firebaseDbUrl').value = data.defaultDatabaseUrl;
        }
        if (data.defaultApiKey && !document.getElementById('firebaseApiKey').value) {
          document.getElementById('firebaseApiKey').value = data.defaultApiKey;
        }
      } catch (e) {
        document.getElementById('baseIdDisplay').textContent = "Connected";
      }
    }

    document.getElementById('setupForm').addEventListener('submit', async (e) => {
      e.preventDefault();
      const btn = document.getElementById('saveBtn');
      const msg = document.getElementById('msg');
      btn.disabled = true;
      btn.textContent = "Saving Configuration...";
      msg.style.display = "none";

      let rawLat = document.getElementById('latitude').value.trim();
      let rawLng = document.getElementById('longitude').value.trim();
      let rawLora = document.getElementById('loraAddress').value.trim();

      const payload = {
        baseId: currentBaseId,
        organizationId: document.getElementById('organizationId').value.trim(),
        networkId: document.getElementById('networkId').value.trim(),
        baseName: document.getElementById('baseName').value.trim(),
        loraAddress: rawLora === "" ? 0 : parseInt(rawLora, 10),
        wifiSSID: document.getElementById('wifiSSID').value.trim(),
        wifiPassword: document.getElementById('wifiPassword').value,
        firebaseDatabaseUrl: document.getElementById('firebaseDbUrl').value.trim(),
        firebaseApiKey: document.getElementById('firebaseApiKey').value.trim(),
        locationName: document.getElementById('locationName').value.trim(),
        location: {
          latitude: rawLat === "" ? 0.0 : parseFloat(rawLat),
          longitude: rawLng === "" ? 0.0 : parseFloat(rawLng)
        }
      };

      try {
        const res = await fetch('/api/provision', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload)
        });
        const result = await res.json();

        if (res.ok && result.success) {
          msg.className = "success";
          msg.textContent = "Configuration saved! Base Station is shutting down AP and connecting to " + payload.wifiSSID + "...";
          msg.style.display = "block";
          btn.textContent = "Configuration Applied";
        } else {
          throw new Error(result.message || "Failed to save configuration");
        }
      } catch (err) {
        msg.className = "error";
        msg.textContent = "Error: " + err.message;
        msg.style.display = "block";
        btn.disabled = false;
        btn.textContent = "Save & Connect Base";
      }
    });

    loadInfo();
  </script>
</body>
</html>
)HTML";

void handleRoot() {
  server.send_P(200, "text/html", PROVISION_PAGE_HTML);
}

void handleHealth() {
  JsonDocument response;
  response["ok"] = true;
  response["service"] = "provisioning";
  sendJson(200, response);
}

void handleInfo() {
  String activeBaseId = getBaseId();
  if (activeBaseId.isEmpty()) {
    activeBaseId = getHardwareBaseId();
  }

  JsonDocument response;
  response["success"] = true;
  response["deviceUid"] = getHardwareBaseId();
  response["hardwareUid"] = getHardwareBaseId();
  response["baseId"] = activeBaseId;
  response["provisioned"] = (provisioningState != Aviora::ProvisioningState::Unprovisioned &&
                             provisioningState != Aviora::ProvisioningState::ApProvisioning);
  response["deviceName"] = AVIORA_DEVICE_NAME;
  response["firmwareVersion"] = AVIORA_FIRMWARE_VERSION;
  response["provisioningState"] = Aviora::provisioningStateToString(provisioningState);
  response["networkMode"] = (WiFi.getMode() & WIFI_AP) ? "AP" : "STA";
  response["ipAddress"] = (WiFi.getMode() & WIFI_AP) ? WiFi.softAPIP().toString() : WiFi.localIP().toString();
  response["ssid"] = (WiFi.getMode() & WIFI_AP) ? WiFi.softAPSSID() : WiFi.SSID();
  response["defaultDatabaseUrl"] = AVIORA_DATABASE_URL;
  response["defaultApiKey"] = AVIORA_API_KEY;
  sendJson(200, response);
}

void handleStatus() {
  String activeBaseId = getBaseId();
  if (activeBaseId.isEmpty()) {
    activeBaseId = getHardwareBaseId();
  }

  JsonDocument response;
  response["baseId"] = activeBaseId;
  response["provisioningState"] = Aviora::provisioningStateToString(provisioningState);
  response["wifiConnected"] = (WiFi.status() == WL_CONNECTED);
  response["firebaseAuthenticated"] = (provisioningState == Aviora::ProvisioningState::Provisioned ||
                                       provisioningState == Aviora::ProvisioningState::DeviceEnrollment ||
                                       provisioningState == Aviora::ProvisioningState::Registering);
  response["registered"] = (provisioningState == Aviora::ProvisioningState::Provisioned);
  sendJson(200, response);
}

void handleNotFound() {
  JsonDocument response;
  response["success"] = false;
  response["message"] = "Endpoint not found";
  sendJson(404, response);
}

void handleProvision() {
  String body = server.arg("plain");

  // Fallback if plain is empty but form arguments were delivered
  if (body.isEmpty() && server.args() > 0) {
    JsonDocument formDoc;
    for (int i = 0; i < server.args(); i++) {
      formDoc[server.argName(i)] = server.arg(i);
    }
    serializeJson(formDoc, body);
  }

  Serial.printf("[HTTP] /api/provision received %d bytes: %s\n", body.length(), body.c_str());

  JsonDocument request;
  DeserializationError error = deserializeJson(request, body);
  if (body.isEmpty() || error) {
    Serial.printf("[HTTP] JSON Deserialization error: %s\n", error.c_str());
    server.send(400, "application/json",
                "{\"success\":false,\"message\":\"request body must be valid JSON\"}");
    return;
  }

  // Accept provided hardwareUid/deviceUid or auto-generate from hardware MAC UID (e.g. BASE_7016139C)
  String targetHardwareUid = request["deviceUid"] | request["hardwareUid"] | "";
  if (targetHardwareUid.isEmpty()) {
    targetHardwareUid = getHardwareBaseId();
  }

  // Accept provided baseId or auto-generate from hardware MAC UID (e.g. BASE_7016139C)
  String targetBaseId = request["baseId"] | "";
  if (targetBaseId.isEmpty()) {
    targetBaseId = targetHardwareUid;
  }
  gCurrentBaseId = targetBaseId;

  const char* organizationId = request["orgId"] | request["organizationId"] | request["organization_id"] | "";
  String networkId = request["networkId"] | request["network_id"] | "";
  if (networkId.isEmpty()) {
    networkId = String(organizationId);
  }
  uint32_t loraNetId = request["loraNetworkId"] | (uint32_t)strtoul(networkId.c_str(), nullptr, 10);
  uint8_t syncWord = (uint8_t)(request["syncWord"] | (int)LORA_SYNC_WORD);
  const char* deviceCredential = request["deviceCredential"] | request["device_credential"] | "";
  const char* authBackendUrl = request["authBackendUrl"] | request["backendUrl"] | request["authUrl"] | "";
  const char* reservationId = request["reservationId"] | "";
  (void)reservationId;

  JsonVariant loraVar = request["loraAddress"].isNull() ? request["lora_address"] : request["loraAddress"];
  if (loraVar.isNull() || !loraVar.is<int>()) {
    server.send(400, "application/json",
                "{\"success\":false,\"message\":\"Missing or invalid loraAddress; expected an integer in 1-255\"}");
    return;
  }
  int loraAddrInt = loraVar.as<int>();
  if (loraAddrInt < LORA_ADDR_BASE_MIN || loraAddrInt > LORA_ADDR_BASE_MAX) {
    server.send(400, "application/json",
                "{\"success\":false,\"message\":\"Invalid loraAddress; expected an integer in 1-255\"}");
    return;
  }
  uint16_t loraAddr = static_cast<uint16_t>(loraAddrInt);

  const char* baseName = request["displayName"] | request["baseName"] | request["base_name"] | "";
  const char* wifiSsid = request["wifiSSID"] | request["wifiSsid"] | request["ssid"] | "";
  const char* wifiPassword = request["wifiPassword"] | request["password"] | "";
  
  // Optional / Dynamic Firebase configuration
  const char* fbDbUrl = request["firebaseDatabaseUrl"] | request["firebaseDbUrl"] | "";
  const char* fbApiKey = request["firebaseApiKey"] | "";
  
  // Location name & coordinates (location can be object: {"name": ..., "latitude": ..., "longitude": ...} or string)
  const char* locationName = "";
  float lat = 0.0f;
  float lng = 0.0f;

  if (request["location"].is<JsonObject>()) {
    locationName = request["location"]["name"] | "";
    lat = request["location"]["latitude"] | 0.0f;
    lng = request["location"]["longitude"] | 0.0f;
  } else if (request["location"].is<const char*>()) {
    locationName = request["location"];
  }

  if (String(locationName).isEmpty()) {
    locationName = request["locationName"] | request["location_name"] | "";
  }
  if (lat == 0.0f && lng == 0.0f) {
    lat = request["latitude"] | 0.0f;
    lng = request["longitude"] | 0.0f;
  }

  if (String(organizationId).isEmpty() ||
      String(wifiSsid).isEmpty() || String(wifiPassword).isEmpty()) {
    server.send(400, "application/json",
                "{\"success\":false,\"message\":\"Missing required fields: organizationId, wifiSSID, wifiPassword\"}");
    return;
  }

  preferences.putString(kHardwareUidKey, targetHardwareUid);
  preferences.putString(kBaseIdKey, targetBaseId);
  preferences.putString(kOrganizationIdKey, organizationId);
  preferences.putString(kNetworkIdKey, networkId);
  preferences.putUInt(kLoraNetworkIdKey, loraNetId);
  preferences.putUChar(kSyncWordKey, syncWord);
  preferences.putString(kDeviceCredKey, deviceCredential);
  preferences.putString(kAuthBackendUrlKey, authBackendUrl);
  preferences.putUShort(kLoraAddrKey, loraAddr);
  preferences.putString(kBaseNameKey, baseName);
  preferences.putString(kWifiSsidKey, wifiSsid);
  preferences.putString(kWifiPasswordKey, wifiPassword);
  
  // Save Firebase settings if provided
  if (String(fbDbUrl).length() > 0) {
    preferences.putString(kFirebaseDbUrlKey, fbDbUrl);
  } else {
    preferences.remove(kFirebaseDbUrlKey);
  }
  if (String(fbApiKey).length() > 0) {
    preferences.putString(kFirebaseApiKeyKey, fbApiKey);
  } else {
    preferences.remove(kFirebaseApiKeyKey);
  }

  // Save Location details
  preferences.putString(kLocationNameKey, locationName);
  preferences.putFloat(kLatitudeKey, lat);
  preferences.putFloat(kLongitudeKey, lng);
  preferences.putString(kFirmwareVersionKey, AVIORA_FIRMWARE_VERSION);
  const bool saved = preferences.putBool(kProvisionedKey, true);

  if (!saved) {
    JsonDocument response;
    response["success"] = false;
    response["message"] = "Could not save configuration";
    sendJson(500, response);
    return;
  }

  provisioningState = Aviora::ProvisioningState::ConfigSaved;

  JsonDocument response;
  response["success"] = true;
  response["message"] = "Configuration saved";
  response["hardwareUid"] = targetHardwareUid;
  response["baseId"] = targetBaseId;
  response["loraAddress"] = loraAddr;
  response["state"] = Aviora::provisioningStateToString(provisioningState);
  sendJson(200, response);
}

void handleReset() {
  preferences.clear();
  provisioningState = Aviora::ProvisioningState::Unprovisioned;
  JsonDocument response;
  response["success"] = true;
  response["message"] = "Base station reset to unprovisioned state";
  sendJson(200, response);
}

}  // namespace

namespace Aviora {

const char* provisioningStateToString(ProvisioningState state) {
  switch (state) {
    case ProvisioningState::Unprovisioned:          return "UNPROVISIONED";
    case ProvisioningState::ApProvisioning:         return "AP_PROVISIONING";
    case ProvisioningState::ConfigSaved:            return "CONFIG_SAVED";
    case ProvisioningState::WifiConnecting:         return "WIFI_CONNECTING";
    case ProvisioningState::WifiConnected:          return "WIFI_CONNECTED";
    case ProvisioningState::FirebaseAuthentication: return "FIREBASE_AUTHENTICATION";
    case ProvisioningState::DeviceEnrollment:       return "DEVICE_ENROLLMENT";
    case ProvisioningState::Registering:            return "REGISTERING";
    case ProvisioningState::Provisioned:            return "PROVISIONED";
    case ProvisioningState::WifiError:              return "WIFI_ERROR";
    case ProvisioningState::FirebaseError:          return "FIREBASE_ERROR";
    case ProvisioningState::RegistrationError:      return "REGISTRATION_ERROR";
    default:                                        return "UNKNOWN";
  }
}

void setProvisioningState(ProvisioningState newState) {
  provisioningState = newState;
}

bool loadSavedConfig(SavedConfig &cfg) {
  preferences.begin(kPreferencesNamespace, true);
  cfg.isConfigured = preferences.getBool(kProvisionedKey, false);
  if (!cfg.isConfigured) {
    preferences.end();
    return false;
  }
  cfg.hardwareUid = preferences.getString(kHardwareUidKey, getHardwareBaseId());
  cfg.baseId = preferences.getString(kBaseIdKey, "");
  if (cfg.baseId.isEmpty()) {
    cfg.baseId = cfg.hardwareUid;
  }
  gCurrentBaseId = cfg.baseId;

  cfg.organizationId = preferences.getString(kOrganizationIdKey, "");
  cfg.networkId = preferences.getString(kNetworkIdKey, "");
  if (cfg.networkId.isEmpty()) {
    cfg.networkId = cfg.organizationId;
  }
  cfg.loraAddress = preferences.getUShort(kLoraAddrKey, 0);
  cfg.loraNetworkId = preferences.getUInt(kLoraNetworkIdKey, 0);
  cfg.syncWord = preferences.getUChar(kSyncWordKey, LORA_SYNC_WORD);
  cfg.deviceCredential = preferences.getString(kDeviceCredKey, "");
  cfg.authBackendUrl = preferences.getString(kAuthBackendUrlKey, "");
  cfg.baseName = preferences.getString(kBaseNameKey, "");
  cfg.wifiSsid = preferences.getString(kWifiSsidKey, "");
  cfg.wifiPassword = preferences.getString(kWifiPasswordKey, "");
  cfg.firebaseDatabaseUrl = preferences.getString(kFirebaseDbUrlKey, "");
  cfg.firebaseApiKey = preferences.getString(kFirebaseApiKeyKey, "");
  cfg.locationName = preferences.getString(kLocationNameKey, "");
  cfg.latitude = preferences.getFloat(kLatitudeKey, 0.0f);
  cfg.longitude = preferences.getFloat(kLongitudeKey, 0.0f);
  cfg.firmwareVersion = preferences.getString(kFirmwareVersionKey, AVIORA_FIRMWARE_VERSION);
  preferences.end();
  return (cfg.wifiSsid.length() > 0);
}

void beginProvisioning() {
  preferences.begin(kPreferencesNamespace, false);
  bool isProvisioned = preferences.getBool(kProvisionedKey, false);
  provisioningState = isProvisioned ? ProvisioningState::ConfigSaved : ProvisioningState::Unprovisioned;

  WiFi.mode(WIFI_AP);
  const IPAddress apIp(192, 168, 4, 1);
  const IPAddress apSubnet(255, 255, 255, 0);
  WiFi.softAPConfig(apIp, apIp, apSubnet);
  String activeBaseId = getBaseId();
  if (activeBaseId.isEmpty()) {
    activeBaseId = getHardwareBaseId();
    gCurrentBaseId = activeBaseId;
  }
  const String apSsid = String(AVIORA_AP_SSID_PREFIX) + activeBaseId;
  const bool apStarted = WiFi.softAP(apSsid.c_str(), AVIORA_DEFAULT_AP_PASSWORD);
  if (!apStarted) {
    Serial.println("[Provisioning] Failed to start access point");
    return;
  }

  server.on("/", HTTP_GET, handleRoot);
  server.on("/health", HTTP_GET, handleHealth);
  server.on("/info", HTTP_GET, handleInfo);
  server.on("/api/info", HTTP_GET, handleInfo);
  server.on("/status", HTTP_GET, handleStatus);
  server.on("/api/status", HTTP_GET, handleStatus);
  server.on("/provision", HTTP_POST, handleProvision);
  server.on("/api/provision", HTTP_POST, handleProvision);
  server.on("/api/reset", HTTP_POST, handleReset);
  server.onNotFound(handleNotFound);
  server.begin();

  Serial.println("\n[BOOT] Aviora Base Station");
  Serial.printf("[BOOT] Base ID: %s\n", activeBaseId.c_str());
  Serial.println("[CONFIG] Checking NVS configuration...");
  if (!isProvisioned) {
    Serial.println("[CONFIG] No valid provisioning configuration found.");
    Serial.println("[WIFI] Starting AP provisioning mode...");
    provisioningState = ProvisioningState::ApProvisioning;
  }
  Serial.printf("[WIFI] SSID: %s\n", WiFi.softAPSSID().c_str());
  Serial.printf("[WIFI] Gateway IP: %s\n", WiFi.softAPIP().toString().c_str());
  Serial.println("[HTTP] Provisioning server started.");
  Serial.printf("[STATE] %s\n", provisioningStateToString(provisioningState));
}


void handleProvisioning() {
  server.handleClient();
}

ProvisioningState getProvisioningState() {
  return provisioningState;
}

bool saveLoraAddressToNvs(uint16_t loraAddress) {
  if (loraAddress < LORA_ADDR_BASE_MIN || loraAddress > LORA_ADDR_BASE_MAX) {
    return false;
  }
  preferences.begin(kPreferencesNamespace, false);
  size_t written = preferences.putUShort(kLoraAddrKey, loraAddress);
  preferences.end();
  return written > 0;
}

void clearProvisioningNvs() {
  preferences.end();
  if (preferences.begin(kPreferencesNamespace, false)) {
    preferences.clear();
    preferences.end();
  }
}

bool saveNetworkConfigToNvs(uint32_t loraNetworkId, uint8_t syncWord) {
  preferences.end();
  if (!preferences.begin(kPreferencesNamespace, false)) return false;
  preferences.putUInt(kLoraNetworkIdKey, loraNetworkId);
  preferences.putUChar(kSyncWordKey, syncWord);
  preferences.end();
  return true;
}

void resetProvisioning() {
  preferences.begin(kPreferencesNamespace, false);
  preferences.clear();
  preferences.end();
  provisioningState = ProvisioningState::Unprovisioned;
}

}  // namespace Aviora
