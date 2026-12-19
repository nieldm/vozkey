import Foundation
import IOKit
import IOKit.usb
import IOKit.serial
import Observation

/// Whether the board is plugged into this Mac as its USB target (docs/protocol.md, "Destino USB").
/// Watches the IOKit registry for the board's USB device, which needs no permission, unlike
/// opening its keyboard. Lives as long as the app, so its notifications are never torn down.
@Observable
final class USBWatch {
    static let vendor = 0x1209
    static let product = 0x0001

    private(set) var connected = false
    /// The board's client serial port, once macOS has published it.
    private(set) var clientPath: String?
    /// Called after each change, with the board plugged in or not.
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private var port: IONotificationPortRef?
    @ObservationIgnored private var iterators: [io_iterator_t] = []

    init() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .defaultMode)
        for type in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            watch(type, IOServiceMatching(kIOUSBHostDeviceClassName) as NSMutableDictionary, board: true)
            // Serial ports appear a moment after the device: look again when one comes or goes.
            watch(type, IOServiceMatching(kIOSerialBSDServiceValue) as NSMutableDictionary, board: false)
        }
    }

    private func watch(_ type: String, _ matching: NSMutableDictionary, board: Bool) {
        if board {
            matching[kUSBVendorID] = Self.vendor
            matching[kUSBProductID] = Self.product
        }
        var iterator: io_iterator_t = 0
        let me = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            guard let refcon else { return }
            // The port's source runs on the main run loop.
            MainActor.assumeIsolated { Unmanaged<USBWatch>.fromOpaque(refcon).takeUnretainedValue().drain(iterator) }
        }
        guard IOServiceAddMatchingNotification(port, type, matching, callback, me, &iterator) == KERN_SUCCESS else { return }
        iterators.append(iterator)
        drain(iterator) // arms the notification and reports a board already plugged in
    }

    private func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 {
            IOObjectRelease(service)
        }
        connected = Self.present()
        clientPath = connected ? ClientPortFinder.path(vendor: Self.vendor, product: Self.product) : nil
        onChange?()
    }

    private static func present() -> Bool {
        let matching = IOServiceMatching(kIOUSBHostDeviceClassName) as NSMutableDictionary
        matching[kUSBVendorID] = vendor
        matching[kUSBProductID] = product
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        defer { if service != 0 { IOObjectRelease(service) } }
        return service != 0
    }
}
