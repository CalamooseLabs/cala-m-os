"""Unit tests, run by `python3 -m unittest` when the package is built."""

import tempfile
import unittest
from pathlib import Path

import camera_monitor as cm


class PowerButton(unittest.TestCase):
    def play(self, *steps):
        """Each step is (time, device, pressed), or (time,) for a tick. What came out, in order."""
        button = cm.PowerButton()
        out = [button.tick(s[0]) if len(s) == 1 else button.feed(s[1], s[2], s[0]) for s in steps]
        return [o for o in out if o]

    def test_press(self):
        self.assertEqual(self.play((0, "a", True), (0.2, "a", False), (0.21,), (0.4,), (5,)), ["press"])

    def test_instant_tap_from_a_driver_without_releases(self):
        self.assertEqual(self.play((0, "a", True), (0, "a", False), (0.1,)), ["press"])

    def test_hold_fires_while_down_and_only_once(self):
        self.assertEqual(self.play((0, "a", True), (0.9,)), [])
        self.assertEqual(self.play((0, "a", True), (1.0,), (2.0,), (3, "a", False), (3.2,)), ["hold"])

    def test_one_push_on_two_devices_is_one_press(self):
        self.assertEqual(
            self.play((0, "a", True), (0, "a", False), (0.02, "b", True), (0.3, "b", False), (0.5,)), ["press"]
        )
        self.assertEqual(self.play((0, "a", True), (0, "a", False), (0.02, "b", True), (1.0,), (2, "b", False)), ["hold"])

    def test_two_presses(self):
        self.assertEqual(
            self.play((0, "a", True), (0.1, "a", False), (0.3,), (0.4, "a", True), (0.5, "a", False), (0.7,)),
            ["press", "press"],
        )

    def test_a_button_that_never_says_it_was_let_go(self):
        # Every push is only a press; the driver releases the last one right before it.
        push = lambda t: ((t, "a", False), (t + 0.001, "a", True), (t + 1.5,))
        self.assertEqual(self.play((0, "a", True), (1.1,), *push(5), *push(9), *push(13)), ["hold"] + ["press"] * 3)
        self.assertEqual(self.play((0, "a", True), (0.3,), *push(0.5), *push(9)), ["press", "press"])

    def test_a_real_release_brings_holding_back(self):
        late = ((0, "a", True), (1.1,), (5, "a", False), (5.001, "a", True), (5.2, "a", False), (5.4,))
        self.assertEqual(self.play(*late, (8, "a", True), (9.1,), (10, "a", False), (10.2,)), ["hold", "press", "hold"])

    def test_unplugged_while_held(self):
        button = cm.PowerButton()
        button.feed("a", True, 0)
        button.forget("a", 0.2)
        self.assertEqual(button.tick(5), "press")
        self.assertIsNone(button.tick(9))


class Reading(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)

    def test_key_bitmap(self):
        self.assertTrue(cm.has_key("10000000000000 0", cm.KEY_POWER))
        self.assertFalse(cm.has_key("10000000000000 0", cm.KEY_VOLUMEUP))
        self.assertFalse(cm.has_key("3", cm.KEY_POWER))

    def test_battery_skips_mains_and_accessories(self):
        def supply(name, **files):
            folder = self.root / "class/power_supply" / name
            folder.mkdir(parents=True)
            for key, value in files.items():
                (folder / key).write_text(value + "\n")

        self.assertIsNone(cm.read_battery(self.root))
        supply("ADP1", type="Mains")
        supply("AMouse", type="Battery", scope="Device", capacity="3", status="Discharging")
        supply("BAT1", type="Battery", capacity="57", status="Not charging")
        self.assertEqual(cm.read_battery(self.root), {"percent": 57, "charging": True})

    def test_network(self):
        table = self.root / "route"
        self.assertFalse(cm.has_network(table))
        table.write_text("Iface\tDestination\nwlan0\t000A0A0A\n")
        self.assertFalse(cm.has_network(table))
        table.write_text("Iface\tDestination\nwlan0\t00000000\n")
        self.assertTrue(cm.has_network(table))


class Hardware:
    """A panel and a speaker that only remember what they were told."""

    def __init__(self):
        self.on, self.level = True, 50

    def set(self, on):
        self.on = on

    def volume(self):
        return self.level

    def change(self, delta):
        self.level += delta


