"""Unit tests, run by `python3 -m unittest` when the package is built."""

import tempfile
import unittest
from pathlib import Path

import camera_monitor as cm


class PowerButton(unittest.TestCase):
    def play(self, *events):
        """Each event is (time, value). When a press came out."""
        button = cm.PowerButton()
        return [t for t, value in events if button.feed(value, t)]

    def test_a_press_counts_when_the_button_goes_down(self):
        self.assertEqual(self.play((0, 1), (0.2, 0), (3, 1), (3.1, 0)), [0, 3])

    def test_instant_tap_from_the_surface_driver(self):
        self.assertEqual(self.play((0, 1), (0, 0), (1, 1), (1, 0)), [0, 1])

    def test_holding_is_one_press(self):
        self.assertEqual(self.play((0, 1), (0.3, 2), (0.4, 2), (2, 2), (2.1, 0)), [0])

    def test_one_push_on_two_devices_is_one_press(self):
        self.assertEqual(self.play((0, 1), (0, 0), (0.02, 1), (0.3, 0)), [0])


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

    def menu(self):
        return self.monitor.snapshot()["menu"]

    def test_press_opens_the_menu_and_a_dark_screen_only_comes_back(self):
        self.monitor.watch(["a"])
        self.monitor.power()
        self.assertTrue(self.menu())
        self.assertTrue(self.hardware.on)
        self.monitor.screen_off()
        self.assertFalse(self.menu())
        self.assertFalse(self.hardware.on)
        self.assertEqual(self.monitor.watching, ["a"])
        self.monitor.power()
        self.assertTrue(self.hardware.on)
        self.assertFalse(self.menu())

    def test_menu_closes_by_itself_or_with_another_press(self):
        self.monitor.power()
        self.later(cm.MENU_SECONDS - 1)
        self.assertTrue(self.menu())
        self.later(2)
        self.assertFalse(self.menu())
        self.monitor.power()
        self.monitor.power()
        self.assertFalse(self.menu())
        self.assertTrue(self.hardware.on)
        self.assertEqual(self.offs, 0)

    def test_alarm_with_the_menu_open(self):
        self.monitor.watch(["a"])
        self.monitor.power()
        self.monitor.beat({"a": "No picture"})
        self.assertTrue(self.later(1))
        self.assertEqual(self.monitor.snapshot()["faults"], {"a": "No picture"})
        self.monitor.screen_off()  # not while something is wrong and nobody silenced it
        self.assertTrue(self.later(1))
        self.assertTrue(self.hardware.on)
        self.monitor.silence()
        self.monitor.screen_off()
        self.assertFalse(self.later(1))
        self.assertFalse(self.hardware.on)

    def test_menu_on_a_screen_that_an_alarm_lit(self):
        self.monitor.watch(["a"])
        self.monitor.screen_off()
        self.monitor.beat({"a": "No picture"})
        self.later(1)
        self.monitor.power()
        self.monitor.beat({})
        self.later(1)
        self.monitor.beat({})
        self.later(cm.SCREEN_BACK_OFF)
        self.assertTrue(self.hardware.on)  # it does not go dark under somebody's finger

    def test_fault_sounds_lights_the_screen_and_darkens_it_again(self):
        self.monitor.watch(["a"])
        self.monitor.screen_off()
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
