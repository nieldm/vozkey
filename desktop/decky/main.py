"""VozKey Decky plugin backend.

Writes the board's `host` characteristic (docs/protocol.md) over the Deck's existing
Bluetooth keyboard link, through BlueZ on D-Bus with `busctl`, so it needs no Python packages.
"""
import asyncio
import glob
import re
import subprocess
import json
import os
import select
import threading

try:
    import decky  # provided by Decky Loader at runtime
except ImportError:  # unit tests
    decky = None

HOST_UUID = "3f6b2c1e-8d4a-4b7e-9c21-5e0d7a4f91b3"
# Panel actions from the phone, forwarded by the board: [kind, argument UTF-8].
ACTION_UUID = "c4e8a0b2-5d31-4a7f-8e19-6b2f0d93a7c5"
(OPEN_APP, RUN_COMMAND, VOLUME_UP, VOLUME_DOWN, MUTE, SET_VOLUME, AUDIO_OUTPUT,
 PLAY_PAUSE, NEXT, PREVIOUS, OPEN_URL) = range(1, 12)
PTT, FOCUS = 0x01, 0x02
FOCUS_MAX = 32
# Steam Deck controller input report (hidraw, 64 bytes): 01 00 09 .., buttons as a
# little-endian 64-bit field at bytes 8..15 (layout from Linux hid-steam.c).
DECK_HID_ID = "HID_ID=0003:000028DE:00001205"
BUTTON_NAMES = {
    0: "R2", 1: "L2", 2: "R1", 3: "L1", 4: "Y", 5: "B", 6: "X", 7: "A",
    8: "Arriba", 9: "Derecha", 10: "Izquierda", 11: "Abajo", 12: "View", 13: "Steam",
    14: "Menú", 15: "L5", 16: "R5", 22: "L3", 26: "R3", 41: "L4", 42: "R4", 50: "···",
}
DEFAULT_BUTTON = {"bit": 42, "label": "R4"}
DEFAULT_SETTINGS = {"button": DEFAULT_BUTTON, "enabled": True}


def buttons_of(report):
    """The 64-bit button field of a controller report, or None for other reports."""
    if len(report) < 16 or report[0] != 0x01 or report[2] != 0x09:
        return None
    return int.from_bytes(report[8:16], "little")


def newly_pressed(before, now):
    """Lowest bit pressed in `now` that was not in `before`."""
    fresh = now & ~before
    if not fresh:
        return None
    bit = (fresh & -fresh).bit_length() - 1
    return {"bit": bit, "label": BUTTON_NAMES.get(bit, f"Botón {bit}")}


def controller_path():
    for d in sorted(glob.glob("/sys/class/hidraw/hidraw*")):
        try:
            with open(os.path.join(d, "device/uevent")) as f:
                uevent = f.read()
        except OSError:
            continue
        if DECK_HID_ID in uevent and "input2" in uevent:
            return "/dev/" + os.path.basename(d)
    return None


def log(msg):
    if decky:
        decky.logger.info(msg)


def find_host_char(objects, uuid=HOST_UUID):
    """Path of a VozKey characteristic on a connected device, from GetManagedObjects JSON."""
    connected = {
        path for path, ifaces in objects.items()
        if ifaces.get("org.bluez.Device1", {}).get("Connected", {}).get("data")
    }
    for path, ifaces in objects.items():
        char = ifaces.get("org.bluez.GattCharacteristic1")
        if not char or char.get("UUID", {}).get("data", "").lower() != uuid:
            continue
        if any(path.startswith(dev + "/") for dev in connected):
            return path
    return None


def focus_frame(name):
    data = name.encode("utf-8")
    while len(data) > FOCUS_MAX:  # cut at a character boundary
        name = name[:-1]
        data = name.encode("utf-8")
    return bytes([FOCUS]) + data


ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]|\x01|\x02")
HEX_LINE = re.compile(r"^\s+((?:[0-9a-f]{2} )+)", re.I)


class NotifyParser:
    """Values of one characteristic from `bluetoothctl` output, which prints a notification
    as "[CHG] Attribute <path> Value:" and then hex dump lines of up to 16 bytes."""

    def __init__(self, path):
        self.path = path
        self.value = None

    def feed(self, line):
        """Returns a finished value (bytes) when this line ends one, else None."""
        line = ANSI.sub("", line).rstrip("\n")
        m = HEX_LINE.match(line)
        if self.value is not None and m:
            self.value += bytes.fromhex(m.group(1))
            return None
        done, self.value = self.value, None
        if f"Attribute {self.path} Value:" in line:
            self.value = b""
        return done or None


