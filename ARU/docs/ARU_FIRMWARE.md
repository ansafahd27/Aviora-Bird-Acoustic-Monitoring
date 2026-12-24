# ARU Firmware Interface and Implementation Notes

## BLE commands

Commands below require an authenticated BLE connection unless noted by the firmware.

| Command | Response / behavior |
| --- | --- |
| `GET` or `{"cmd":"GET"}` | Newline-terminated `STATUS` JSON with identity, health, runtime state, firmware version, SD mount state, and current configuration. The JSON is split into notifications no larger than the negotiated ATT payload. |
| `GET_CONFIG` or `{"cmd":"GET_CONFIG"}` | `CONFIG` JSON with the complete saved configuration and duty windows. |
| `{"cmd":"PLAY_FILE","file":"/call/owl_call.wav","volume":70,"requestId":"test-1"}` | Authenticated BLE speaker test. `file` may be omitted to use the configured playback file. Returns `PLAY_FILE_RESP` followed by `PLAYBACK_STATUS` when playback finishes. |
| `{"cmd":"STOP_PLAYBACK","requestId":"test-1"}` | Stops current playback and returns `STOP_PLAYBACK_RESP`. |
| `{"cmd":"UPLOAD_FILE","fileName":"owl_call.wav","fileSize":123456,"transferId":"up-1"}` | Authenticated BLE WAV upload. A simple filename is stored under `/call/`; then use `PLAY_FILE` to test the speaker. The app sends the binary chunks and finalization using the existing upload framing. |
| `{"cmd":"PROVISION",...}` | Authenticated, one-shot provisioning. Requires `organizationId`, `deviceId`, `baseId`, `loraAddress`, numeric `networkId`, `syncWord`, `baseAddress`, and `baseUid`, plus hardware UID and reservation ID; writes identity and radio assignment together and reports success only after verified NVS writes. |
| `{"cmd":"RESET_IDENTITY","requestId":"...","confirmReset":true}` | Authenticated, explicit identity reset. Clears registration and LoRa assignment from the `aru-identity` NVS namespace while preserving audio/configuration settings and the BLE password. Returns `RESET_IDENTITY_RESP` with the matching `requestId` and status `RESET` or `FAILED`. Required before replacing an existing provisioned identity. |
| `{"cmd":"SET_CONFIG","config":{...}}` | Applies all supplied configuration fields as one validated update, writes once to NVS, and increments `configVersion` once. A successful response is `{"cmd":"SET_CONFIG","status":"OK","configVersion":N}`, followed by the usual `STATUS`. First configuration must include D1, D2, and D3 duty windows; all three are disabled until supplied. |
| `{"cmd":"SET_PARAM","param":"FILTER_ENABLED","val":true}` | Applies one validated setting; filter keys are `FILTER_ENABLED`, `FILTER_HPF`, `FILTER_LPF`, and `FILTER_GAIN`. |
| `{"cmd":"SET_IDENTITY",...}` | Legacy initial identity setup; accepts factory UID as `deviceUid`, `hardwareUid`, or `uid`; checks it against this ESP32's EFUSE-derived UID, never the newly assigned `aruId`. `GET_INFO` reports that factory value as `hardwareUid`; `GET_ID` remains the legacy assigned-ID response. |
| `{"cmd":"SET_ASSIGNMENT",...}` | Legacy completion path for old partial records. Stores numeric network ID, ARU/Base LoRa addresses, assigned Base UID/ID, and required Base `syncWord` (1–255). |
| `{"cmd":"GET_INFO"}` | Device registration and identity details. |

The default call playback path is `/call/owl_call.wav`. Copy the WAV into the SD card's `/call/` directory, or upload it over BLE with `UPLOAD_FILE` using the simple filename `owl_call.wav`. After authenticating, the mobile app can send `{"cmd":"PLAY_FILE","file":"/call/owl_call.wav","volume":70,"requestId":"test-1"}` and listen for `PLAY_FILE_RESP` then `PLAYBACK_STATUS`; use `STOP_PLAYBACK` to stop early. Volume is a 0–100 software gain.

Filter keys in `GET_CONFIG`: `filter_enabled`, `filter_high_pass_hz`, `filter_low_pass_hz`, and `filter_gain`. `GET` returns those values as `filterEnabled`, `highPassHz`, `lowPassHz`, and `gainMultiplier` (and retains the earlier `filterHighPassHz`, `filterLowPassHz`, and `filterGain` aliases). `GET` also includes `hardwareUid`, `loraAddress`, and `D1`–`D3` duty-window objects for the mobile app's ARU Info and Configuration views.

Identity fields are distinct: `hardwareUid` is the physical ESP32 UID, `deviceId`/`aruId` is the researcher-assigned ARU ID, and `displayName`/`bleName` is the human-visible name. Use `displayName` as the app's device title and do not display `deviceId` as the hardware UID. `PROVISION` and `SET_IDENTITY` accept the optional researcher name as `displayName`; it defaults to `Aviora_ARU`.

During BLE activity the green LED blinks at the configured 500 ms interval. While advertising, the red LED blinks as an additional indicator; when BLE is inactive both LEDs are off.

Example batch update:

