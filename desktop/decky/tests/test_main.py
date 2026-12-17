import sys, os, unittest
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import main

DEV = "/org/bluez/hci0/dev_AA_BB"


def objects(connected=True, uuid=main.HOST_UUID):
    return {
        DEV: {"org.bluez.Device1": {"Connected": {"type": "b", "data": connected}}},
        DEV + "/service0010/char0020": {"org.bluez.GattCharacteristic1": {"UUID": {"type": "s", "data": uuid}}},
        "/org/bluez/hci0/dev_CC/service0010/char0020": {
            "org.bluez.GattCharacteristic1": {"UUID": {"type": "s", "data": main.HOST_UUID}}},
    }


class FindHostChar(unittest.TestCase):
    def test_connected_device(self):
        self.assertEqual(main.find_host_char(objects()), DEV + "/service0010/char0020")

    def test_disconnected_device_is_ignored(self):
        self.assertIsNone(main.find_host_char(objects(connected=False)))

    def test_other_uuid_is_ignored(self):
        self.assertIsNone(main.find_host_char(objects(uuid="0000")))


class FocusFrame(unittest.TestCase):
    def test_short_name(self):
        self.assertEqual(main.focus_frame("WoW"), b"\x02WoW")

    def test_long_name_cut_on_character_boundary(self):
        frame = main.focus_frame("ñ" * 40)
        self.assertLessEqual(len(frame) - 1, main.FOCUS_MAX)
        frame[1:].decode("utf-8")



if __name__ == "__main__":
    unittest.main()


ACTION = DEV + "/service0010/char0030"


class Actions(unittest.TestCase):
    def test_notification_from_bluetoothctl(self):
        p = main.NotifyParser(ACTION)
        lines = [
            "\x1b[0;93m[CHG]\x1b[0m Attribute " + ACTION + " Value:\n",
            "  01 53 61 66 61 72 69                             .Safari          \n",
            "[VozKey]# \n",
        ]
        got = [v for v in map(p.feed, lines) if v]
        self.assertEqual(got, [b"\x01Safari"])
        self.assertEqual(main.parse_action(got[0]), (main.OPEN_APP, "Safari"))

    def test_other_attribute_is_ignored(self):
        p = main.NotifyParser(ACTION)
        lines = ["[CHG] Attribute /x/char0099 Value:\n", "  01 02\n", "done\n"]
        self.assertEqual([v for v in map(p.feed, lines) if v], [])

    def test_unknown_kind(self):
        self.assertIsNone(main.parse_action(b"\x00x"))
        self.assertIsNone(main.parse_action(b""))

    def test_audio_output_by_description(self):
        sinks = "Sink #1\n\tName: alsa_output.pci.analog\n\tDescription: Altavoces\n" \
                "Sink #2\n\tName: bluez_output.AA_BB.1\n\tDescription: AirPods de Niel\n"
        self.assertEqual(main.action_commands(main.AUDIO_OUTPUT, "airpods", sinks),
                         [["pactl", "set-default-sink", "bluez_output.AA_BB.1"]])
        self.assertEqual(main.action_commands(main.AUDIO_OUTPUT, "HDMI", sinks), [])

    def test_steam_game_by_id(self):
        self.assertEqual(main.action_commands(main.OPEN_APP, "570"), [["steam", "steam://rungameid/570"]])

    def test_volume(self):
        self.assertEqual(main.action_commands(main.SET_VOLUME, "30"),
                         [["pactl", "set-sink-volume", "@DEFAULT_SINK@", "30%"]])
        self.assertEqual(main.action_commands(main.SET_VOLUME, "300"), [])