def parse_action(value):
    if not value or not 1 <= value[0] <= OPEN_URL:
        return None
    return value[0], value[1:].decode("utf-8", "replace").strip()


def sink_named(listing, wanted):
    """Sink name whose name or description contains `wanted`, from `pactl list sinks`."""
    name = None
    for line in listing.splitlines():
        line = line.strip()
        if line.startswith("Name:"):
            name = line.split(":", 1)[1].strip()
        elif line.startswith("Description:") and name:
            desc = line.split(":", 1)[1].strip()
            if wanted.lower() in desc.lower() or wanted.lower() in name.lower():
                return name
    return None


def action_commands(kind, arg, sinks=""):
    """Commands (argv lists, run as the desktop user) for one panel action."""
    if kind == VOLUME_UP:
        return [["pactl", "set-sink-volume", "@DEFAULT_SINK@", "+6%"]]
    if kind == VOLUME_DOWN:
        return [["pactl", "set-sink-volume", "@DEFAULT_SINK@", "-6%"]]
    if kind == MUTE:
        return [["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"]]
    if kind == SET_VOLUME and arg.isdigit() and int(arg) <= 100:
        return [["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{int(arg)}%"]]
    if kind == AUDIO_OUTPUT:
        sink = sink_named(sinks, arg)
        return [["pactl", "set-default-sink", sink]] if sink else []
    if kind in (PLAY_PAUSE, NEXT, PREVIOUS):
        method = {PLAY_PAUSE: "PlayPause", NEXT: "Next", PREVIOUS: "Previous"}[kind]
        return [["sh", "-c",
                 "for p in $(busctl --user list --no-legend | awk '/^org.mpris.MediaPlayer2/ {print $1}'); "
                 f"do busctl --user call $p /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2.Player {method}; done"]]
    if kind == OPEN_APP:
        # A number is a Steam app id; anything else, a program to start.
        return [["steam", f"steam://rungameid/{arg}"]] if arg.isdigit() else [["sh", "-c", arg]]
    if kind == OPEN_URL:
        return [["steam", arg]] if arg.startswith("steam://") else [["xdg-open", arg]]
    if kind == RUN_COMMAND and arg:
        return [["sh", "-c", arg]]
    return []


def as_user(argv):
    """The plugin runs as root; audio, media and Steam live in the desktop user's session."""
    user = getattr(decky, "DECKY_USER", "deck") if decky else "deck"
    uid = 1000
    try:
        import pwd
        uid = pwd.getpwnam(user).pw_uid
    except (ImportError, KeyError):
        pass
    env = [f"XDG_RUNTIME_DIR=/run/user/{uid}", f"DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/{uid}/bus",
           "DISPLAY=:0"]
    return ["runuser", "-u", user, "--", "env", *env, *argv]


async def run(*args):
    proc = await asyncio.create_subprocess_exec(
        *args, stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.PIPE)
    out, err = await proc.communicate()
    if proc.returncode != 0:
        raise RuntimeError(err.decode().strip() or f"{args[0]} failed")
    return out.decode()


