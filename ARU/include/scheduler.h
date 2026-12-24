#pragma once
#include <Arduino.h>
#include <RTClib.h>
#include "types.h"

int minutesOfDay(uint8_t hour, uint8_t minute);
bool dutyActive(const DutyWindow &duty, int nowMinutes);
int currentDuty(const DateTime &now);
DateTime calculateNextDutyStart(const DateTime &now);
DateTime calculateNextWakeEvent(const DateTime &now);
void scheduleNextWake();
void scheduleEmergencyWake();
bool emergencyCondition(int &batteryPercent, int &sdPercent);
void runAAMCycle();
