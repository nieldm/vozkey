// Push-to-talk from the Mac: turns the Kana LED of the VozKey keyboard on or off.
// The board copies it to status (byte 4, bit 4) and the iPhone starts or stops dictating.
//   swift desktop/mac/ptt.swift on|off|hold   (hold: on until Enter, then off)
import Foundation
import IOKit.hid

let arg = CommandLine.arguments.dropFirst().first ?? "hold"
let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
    kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard,
] as CFDictionary)
IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
let vozkey = devices.filter {
    (IOHIDDeviceGetProperty($0, kIOHIDProductKey as CFString) as? String)?.localizedCaseInsensitiveContains("vozkey") == true
}
guard let device = vozkey.first else {
    let names = devices.compactMap { IOHIDDeviceGetProperty($0, kIOHIDProductKey as CFString) as? String }
    FileHandle.standardError.write("VozKey keyboard not found. Keyboards: \(names)\n".data(using: .utf8)!)
    exit(1)
}

// Opening the device (not seizing it) lets IOKit route the LED write; needs Input Monitoring.
let opened = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
if opened != kIOReturnSuccess {
    FileHandle.standardError.write("Open failed (\(String(opened, radix: 16))). Grant Input Monitoring to the terminal.\n".data(using: .utf8)!)
}

let kana = (IOHIDDeviceCopyMatchingElements(device, [
    kIOHIDElementUsagePageKey: kHIDPage_LEDs,
    kIOHIDElementUsageKey: kHIDUsage_LED_Kana,
] as CFDictionary, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement])?.first
guard let kana else { FileHandle.standardError.write("No Kana LED element\n".data(using: .utf8)!); exit(1) }

func set(_ on: Bool) {
    let value = IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, kana, mach_absolute_time(), on ? 1 : 0)
    let r = IOHIDDeviceSetValue(device, kana, value)
    print(on ? "PTT on" : "PTT off", r == kIOReturnSuccess ? "" : "(error \(String(r, radix: 16)))")
}

switch arg {
case "on": set(true)
case "off": set(false)
default:
    set(true)
    print("Habla. Pulsa Enter para parar.")
    _ = readLine()
    set(false)
}
