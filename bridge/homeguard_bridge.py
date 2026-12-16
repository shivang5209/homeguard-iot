#!/usr/bin/env python3
"""HomeGuard laptop agent: USB serial (NodeMCU ESP8266) <-> Cloud Firestore bridge.

Firestore contract (project homeguard-iot-shiva, home "home-main"):
  homes/{home}/commands/{id}   status "pending" -> "processing" -> "acknowledged" | "failed" | "expired"
  homes/{home}/state/current   mode, lights, motion, simulator=false, connectionLabel, agentHeartbeat (+ lastScan untouched)
  homes/{home}/events/{id}     title, detail, level, at (+ source, agentId, commandId)

Credentials: a Firebase service-account JSON loaded from the path in
HOMEGUARD_FIREBASE_CREDENTIALS. The file must live outside the repo or be git-ignored.
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import queue
import re
import signal
import socket
import subprocess
import sys
import threading
import time
import uuid
from collections import OrderedDict, deque
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any, Callable, Optional

log = logging.getLogger("homeguard.bridge")

# ---------------------------------------------------------------------------
# Protocol constants (must match firmware/HomeGuardFirmware/HomeGuardFirmware.ino)
# ---------------------------------------------------------------------------
DEFAULT_PROJECT_ID = "homeguard-iot-shiva"
DEFAULT_HOME_ID = "home-main"
VALID_MODES = ("manual", "automatic", "armed")
EVENT_LEVELS = ("info", "success", "warning", "danger")
FORWARDED_TYPES = ("set_light", "set_mode")
IGNORED_TYPES = ("scan_lan",)  # handled by the LAN scanner, not by this bridge
LIGHT_NAMES = ("Living room", "Bedroom")
LIGHT_COUNT = len(LIGHT_NAMES)
CMD_ID_RE = re.compile(r"^[A-Za-z0-9_\-:.]{1,40}$")
KNOWN_USB_SERIAL_VIDS = {0x1A86: "CH340", 0x10C4: "CP210x", 0x0403: "FTDI"}

ERROR_TEXT = {
    "mode_not_manual": "Lights can only be switched in Manual mode.",
    "bad_light_index": "Unknown light.",
    "bad_on_value": "Invalid on/off value.",
    "bad_mode": "Unknown mode.",
    "unknown_type": "The board does not support this command.",
    "invalid_json": "The board could not parse the command.",
    "bad_cmd_id": "Invalid command id.",
    "line_too_long": "Command too long for the board.",
    "no_ack": "The board did not acknowledge the command in time.",
    "serial_disconnected": "The board disconnected before acknowledging.",
}


@dataclass
class Config:
    credentials_path: Optional[Path] = None
    project_id: str = DEFAULT_PROJECT_ID
    home_id: str = DEFAULT_HOME_ID
    serial_port: str = "auto"
    serial_baud: int = 115200
    ack_timeout_s: float = 3.0
    ack_retries: int = 1
    command_max_ttl_s: int = 300
    heartbeat_s: float = 20.0
    telemetry_stale_s: float = 15.0
    auto_off_delay_s: int = 30
    armed_alert_cooldown_s: int = 15
    max_board_events_per_min: int = 20
    agent_id: str = field(default_factory=lambda: f"laptop-{socket.gethostname()}".lower()[:60])

    @classmethod
    def from_env(cls) -> "Config":
        e = os.environ
        cred = e.get("HOMEGUARD_FIREBASE_CREDENTIALS", "").strip()
        cfg = cls(
            credentials_path=Path(cred).expanduser() if cred else None,
            project_id=e.get("FIREBASE_PROJECT_ID", DEFAULT_PROJECT_ID).strip(),
            home_id=e.get("HOMEGUARD_HOME_ID", DEFAULT_HOME_ID).strip(),
            serial_port=e.get("SERIAL_PORT", "auto").strip() or "auto",
            serial_baud=int(e.get("SERIAL_BAUD", "115200")),
            ack_timeout_s=float(e.get("ACK_TIMEOUT_S", "3")),
            command_max_ttl_s=int(e.get("COMMAND_MAX_TTL_S", "300")),
            heartbeat_s=float(e.get("STATE_HEARTBEAT_S", "20")),
            telemetry_stale_s=float(e.get("TELEMETRY_STALE_S", "15")),
            auto_off_delay_s=int(e.get("AUTO_OFF_DELAY_S", "30")),
            armed_alert_cooldown_s=int(e.get("ARMED_ALERT_COOLDOWN_S", "15")),
        )
        if e.get("HOMEGUARD_AGENT_ID"):
            cfg.agent_id = e["HOMEGUARD_AGENT_ID"].strip()[:60]
        for name in ("auto_off_delay_s", "armed_alert_cooldown_s"):
            if not 1 <= getattr(cfg, name) <= 3600:
                raise SystemExit(f"{name.upper()} must be between 1 and 3600 seconds")
        return cfg


# ---------------------------------------------------------------------------
# Pure validation helpers (unit-tested)
# ---------------------------------------------------------------------------
def utcnow() -> datetime:
    return datetime.now(timezone.utc)


def _as_utc(value: Any) -> Optional[datetime]:
    if isinstance(value, datetime):
        return value if value.tzinfo else value.replace(tzinfo=timezone.utc)
    return None


def classify_command(doc_id: str, data: dict, now: datetime, max_ttl_s: int) -> tuple[str, Any]:
    """Return (verdict, detail).

    verdict: "skip" (not pending), "ignore" (not ours), "expired", "invalid" (reason str)
             or "ok" (serial payload dict).
    """
    if data.get("status") != "pending":
        return "skip", None
    ctype = data.get("type")
    if ctype in IGNORED_TYPES:
        return "ignore", None
    expires_at = _as_utc(data.get("expiresAt"))
    if expires_at is None:
        return "invalid", "Command has no valid expiresAt timestamp."
    if expires_at <= now:
        return "expired", None
    if expires_at - now > timedelta(seconds=max_ttl_s):
        return "invalid", f"Command expiry is more than {max_ttl_s} s ahead; refusing long-lived command."
    if not CMD_ID_RE.match(doc_id):
        return "invalid", "Command id has unsupported characters."
    created_by = data.get("createdBy")
    if not isinstance(created_by, str) or not created_by.strip():
        return "invalid", "Command has no creator."
    if ctype not in FORWARDED_TYPES:
        return "invalid", f"Unsupported command type {ctype!r}."
    if ctype == "set_light":
        idx, on = data.get("lightIndex"), data.get("on")
        if type(idx) is not int or not 0 <= idx < LIGHT_COUNT:
            return "invalid", "lightIndex must be 0 or 1."
        if type(on) is not bool:
            return "invalid", "on must be true or false."
        return "ok", {"cmdId": doc_id, "type": "set_light", "lightIndex": idx, "on": on}
    mode = data.get("mode")
    if mode not in VALID_MODES:
        return "invalid", "mode must be manual, automatic or armed."
    return "ok", {"cmdId": doc_id, "type": "set_mode", "mode": mode}


def describe_command(payload: dict) -> str:
    if payload.get("type") == "set_light":
        name = LIGHT_NAMES[payload["lightIndex"]]
        return f"{name} light {'on' if payload['on'] else 'off'}"
    if payload.get("type") == "set_mode":
        return f"{payload['mode'].capitalize()} mode"
    return str(payload.get("type"))


def parse_serial_line(line: str) -> Optional[dict]:
    line = line.strip()
    if not line.startswith("{"):
        return None  # ESP8266 boot banner / noise
    try:
        msg = json.loads(line)
    except ValueError:
        return None
    if not isinstance(msg, dict) or msg.get("type") not in ("ack", "state", "event"):
        return None
    return msg


def validate_state(msg: dict) -> Optional[dict]:
    mode, lights, motion = msg.get("mode"), msg.get("lights"), msg.get("motion")
    if mode not in VALID_MODES or type(motion) is not bool:
        return None
    if not isinstance(lights, list) or len(lights) != LIGHT_COUNT or any(type(x) is not bool for x in lights):
        return None
    out = {"mode": mode, "lights": list(lights), "motion": motion}
    fw = {}
    for key, typ in (("fw", str), ("uptimeMs", int), ("offDelayMs", int), ("alertCooldownMs", int), ("pirReady", bool)):
        if type(msg.get(key)) is typ:
            fw[key] = msg[key][:20] if typ is str else msg[key]
    out["firmware"] = fw
    return out


def validate_event(msg: dict) -> Optional[dict]:
    title, detail, level = msg.get("title"), msg.get("detail"), msg.get("level")
    if not isinstance(title, str) or not title.strip() or not isinstance(detail, str) or level not in EVENT_LEVELS:
        return None
    return {"title": title.strip()[:120], "detail": detail.strip()[:500], "level": level}


def validate_ack(msg: dict) -> Optional[dict]:
    if not isinstance(msg.get("cmdId"), str) or type(msg.get("ok")) is not bool:
        return None
    err = msg.get("error")
    return {"cmdId": msg["cmdId"], "ok": msg["ok"], "error": err if isinstance(err, str) else "",
            "duplicate": msg.get("duplicate") is True}


# ---------------------------------------------------------------------------
# Serial link
# ---------------------------------------------------------------------------
def find_serial_port() -> str:
    from serial.tools import list_ports

    ports = list(list_ports.comports())
    candidates = [p for p in ports if p.vid in KNOWN_USB_SERIAL_VIDS]
    if len(candidates) == 1:
        return candidates[0].device
    names = ", ".join(f"{p.device} ({p.description})" for p in (candidates or ports)) or "none"
    if not candidates:
        raise RuntimeError(f"No CH340/CP210x USB-serial adapter found. Ports seen: {names}")
    raise RuntimeError(f"Several USB-serial adapters found ({names}); set SERIAL_PORT, e.g. SERIAL_PORT=COM5")


class SerialLink:
    """Owns the serial port: reconnects, reads lines, matches acks to waiters."""

    def __init__(self, cfg: Config, on_state: Callable[[dict], None], on_event: Callable[[dict], None],
                 on_connection: Callable[[bool, str], None]):
        self.cfg = cfg
        self.on_state, self.on_event, self.on_connection = on_state, on_event, on_connection
        self._ser = None
        self._port_name = ""
        self._write_lock = threading.Lock()
        self._waiters: dict[str, "queue.Queue[dict]"] = {}
        self._waiters_lock = threading.Lock()
        self._stop = threading.Event()
        self.connected = threading.Event()
        self._thread = threading.Thread(target=self._run, name="serial", daemon=True)

    @property
    def port_name(self) -> str:
        return self._port_name

    def start(self) -> None:
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        self._close()
        self._thread.join(timeout=3)

    def _open(self):
        import serial

        port = self.cfg.serial_port if self.cfg.serial_port.lower() != "auto" else find_serial_port()
        ser = serial.Serial()
        ser.port = port
        ser.baudrate = self.cfg.serial_baud
        ser.timeout = 0.5
        ser.write_timeout = 2
        # Keep DTR/RTS low so opening the port does not reset the NodeMCU.
        ser.dtr = False
        ser.rts = False
        ser.open()
        ser.reset_input_buffer()
        return ser, port

    def _close(self) -> None:
        ser, self._ser = self._ser, None
        if ser is not None:
            try:
                ser.close()
            except Exception:  # noqa: BLE001
                pass
        if self.connected.is_set():
            self.connected.clear()
            self._fail_waiters()
            self.on_connection(False, self._port_name)

    def _run(self) -> None:
        backoff = 1.0
        last_error = ""
        while not self._stop.is_set():
            if self._ser is None:
                try:
                    self._ser, self._port_name = self._open()
                    backoff = 1.0
                    last_error = ""
                    log.info("Serial port %s open at %d baud", self._port_name, self.cfg.serial_baud)
                    self.connected.set()
                    self.on_connection(True, self._port_name)
                except Exception as exc:  # noqa: BLE001
                    msg = str(exc)
                    if "PermissionError" in msg or "Access is denied" in msg:
                        msg += " (close Arduino Serial Monitor / pio device monitor)"
                    if msg != last_error:
                        log.warning("Serial not available: %s", msg)
                        last_error = msg
                    self._stop.wait(backoff)
                    backoff = min(backoff * 2, 10.0)
                    continue
            try:
                raw = self._ser.readline()
            except Exception as exc:  # noqa: BLE001
                if self._stop.is_set():
                    break
                log.warning("Serial read failed: %s", exc)
                self._close()
                continue
            if raw:
                self._dispatch(raw.decode("utf-8", errors="replace"))

    def _dispatch(self, line: str) -> None:
        msg = parse_serial_line(line)
        if msg is None:
            if line.strip():
                log.debug("ignored serial line: %r", line.strip()[:120])
            return
        if msg["type"] == "ack":
            ack = validate_ack(msg)
            if ack is None:
                return
            with self._waiters_lock:
                waiter = self._waiters.get(ack["cmdId"])
            if waiter is not None:
                waiter.put(ack)
            elif not ack["ok"]:
                log.warning("Unsolicited error ack from board: %s", ack)
        elif msg["type"] == "state":
            state = validate_state(msg)
            if state is None:
                log.warning("Discarded malformed state telemetry: %r", line.strip()[:200])
            else:
                self.on_state(state)
        else:
            event = validate_event(msg)
            if event is None:
                log.warning("Discarded malformed event: %r", line.strip()[:200])
            else:
                self.on_event(event)

    def _fail_waiters(self) -> None:
        with self._waiters_lock:
            for cmd_id, waiter in self._waiters.items():
                waiter.put({"cmdId": cmd_id, "ok": False, "error": "serial_disconnected", "duplicate": False})

    def send_and_wait(self, payload: dict) -> dict:
        """Send one command and wait for its ack. Retries reuse the same cmdId, which the firmware
        de-duplicates, so a retry can never execute a command twice."""
        cmd_id = payload["cmdId"]
        line = (json.dumps(payload, separators=(",", ":")) + "\n").encode()
        waiter: "queue.Queue[dict]" = queue.Queue()
        with self._waiters_lock:
            self._waiters[cmd_id] = waiter
        try:
            for attempt in range(self.cfg.ack_retries + 1):
                ser = self._ser
                if ser is None or not self.connected.is_set():
                    return {"cmdId": cmd_id, "ok": False, "error": "serial_disconnected", "duplicate": False}
                try:
                    with self._write_lock:
                        ser.write(line)
                        ser.flush()
                except Exception as exc:  # noqa: BLE001
                    log.warning("Serial write failed: %s", exc)
                    self._close()
                    return {"cmdId": cmd_id, "ok": False, "error": "serial_disconnected", "duplicate": False}
                try:
                    return waiter.get(timeout=self.cfg.ack_timeout_s)
                except queue.Empty:
                    log.warning("No ack for %s (attempt %d)", cmd_id, attempt + 1)
            return {"cmdId": cmd_id, "ok": False, "error": "no_ack", "duplicate": False}
        finally:
            with self._waiters_lock:
                self._waiters.pop(cmd_id, None)


# ---------------------------------------------------------------------------
# Firestore store (thin wrapper so the agent logic can be tested with a fake)
# ---------------------------------------------------------------------------
class FirestoreStore:
    def __init__(self, cfg: Config):
        import firebase_admin
        from firebase_admin import credentials, firestore

        cred = credentials.Certificate(str(cfg.credentials_path))
        app = firebase_admin.initialize_app(cred, {"projectId": cfg.project_id}, name="homeguard-bridge")
        self._fs = firestore
        self.db = firestore.client(app)
        self.home = self.db.collection("homes").document(cfg.home_id)
        self.commands = self.home.collection("commands")
        self.SERVER_TIMESTAMP = firestore.SERVER_TIMESTAMP

    def watch_pending(self, callback: Callable[[str, Optional[dict]], None]):
        from google.cloud.firestore_v1.base_query import FieldFilter

        # Equality-only query: no composite index needed, and it also returns already-expired
        # pending commands so they can be marked "expired" (expiresAt is checked in code).
        def on_snapshot(_docs, changes, _read_time):
            for ch in changes:
                callback(ch.document.id, None if ch.type.name == "REMOVED" else ch.document.to_dict())

        return self.commands.where(filter=FieldFilter("status", "==", "pending")).on_snapshot(on_snapshot)

    def list_by_status(self, status: str) -> list[tuple[str, dict]]:
        from google.cloud.firestore_v1.base_query import FieldFilter

        return [(d.id, d.to_dict()) for d in self.commands.where(filter=FieldFilter("status", "==", status)).stream()]

    def transition(self, doc_id: str, check: Callable[[dict], Optional[dict]]) -> Optional[dict]:
        """Atomically read the command, let `check` return the update (or None to abort)."""
        ref = self.commands.document(doc_id)

        @self._fs.transactional
        def txn_fn(txn):
            snap = ref.get(transaction=txn)
            if not snap.exists:
                return None
            data = snap.to_dict()
            update = check(data)
            if update is None:
                return None
            txn.update(ref, update)
            return data

        return txn_fn(self.db.transaction())

    def write_state(self, fields: dict) -> None:
        self.home.collection("state").document("current").set(fields, merge=True)

    def add_event(self, fields: dict) -> None:
        self.home.collection("events").add(fields)


# ---------------------------------------------------------------------------
# Agent
# ---------------------------------------------------------------------------
class Agent:
    def __init__(self, cfg: Config, store, link_factory=SerialLink):
        self.cfg = cfg
        self.store = store
        self.ts = store.SERVER_TIMESTAMP
        self._stop = threading.Event()
        self._pending: dict[str, dict] = {}
        self._pending_lock = threading.Lock()
        self._queued: set[str] = set()
        self._done: "OrderedDict[str, None]" = OrderedDict()
        self._work: "queue.Queue[Optional[str]]" = queue.Queue()
        self._events: "queue.Queue[Optional[dict]]" = queue.Queue()
        self._board_event_times: deque = deque()
        self._dropped_board_events = 0
        # telemetry
        self._state_lock = threading.Lock()
        self._telemetry: Optional[dict] = None
        self._telemetry_at = 0.0
        self._state_dirty = True
        self._last_written_label = ""
        self._last_state_write = 0.0
        self._watch = None
        self._watch_inactive_since: Optional[float] = None
        self.link = link_factory(cfg, self._on_state, self._on_board_event, self._on_connection)
        self._threads = [
            threading.Thread(target=self._command_worker, name="commands", daemon=True),
            threading.Thread(target=self._event_writer, name="events", daemon=True),
            threading.Thread(target=self._state_writer, name="state", daemon=True),
        ]

    # ----- lifecycle -------------------------------------------------------
    def start(self) -> None:
        for t in self._threads:
            t.start()
        self._recover_stuck_commands()
        self.emit("Laptop agent online", f"Bridge {self.cfg.agent_id} started; waiting for the ESP8266 on USB.",
                  "info")
        self.link.start()
        self._subscribe()

    def run_forever(self) -> None:
        while not self._stop.wait(2.0):
            self._sweep()
            self._check_watch()

    def stop(self) -> None:
        if self._stop.is_set():
            return
        self._stop.set()
        if self._watch is not None:
            try:
                self._watch.unsubscribe()
            except Exception:  # noqa: BLE001
                pass
        self.link.stop()
        self._work.put(None)
        self._threads[2].join(timeout=3)  # state writer done before the final "offline" write
        try:
            self.store.write_state({"connectionLabel": "Laptop agent offline", "agentHeartbeat": self.ts,
                                    "agentId": self.cfg.agent_id, "simulator": False})
            self.store.add_event(self._event_doc("Laptop agent stopped",
                                                 "Cloud control is unavailable until the bridge restarts. "
                                                 "Automatic and armed modes keep running on the board.",
                                                 "warning", "agent"))
        except Exception as exc:  # noqa: BLE001
            log.warning("Could not write shutdown state: %s", exc)
        self._events.put(None)

    # ----- Firestore commands ---------------------------------------------
    def _subscribe(self) -> None:
        self._watch = self.store.watch_pending(self._on_command_change)
        self._watch_inactive_since = None

    def _check_watch(self) -> None:
        active = getattr(self._watch, "is_active", True)
        if active:
            self._watch_inactive_since = None
            return
        now = time.monotonic()
        if self._watch_inactive_since is None:
            self._watch_inactive_since = now
        elif now - self._watch_inactive_since > 30:
            log.warning("Firestore command listener inactive for 30 s; re-subscribing")
            try:
                self._watch.unsubscribe()
            except Exception:  # noqa: BLE001
                pass
            self._subscribe()

    def _on_command_change(self, doc_id: str, data: Optional[dict]) -> None:
        with self._pending_lock:
            if data is None:
                self._pending.pop(doc_id, None)
                return
            self._pending[doc_id] = data
        self._enqueue(doc_id)

    def _enqueue(self, doc_id: str) -> None:
        with self._pending_lock:
            if doc_id in self._queued or doc_id in self._done:
                return
            self._queued.add(doc_id)
        self._work.put(doc_id)

    def _sweep(self) -> None:
        """Retry pending commands (e.g. after the board reconnects) and expire old ones."""
        with self._pending_lock:
            ids = list(self._pending)
        for doc_id in ids:
            self._enqueue(doc_id)

    def _mark_done(self, doc_id: str) -> None:
        with self._pending_lock:
            self._queued.discard(doc_id)
            self._pending.pop(doc_id, None)
            self._done[doc_id] = None
            while len(self._done) > 1000:
                self._done.popitem(last=False)

    def _command_worker(self) -> None:
        while True:
            doc_id = self._work.get()
            if doc_id is None:
                return
            try:
                finished = self._handle_command(doc_id)
            except Exception:  # noqa: BLE001
                log.exception("Command %s failed unexpectedly", doc_id)
                finished = False
            if finished:
                self._mark_done(doc_id)
            else:
                with self._pending_lock:
                    self._queued.discard(doc_id)

    def _handle_command(self, doc_id: str) -> bool:
        """Return True when this command needs no further attention from this agent."""
        with self._pending_lock:
            data = self._pending.get(doc_id)
        if data is None:
            return True
        verdict, detail = classify_command(doc_id, data, utcnow(), self.cfg.command_max_ttl_s)
        if verdict in ("skip", "ignore"):
            return True
        if verdict == "expired":
            self._finalize_pending(doc_id, "expired", "Command expired before the laptop agent could deliver it.")
            return True
        if verdict == "invalid":
            self._finalize_pending(doc_id, "failed", detail)
            return True
        if not self.link.connected.is_set():
            return False  # stay pending; retried by the sweep until it expires

        payload = detail
        claim = {"status": "processing", "claimedBy": self.cfg.agent_id, "claimedAt": self.ts}

        def can_claim(fresh: dict) -> Optional[dict]:
            v, d = classify_command(doc_id, fresh, utcnow(), self.cfg.command_max_ttl_s)
            return claim if v == "ok" and d == payload else None

        if self.store.transition(doc_id, can_claim) is None:
            return True  # changed, expired or claimed elsewhere; the listener will report any new state

        ack = self.link.send_and_wait(payload)
        what = describe_command(payload)
        if ack["ok"]:
            update = {"status": "acknowledged", "ackOk": True, "ackError": "", "ackAt": self.ts,
                      "handledBy": self.cfg.agent_id}
            self._set_status(doc_id, update)
            self.emit(f"{what} confirmed", f"ESP8266 acknowledged: {what}.", "success", command_id=doc_id)
        else:
            code = ack.get("error") or "unknown"
            text = ERROR_TEXT.get(code, f"Board error: {code}")
            update = {"status": "failed", "ackOk": False, "ackError": code, "error": text, "ackAt": self.ts,
                      "handledBy": self.cfg.agent_id}
            self._set_status(doc_id, update)
            self.emit(f"{what} failed", text, "warning", command_id=doc_id)
        return True

    def _set_status(self, doc_id: str, update: dict) -> None:
        def only_if_processing(fresh: dict) -> Optional[dict]:
            return update if fresh.get("status") == "processing" and fresh.get("claimedBy") == self.cfg.agent_id else None

        for attempt in range(3):
            try:
                self.store.transition(doc_id, only_if_processing)
                return
            except Exception as exc:  # noqa: BLE001
                log.warning("Status update for %s failed (attempt %d): %s", doc_id, attempt + 1, exc)
                time.sleep(1 + attempt)

    def _finalize_pending(self, doc_id: str, status: str, reason: str) -> None:
        update = {"status": status, "error": reason, "handledBy": self.cfg.agent_id, "finalizedAt": self.ts}
        done = self.store.transition(doc_id, lambda fresh: update if fresh.get("status") == "pending" else None)
        if done is not None:
            level = "warning"
            title = "Command expired" if status == "expired" else "Command rejected"
            self.emit(title, f"{_safe_describe(done)}: {reason}", level, command_id=doc_id)

    def _recover_stuck_commands(self) -> None:
        """Commands this agent claimed but never finished (crash / power loss) are failed, never re-sent."""
        try:
            stuck = self.store.list_by_status("processing")
        except Exception as exc:  # noqa: BLE001
            log.warning("Could not check for stuck commands: %s", exc)
            return
        for doc_id, data in stuck:
            if data.get("claimedBy") != self.cfg.agent_id:
                continue
            update = {"status": "failed", "ackOk": False, "ackError": "agent_restarted",
                      "error": "Laptop agent restarted before the board acknowledged; check the live state.",
                      "handledBy": self.cfg.agent_id, "finalizedAt": self.ts}
            self.store.transition(doc_id, lambda f, u=update: u if f.get("status") == "processing" else None)
            log.info("Marked stuck command %s as failed", doc_id)

    # ----- serial callbacks -------------------------------------------------
    def _on_connection(self, connected: bool, port: str) -> None:
        if self._stop.is_set():
            return
        with self._state_lock:
            self._state_dirty = True
            if not connected:
                self._telemetry_at = 0.0
        if connected:
            self.emit("ESP8266 connected", f"Board found on {port}.", "success")
            threading.Thread(target=self._configure_board, name="configure", daemon=True).start()
        else:
            self.emit("ESP8266 disconnected", f"Lost USB serial on {port}. Local automation keeps running on the "
                      "board; cloud control pauses until it reconnects.", "warning")

    def _configure_board(self) -> None:
        cfg_cmd = {"cmdId": f"cfg-{uuid.uuid4().hex[:12]}", "type": "set_config",
                   "offDelayMs": self.cfg.auto_off_delay_s * 1000,
                   "alertCooldownMs": self.cfg.armed_alert_cooldown_s * 1000}
        ack = self.link.send_and_wait(cfg_cmd)
        if not ack["ok"]:
            log.warning("Board rejected set_config: %s", ack.get("error"))
        ping = self.link.send_and_wait({"cmdId": f"ping-{uuid.uuid4().hex[:12]}", "type": "ping"})
        if not ping["ok"]:
            log.warning("Board did not answer ping: %s", ping.get("error"))
        self._sweep()

    def _on_state(self, state: dict) -> None:
        with self._state_lock:
            prev = self._telemetry
            changed = prev is None or any(prev[k] != state[k] for k in ("mode", "lights", "motion"))
            self._telemetry = state
            self._telemetry_at = time.monotonic()
            if changed:
                self._state_dirty = True

    def _on_board_event(self, event: dict) -> None:
        now = time.monotonic()
        while self._board_event_times and now - self._board_event_times[0] > 60:
            self._board_event_times.popleft()
        if len(self._board_event_times) >= self.cfg.max_board_events_per_min:
            self._dropped_board_events += 1
            return
        self._board_event_times.append(now)
        if self._dropped_board_events:
            event = dict(event)
            event["detail"] += f" ({self._dropped_board_events} earlier board events were rate-limited.)"
            self._dropped_board_events = 0
        self._events.put(self._event_doc(event["title"], event["detail"], event["level"], "esp8266"))

    # ----- state + events writers -----------------------------------------
    def connection_label(self) -> str:
        if not self.link.connected.is_set():
            return "Laptop agent online · ESP8266 not connected"
        with self._state_lock:
            fresh = self._telemetry_at and time.monotonic() - self._telemetry_at <= self.cfg.telemetry_stale_s
        if not fresh:
            return f"Laptop agent online · ESP8266 not responding ({self.link.port_name})"
        return f"ESP8266 live via {self.link.port_name}"

    def _state_writer(self) -> None:
        while not self._stop.wait(0.25):
            label = self.connection_label()
            now = time.monotonic()
            with self._state_lock:
                dirty = self._state_dirty or label != self._last_written_label
                due = now - self._last_state_write >= self.cfg.heartbeat_s
                if not (dirty or due) or now - self._last_state_write < 1.0:  # Firestore: <= 1 write/s per doc
                    continue
                fields = {"simulator": False, "connectionLabel": label, "agentHeartbeat": self.ts,
                          "agentId": self.cfg.agent_id}
                telemetry = self._telemetry if label.startswith("ESP8266 live") else None
                if telemetry is not None:
                    fields.update(mode=telemetry["mode"], lights=telemetry["lights"], motion=telemetry["motion"],
                                  firmware=telemetry["firmware"], hardwareSeenAt=self.ts,
                                  serialPort=self.link.port_name)
                self._state_dirty = False
            try:
                self.store.write_state(fields)
                self._last_state_write = now
                self._last_written_label = label
            except Exception as exc:  # noqa: BLE001
                log.warning("State write failed: %s", exc)
                with self._state_lock:
                    self._state_dirty = True
                self._stop.wait(5)

    def _event_doc(self, title: str, detail: str, level: str, source: str, command_id: Optional[str] = None) -> dict:
        doc = {"title": title, "detail": detail, "level": level, "at": self.ts, "source": source,
               "agentId": self.cfg.agent_id}
        if command_id:
            doc["commandId"] = command_id
        return doc

    def emit(self, title: str, detail: str, level: str, command_id: Optional[str] = None) -> None:
        log.info("[%s] %s - %s", level, title, detail)
        self._events.put(self._event_doc(title, detail, level, "agent", command_id))

    def _event_writer(self) -> None:
        while True:
            doc = self._events.get()
            if doc is None:
                return
            for attempt in range(3):
                try:
                    self.store.add_event(doc)
                    break
                except Exception as exc:  # noqa: BLE001
                    log.warning("Event write failed (attempt %d): %s", attempt + 1, exc)
                    time.sleep(2 * (attempt + 1))


def _safe_describe(data: dict) -> str:
    ctype = data.get("type")
    if ctype == "set_light" and data.get("lightIndex") in (0, 1) and isinstance(data.get("on"), bool):
        return describe_command({"type": "set_light", "lightIndex": data["lightIndex"], "on": data["on"]})
    if ctype == "set_mode" and data.get("mode") in VALID_MODES:
        return describe_command({"type": "set_mode", "mode": data["mode"]})
    return f"Command {str(ctype)[:30]}"


# ---------------------------------------------------------------------------
# Credentials safety
# ---------------------------------------------------------------------------
def check_credentials(cfg: Config) -> None:
    if cfg.credentials_path is None:
        raise SystemExit("Set HOMEGUARD_FIREBASE_CREDENTIALS to the path of your service-account JSON "
                         "(keep it outside the repo, e.g. %USERPROFILE%\\.homeguard\\homeguard-agent.json).")
    path = cfg.credentials_path.resolve()
    cfg.credentials_path = path
    if not path.is_file():
        raise SystemExit(f"Credentials file not found: {path}")
    ensure_not_committable(path)
    try:
        info = json.loads(path.read_text(encoding="utf-8"))
    except ValueError as exc:
        raise SystemExit(f"Credentials file is not valid JSON: {exc}") from None
    if info.get("type") != "service_account":
        raise SystemExit("Credentials file is not a Firebase/Google service-account key.")
    if info.get("project_id") != cfg.project_id:
        raise SystemExit(f"Credentials are for project {info.get('project_id')!r}, expected {cfg.project_id!r}.")


def ensure_not_committable(path: Path) -> None:
    """Refuse a key file that sits inside a git work tree without being ignored, or that is tracked."""
    try:
        top = subprocess.run(["git", "-C", str(path.parent), "rev-parse", "--show-toplevel"],
                             capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        log.warning("git not available; cannot verify that %s is git-ignored", path)
        return
    if top.returncode != 0:
        return  # not inside a repository
    root = top.stdout.strip()
    tracked = subprocess.run(["git", "-C", root, "ls-files", "--error-unmatch", str(path)],
                             capture_output=True, timeout=10)
    if tracked.returncode == 0:
        raise SystemExit(f"{path} is tracked by git. Remove it from the repo (git rm --cached) and rotate the key.")
    ignored = subprocess.run(["git", "-C", root, "check-ignore", "-q", str(path)], capture_output=True, timeout=10)
    if ignored.returncode != 0:
        raise SystemExit(f"{path} is inside the git repo and not ignored. Move it outside the repo or into secrets/.")


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="HomeGuard USB-serial <-> Firestore bridge")
    parser.add_argument("--env-file", default=str(Path(__file__).with_name(".env")),
                        help="optional .env file with settings (default: bridge/.env)")
    parser.add_argument("--list-ports", action="store_true", help="list serial ports and exit")
    parser.add_argument("-v", "--verbose", action="store_true", help="debug logging")
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.DEBUG if args.verbose else os.environ.get("LOG_LEVEL", "INFO"),
                        format="%(asctime)s %(levelname)-7s %(threadName)-9s %(message)s")
    if args.list_ports:
        from serial.tools import list_ports
        for p in list_ports.comports():
            tag = KNOWN_USB_SERIAL_VIDS.get(p.vid, "")
            print(f"{p.device:10} {tag:7} {p.description}")
        return 0

    env_file = Path(args.env_file)
    if env_file.is_file():
        try:
            from dotenv import load_dotenv
            load_dotenv(env_file, override=False)
        except ImportError:
            log.warning("python-dotenv not installed; ignoring %s", env_file)

    cfg = Config.from_env()
    check_credentials(cfg)
    store = FirestoreStore(cfg)
    agent = Agent(cfg, store)

    def handle_signal(*_):
        raise KeyboardInterrupt

    signal.signal(signal.SIGTERM, handle_signal)
    log.info("HomeGuard bridge %s -> project %s, home %s", cfg.agent_id, cfg.project_id, cfg.home_id)
    agent.start()
    try:
        agent.run_forever()
    except KeyboardInterrupt:
        log.info("Stopping...")
    finally:
        agent.stop()
        time.sleep(1.5)  # let the final event flush
    return 0


if __name__ == "__main__":
    sys.exit(main())
