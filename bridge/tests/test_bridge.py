"""Bridge tests. Run from the bridge folder:  python -m unittest discover -s tests -v

Unit tests need no hardware. The end-to-end tests run only where the firmware
host simulator (FWSIM env var -> compiled harness) and a POSIX pty are available.
"""
import copy
import os
import sys
import threading
import time
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import homeguard_bridge as hb  # noqa: E402

NOW = datetime(2026, 12, 16, 3, 0, tzinfo=timezone.utc)


def pending(**kw):
    doc = {"status": "pending", "createdBy": "uid-1", "expiresAt": NOW + timedelta(seconds=30)}
    doc.update(kw)
    return doc


class ClassifyTests(unittest.TestCase):
    def c(self, data, doc_id="AbC123xyz", now=NOW):
        return hb.classify_command(doc_id, data, now, 300)

    def test_valid_light(self):
        self.assertEqual(self.c(pending(type="set_light", lightIndex=1, on=True)),
                         ("ok", {"cmdId": "AbC123xyz", "type": "set_light", "lightIndex": 1, "on": True}))

    def test_valid_mode(self):
        self.assertEqual(self.c(pending(type="set_mode", mode="armed"))[1]["mode"], "armed")

    def test_expired_and_missing_expiry(self):
        self.assertEqual(self.c(pending(type="set_mode", mode="armed", expiresAt=NOW))[0], "expired")
        self.assertEqual(self.c(pending(type="set_mode", mode="armed", expiresAt=None))[0], "invalid")
        self.assertEqual(self.c(pending(type="set_mode", mode="armed", expiresAt="2026-12-16"))[0], "invalid")

    def test_long_lived_command_refused(self):
        v = self.c(pending(type="set_mode", mode="armed", expiresAt=NOW + timedelta(days=1)))
        self.assertEqual(v[0], "invalid")

    def test_naive_datetime_treated_as_utc(self):
        naive = (NOW + timedelta(seconds=10)).replace(tzinfo=None)
        self.assertEqual(self.c(pending(type="set_mode", mode="manual", expiresAt=naive))[0], "ok")

    def test_bad_values(self):
        for bad in (dict(lightIndex=2, on=True), dict(lightIndex=True, on=True), dict(lightIndex=0, on=1),
                    dict(lightIndex="0", on=True), dict(lightIndex=0.0, on=True), dict(on=True)):
            self.assertEqual(self.c(pending(type="set_light", **bad))[0], "invalid", bad)
        self.assertEqual(self.c(pending(type="set_mode", mode="party"))[0], "invalid")
        self.assertEqual(self.c(pending(type="reboot"))[0], "invalid")
        self.assertEqual(self.c(pending(type="set_mode", mode="armed", createdBy=""))[0], "invalid")
        self.assertEqual(self.c(pending(type="set_mode", mode="armed"), doc_id="bad id!")[0], "invalid")

    def test_skip_and_ignore(self):
        self.assertEqual(self.c(pending(type="set_mode", mode="armed", status="acknowledged"))[0], "skip")
        self.assertEqual(self.c(pending(type="scan_lan"))[0], "ignore")


class SerialParsingTests(unittest.TestCase):
    def test_parse_lines(self):
        self.assertIsNone(hb.parse_serial_line("ets Jan  8 2013,rst cause:2"))
        self.assertIsNone(hb.parse_serial_line("{broken"))
        self.assertIsNone(hb.parse_serial_line('{"type":"weird"}'))
        self.assertEqual(hb.parse_serial_line('{"type":"ack","cmdId":"a","ok":true}\r\n')["cmdId"], "a")

    def test_state_validation(self):
        good = {"type": "state", "mode": "automatic", "lights": [True, False], "motion": True, "fw": "1.0.0",
                "uptimeMs": 5, "pirReady": True}
        st = hb.validate_state(good)
        self.assertEqual((st["mode"], st["lights"], st["motion"]), ("automatic", [True, False], True))
        self.assertEqual(st["firmware"], {"fw": "1.0.0", "uptimeMs": 5, "pirReady": True})
        for bad in ({"lights": [True]}, {"lights": [1, 0]}, {"mode": "party"}, {"motion": "yes"}):
            msg = dict(good, **bad)
            self.assertIsNone(hb.validate_state(msg), bad)

    def test_event_validation(self):
        ev = hb.validate_event({"title": "T" * 300, "detail": "d", "level": "danger"})
        self.assertEqual(len(ev["title"]), 120)
        self.assertIsNone(hb.validate_event({"title": "x", "detail": "d", "level": "critical"}))
        self.assertIsNone(hb.validate_event({"title": "", "detail": "d", "level": "info"}))


