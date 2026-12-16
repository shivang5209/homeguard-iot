"""Behavioural tests for HomeGuardFirmware.ino, run on the host harness (fwsim)."""
import json
import subprocess
import unittest
from pathlib import Path

SIM = Path(__file__).with_name("fwsim")


def run(script):
    out = subprocess.run([str(SIM), "script"], input="\n".join(script) + "\n",
                         capture_output=True, text=True, timeout=20).stdout
    msgs = []
    for line in out.splitlines():
        line = line.strip()
        if line.startswith("{"):
            msgs.append(json.loads(line))
        elif line.startswith("#"):
            msgs.append({"type": "#", "raw": line})
    return msgs


def acks(msgs):
    return {m["cmdId"]: m for m in msgs if m["type"] == "ack"}


def events(msgs, title=None):
    return [m for m in msgs if m["type"] == "event" and (title is None or m["title"] == title)]


def last_state(msgs):
    return [m for m in msgs if m["type"] == "state"][-1]


def cmd(cid, type_, **kw):
    return json.dumps({"cmdId": cid, "type": type_, **kw})


class FirmwareTests(unittest.TestCase):
    def test_boot_messages(self):
        m = run([])
        self.assertEqual(events(m)[0]["title"], "HomeGuard board started")
        s = last_state(m)
        self.assertEqual((s["mode"], s["lights"], s["motion"]), ("manual", [False, False], False))

    def test_manual_set_light_and_gpio(self):
        m = run([cmd("a1", "set_light", lightIndex=0, on=True), cmd("a2", "set_light", lightIndex=1, on=True),
                 cmd("a3", "set_light", lightIndex=0, on=False), "@leds"])
        a = acks(m)
        self.assertTrue(all(a[k]["ok"] for k in ("a1", "a2", "a3")))
        self.assertEqual(a["a1"]["error"], "")
        self.assertEqual(last_state(m)["lights"], [False, True])
        self.assertIn("#leds 0 1", [x.get("raw") for x in m])

    def test_validation_errors(self):
        m = run([cmd("b1", "set_light", lightIndex=2, on=True), cmd("b2", "set_light", lightIndex=True, on=True),
                 cmd("b3", "set_light", lightIndex=0, on=1), cmd("b4", "set_mode", mode="party"),
                 cmd("b5", "reboot"), "not json", json.dumps({"type": "ping"}),
                 cmd("bad id!", "ping"), cmd("x" * 41, "ping"), "{" + "\"p\":1," * 60 + "\"q\":1}"])
        a = acks(m)
        self.assertEqual(a["b1"]["error"], "bad_light_index")
        self.assertEqual(a["b2"]["error"], "bad_light_index")
        self.assertEqual(a["b3"]["error"], "bad_on_value")
        self.assertEqual(a["b4"]["error"], "bad_mode")
        self.assertEqual(a["b5"]["error"], "unknown_type")
        errs = [x["error"] for x in m if x["type"] == "ack" and x["cmdId"] == ""]
        self.assertEqual(errs, ["invalid_json", "bad_cmd_id", "bad_cmd_id", "bad_cmd_id", "line_too_long"])

    def test_set_light_rejected_outside_manual(self):
        m = run([cmd("c1", "set_mode", mode="armed"), cmd("c2", "set_light", lightIndex=0, on=True),
                 cmd("c3", "set_mode", mode="automatic"), cmd("c4", "set_light", lightIndex=1, on=True)])
        a = acks(m)
        self.assertTrue(a["c1"]["ok"] and a["c3"]["ok"])
        self.assertEqual((a["c2"]["ok"], a["c2"]["error"]), (False, "mode_not_manual"))
        self.assertEqual(a["c4"]["error"], "mode_not_manual")
        self.assertEqual(last_state(m)["lights"], [False, False])

    def test_duplicate_cmd_not_replayed(self):
        m = run([cmd("d1", "set_light", lightIndex=0, on=True),
                 cmd("d2", "set_light", lightIndex=0, on=False),
                 cmd("d1", "set_light", lightIndex=0, on=True)])  # stale replay of d1
        dup = [x for x in m if x["type"] == "ack" and x["cmdId"] == "d1"]
        self.assertEqual(len(dup), 2)
        self.assertTrue(dup[1].get("duplicate"))
        self.assertEqual(last_state(m)["lights"], [False, False])  # d2 result kept

    def test_duplicate_failed_cmd_returns_same_error(self):
        m = run([cmd("e1", "set_mode", mode="armed"), cmd("e2", "set_light", lightIndex=0, on=True),
                 cmd("e3", "set_mode", mode="manual"), cmd("e2", "set_light", lightIndex=0, on=True)])
        e2 = [x for x in m if x["type"] == "ack" and x["cmdId"] == "e2"]
        self.assertEqual([x["error"] for x in e2], ["mode_not_manual", "mode_not_manual"])
        self.assertEqual(last_state(m)["lights"], [False, False])

    def test_pir_ignored_during_warmup(self):
        m = run([cmd("f1", "set_mode", mode="armed"), "@pir 1", "@t 20000"])
        self.assertEqual(events(m, "Motion while armed"), [])
        self.assertFalse(last_state(m)["motion"])

    def test_automatic_mode_on_and_off_delay(self):
        m = run([cmd("g1", "set_mode", mode="automatic"), "@t 31000",
                 "@pir 1", "@t 31200", "@leds",
                 "@pir 0", "@t 50000", "@leds",                # 18.8 s after motion stopped: still on
                 "@t 61300", "@leds"])                         # > 30 s: off
        self.assertEqual(len(events(m, "Motion sensor ready")), 1)
        self.assertEqual(len(events(m, "Motion detected")), 1)
        leds = [x["raw"] for x in m if x.get("raw", "").startswith("#leds")]
        self.assertEqual(leds, ["#leds 1 1", "#leds 1 1", "#leds 0 0"])
        self.assertEqual(len(events(m, "Lights off")), 1)

    def test_automatic_retrigger_extends_timer(self):
        m = run([cmd("h1", "set_mode", mode="automatic"), "@t 31000",
                 "@pir 1", "@t 31200", "@pir 0", "@t 55000",
                 "@pir 1", "@t 55200", "@pir 0", "@t 80000", "@leds",   # 24.8 s after 2nd motion: on
                 "@t 85400", "@leds"])
        leds = [x["raw"] for x in m if x.get("raw", "").startswith("#leds")]
        self.assertEqual(leds, ["#leds 1 1", "#leds 0 0"])
        self.assertEqual(len(events(m, "Motion detected")), 1)  # no spam on re-trigger while on

    def test_pir_debounce_filters_glitch(self):
        m = run([cmd("i1", "set_mode", mode="automatic"), "@t 31000",
                 "@pir 1", "@t 31050", "@pir 0", "@t 32000", "@leds"])
        self.assertEqual(events(m, "Motion detected"), [])
        self.assertIn("#leds 0 0", [x.get("raw") for x in m])

    def test_armed_alert_cooldown(self):
        script = [cmd("j1", "set_mode", mode="armed"), "@t 31000"]
        t = 31000
        for _ in range(4):           # 4 triggers 3 s apart: within 15 s cooldown
            script += ["@pir 1", f"@t {t + 200}", "@pir 0", f"@t {t + 3000}"]
            t += 3000
        script += [f"@t {t + 16000}", "@pir 1", f"@t {t + 16200}"]
        m = run(script)
        alerts = events(m, "Motion while armed")
        self.assertEqual(len(alerts), 2)
        self.assertEqual(alerts[0]["level"], "danger")
        self.assertIn("3 more triggers", alerts[1]["detail"])
        self.assertEqual(last_state(m)["lights"], [False, False])

    def test_mode_change_keeps_lights(self):
        m = run([cmd("k1", "set_light", lightIndex=1, on=True), cmd("k2", "set_mode", mode="armed")])
        self.assertEqual(last_state(m)["lights"], [False, True])

    def test_entering_automatic_with_lights_on_starts_off_timer(self):
        m = run(["@t 31000", cmd("l1", "set_light", lightIndex=0, on=True),
                 cmd("l2", "set_mode", mode="automatic"), "@t 60000", "@leds", "@t 61200", "@leds"])
        leds = [x["raw"] for x in m if x.get("raw", "").startswith("#leds")]
        self.assertEqual(leds, ["#leds 1 0", "#leds 0 0"])

    def test_set_config_and_persistence(self):
        m = run([cmd("m1", "set_config", offDelayMs=5000, alertCooldownMs=20000),
                 cmd("m2", "set_config", offDelayMs=10),
                 cmd("m3", "set_config"),
                 cmd("m4", "set_mode", mode="automatic"),
                 "@reboot", "@commits"])
        a = acks(m)
        self.assertTrue(a["m1"]["ok"])
        self.assertEqual(a["m2"]["error"], "bad_off_delay")
        self.assertEqual(a["m3"]["error"], "empty_config")
        s = last_state(m)
        self.assertEqual((s["mode"], s["offDelayMs"], s["alertCooldownMs"]), ("automatic", 5000, 20000))
        self.assertIn("#commits 2", [x.get("raw") for x in m])

    def test_no_flash_write_when_unchanged(self):
        m = run([cmd("n1", "set_mode", mode="manual"), cmd("n2", "set_mode", mode="manual"), "@commits"])
        self.assertIn("#commits 0", [x.get("raw") for x in m])

    def test_heartbeat(self):
        m = run(["@t 20000"])
        self.assertGreaterEqual(len([x for x in m if x["type"] == "state"]), 4)

    def test_dedupe_cache_evicts_after_16(self):
        script = [cmd("o0", "set_light", lightIndex=0, on=True)]
        script += [cmd(f"p{i}", "ping") for i in range(16)]
        script += [cmd("o0", "set_light", lightIndex=0, on=True)]
        o0 = [x for x in run(script) if x["type"] == "ack" and x["cmdId"] == "o0"]
        self.assertFalse(o0[1].get("duplicate", False))  # evicted: bridge-side expiry is the real guard


if __name__ == "__main__":
    unittest.main()
