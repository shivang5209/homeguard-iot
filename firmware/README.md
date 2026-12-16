# HomeGuard firmware: NodeMCU 1.0 (ESP-12E, ESP8266)

The source is one sketch, `HomeGuardFirmware/HomeGuardFirmware.ino`. It builds unchanged with PlatformIO (`platformio.ini` points `src_dir` at it) and with the Arduino IDE.

## Wiring

| Part | NodeMCU pin | GPIO | Notes |
|---|---|---|---|
| LED 0, living room | **D1** | 5 | D1 → 220–330 Ω → LED anode (long leg); cathode → GND |
| LED 1, bedroom | **D2** | 4 | D2 → 220–330 Ω → LED anode; cathode → GND |
| PIR OUT | **D5** | 14 | Output is 3.3 V, safe for the ESP8266 |
| PIR VCC | **VIN** (5 V from USB) | – | The HC-SR501 needs 4.5 V or more. An AM312 mini PIR can use 3V3 instead |
| PIR GND | **GND** | – | All grounds shared |

HC-SR501 jumper and pots: set the trigger jumper to **H** (repeat trigger) and the **time** pot fully anticlockwise (about 3 s). The firmware does the real off-delay, so leave sensitivity mid-way. After power-up the PIR needs 30–60 s to settle, so the firmware ignores it for 30 s and then sends a "Motion sensor ready" event.

Pin numbers and timings are at the top of the sketch (`LED_PINS`, `PIR_PIN`, `DEFAULT_AUTO_OFF_DELAY_MS`, `DEFAULT_ALERT_COOLDOWN_MS`, ...).

## Behaviour

| Mode | LEDs | PIR |
|---|---|---|
| `manual` | Only `set_light` commands change them | Reported in telemetry only |
| `automatic` | Motion turns both on. They go off once there has been **no motion for the off-delay** (default 30 s), measured with millis(); any motion restarts the countdown. `set_light` is rejected. | Lights on/off events |
| `armed` | Lights keep their current state; `set_light` is rejected | Danger event **"Motion while armed"**, at most one per cooldown (default 15 s); triggers during the cooldown are counted in the next alert |

- Changing mode never switches lights. The one side effect: if lights are on when you enter `automatic`, the off-delay countdown starts.
- Automatic and armed run entirely on the board, so they keep working when the laptop, USB link or cloud is down. The mode, off-delay and cooldown are saved to flash (only when they change), so they survive a power cycle.
- PIR debounce is non-blocking: the level must hold for 100 ms. The code never calls `delay()`.
- The board keeps the last 16 `cmdId`s with their results. A repeated `cmdId` is **not executed again**; the original ack is re-sent with `"duplicate": true`. The bridge's expiry check is the main guard against stale replays; this is the second layer.

## Serial protocol (115200 baud, one JSON object per line)

Inbound:
```json
{"cmdId":"abc1","type":"set_light","lightIndex":0,"on":true}
{"cmdId":"abc2","type":"set_mode","mode":"automatic"}
{"cmdId":"abc3","type":"ping"}
{"cmdId":"abc4","type":"set_config","offDelayMs":30000,"alertCooldownMs":15000}
```
`cmdId` can be 1–40 characters from `A-Z a-z 0-9 - _ : .`. `set_config` timers must be 1 000–3 600 000 ms; the bridge sends it on every connect using `AUTO_OFF_DELAY_S` and `ARMED_ALERT_COOLDOWN_S`.

Outbound:
```json
{"type":"ack","cmdId":"abc1","ok":true,"error":""}
{"type":"ack","cmdId":"abc5","ok":false,"error":"mode_not_manual"}
{"type":"state","mode":"manual","lights":[true,false],"motion":false,"pirReady":true,"offDelayMs":30000,"alertCooldownMs":15000,"fw":"1.0.0","uptimeMs":123456}
{"type":"event","title":"Motion while armed","detail":"PIR detected motion while the home is armed.","level":"danger"}
```
State is sent on every change and every 5 s. The possible error codes are `invalid_json`, `bad_cmd_id`, `line_too_long`, `unknown_type`, `bad_light_index`, `bad_on_value`, `bad_mode`, `mode_not_manual`, `bad_off_delay`, `bad_cooldown` and `empty_config`.

## Build and upload: PlatformIO (VS Code)

1. Install VS Code and the **PlatformIO IDE** extension. If Windows doesn't show a COM port when the board is plugged in, install the USB driver for its chip: **CH340** (most NodeMCU v3 boards) or **CP210x** (v2).
2. Open the `firmware` folder in VS Code (the folder that contains `platformio.ini`).
3. Build: `pio run` · Upload: `pio run -t upload` · Monitor: `pio device monitor`.
4. If the wrong port is picked, uncomment `upload_port` / `monitor_port` in `platformio.ini`.

ArduinoJson 7 is installed automatically from `lib_deps`.

## Build and upload: Arduino IDE 2.x

1. *File → Preferences → Additional boards manager URLs*: `https://arduino.esp8266.com/stable/package_esp8266com_index.json`
2. *Boards Manager* → install **esp8266 by ESP8266 Community**.
3. *Library Manager* → install **ArduinoJson** by Benoit Blanchon, **version 7.x**.
4. Open `firmware/HomeGuardFirmware/HomeGuardFirmware.ino`.
5. *Tools → Board*: **NodeMCU 1.0 (ESP-12E Module)**; *Port*: your COM port; *Upload Speed*: 115200 (raise it if uploads work).
6. Upload.

## Test by hand

Open the Serial Monitor at **115200** with line ending **Newline** (PlatformIO: `pio device monitor`). The first line may show a little garbage from the ESP8266 boot ROM; that is normal. Paste these lines one at a time:

```
{"cmdId":"t1","type":"ping"}
{"cmdId":"t2","type":"set_light","lightIndex":0,"on":true}
{"cmdId":"t3","type":"set_mode","mode":"armed"}
{"cmdId":"t4","type":"set_light","lightIndex":1,"on":true}
{"cmdId":"t2","type":"set_light","lightIndex":0,"on":true}
```
`t4` should return `mode_not_manual`. Sending `t2` again returns its original ack with `"duplicate":true` and runs nothing. Close the monitor before starting the bridge.

## Host tests (Linux / macOS / WSL)

`host-test/` compiles this exact sketch against a small Arduino mock with a simulated clock and PIR. It checks the modes, off-delay, cooldown, debounce, de-duplication and flash persistence:

```bash
cd firmware && pio run                       # fetches ArduinoJson into .pio/libdeps
cd host-test
g++ -std=c++17 -Imock -I../.pio/libdeps/nodemcuv2/ArduinoJson/src -x c++ harness.cpp -o fwsim
python3 -m unittest test_firmware -v
FWSIM=$PWD/fwsim python3 -m unittest discover -s ../../bridge/tests -v   # bridge end-to-end
```
