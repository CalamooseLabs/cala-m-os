"""The tablet half of the camera monitor (modules/camera-monitor).

Runs inside the kiosk compositor and does everything a web page cannot: it reads
the hardware buttons and the battery, switches the panel's light, sets the volume,
sounds the alarm, powers the machine off, and keeps the browser that shows the page
(index.html) alive. The page does the pictures and the sound, and reports here every
two seconds; when those reports stop, the browser is restarted and the alarm sounds.

Standard library only. Everything the machine provides is reached through Settings,
so the tests (test_camera_monitor.py, run when the package is built) use fakes.
"""

import json
import math
import os
import select
import signal
import struct
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.request
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

EV_KEY = 1
KEY_VOLUMEDOWN, KEY_VOLUMEUP, KEY_POWER = 114, 115, 116
INPUT_EVENT = struct.Struct("llHHi")

HOLD_SECONDS = 1.0  # holding the power button this long asks about turning off
SETTLE_SECONDS = 0.08  # one press can arrive on two input devices a moment apart
LATE_RELEASE = 0.02  # let go and pressed again faster than any finger can
PROMPT_SECONDS = 30  # an unanswered question closes itself
VOLUME_STEP = 5
VOLUME_FLOOR = 10  # quiet, never silent: the alarm uses the same speaker
BEAT_LOST = 15  # the page reports every 2 s
LOW_BATTERY = 15
SCREEN_BACK_OFF = 10  # an alarm lit a dark screen: darken it this long after it clears


def log(message):
    print(f"camera-monitor: {message}", file=sys.stderr, flush=True)


class Settings:
    def __init__(self, env=os.environ):
        self.server = env.get("CAMERA_MONITOR_SERVER", "http://127.0.0.1:8460").rstrip("/")
        self.quality = env.get("CAMERA_MONITOR_QUALITY", "medium")
        self.alarm_after = int(env.get("CAMERA_MONITOR_ALARM_AFTER", "20"))
        self.port = int(env.get("CAMERA_MONITOR_PORT", "8470"))
        self.scale = float(env.get("CAMERA_MONITOR_SCALE", "1"))
        # How long the browser has from its start until the page reports. Generous for a
        # tablet; a test in an emulated machine needs minutes.
        self.browser_start = int(env.get("CAMERA_MONITOR_BROWSER_START", "30"))
        self.page = Path(env.get("CAMERA_MONITOR_PAGE", Path(__file__).with_name("index.html")))
        self.state_dir = Path(env.get("CAMERA_MONITOR_STATE", "/var/lib/camera-monitor"))
        self.run_dir = Path(env.get("CAMERA_MONITOR_RUN", "/run/camera-monitor"))
        self.sys = Path(env.get("CAMERA_MONITOR_SYS", "/sys"))
        self.dev_input = Path(env.get("CAMERA_MONITOR_INPUT", "/dev/input"))
        self.route = Path(env.get("CAMERA_MONITOR_ROUTE", "/proc/net/route"))


# ---------- hardware ----------


class PowerButton:
    """Turns raw KEY_POWER transitions into one "press" or one "hold".

    feed() takes transitions from any number of devices, tick() is called often, and
    both return "press", "hold" or None. A press counts once the button has stayed up
    for SETTLE_SECONDS, so the same push seen by two devices stays one push. A hold
    counts while the button is still down; letting go afterwards does nothing.

    If the machine never says that the button was let go, the driver makes up for it
    just before the next press. From then on every push is a press, at once: that keeps
    the screen switch working, and the question is still on the screen's own button.
    The first real release brings holding back.
    """

    def __init__(self):
        self.down = set()
        self.since = None
        self.released = None
        self.released_by = None
        self.held = False
        self.no_release = False

    def feed(self, device, pressed, now):
        if pressed:
            if self.released_by == device and now - self.released < LATE_RELEASE:
                if not self.no_release:
                    log("this power button never says that it was let go; only presses work")
                self.no_release = True
            if self.no_release:
                self.down, self.since = set(), None
                self.released, self.released_by = None, None
                return "press"
            self.down.add(device)
            if self.since is None:
                self.since, self.held = now, False
            self.released, self.released_by = None, None
        else:
            self.down.discard(device)
            if self.no_release or (not self.down and self.since is not None):
                self.released, self.released_by = now, device
        return self.tick(now)

    def forget(self, device, now):
        """The device went away; whatever it was holding down is let go."""
        if device in self.down:
            self.feed(device, False, now)

    def tick(self, now):
        if self.no_release and self.released is not None and now - self.released >= SETTLE_SECONDS:
            self.no_release = False  # nothing was pressed right after it: a real one
            self.released, self.released_by = None, None
        if self.since is None:
            return None
        if self.down and not self.held and now - self.since >= HOLD_SECONDS:
            self.held = True
            return "hold"
        if self.released is not None and now - self.released >= SETTLE_SECONDS:
            held, self.since = self.held, None
            self.released, self.released_by = None, None
            return None if held else "press"
        return None