```json
{"cmd":"SET_CONFIG","config":{"recordSec":30,"sampleRateHz":16000,"playEnabled":true,"playSec":20,"playRep":2,"playVol":85,"D1":{"enabled":true,"startHour":17,"startMinute":0,"endHour":22,"endMinute":0}}}
```

Send one `SET_CONFIG` command after the user finishes editing, rather than a separate `SET|KEY|VALUE` command for each field. Each legacy `SET` commits immediately and increments the version; firmware cannot know that separate `SET` commands belong to one user edit. `SET_CONFIG` updates only the fields included in its `config` object and preserves the rest.

## LoRa protocol

The textual envelope uses pipe-separated `KEY:value` fields, LoRa hardware CRC, assigned 16-bit source/destination addresses, and a monotonically increasing sequence `Q`.

- Telemetry types: `STATUS`, `ALIVE`, and `EMG` (`T`, `S`, `D`, `Q`, battery, SD, GPS, RTC, state, errors, and config version fields).
- The ARU retries unacknowledged normal telemetry up to three times after the initial send (four total attempts), with randomized delay. EMG is capped at two total attempts to limit battery use.
- Matching Base acknowledgement: `T:ACK|S:<base>|D:<aru>|Q:<seq>|AQ:<telemetry-seq>|R:OK`.
- After telemetry, the caller opens a 20-second receive window. `CFG` is accepted only from the assigned Base and for this ARU, and only at a newer config version. Supported fields include `D1`–`D3`, `RD`, `SR`, `PB`, and `F` (enable, HPF, LPF, gain). A valid CFG is persisted, then acknowledged using the normal `ACK` envelope. The last applied source/sequence is persisted to make retransmission idempotent across wake cycles.
- `CFG_ACK`, `CFG_REQ`, `TIME_SYNC`, and `PING` are not implemented.

## NVS storage

| Namespace | Stored values |
| --- | --- |
| `aru-identity` | Hardware UID, ARU/device ID, display name, organization, assigned Base ID/UID, network ID, reservation ID, ARU/Base LoRa addresses, provisioned flag. The legacy path falls back to the ESP32 eFuse UID when no provisioned UID is stored. |
| `config` | Config version, recording/sample/playback settings, filter settings, and D1–D3 schedule fields. |
| `lora` | Transmit sequence counter. |
| `cfg-rx` | Last applied CFG source and sequence. |
| `gps` | Last valid latitude, longitude, and fix epoch. |
| `hb`, `emg` | Last heartbeat and emergency transmission epochs. |

Configuration APIs now report NVS write failures rather than returning success after an unsuccessful write. The firmware has no transactional shadow-copy scheme for a power loss during the multi-key write; startup validation falls back to defaults if the loaded record is invalid.

## Audio filter

The implementation is two cascaded second-order Butterworth biquads in Direct Form II Transposed: one high-pass section followed by one low-pass section. Each section is order 2; the combined cascade has four poles (overall order 4). Coefficients use the bilinear-transform RBJ form with Butterworth `Q = 1/sqrt(2)`, computed for the configured microphone sample rate at the start of each recording. Cutoffs have no defaults; filtering is disabled unless both HPF and LPF are configured. Supported post-filter gains are 1×, 2×, and 4×. Configured cutoffs must satisfy `0 < HPF < LPF < sampleRate/2`. Filter states persist across audio read blocks, and filtered samples are clamped before conversion to signed 16-bit PCM. Playback does not apply the filter.

Filter coefficients are computed when recording begins. The filter is applied to microphone samples before they are written as signed 16-bit PCM to the WAV; playback does not apply this filter.

Recording sample rate accepts only `16000`, `32000`, `44100`, or `48000` Hz; new devices default to `16000` Hz. HPF and LPF have no default cutoff (`0` means unset). The filter runs only when enabled and both configured cutoffs satisfy `0 < HPF < LPF < sampleRate/2`. BLE `SET_CONFIG` uses `sampleRateHz`, `filterEnabled`, `filterHighPassHz`, and `filterLowPassHz`. LoRa Base configuration uses `SR` for sample rate and `F:<enabled>,<hpf>,<lpf>,<gain>` for filter settings; send zero cutoffs when no filter is configured.

## Health and power behavior

`hardwareErrors` is a bit mask: bit 0 SD unavailable, bit 1 INA219 unavailable/read failure, bit 2 RTC unavailable, and bit 3 I2S begin/write failure. LoRa `ERR` carries the same mask. Low battery, low SD capacity, or those peripheral failures trigger emergency handling; when the RTC itself is unavailable, RTC scheduling and normal scheduled cycles are stopped because a safe timed wake cannot be programmed. EMG attempts are bounded as described above.

The switched 3.3 V rail is shared by GPS and LoRa; the switched 5 V rail powers SD and the MAX98357A audio module. SD initialization only enables 5 V. GPS acquisition first shuts LoRa down if needed, powers the shared 3.3 V rail for the fix, ends the UART, then cuts 3.3 V; LoRa is powered again when radio communication starts. Power consumption has not been measured on the physical board. There is no hardware test evidence in this repository; rail current, GPS cold-start/fix time, radio retries, deep-sleep alarm behavior, audio levels, and emergency thresholds still need validation on the target assembly.
