import Darwin
import Foundation
import IOKit
import IOKit.serial
import Observation

/// The Mac's side of the board's client serial port (docs/protocol.md, "Canal del cliente por
/// USB"): the same `host` and `action` messages as over Bluetooth, framed for a byte stream.
@Observable
final class USBClient {
    private(set) var ready = false
    private(set) var lastError: String?
    /// Called for each panel action the board forwards.
    @ObservationIgnored var onAction: ((HostAction) -> Void)?
    /// Called once the port is open, so the model can send its state.
    @ObservationIgnored var onReady: (() -> Void)?

    @ObservationIgnored private var fd: Int32 = -1
    @ObservationIgnored private var path: String?
    @ObservationIgnored private var reader: DispatchSourceRead?
    @ObservationIgnored private var writer: DispatchSourceWrite?
    @ObservationIgnored private var pending = Data()
    @ObservationIgnored private var rx = ClientFrame.Reader()
    @ObservationIgnored private var focus = ""

    /// Opens the port at `path`, or closes it when nil (the board was unplugged).
    func use(_ newPath: String?) {
        guard newPath != path else { return }
        close()
        path = newPath
        guard let newPath else { return }
        let fd = Darwin.open(newPath, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            lastError = "No se pudo abrir \(newPath): \(String(cString: strerror(errno)))"
            return
        }
        var t = termios()
        tcgetattr(fd, &t)
        cfmakeraw(&t)
        tcsetattr(fd, TCSANOW, &t)
        self.fd = fd
        let reader = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        reader.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read() } }
        reader.resume()
        self.reader = reader
        lastError = nil
        ready = true
        onReady?()
        if !focus.isEmpty { write(HostFrame.focus(focus)) }
    }

    func setPTT(_ on: Bool) { write(HostFrame.ptt(on)) }

    func setFocus(_ app: String) {
        focus = app
        write(HostFrame.focus(app))
    }

    func send(message: Data) {
        for frame in DataFrames.frames(message) { write(frame) }
    }

    private func write(_ message: Data) {
        guard ready else { return }
        pending += ClientFrame.encode(message)
        flush()
    }

    private func flush() {
        while !pending.isEmpty {
            let n = pending.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if n > 0 {
                pending.removeFirst(n)
            } else if n < 0, errno == EAGAIN {
                waitForRoom()
                return
            } else {
                fail()
                return
            }
        }
    }

    /// The board is busy (its queue to the phone is full): write the rest when it takes more.
    private func waitForRoom() {
        guard writer == nil else { return }
        let writer = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: .main)
        writer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.writer?.cancel()
                self?.writer = nil
                self?.flush()
            }
        }
        writer.resume()
        self.writer = writer
    }

    private func read() {
        var buf = [UInt8](repeating: 0, count: 512)
        let n = Darwin.read(fd, &buf, buf.count)
        guard n > 0 else {
            if n == 0 || errno != EAGAIN { fail() }
            return
        }
        for byte in buf[..<n] {
            if let payload = rx.feed(byte), let action = HostAction(payload) { onAction?(action) }
        }
    }

    private func fail() {
        lastError = "Se perdió el puerto USB del cliente"
        close()
    }

    private func close() {
        reader?.cancel()
        writer?.cancel()
        reader = nil
        writer = nil
        if fd >= 0 { Darwin.close(fd) }
        fd = -1
        pending = Data()
        rx = ClientFrame.Reader()
        ready = false
        path = nil
    }
}

/// Frames on the client serial port: a sync byte, the payload length and the payload.
enum ClientFrame {
    static let sync: UInt8 = 0x56
    static let payloadMax = 128

    static func encode(_ payload: Data) -> Data {
        guard !payload.isEmpty, payload.count <= payloadMax else { return Data() }
        return Data([sync, UInt8(payload.count)]) + payload
    }

    struct Reader {
        private enum State { case sync, length, payload }
        private var state = State.sync
        private var length = 0
        private var buf = Data()

        /// A whole payload once its last byte arrives; skips bytes until a sync byte.
        mutating func feed(_ b: UInt8) -> Data? {
            switch state {
            case .sync:
                if b == ClientFrame.sync { state = .length }
            case .length:
                if b == 0 || Int(b) > ClientFrame.payloadMax {
                    state = b == ClientFrame.sync ? .length : .sync
                } else {
                    length = Int(b)
                    buf = Data()
                    state = .payload
                }
            case .payload:
                buf.append(b)
                if buf.count == length {
                    state = .sync
                    return buf
                }
            }
            return nil
        }
    }
}

/// Finds the board's client serial port: the CDC data interface right after the control
/// interface named "VozKey cliente" (the first serial port is the board's log console).
enum ClientPortFinder {
    static let interfaceName = "VozKey cliente"

    static func path(vendor: Int, product: Int) -> String? {
        let matching = IOServiceMatching(kIOUSBHostDeviceClassName) as NSMutableDictionary
        matching[kUSBVendorID] = vendor
        matching[kUSBProductID] = product
        let device = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard device != 0 else { return nil }
        defer { IOObjectRelease(device) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(device, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var control: Int?
        var serials: [(interface: Int, path: String)] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            if string(entry, "kUSBString") == interfaceName, let n = number(entry, "bInterfaceNumber") {
                control = n
            }
            if let path = string(entry, kIOCalloutDeviceKey), let n = parentInterface(entry) {
                serials.append((n, path))
            }
        }
        guard let control else { return nil }
        return serials.first { $0.interface == control + 1 }?.path
    }

    private static func string(_ entry: io_object_t, _ key: String) -> String? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
    }

    private static func number(_ entry: io_object_t, _ key: String) -> Int? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
    }

    private static func parentInterface(_ entry: io_object_t) -> Int? {
        IORegistryEntrySearchCFProperty(entry, kIOServicePlane, "bInterfaceNumber" as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? Int
    }
}