def has_key(capabilities, code):
    """Whether a sysfs key bitmap (64-bit hex words, highest first) contains `code`."""
    words = capabilities.split()
    index = code // 64
    return index < len(words) and bool(int(words[-1 - index], 16) >> (code % 64) & 1)


class Buttons(threading.Thread):
    """Watches every input device that has a power or a volume key."""

    def __init__(self, settings, on_power, on_volume):
        super().__init__(daemon=True, name="buttons")
        self.settings = settings
        self.on_power, self.on_volume = on_power, on_volume
        self.power = PowerButton()
        self.open = {}

    def scan(self):
        for node in (self.settings.sys / "class/input").glob("event*"):
            if node.name in self.open:
                continue
            try:
                keys = (node / "device/capabilities/key").read_text()
                if any(has_key(keys, k) for k in (KEY_POWER, KEY_VOLUMEUP, KEY_VOLUMEDOWN)):
                    self.open[node.name] = os.open(
                        self.settings.dev_input / node.name, os.O_RDONLY | os.O_NONBLOCK
                    )
                    log(f"watching the buttons on {node.name}")
            except OSError as e:
                log(f"cannot read {node.name}: {e}")

    def run(self):
        next_scan = 0
        while True:
            now = time.monotonic()
            if now >= next_scan:  # drivers load late, and keyboards come and go
                self.scan()
                next_scan = now + 3
            names = {fd: name for name, fd in self.open.items()}
            ready, _, _ = select.select(list(names), [], [], 0.05)
            for fd in ready:
                self.read(names[fd], fd)
            self.act(self.power.tick(time.monotonic()))

    def read(self, name, fd):
        try:
            data = os.read(fd, INPUT_EVENT.size * 64)
        except BlockingIOError:
            return
        except OSError:
            data = b""
        if not data:
            os.close(fd)
            del self.open[name]
            self.power.forget(name, time.monotonic())
            return
        for _, _, kind, code, value in INPUT_EVENT.iter_unpack(data):
            if kind != EV_KEY:
                continue
            if code == KEY_POWER and value in (0, 1):
                self.act(self.power.feed(name, value == 1, time.monotonic()))
            elif code in (KEY_VOLUMEUP, KEY_VOLUMEDOWN) and value in (1, 2):
                self.on_volume(VOLUME_STEP if code == KEY_VOLUMEUP else -VOLUME_STEP)

    def act(self, what):
        if what:
            log(f"power button: {what}")
            self.on_power(what)


class Panel:
    """The light behind the screen.

    Only the light goes off: the compositor, the browser and the sound run on as
    before, and there is no display to bring back when the light returns.
    """

    def __init__(self, sys_root):
        self.root = sys_root / "class/backlight"

    def set(self, on):
        lights = list(self.root.glob("*")) if self.root.is_dir() else []
        done = False
        for light in lights:
            try:
                (light / "bl_power").write_text("0" if on else "4")
                done = True
            except OSError as e:
                log(f"cannot switch {light.name}: {e}")
        if not done:
            log("no panel light to switch; the page only turns black")
        return done


def read_battery(sys_root):
    """{"percent", "charging"}, or None when there is no battery to read."""
    for supply in sorted((sys_root / "class/power_supply").glob("*")):
        try:
            if (supply / "type").read_text().strip() != "Battery":
                continue
            if (supply / "scope").exists() and "Device" in (supply / "scope").read_text():
                continue  # the battery of a mouse or a pen
            return {
                "percent": int((supply / "capacity").read_text()),
                "charging": (supply / "status").read_text().strip() != "Discharging",
            }
        except (OSError, ValueError):
            continue
    return None


def has_network(route_file):
    """Whether there is a default route."""
    try:
        return any(line.split()[1:2] == ["00000000"] for line in route_file.read_text().splitlines()[1:])
    except OSError:
        return False


