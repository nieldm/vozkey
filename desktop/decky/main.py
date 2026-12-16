"""VozKey Decky plugin backend.

Writes the board's `host` characteristic (docs/protocol.md) over the Deck's existing
Bluetooth keyboard link, through BlueZ on D-Bus with `busctl`, so it needs no Python packages.
"""
import asyncio
import json
import os

try:
    import decky  # provided by Decky Loader at runtime
except ImportError:  # unit tests
    decky = None

HOST_UUID = "3f6b2c1e-8d4a-4b7e-9c21-5e0d7a4f91b3"
PTT, FOCUS = 0x01, 0x02
FOCUS_MAX = 32
DEFAULT_SETTINGS = {"button": {"word": "upper", "bit": 10, "label": "R4"}, "enabled": True}


def log(msg):
    if decky:
        decky.logger.info(msg)


def find_host_char(objects):
    """Path of the `host` characteristic on a connected device, from GetManagedObjects JSON."""
    connected = {
        path for path, ifaces in objects.items()
        if ifaces.get("org.bluez.Device1", {}).get("Connected", {}).get("data")
    }
    for path, ifaces in objects.items():
        char = ifaces.get("org.bluez.GattCharacteristic1")
        if not char or char.get("UUID", {}).get("data", "").lower() != HOST_UUID:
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

    def _settings_path(self):
        return os.path.join(decky.DECKY_PLUGIN_SETTINGS_DIR, "settings.json")

    async def _main(self):
        try:
            with open(self._settings_path()) as f:
                self.settings = {**DEFAULT_SETTINGS, **json.load(f)}
        except (OSError, ValueError):
            self.settings = dict(DEFAULT_SETTINGS)
        log("VozKey plugin started")

    async def _unload(self):
        await self.ptt(False)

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
