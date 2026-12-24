#include <Arduino.h>

#include "gateway.h"
#include "provisioning.h"

String gCurrentBaseId = "";

static TaskHandle_t gatewayTaskHandle = NULL;

static void gatewayTask(void *pvParameters) {
  (void)pvParameters;
  Aviora::beginGateway();

  while (true) {
    Aviora::handleGateway();
    vTaskDelay(pdMS_TO_TICKS(5));
  }
}

static void launchGatewayTask() {
  if (gatewayTaskHandle == NULL) {
    // Firebase SSL TLS handshake requires ~12-16KB stack, exceeding loopTask's 8KB stack
    xTaskCreatePinnedToCore(
        gatewayTask,
        "gatewayTask",
        16384,
        NULL,
        1,
        &gatewayTaskHandle,
        1
    );
  }
}

void setup() {
  Serial.begin(115200);
  delay(1000);

  // Check if factory reset is requested (e.g. temporary wipe for testing/provisioning fresh)
  // To wipe stored NVS credentials:
  #if defined(RESET_CONFIG_ON_BOOT)
  Serial.println("[BOOT] RESET_CONFIG_ON_BOOT flag detected -> Erasing NVS configuration...");
  Aviora::resetProvisioning();
  delay(500);
  #endif

  // Check whether the Base Station has been provisioned via NVS
  Aviora::SavedConfig cfg;
  if (!Aviora::loadSavedConfig(cfg)) {
    // Unprovisioned first-boot: start dedicated AP provisioning mode
    Serial.println("[BOOT] No saved configuration found in NVS -> entering Provisioning AP Mode");
    Aviora::beginProvisioning();
  } else {
    // Provisioned device: launch gateway operations in dedicated task with 16KB stack
    Serial.println("[BOOT] Valid configuration found in NVS -> entering Gateway Mode");
    launchGatewayTask();
  }
}

void loop() {
  if (Aviora::getProvisioningState() == Aviora::ProvisioningState::ConfigSaved) {
    // Keep AP server running for 1.5 seconds so mobile app receives HTTP 200 JSON response cleanly
    unsigned long ackWait = millis();
    while (millis() - ackWait < 1500) {
      Aviora::handleProvisioning();
      delay(10);
    }

    // Transition from AP provisioning to Gateway Mode
    Serial.println("[PROVISION] Config saved! Switching from AP to Gateway operation...");
    WiFi.softAPdisconnect(true);
    delay(200);
    launchGatewayTask();
  } else if (gatewayTaskHandle == NULL) {
    Aviora::handleProvisioning();
  } else {
    Aviora::handleLoRaLoop();
  }
  delay(10);
}
