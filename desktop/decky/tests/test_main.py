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
