# Aviora — Bird Acoustic Monitoring System

Aviora is an autonomous, low-power bird acoustic monitoring platform designed for remote wildlife conservation (e.g., the **Serendib Scops Owl**, target acoustic range **400–900 Hz**).

## Repository Structure

| Folder | Description |
|---|---|
| `ARU/` | ESP32-S3 Autonomous Recording Unit firmware (PlatformIO / Arduino) |
| `BASE/` | ESP32 Base Station gateway firmware (LoRa ↔ Firebase) |
| `mobile-app/` | Flutter mobile application for BLE provisioning, configuration, and SD file management |

## ARU Hardware

- **MCU**: ESP32-S3 DevKitC-1 N16R8V (16 MB Flash, 8 MB PSRAM)
- **Microphone**: INMP441 (I2S digital mic)
- **Amplifier**: MAX98357A (I2S audio amplifier for playback)
- **LoRa**: SX1278 RA-02 (433 MHz)
- **Storage**: MicroSD card (FAT32)
- **RTC**: DS3231
- **Power Monitoring**: INA219 (1S2P 18650 battery)
- **GPS**: NEO-M8N (UART, 4-hour automatic fix interval)

## Key Features

- **Digital Band-Pass Filtering**: Cascaded 2nd-order Butterworth HPF + LPF executed on the ESP32-S3 using **ESP-DSP** (`dsps_biquad_f32`) before writing WAV audio to the SD card.
- **Audio Recording & Playback**: Scheduled recording to `/recordings/<ARU_ID>_YYYYMMDD_HHMMSS.WAV` and playback of configured bird-call files from `/call/`.
- **Duty-Cycle Scheduling**: 3 configurable RTC-based duty windows (`D1`, `D2`, `D3`) persisted in NVS with deep sleep between cycles and emergency low-battery / low-SD protection.
- **BLE Provisioning & Control**: Nordic UART Service (NUS) for authentication, identity/network provisioning, custom naming, configuration updates, SD file listing/downloading, and GPS sync.
- **LoRa Telemetry**: Periodic `STATUS`, `ALIVE` (heartbeat), and `EMG` (emergency) packets with Base Station `ACK` and `CFG`/`CMD` handling during a 20-second RX window.

## LoRa Configuration

| Parameter | Value |
|---|---|
| Module | SX1278 RA-02 |
| Frequency | 433 MHz |
| Spreading Factor (SF) | SF9 |
| Bandwidth (BW) | 125 kHz |
| Coding Rate (CR) | 4/8 |
| TX Power | 17 dBm |
| Hardware CRC | Enabled |

## Building the ARU Firmware

```bash
cd ARU
pio run
pio run -t upload
pio device monitor --baud 115200
```
