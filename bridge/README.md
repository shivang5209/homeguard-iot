# HomeGuard laptop agent (USB serial ⇄ Cloud Firestore)

The agent runs on the Windows laptop that the NodeMCU is plugged into. It forwards Firestore commands to the board, writes the board's real state back, and appends events. It only makes outbound connections, so no open port is needed.

```
Flutter app ──► homes/home-main/commands (pending)
                      │  listener (status == "pending")
                      ▼
              homeguard_bridge.py ──USB 115200──► NodeMCU ESP8266
                      ▲                               │ ack / state / event
                      └───────────────────────────────┘
              ──► state/current, events, command status
```

## 1. Create a narrowly-scoped key (one time)

Avoid the default `firebase-adminsdk` key: it can administer the whole Firebase project. Instead, create a key that can only read and write Firestore:

1. Google Cloud console → project **homeguard-iot-shiva** → *IAM & Admin → Service accounts → Create service account*. Name it `homeguard-agent`.
2. Grant only the role **Cloud Datastore User** (`roles/datastore.user`).
3. *Keys → Add key → JSON*. Save the file **outside the repo**, e.g. `C:\Users\<you>\.homeguard\homeguard-agent.json`.

Keep the key off GitHub. `.gitignore` already excludes `.env`, `secrets/` and `*service-account*.json`. The bridge also refuses to start if the key is tracked by git, or is inside the repo without being ignored. If a key is ever committed, delete it in the console and create a new one.

## 2. Configure and run

```powershell
cd "D:\IOT Smart Home Firewall Detection\bridge"
copy .env.example .env        # then edit HOMEGUARD_FIREBASE_CREDENTIALS (and SERIAL_PORT if needed)
.\run-bridge.cmd              # first run creates .venv and installs requirements.txt
```

Useful options: `.\run-bridge.cmd --list-ports` and `.\run-bridge.cmd -v` (debug logging). Stop the bridge with Ctrl+C: it marks the agent offline in Firestore.

Close Arduino Serial Monitor or `pio device monitor` first, because only one program can hold the COM port. The bridge opens the port with DTR/RTS held low, so connecting does **not** reset the board.

## What it does

**Commands** (`homes/home-main/commands`)
- Listens for `status == "pending"`. This query needs no composite index, and it also sees commands that are already expired, so it can mark them.
- It checks each command before sending it: `type` must be `set_light` or `set_mode`, `lightIndex` must be the integer 0 or 1, `on` must be a boolean, `mode` must be one of the three modes, and `createdBy` must be set. `expiresAt` must be in the future and no more than `COMMAND_MAX_TTL_S` (300 s) ahead. Commands that fail these checks are marked `failed` with a reason. Expired commands are marked `expired` and are **never sent**, including after a reconnect.
- `scan_lan` commands are left `pending` for the LAN scanner.
- Before sending, it claims the command in a transaction (`pending → processing`, `claimedBy`). Each command is therefore delivered once, even if two bridges run.
- After sending, it waits up to `ACK_TIMEOUT_S` for the board's ack and retries once with the **same** `cmdId`. The firmware de-duplicates by `cmdId`, so a retry can never run a command twice.
- Then it sets `status` to `acknowledged` or `failed`, plus `ackOk`, `ackError`, `error` (readable text), `ackAt` and `handledBy`.
- While the board is unplugged, commands stay `pending` and are delivered on reconnect if they haven't expired yet. Otherwise they become `expired`.
- If the agent crashes mid-command, that command is marked `failed` at the next start (`agent_restarted`). It is never re-sent.

**State** (`homes/home-main/state/current`, merge write)
- `mode`, `lights`, `motion`: written only from telemetry that passed validation, and only while it is fresh (≤ `TELEMETRY_STALE_S`).
- `simulator: false`, `connectionLabel`, `agentHeartbeat` (server time), `agentId`, `serialPort`, `hardwareSeenAt`, `firmware {fw, uptimeMs, offDelayMs, alertCooldownMs, pirReady}`.
- Writes happen on a change (at most once a second) and as a heartbeat every `STATE_HEARTBEAT_S`.
- `connectionLabel` is one of: `ESP8266 live via COM5` · `Laptop agent online · ESP8266 not responding (COM5)` · `Laptop agent online · ESP8266 not connected` · `Laptop agent offline`.
- **`lastScan` is not touched.** It belongs to the LAN scanner, and a merge write keeps whatever value is there.

**Events** (`homes/home-main/events`)
- Every event has `title`, `detail`, `level`, `at` (server time), `source` (`agent` or `esp8266`), `agentId`, and `commandId` where relevant.
- Board events (boot, motion, lights off, motion while armed) are validated and limited to 20 per minute.
- Agent events cover command confirmed, failed, expired or rejected; agent online/stopped; and board connected/disconnected.

## Tests

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
```

Validation tests run anywhere. The end-to-end tests run the real firmware source over a virtual serial port. They need Linux, macOS or WSL plus a compiled `firmware/host-test` simulator (see `firmware/README.md`), and are skipped otherwise.