class Speaker:
    """Volume and the alarm sound, through PipeWire."""

    SINK = "@DEFAULT_AUDIO_SINK@"

    def __init__(self, run_dir):
        self.alarm_file = run_dir / "alarm.wav"
        self.playing = None

    def ask(self, *args):
        try:
            r = subprocess.run(["wpctl", *args], capture_output=True, text=True, timeout=5)
            return r.stdout if r.returncode == 0 else None
        except (OSError, subprocess.TimeoutExpired):
            return None

    def volume(self):
        """Percent, or None when there is no speaker."""
        node = self.ask("inspect", self.SINK)
        level = self.ask("get-volume", self.SINK)
        if not node or not level or "auto_null" in node:
            return None
        try:
            return 0 if "MUTED" in level else round(float(level.split()[1]) * 100)
        except (IndexError, ValueError):
            return None

    def change(self, delta):
        now = self.volume()
        if now is None:
            return
        self.ask("set-mute", self.SINK, "0")
        self.ask("set-volume", self.SINK, f"{max(VOLUME_FLOOR, min(100, now + delta))}%")

    def write_alarm(self):
        rate, frames = 48000, bytearray()
        for frequency, seconds in ((880, 0.18), (0, 0.07), (660, 0.18), (0, 0.07), (880, 0.3), (0, 0.2)):
            count = int(rate * seconds)
            for n in range(count):
                edge = min(1.0, n / 480, (count - n) / 480)  # 10 ms ramps: no clicks
                level = 0.8 * edge * math.sin(2 * math.pi * frequency * n / rate)
                frames += struct.pack("<h", int(32767 * level))
        with wave.open(str(self.alarm_file), "wb") as out:
            out.setnchannels(1)
            out.setsampwidth(2)
            out.setframerate(rate)
            out.writeframes(bytes(frames))

    def alarm(self):
        if self.playing and self.playing.poll() is None:
            return
        try:
            self.playing = subprocess.Popen(
                ["pw-play", str(self.alarm_file)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
            )
        except OSError as e:
            log(f"cannot play the alarm: {e}")


# ---------- the monitor ----------


class Monitor:
    """What is being watched, what is wrong, and what the screen should show."""

    def __init__(self, settings, panel, speaker, poweroff, clock=time.monotonic):
        self.settings, self.panel, self.speaker = settings, panel, speaker
        self.poweroff, self.clock = poweroff, clock
        self.changed = threading.Condition(threading.RLock())
        self.version = 0
        self.screen = True
        self.prompt_until = None
        self.watching = self.load(settings.run_dir / "watching.json")
        self.battery = None
        self.volume = None
        self.page_faults = {}
        self.beat_deadline = None
        self.page_lost = False
        self.volume_misses = 0
        self.silenced = set()
        self.dark_before_alarm = False
        self.clear_since = None

    # -- files: what is watched now outlives a crash but not a reboot, and the last
    #    choice is kept so that the checklist comes up ticked.

    def load(self, path):
        try:
            ids = json.loads(path.read_text())
            return [i for i in ids if isinstance(i, str)] or None
        except (OSError, ValueError, TypeError):
            return None

    def save(self, path, ids):
        try:
            if ids is None:
                path.unlink(missing_ok=True)
            else:
                partial = path.with_suffix(".new")
                partial.write_text(json.dumps(ids))
                partial.replace(path)
        except OSError as e:
            log(f"cannot save {path}: {e}")

    # -- state

    def touch(self):
        self.version += 1
        self.changed.notify_all()

    def snapshot(self):
        with self.changed:
            return {
                "server": self.settings.server,
                "quality": self.settings.quality,
                "alarmAfter": self.settings.alarm_after,
                "scale": self.settings.scale,
                "screen": self.screen,
                "prompt": self.prompt_until is not None,
                "watching": self.watching,
                "last": self.load(self.settings.state_dir / "last.json") or [],
                "battery": self.battery,
                "volume": self.volume,
                "faults": self.faults(),
                "silenced": bool(self.faults()) and set(self.faults()) <= self.silenced,
            }

    def faults(self):
        """Everything wrong right now, as {key: what the screen says}."""
        found = {}
        if self.battery and not self.battery["charging"] and self.battery["percent"] <= LOW_BATTERY:
            found["battery"] = f"Battery at {self.battery['percent']}%. Plug in the charger."
        if self.watching:
            found.update(self.page_faults)
            if self.volume is None and self.volume_misses > 1:
                found["speaker"] = "This tablet has no working speaker, so you can't hear the cameras."
            if self.page_lost:
                found["viewer"] = "The camera view stopped. Restarting it."
        return found

    def set_screen(self, on):
        with self.changed:
            self.screen = on
            self.panel.set(on)
            self.touch()

    # -- what people do

    def power(self, what):
        with self.changed:
            if what == "hold":
                self.dark_before_alarm = False
                self.ask_poweroff(True)
            elif self.prompt_until is not None:
                self.ask_poweroff(False)
            else:
                self.dark_before_alarm = False
                self.set_screen(not self.screen)

    def ask_poweroff(self, asking):
        with self.changed:
            self.prompt_until = self.clock() + PROMPT_SECONDS if asking else None
            if asking and not self.screen:
                self.set_screen(True)
            self.touch()

    def change_volume(self, delta):
        self.speaker.change(delta)
        self.read_volume()

    def read_volume(self):
        volume = self.speaker.volume()
        with self.changed:
            self.volume_misses = 0 if volume is not None else self.volume_misses + 1
            if volume is None and self.volume_misses == 1:
                return  # one slow answer is not a missing speaker
            if volume != self.volume or self.volume_misses == 2:
                self.volume = volume
                self.touch()

    def watch(self, ids):
        """Start watching `ids`, or go back to the checklist with None."""
        with self.changed:
            self.watching = ids or None
            self.page_faults, self.silenced = {}, set()
            self.save(self.settings.run_dir / "watching.json", self.watching)
            if ids:
                self.save(self.settings.state_dir / "last.json", ids)
            self.touch()

    def silence(self):
        with self.changed:
            self.silenced = set(self.faults())
            self.touch()

    # -- what the page and the browser report

    def beat(self, faults):
        with self.changed:
            self.beat_deadline = self.clock() + BEAT_LOST
            self.page_lost = False
            if faults != self.page_faults:
                for key in faults.keys() - self.page_faults.keys():
                    log(f"fault: {faults[key]}")
                self.page_faults = faults
                self.touch()

    def browser_started(self):
        with self.changed:
            self.beat_deadline = self.clock() + self.settings.browser_start

    def browser_lost(self):
        """The page stopped reporting, or never started to: it has to be loaded afresh."""
        with self.changed:
            if self.clock() <= (self.beat_deadline or math.inf):
                return False
            self.page_lost = True  # until it reports again
            self.touch()
            return True

    # -- once a second

    def tick(self):
        battery = read_battery(self.settings.sys)
        with self.changed:
            if battery != self.battery:
                self.battery = battery
                self.touch()
            now = self.clock()
            if self.prompt_until is not None and now > self.prompt_until:
                self.ask_poweroff(False)
            faults = set(self.faults())
            self.silenced &= faults  # a fault that comes back is heard again
            if faults - self.silenced:
                self.clear_since = None
                if not self.screen:
                    self.dark_before_alarm = True
                    self.set_screen(True)
                return True
            if not faults and self.dark_before_alarm:
                self.clear_since = self.clear_since or now
                if now - self.clear_since >= SCREEN_BACK_OFF:
                    self.dark_before_alarm, self.clear_since = False, None
                    self.set_screen(False)
            return False


# ---------- the page's side door (loopback only) ----------


def fetch_cameras(settings):
    """(status, body) for the checklist: the camera list, or why there is none."""
    if not has_network(settings.route):
        return 503, {"error": "network"}
    try:
        with urllib.request.urlopen(settings.server + "/api/cameras", timeout=6) as r:
            return 200, {"cameras": json.load(r)["cameras"]}
    except urllib.error.HTTPError:
        return 502, {"error": "console"}  # the wall answers, the UniFi console does not
    except (OSError, ValueError, KeyError):
        return 502, {"error": "server"}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    monitor = None

    def log_message(self, *_):
        pass

    def reply(self, status, body, kind="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(status)
        self.send_header("content-type", kind)
        self.send_header("content-length", str(len(data)))
        self.send_header("cache-control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def local(self):
        return self.headers.get("host") == f"127.0.0.1:{self.server.server_address[1]}"

    def do_GET(self):
        m = self.monitor
        if not self.local():
            return self.reply(403, {})
        if self.path == "/":
            return self.reply(200, m.settings.page.read_bytes(), "text/html; charset=utf-8")
        if self.path == "/api/cameras":
            return self.reply(*fetch_cameras(m.settings))
        if self.path == "/api/events":
            return self.events()
        return self.reply(404, {})

    def events(self):
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("cache-control", "no-store")
        self.send_header("connection", "close")
        self.end_headers()
        self.close_connection = True
        m, seen = self.monitor, None
        try:
            while True:
                with m.changed:
                    if m.version == seen:
                        m.changed.wait(10)
                    seen, state = m.version, m.snapshot()
                self.wfile.write(b"data: " + json.dumps(state).encode() + b"\n\n")
                self.wfile.flush()
        except OSError:
            pass

    def do_POST(self):
        m = self.monitor
        # A header no other site can send here without this server's consent.
        if not self.local() or self.headers.get("x-camera-monitor") != "1":
            return self.reply(403, {})
        try:
            body = json.loads(self.rfile.read(min(int(self.headers.get("content-length", 0)), 65536)) or b"{}")
            if self.path == "/api/beat":
                m.beat({str(k): str(v) for k, v in body["faults"].items()})
            elif self.path == "/api/watch":
                m.watch([str(i) for i in body["ids"]] if body["ids"] else None)
            elif self.path == "/api/volume":
                m.change_volume(VOLUME_STEP * (1 if body["up"] else -1))
            elif self.path == "/api/prompt":
                m.ask_poweroff(bool(body["open"]))
            elif self.path == "/api/screen-off":
                m.ask_poweroff(False)
                m.set_screen(False)
            elif self.path == "/api/silence":
                m.silence()
            elif self.path == "/api/poweroff":
                log("turning off")
                m.poweroff()
            else:
                return self.reply(404, {})
        except (KeyError, TypeError, ValueError, AttributeError):
            return self.reply(400, {})
        return self.reply(200, {})


# ---------- running it ----------


def browser_command(settings):
    return [
        "chromium",
        "--kiosk",
        f"--app=http://127.0.0.1:{settings.port}/",
        "--ozone-platform=wayland",
        f"--user-data-dir={settings.run_dir / 'browser'}",
        "--autoplay-policy=no-user-gesture-required",
        "--no-first-run",
        "--noerrdialogs",
        "--disable-infobars",
        "--disable-pinch",
        "--overscroll-history-navigation=0",
        "--password-store=basic",
        "--disable-session-crashed-bubble",
        "--disable-features=Translate,MediaRouter",
        "--force-dark-mode",  # no white flash in a dark room while the page loads
        # Nothing here needs the Internet.
        "--check-for-update-interval=31536000",
        "--disable-background-networking",
        "--disable-component-update",
        "--disable-sync",
        # The screen may be dark for hours; the page must never be treated as idle.
        "--disable-background-timer-throttling",
        "--disable-backgrounding-occluded-windows",
        "--disable-renderer-backgrounding",
        *os.environ.get("CAMERA_MONITOR_BROWSER_ARGS", "").split(),
    ]


def keep_browser(settings, monitor):
    """Run the browser, and run it again whenever it exits or stops reporting.

    Returns once the compositor that started this program is gone: greetd is bringing up
    a new session then, with a new one of these.
    """
    compositor = os.getppid()
    while os.getppid() == compositor:
        monitor.browser_started()
        browser = subprocess.Popen(browser_command(settings), start_new_session=True)
        log("browser started")
        while browser.poll() is None and os.getppid() == compositor:
            time.sleep(1)
            if monitor.browser_lost():
                log("the page stopped reporting; restarting the browser")
                break
        try:
            os.killpg(browser.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        browser.wait()
        time.sleep(1)
    log("the compositor is gone")


def listen(port):
    for _ in range(20):  # the session before this one may still be letting go of the port
        try:
            return ThreadingHTTPServer(("127.0.0.1", port), Handler)
        except OSError:
            time.sleep(0.5)
    sys.exit(f"camera-monitor: port {port} is taken")


def main():
    settings = Settings()
    speaker = Speaker(settings.run_dir)
    speaker.write_alarm()
    panel = Panel(settings.sys)
    panel.set(True)
    monitor = Monitor(settings, panel, speaker, lambda: subprocess.Popen(["systemctl", "poweroff"]))
    Handler.monitor = monitor

    def ticking():
        n = 0
        while True:
            try:
                if monitor.tick() and n % 2 == 0:
                    speaker.alarm()
            except Exception as e:  # the alarm must outlive any surprise
                log(f"unexpected: {e!r}")
            n += 1
            time.sleep(1)

    def listening():
        while True:
            monitor.read_volume()
            time.sleep(5)

    server = listen(settings.port)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, daemon=True).start()
    threading.Thread(target=ticking, daemon=True, name="ticking").start()
    threading.Thread(target=listening, daemon=True, name="volume").start()
    Buttons(settings, monitor.power, monitor.change_volume).start()
    keep_browser(settings, monitor)


if __name__ == "__main__":
    main()
