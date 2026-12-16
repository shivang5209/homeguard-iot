# HomeGuard dashboard

Responsive smart-home security dashboard prototype for desktop and phone browsers. Node.js 20.18.0+ is required. The current runtime has no third-party dependencies.

## Flutter Android and web source

The modular Dart version is in [flutter_app](flutter_app/README.md), with a responsive dashboard, device table/cards, lighting/motion controls and an in-memory demonstration repository. Android/web scaffolds and the dependency lockfile are included. Web compilation and analysis are currently blocked by Windows Application Control on this laptop; no Flutter tests have been run and compilation is not verified.

After installing the SDK, use `start-flutter.cmd` for the Edge web preview on port 3100. Android package ID: `com.shivang.homeguard`. Firebase and the real Windows agent will connect through a repository interface in a later step. See the Flutter README for the current security-policy blocker and platform regeneration instructions.

## Install on another Windows computer

Download/clone the project, extract it if zipped, then run:

```powershell
.\setup.cmd
.\start.cmd
```

Setup checks Node/npm, restores dependencies from the lockfile, creates `.env` with a unique local password, and runs checks. Rerunning it preserves your settings and saved data. If Node is missing, use `setup.cmd -InstallNode` or install Node.js LTS from its official site first.

See [SETUP.md](SETUP.md) for offline installation, phone preview, and troubleshooting. Create a shareable source archive with `npm run package`. Local settings and saved data are excluded.

## Run

```powershell
npm start
```

Open http://127.0.0.1:3000 and enter the workspace password printed in the terminal. The server loads `.env` automatically. Existing terminal environment variables take precedence. Without a configured password, a new one is generated on every start. Keep that terminal open.

For a predictable development password:

```powershell
$env:DASHBOARD_PASSWORD = 'choose-your-own-local-password'
npm start
```

For a phone on the same trusted Wi-Fi, explicitly bind to all interfaces:

```powershell
$env:HOST = '0.0.0.0'
npm start
```

On the phone open `http://<laptop-Wi-Fi-IP>:3000`; use `ipconfig` to find that IPv4 address. Windows Firewall may need a private-network inbound rule for Node/port 3000. The laptop and phone must be able to reach each other (guest networks may isolate them). Local HTTP is a development preview; do not expose this server to the internet or reuse a personal password. Default binding is loopback only.

## Implemented

- Responsive desktop sidebar and table, phone bottom navigation and device cards.
- Password sign-in, HTTP-only session cookie, same-origin write checks, and login throttling.
- Sample inventory search/filter, details, approve/remove approval.
- Two simulated LEDs; manual, automatic and armed modes; simulated PIR motion.
- Server-side event history, JSON export, and local persistence in `.data/state.json`.
- Accessible labels, keyboard focus, reduced-motion support, and mobile touch targets.

Everything that represents devices/hardware is explicitly labelled as a simulator. Demo scan only refreshes sample data. Approval does not change router access. Simulator LED commands are acknowledged by software, not physical hardware. Automatic simulation keeps lights on while motion is active; clearing motion turns them off. A physical PIR off-delay is part of the hardware milestone.

## Hardware: NodeMCU firmware and laptop agent

- [firmware/](firmware/README.md): NodeMCU 1.0 (ESP-12E, ESP8266) sketch for PlatformIO or the Arduino IDE. LEDs on D1/D2, PIR on D5; manual, automatic (off-delay) and armed (alert cooldown) modes run on the board; USB serial JSON protocol at 115200 baud.
- [bridge/](bridge/README.md): Python agent that forwards pending Firestore commands to the board, waits for its ack, and writes command status, `state/current` and events. It reads the service-account key from the path in `HOMEGUARD_FIREBASE_CREDENTIALS` (kept out of Git). Start it with `bridge\run-bridge.cmd`.

## Remaining integrations

- Real local network scanner (the USB serial agent is in `bridge/`; it leaves `scan_lan` commands and `lastScan` to the scanner).
- Physical LED/PIR validation on the NodeMCU. The firmware and bridge are written and tested against a simulator, but have not yet run on the real board.
- Firebase Google sign-in, explicit home membership, Firestore and tested security rules.
- Hosted web build; Flutter/Android APK if needed.
- Voice commands and optional AWS IoT extension.
- Router/gateway firewall enforcement if added to scope.

The current Node server is a local prototype, not a Firebase-deployable static build. Moving to Firebase Hosting requires replacing local API calls with the authenticated Firebase data layer. A Firebase project/web app and Firestore database were created separately during setup, but the source is not connected to them yet. No hosting deployment or Android APK is included.

## Checks

```powershell
npm test
```

Tests cover unauthenticated access, cross-origin mutation rejection, input validation, mode transitions, motion alerts, approval persistence, and static file boundaries. Test data uses temporary directories, not the saved dashboard workspace.

See REQUIREMENTS.md for the complete delivery scope and budget.
