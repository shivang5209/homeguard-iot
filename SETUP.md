# Portable Windows installation

## Give the project to another person

Use a GitHub clone or run `npm run package` to produce `dist/homeguard-0.1.0-source.zip`. Extract the ZIP first. The distribution contains source, setup scripts, dependency manifests, tests and documentation. It excludes your `.env`, passwords, saved device data, Git history and installed modules.

## On the other Windows computer

1. Extract or clone the project to a writable folder.
2. Run `setup.cmd` (double-click, or run from a terminal).
3. If Node.js is missing, install the official LTS runtime from https://nodejs.org and rerun setup. Alternatively, `setup.cmd -InstallNode` invokes the official Windows Package Manager package; follow its installation prompts and reopen the terminal afterwards.
4. Setup installs the dependency versions declared in `package-lock.json`, creates `.env` if it does not already exist, and runs tests.
5. Run `start.cmd`. Keep the server window open. It prints the URL and workspace password.
6. Open http://127.0.0.1:3000, or the configured address/port.

`npm ci` restores the project's Node modules. Lifecycle install scripts are disabled. The current dashboard uses Node's standard library and has no third-party runtime packages. Firebase CLI, Python, Java, ESP32 drivers and firmware tools are not installed because those integrations are not in the current runtime. When an integration is added, its versioned dependencies and prerequisite checks must be added to setup too.

`setup.cmd -Offline` uses only the local npm cache. Missing packages and Node.js cannot be downloaded in this mode. `setup.cmd -SkipTests` installs/configures without running the test suite. Run `test.cmd` later for validation.

Setup is safe to rerun: it preserves existing `.env` and `.data`. Dependency installation uses a clean npm restore, so local edits inside node_modules are replaced.

## Configuration versus dependencies

- `.env`: local settings, such as port and password. Each computer has its own copy.
- `.env.example`: shareable settings template, without a password.
- `package.json`: supported runtime, dependency declarations and project commands.
- `package-lock.json`: exact dependency versions for reproducible installation.
- `setup.cmd` / `scripts/setup.ps1`: prerequisite checks, installation, configuration and checks.

Node.js 20.18.0+ is required for the current code. The setup script checks this before starting. Environment variables already set in the terminal take precedence over `.env`; remove an old override if an edited setting appears not to apply.

Example `.env`:

```dotenv
HOST=127.0.0.1
PORT=3000
DASHBOARD_PASSWORD=your-local-demo-password
```

If port 3000 is occupied, stop the old HomeGuard process with Ctrl+C or change PORT in `.env`. Do not start multiple instances against the same local data directory.

## Phone browser preview

Set `HOST=0.0.0.0` in `.env`, restart, and open `http://<laptop-Wi-Fi-IPv4>:3000` on the phone. Both devices must be on the same trusted network, and Windows Firewall must allow the inbound connection on the private network. This is a local development preview over HTTP, not public internet hosting.

## What is portable

The source and simulator can run on another Windows laptop. Its network addresses, available permissions, attached hardware, Firebase account access and firewall rules are machine-specific. Those must be configured on each demonstration laptop when their integrations are implemented.

No Firebase connection, real network discovery, physical ESP32 communication, or Windows Firewall enforcement is implemented in this package yet. Creating the Firebase project in the console does not connect this source automatically.
