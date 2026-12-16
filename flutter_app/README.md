# HomeGuard Flutter source

Android and web dashboard modules. Platform files have been generated with Flutter 3.50.3 and dependencies restored from the local cache. Web compilation and Dart analysis were attempted but Windows Application Control blocked SDK executables before validation completed. No project tests have been run; this source has not yet been verified to compile.

## Run after installing Flutter

Run `start-flutter.cmd` from the repository root to launch the web dashboard in Edge on port 3100. This differs from the original Node.js prototype on port 3000. Android Studio is not required for the web target. Keep the Flutter terminal open for development.

The launcher sets PUB_CACHE to the standard Windows user package cache if not already configured, avoiding redundant first-run unpacking of the SDK's preload archives.

The Android/web scaffolds are already included. On a fresh checkout, restore packages with `flutter pub get` inside this folder. Only use the generation helper below if platform files need regenerating:

From the repository root:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/prepare-flutter.ps1
cd flutter_app
flutter pub get
flutter run -d edge
```

The preparation script generates Android/web platform files using the installed SDK, keeping a backup of and restoring the hand-written modules. It uses `--no-pub`; the helper itself does not download packages, analyze, test or build. Review regenerated changes before committing. SDK caches and build output do not belong in Git.

Use `flutter devices` to find an Android phone/emulator and then `flutter run -d <device-id>`. Android SDK setup and licences must be completed locally. To validate later, run `flutter analyze`, then add/run widget and repository tests before claiming the Flutter app is verified. No starter tests are supplied as passing evidence.

For a physical phone, enable USB debugging, authorize the laptop on the phone, and use `run-phone.cmd <device-id>` from the repository root. The launcher runs Flutter from the terminal; Android Studio can remain closed. Gradle is configured with a 2 GB Java heap limit, two workers and parallel builds disabled to reduce build memory pressure. Other processes, including Kotlin and Dart, use additional memory.

The connected physical phone was detected and authorized on this laptop. An Android debug launch was attempted, but Windows Application Control blocked `dartaotruntime.exe` before compilation; no APK was installed or started by that attempt.

## Modules

| Path | Responsibility |
|---|---|
| lib/main.dart | Entry point |
| lib/app.dart | Theme, controller lifetime and repository injection |
| lib/core/app_theme.dart | Shared colors and Material 3 styling |
| lib/domain/home_models.dart | Immutable device, event and dashboard models |
| lib/data/home_repository.dart | Backend-independent command/snapshot contract |
| lib/data/demo_home_repository.dart | Functional in-memory simulator |
| lib/features/dashboard/dashboard_controller.dart | Search, filters, commands, subscriptions and errors |
| lib/features/dashboard/dashboard_screen.dart | Responsive shell, sidebar and bottom navigation |
| lib/features/dashboard/widgets/ | Summary, device list/table, controls, activity and scope panels |

## Responsive behavior

- Below 850 logical pixels: phone/tablet navigation bar.
- At 850+: desktop sidebar.
- Overview content at 1050+: main device/activity column plus control sidebar.
- Device panel at 660+: desktop table with horizontal scrolling if necessary; below that, cards.
- Search/filter stack on narrow panels; summary cards adapt to available space.
- Uses system fonts and built-in Material icons. No downloaded fonts, images or large bundled assets.

## What is implemented in source

Two simulated LED switches; manual/automatic/armed mode; motion input simulation; device search/filter/details/approval; and capped session activity. Sample scanning refreshes sample timestamps. State resets when the app restarts. In automatic mode, clearing simulated motion switches lights off; a physical timer belongs in the hardware integration.

## Firebase handoff

Register Android package ID **com.shivang.homeguard** and the web app in the same Firebase project. After platform generation, provide the Android `google-services.json` and the web client configuration (already supplied separately), or use FlutterFire CLI to generate `lib/firebase_options.dart`.

The Firebase adapter is not implemented or connected yet. Once the SDK and client configuration are ready, add compatible versions of `firebase_core`, `firebase_auth`, `cloud_firestore`, and Android Google sign-in support; initialize Firebase before `runApp`; implement a Firestore repository and an authentication gate; inject the repository into `HomeGuardApp`. Google sign-in needs separate Android fingerprint/provider and web authorized-domain settings.

Client config is not a service-account key. Never embed admin/private keys in Flutter or commit signing keys. Firestore authorization and device acknowledgement must be enforced by the backend, not just by UI controls.

Real LAN scanning remains a Windows laptop agent responsibility; a cloud database or Flutter UI cannot scan another private network. Windows host firewall controls require a trusted laptop agent and elevated, scoped rules. Approving a sample device does not block traffic.

## Repository size

Hand-written source, generated platform source, small starter icons, and a dependency lockfile are included. No Flutter SDK, APK, build folder, emulator or installed package caches are included. `pubspec.lock` pins application dependencies. Keep `android/local.properties` and build caches out of Git.

## Current Windows execution blocker

On this demonstration laptop, Windows Application Control blocked:

- `bin/cache/artifacts/engine/windows-x64/impellerc.exe`, needed for Flutter's web shader assets.
- `bin/cache/dart-sdk/bin/dartaotruntime.exe`, needed by the analysis server.

An authorized device administrator must review these official SDK executables through the applicable Windows security policy. Do not turn off security protections or assume the block is caused by Android Studio. No exceptions or security-policy changes were made by this project. After the toolchain is approved, rerun the web launcher and then perform analysis and UI validation.