class Plugin:
    char = None
    settings = dict(DEFAULT_SETTINGS)
    loop = None
    learner = None  # future resolved with the next pressed button
    stop = None
    notifier = None  # bluetoothctl process subscribed to `action`

    def _watch_buttons(self):
        """Reader thread: edges of the bound button become PTT writes."""
        last, pressed = 0, False
        while not self.stop.is_set():
            path = controller_path()
            if not path:
                self.stop.wait(5)
                continue
            try:
                with open(path, "rb", buffering=0) as dev:
                    while not self.stop.is_set():
                        # Time out so a stop request is seen even with no input.
                        if not select.select([dev], [], [], 0.5)[0]:
                            continue
                        now = buttons_of(dev.read(64))
                        if now is None:
                            continue
                        if self.learner and not self.learner.done():
                            b = newly_pressed(last, now)
                            if b:
                                self.loop.call_soon_threadsafe(self.learner.set_result, b)
                        elif self.settings.get("enabled"):
                            down = bool(now >> self.settings["button"]["bit"] & 1)
                            if down != pressed:
                                pressed = down
                                asyncio.run_coroutine_threadsafe(self.ptt(down), self.loop)
                        last = now
            except OSError as e:
                log(f"controller read failed: {e}")
                self.stop.wait(2)

    def _watch_actions(self):
        """Keeps `bluetoothctl` subscribed to `action` and runs each panel action it reports."""
        while not self.stop.is_set():
            path = None
            try:
                out = subprocess.run(["busctl", "--json=short", "call", "org.bluez", "/",
                                      "org.freedesktop.DBus.ObjectManager", "GetManagedObjects"],
                                     capture_output=True, text=True, timeout=10).stdout
                path = find_host_char(json.loads(out)["data"][0], ACTION_UUID)
            except (OSError, ValueError, KeyError, subprocess.SubprocessError) as e:
                log(f"action lookup failed: {e}")
            if not path:
                self.stop.wait(5)
                continue
            proc = subprocess.Popen(["bluetoothctl"], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, text=True, bufsize=1)
            self.notifier = proc
            proc.stdin.write(f"menu gatt\nselect-attribute {path}\nnotify on\n")
            proc.stdin.flush()
            log(f"listening for actions on {path}")
            parser = NotifyParser(path)
            for line in proc.stdout:
                if self.stop.is_set():
                    break
                value = parser.feed(line)
                action = parse_action(value)
                if action:
                    self._run_action(*action)
            proc.kill()
            self.notifier = None
            self.stop.wait(2)

    def _run_action(self, kind, arg):
        sinks = ""
        if kind == AUDIO_OUTPUT:
            sinks = subprocess.run(as_user(["pactl", "list", "sinks"]), capture_output=True,
                                   text=True).stdout
        cmds = action_commands(kind, arg, sinks)
        log(f"action {kind} {arg!r}: {cmds or 'nothing to do'}")
        for argv in cmds:
            try:
                subprocess.Popen(as_user(argv), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError as e:
                log(f"action failed: {e}")

    def _settings_path(self):
        return os.path.join(decky.DECKY_PLUGIN_SETTINGS_DIR, "settings.json")

    async def _main(self):
        try:
            with open(self._settings_path()) as f:
                self.settings = {**DEFAULT_SETTINGS, **json.load(f)}
        except (OSError, ValueError):
            self.settings = dict(DEFAULT_SETTINGS)
        if "bit" not in self.settings.get("button", {}):
            self.settings["button"] = DEFAULT_BUTTON
        self.loop = asyncio.get_running_loop()
        self.stop = threading.Event()
        threading.Thread(target=self._watch_buttons, daemon=True).start()
        threading.Thread(target=self._watch_actions, daemon=True).start()
        log("VozKey plugin started")

    async def _unload(self):
        self.stop.set()
        if self.notifier:
            self.notifier.kill()
        await self.ptt(False)

    async def learn(self):
        """Waits up to 10 s for a button press and binds it."""
        self.learner = self.loop.create_future()
        try:
            b = await asyncio.wait_for(self.learner, 10)
        except asyncio.TimeoutError:
            return None
        finally:
            self.learner = None
        await self.set_settings({"button": b})
        return b

    async def get_settings(self):
        return self.settings

    async def set_settings(self, settings):
        self.settings = {**self.settings, **settings}
        os.makedirs(os.path.dirname(self._settings_path()), exist_ok=True)
        with open(self._settings_path(), "w") as f:
            json.dump(self.settings, f)
        return self.settings

    async def _resolve(self):
        out = await run("busctl", "--json=short", "call", "org.bluez", "/",
                        "org.freedesktop.DBus.ObjectManager", "GetManagedObjects")
        objects = json.loads(out)["data"][0]
        self.char = find_host_char(objects)
        return self.char

    async def _write(self, frame):
        for attempt in range(2):
            if not self.char and not await self._resolve():
                return {"ok": False, "error": "VozKey no está conectado"}
            try:
                await run("busctl", "call", "org.bluez", self.char, "org.bluez.GattCharacteristic1",
                          "WriteValue", "aya{sv}", str(len(frame)), *map(str, frame),
                          "1", "type", "s", "request")
                return {"ok": True}
            except RuntimeError as e:
                log(f"write failed: {e}")
                self.char = None  # reconnected or moved: resolve again
                if attempt:
                    return {"ok": False, "error": str(e)}
        return {"ok": False, "error": "unreachable"}

    async def status(self):
        try:
            return {"connected": bool(await self._resolve())}
        except Exception as e:  # busctl missing, BlueZ down
            return {"connected": False, "error": str(e)}

    async def ptt(self, on):
        return await self._write(bytes([PTT, 1 if on else 0]))

    async def set_focus(self, name):
        return await self._write(focus_frame(name or ""))