# ---------------------------------------------------------------------------
# Fake Firestore + end-to-end with the firmware simulator over a pty
# ---------------------------------------------------------------------------
class FakeWatch:
    is_active = True

    def unsubscribe(self):
        pass


class FakeStore:
    SERVER_TIMESTAMP = "<server-ts>"

    def __init__(self):
        self.lock = threading.RLock()
        self.commands = {}
        self.states = []
        self.state = {}
        self.events = []
        self.cb = None

    def watch_pending(self, cb):
        self.cb = cb
        with self.lock:
            for k, v in self.commands.items():
                if v["status"] == "pending":
                    cb(k, copy.deepcopy(v))
        return FakeWatch()

    def add_command(self, doc_id, data):
        with self.lock:
            self.commands[doc_id] = data
        if self.cb:
            self.cb(doc_id, copy.deepcopy(data))

    def list_by_status(self, status):
        with self.lock:
            return [(k, copy.deepcopy(v)) for k, v in self.commands.items() if v["status"] == status]

    def transition(self, doc_id, check):
        with self.lock:
            data = self.commands.get(doc_id)
            if data is None:
                return None
            before = copy.deepcopy(data)
            upd = check(copy.deepcopy(data))
            if upd is None:
                return None
            data.update(upd)
            was_pending = before["status"] == "pending"
        if was_pending and data["status"] != "pending" and self.cb:
            self.cb(doc_id, None)
        return before

    def write_state(self, fields):
        with self.lock:
            self.states.append(copy.deepcopy(fields))
            self.state.update(fields)

    def add_event(self, fields):
        with self.lock:
            self.events.append(copy.deepcopy(fields))


def wait_for(pred, timeout=8.0):
    end = time.time() + timeout
    while time.time() < end:
        if pred():
            return True
        time.sleep(0.05)
    return False


FWSIM = os.environ.get("FWSIM")


