# Secure IoT Smart Home — Requirements and Delivery Plan

## Decision

For the simplest delivery, use one Flutter project for Android and web, Firebase Authentication (Google sign-in), Cloud Firestore, Firebase Hosting for the web build, and a Python agent on the existing home laptop. Connect ESP32 to the laptop by USB serial. Add AWS IoT Core later as a learning extension, replacing USB communication with MQTT over TLS.

Firebase Hosting serves the web build; Android is delivered as an APK. Google sign-in needs separate Android and web configuration. A mobile browser version can be delivered first if an APK is not essential.

## Objective and scope

Demonstrate local network device discovery, owner approval, secure lighting control, motion alerts, and event history. Small LEDs represent room lighting. Unknown means unapproved, not proven malicious. Whole-network firewall enforcement is excluded unless router/gateway integration is separately implemented and verified.

## Existing equipment and budget

- Customer provides laptop, Wi-Fi router, internet, and Android phone.
- Hardware ceiling: INR 700 for ESP32, PIR, LEDs, resistors, breadboard, wires, USB data cable, and delivery.
- Selling price: INR 1,500.
- INR 800 remains before development time, support, cloud charges, and other expenses. INR 500 profit requires all those additional costs to fit within INR 300; this is a target, not guaranteed profit.
- Cloud usage must remain within verified account allowances or have a separately agreed recurring allowance. No custom domain or app-store publication is included.

## Functional requirements

1. Owner signs in using Google. Signing in alone does not grant access to a home; membership must be explicitly provisioned.
2. Dashboard shows ESP32 connectivity, actual LED states, motion, armed/manual/automatic mode, and last update time.
3. Owner controls two LEDs individually. UI distinguishes pending, acknowledged, failed, and expired commands; writing to the database is not proof of execution.
4. Automatic mode uses PIR motion and an off-delay. Manual mode overrides motion lighting. Armed mode generates motion alerts using a defined cooldown to avoid duplicate alerts.
5. Laptop agent scans only the configured, authorized local subnet. Show reachable IPs, MAC/hostname where available, first/last seen, and approved/unknown status. Discovery is best effort; isolated/sleeping devices may be missed and MAC addresses may change.
6. Owner can approve discovered devices. Approval changes the inventory classification; it does not block or admit devices at the router.
7. Dashboard shows new unknown-device alerts, motion-while-armed events, command outcomes, and last scan time. Background phone push notifications are deferred.
8. Optional tap-to-speak maps a fixed set of phrases to normal authenticated commands. Manual switches remain available. Voice support is tested independently on Android and the selected web browser.
9. Agent offline/stale state is visible. ESP32 retains local PIR automation during laptop/cloud outages; cloud control and discovery updates stop while the agent is unavailable.

## Architecture

Flutter Android/web <-> Firebase Auth + Firestore <-> Python laptop agent <-> USB serial <-> ESP32 LEDs/PIR

The agent also performs LAN discovery. Both Flutter clients use the same Firestore data model. The agent initiates outbound connections; no public laptop port or Lightsail instance is needed.

## Suggested data model

- homes/{homeId}: owner and configuration
- homes/{homeId}/members/{uid}: role
- homes/{homeId}/devices/{deviceId}: inventory and approval fields
- homes/{homeId}/state/current: actual light/motion state, timestamps, agent heartbeat
- homes/{homeId}/commands/{commandId}: requested action, creator, expiry, status, acknowledgement
- homes/{homeId}/events/{eventId}: event type, device reference, timestamp, outcome

## Security requirements

- Deny database access by default; constrain access to authorized home members and validated fields.
- Clients cannot forge hardware acknowledgements, telemetry, agent heartbeat, or audit outcomes.
- Agent uses a separate home-scoped identity with restricted database rules. A broad Firebase Admin credential is not the default. Never commit credentials to GitHub.
- Validate command values, identity, expiry, and IDs; process each command once. Reconnecting must not replay stale commands.
- Test database rules directly, including cross-home reads and forged state writes; hiding UI buttons is insufficient authorization.
- Log denied control attempts at the enforcement point. Firestore-denied requests do not automatically appear in the application event collection; preserve controlled test evidence or add a validated backend endpoint if central denial logging is required.

## Delivery acceptance

- Authorized owner can control both LEDs from web and Android, with hardware acknowledgement.
- Unauthenticated and unrelated accounts cannot read home inventory or submit commands.
- New reachable test device appears as unknown within one scan cycle; manual approval changes its classification.
- PIR produces armed-mode alerts and automatic lighting operates locally.
- Disconnecting the agent produces a stale/offline indicator; expired commands do not execute on reconnect.
- Provide source, APK, hosted web URL, wiring diagram, setup guide, and test evidence.

## Effort estimates

Planning estimates for one developer familiar with the tools, working about six focused hours/day; not fixed delivery commitments.

| Approach | Estimated effort | Assessment |
|---|---|---|
| Responsive web + Firebase + USB laptop agent | 24–40 hours (4–7 days) | Fastest if phone browser is enough |
| Flutter Android + web + Firebase + USB agent | 36–60 hours (6–10 days) | Recommended if APK is required |
| Flutter + Firebase Auth/database + AWS IoT + bridge | 60–100 hours (10–17 days) | Extra credentials, bridge, deployment and failure cases |
| Flutter + Cognito + AWS IoT + DynamoDB/API backend | 72–120 hours (12–20 days) | Broad AWS learning scope; more integration work |

Voice across platforms may add 6–12 hours. Beginners should allow roughly twice the estimates. Hardware, account, and environment issues can extend them.

## Build order

1. Prove ESP32 LED/PIR and USB serial commands locally.
2. Create Firebase project, Google sign-in, home membership, and database rules.
3. Build live dashboard, command acknowledgements, and event history.
4. Add laptop scanning, approval workflow, and stale indicators.
5. Test authorization and reconnect behavior; deploy web and build APK.
6. Add voice if time permits; then implement AWS extension separately.

## AWS extension

AWS IoT Core handles device messages, not the general application database. Its Device Shadow stores device state; historical records need Firestore or an AWS database such as DynamoDB.

For a staged extension, retain Flutter/Firebase and make the laptop agent bridge validated Firestore commands to AWS IoT Core. ESP32 connects directly to AWS using a unique certificate and narrow topic permissions. The agent sends telemetry back to Firestore. Restrict the agent's AWS permissions and keep device private keys off the frontend. The laptop remains necessary for LAN scanning and, in this design, bridging. Moving the bridge to managed cloud infrastructure is additional scope.

Firebase Google sign-in does not automatically authorize AWS operations. Direct client access requires separate federation/authorization configuration; a trusted bridge avoids that work in version one.

## Official references

- Flutter/Firebase setup: https://firebase.google.com/docs/flutter/setup
- Firestore client architecture and rules: https://firebase.google.com/docs/firestore/quickstart?platform=flutter
- Firebase Hosting: https://firebase.google.com/products/hosting/
- AWS Device Shadows: https://docs.aws.amazon.com/iot/latest/developerguide/iot-device-shadows.html
- AWS IoT to DynamoDB: https://docs.aws.amazon.com/iot/latest/developerguide/iot-ddb-rule.html