class Monitor(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name)
        self.settings = cm.Settings(
            {"CAMERA_MONITOR_SYS": folder.name, "CAMERA_MONITOR_RUN": folder.name, "CAMERA_MONITOR_STATE": folder.name}
        )
        self.battery = root / "class/power_supply/BAT1"
        self.battery.mkdir(parents=True)
        for name, value in (("type", "Battery"), ("capacity", "80"), ("status", "Discharging")):
            (self.battery / name).write_text(value)
        self.now, self.hardware, self.offs = 100.0, Hardware(), 0
        self.monitor = self.start()

    def start(self):
        def poweroff():
            self.offs += 1

        monitor = cm.Monitor(self.settings, self.hardware, self.hardware, poweroff, lambda: self.now)
        monitor.read_volume()
        return monitor

    def later(self, seconds):
        self.now += seconds
        return self.monitor.tick()

    def test_press_switches_only_the_light(self):
        self.monitor.watch(["a"])
        self.monitor.power("press")
        self.assertFalse(self.hardware.on)
        self.assertEqual(self.monitor.watching, ["a"])
        self.monitor.power("press")
        self.assertTrue(self.hardware.on)

    def test_hold_asks_and_never_turns_off_by_itself(self):
        self.monitor.power("press")
        self.monitor.power("hold")
        self.assertTrue(self.hardware.on)
        self.assertTrue(self.monitor.snapshot()["prompt"])
        self.monitor.power("press")  # "keep it on"
        self.assertFalse(self.monitor.snapshot()["prompt"])
        self.assertTrue(self.hardware.on)
        self.monitor.power("hold")
        self.later(cm.PROMPT_SECONDS + 1)
        self.assertFalse(self.monitor.snapshot()["prompt"])
        self.assertEqual(self.offs, 0)

    def test_fault_sounds_lights_the_screen_and_darkens_it_again(self):
        self.monitor.watch(["a"])
        self.monitor.power("press")
        self.assertFalse(self.later(1))
        self.monitor.beat({"a": "No picture"})
        self.assertTrue(self.later(1))
        self.assertTrue(self.hardware.on)
        self.monitor.beat({})
        self.assertFalse(self.later(1))
        self.assertTrue(self.hardware.on)
        self.monitor.beat({})
        self.later(cm.SCREEN_BACK_OFF)
        self.assertFalse(self.hardware.on)

    def test_silence_lasts_until_something_new(self):
        self.monitor.watch(["a", "b"])
        self.monitor.beat({"a": "No picture"})
        self.assertTrue(self.later(1))
        self.monitor.silence()
        self.assertFalse(self.later(1))
        self.monitor.beat({"a": "No picture", "b": "No sound"})
        self.assertTrue(self.later(1))
        self.monitor.silence()
        self.monitor.beat({"b": "No sound"})
        self.assertFalse(self.later(1))
        self.monitor.beat({"a": "No picture", "b": "No sound"})
        self.assertTrue(self.later(1))

    def test_page_that_stops_reporting(self):
        self.monitor.browser_started()
        self.assertFalse(self.monitor.browser_lost())
        self.now += self.settings.browser_start + 1
        self.assertTrue(self.monitor.browser_lost())  # restarted, but nobody is listening yet
        self.assertFalse(self.monitor.tick())
        self.monitor.beat({})
        self.monitor.watch(["a"])
        self.now += cm.BEAT_LOST + 1
        self.assertTrue(self.monitor.browser_lost())
        self.assertTrue(self.monitor.tick())
        self.monitor.browser_started()
        self.assertFalse(self.monitor.browser_lost())
        self.assertTrue(self.monitor.tick())  # still sounding until the new page reports
        self.monitor.beat({})
        self.assertFalse(self.monitor.tick())

    def test_missing_speaker_needs_two_answers(self):
        self.monitor.watch(["a"])
        self.hardware.level = None
        self.monitor.read_volume()
        self.assertEqual(self.monitor.faults(), {})
        self.monitor.read_volume()
        self.assertIn("speaker", self.monitor.faults())
        self.hardware.level = 40
        self.monitor.read_volume()
        self.assertEqual(self.monitor.faults(), {})

    def test_low_battery(self):
        (self.battery / "capacity").write_text(str(cm.LOW_BATTERY))
        self.assertTrue(self.later(1))
        (self.battery / "status").write_text("Charging")
        self.assertFalse(self.later(1))

    def test_choice_survives_a_crash_and_is_offered_after_a_reboot(self):
        self.monitor.watch(["a", "b"])
        self.assertEqual(self.start().watching, ["a", "b"])
        (self.settings.run_dir / "watching.json").unlink()  # /run is empty after a reboot
        again = self.start()
        self.assertIsNone(again.watching)
        self.assertEqual(again.snapshot()["last"], ["a", "b"])


if __name__ == "__main__":
    unittest.main()