@unittest.skipUnless(FWSIM and os.name == "posix" and Path(FWSIM or "-").exists(), "set FWSIM to the firmware simulator")
class EndToEndTests(unittest.TestCase):
    def setUp(self):
        import pty
        import subprocess
        import tty

        master, slave = pty.openpty()
        tty.setraw(slave)
        tty.setraw(master)
        self.proc = subprocess.Popen([FWSIM, "rt"], stdin=master, stdout=master, close_fds=True)
        os.close(master)
        self.slave = slave
        self.store = FakeStore()
        cfg = hb.Config(serial_port=os.ttyname(slave), ack_timeout_s=1.0, heartbeat_s=2.0, telemetry_stale_s=8.0,
                        auto_off_delay_s=5, armed_alert_cooldown_s=15, agent_id="test-agent")
        self.agent = hb.Agent(cfg, self.store)
        self.runner = threading.Thread(target=self.agent.run_forever, daemon=True)

    def tearDown(self):
        self.agent.stop()
        self.proc.kill()
        self.proc.wait()
        os.close(self.slave)

    def start(self):
        self.agent.start()
        self.runner.start()
        self.assertTrue(wait_for(lambda: self.store.state.get("connectionLabel", "").startswith("ESP8266 live")),
                        self.store.states[-3:])

    def cmd(self, doc_id, ttl=30, **kw):
        data = {"status": "pending", "createdBy": "uid-1", "createdAt": "x",
                "expiresAt": hb.utcnow() + timedelta(seconds=ttl), **kw}
        self.store.add_command(doc_id, data)

    def status(self, doc_id):
        with self.store.lock:
            return self.store.commands[doc_id]["status"]

    def test_full_flow(self):
        self.start()
        st = self.store.state
        self.assertEqual((st["mode"], st["lights"], st["motion"], st["simulator"]), ("manual", [False, False], False, False))
        self.assertEqual(st["firmware"]["offDelayMs"], 5000)  # set_config pushed on connect

        self.cmd("cmdLight1", type="set_light", lightIndex=0, on=True)
        self.assertTrue(wait_for(lambda: self.status("cmdLight1") == "acknowledged"))
        self.assertTrue(wait_for(lambda: self.store.state.get("lights") == [True, False]))
        self.assertEqual(self.store.commands["cmdLight1"]["claimedBy"], "test-agent")

        self.cmd("cmdArm", type="set_mode", mode="armed")
        self.assertTrue(wait_for(lambda: self.status("cmdArm") == "acknowledged"))
        self.cmd("cmdLight2", type="set_light", lightIndex=1, on=True)
        self.assertTrue(wait_for(lambda: self.status("cmdLight2") == "failed"))
        self.assertEqual(self.store.commands["cmdLight2"]["ackError"], "mode_not_manual")
        self.assertTrue(wait_for(lambda: self.store.state.get("mode") == "armed"))
        self.assertEqual(self.store.state["lights"], [True, False])  # armed keeps lights

        self.cmd("cmdOld", ttl=-5, type="set_mode", mode="manual")
        self.assertTrue(wait_for(lambda: self.status("cmdOld") == "expired"))
        self.cmd("cmdBad", type="set_light", lightIndex=7, on=True)
        self.assertTrue(wait_for(lambda: self.status("cmdBad") == "failed"))
        self.cmd("scan1", type="scan_lan")
        time.sleep(0.5)
        self.assertEqual(self.status("scan1"), "pending")  # left for the LAN scanner

        titles = [e["title"] for e in self.store.events]
        for t in ("Laptop agent online", "ESP8266 connected",
                  "Living room light on confirmed", "Armed mode confirmed", "Bedroom light on failed",
                  "Command expired", "Command rejected"):
            self.assertIn(t, titles)
        self.assertTrue(all(e["level"] in hb.EVENT_LEVELS and e["at"] == "<server-ts>" for e in self.store.events))
        self.assertEqual(self.store.state.get("mode"), "armed")
        self.assertNotIn("lastScan", self.store.state)  # owned by the LAN scanner

    def test_stale_commands_on_startup_and_stuck_recovery(self):
        # Before the agent starts: one expired command, one stuck "processing" from a previous crash.
        self.cmd("oldOne", ttl=-60, type="set_light", lightIndex=0, on=True)
        self.store.commands["stuck1"] = {"status": "processing", "claimedBy": "test-agent", "type": "set_mode",
                                         "mode": "armed", "createdBy": "u", "expiresAt": hb.utcnow()}
        self.start()
        self.assertTrue(wait_for(lambda: self.status("oldOne") == "expired"))
        self.assertEqual(self.store.commands["stuck1"]["status"], "failed")
        self.assertEqual(self.store.state["lights"], [False, False])  # stale command never executed

    def test_pending_waits_for_board_then_expires(self):
        self.proc.kill()
        self.proc.wait()
        self.agent.start()
        self.runner.start()
        self.cmd("noBoard", ttl=3, type="set_mode", mode="armed")
        self.assertTrue(wait_for(lambda: "not" in self.store.state.get("connectionLabel", "")))
        time.sleep(1)
        self.assertEqual(self.status("noBoard"), "pending")
        self.assertTrue(wait_for(lambda: self.status("noBoard") == "expired", timeout=10))

    def test_shutdown_marks_agent_offline(self):
        self.start()
        self.agent.stop()
        self.assertEqual(self.store.state["connectionLabel"], "Laptop agent offline")
        self.assertIn("Laptop agent stopped", [e["title"] for e in self.store.events])


if __name__ == "__main__":
    unittest.main()
