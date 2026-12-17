import Foundation
import os

struct TrackpadDepth {
    private(set) var deep = false

    // Single-finger samples just beyond two slow native stage-2 transitions were 253 and 257.
    // shortcut: calibrated on one built-in trackpad, check other models before distribution.
    mutating func update(pressure: Float) -> Bool? {
        let next = pressure.isFinite && pressure >= (deep ? 150 : 257)
        guard next != deep else { return nil }
        deep = next
        return next
    }
}

// MultitouchSupport is private. Missing symbols or an unavailable device leave AppKit intact.
final class TrackpadForce {
    private typealias Device = UnsafeMutableRawPointer
    private typealias Frame = @convention(c) (Device, UnsafeRawPointer?, Int32, Double, Int32, UInt) -> Void
    private static let library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let library, let address = dlsym(library, name) else { return nil }
        return unsafeBitCast(address, to: type)
    }

    private struct Press {
        let monitor: UInt
        let id = UUID()
        var depth = TrackpadDepth()
        let send: (Bool) -> Void
    }

    // The device thread only reads one pressure value during an armed click.
    private static let press = OSAllocatedUnfairLock<Press?>(uncheckedState: nil)
    private static let frame: Frame = { _, contacts, count, _, _, monitor in
        press.withLockUnchecked { current in
            guard current?.monitor == monitor else { return }
            // 64-bit MTContact.pressure, immediately following the capacitance value.
            let pressure = count == 1 ? contacts?.loadUnaligned(fromByteOffset: 52, as: Float.self) : nil
            guard let deep = current?.depth.update(pressure: pressure ?? 0), let id = current?.id else { return }
            DispatchQueue.main.async {
                let active = press.withLockUnchecked { $0 }
                if active?.id == id { active?.send(deep) }
            }
        }
    }

    private let token = UInt.random(in: 1...UInt.max)
    private let stop: () -> Void

    init?() {
        guard let list = Self.symbol("MTDeviceCreateList", (@convention(c) () -> Unmanaged<CFArray>?).self),
              let builtIn = Self.symbol("MTDeviceIsBuiltIn", (@convention(c) (Device) -> Bool).self),
              let force = Self.symbol("MTDeviceSupportsForce", (@convention(c) (Device) -> Bool).self),
              let register = Self.symbol("MTRegisterContactFrameCallbackWithRefcon", (@convention(c) (Device, Frame, UInt) -> Bool).self),
              let unregister = Self.symbol("MTUnregisterContactFrameCallback", (@convention(c) (Device, Frame) -> Bool).self),
              let start = Self.symbol("MTDeviceStart", (@convention(c) (Device, Int32) -> Int32).self),
              let stopDevice = Self.symbol("MTDeviceStop", (@convention(c) (Device) -> Int32).self),
              let devices = list()?.takeRetainedValue() else { return nil }

        for i in 0..<CFArrayGetCount(devices) {
            guard let device = Device(mutating: CFArrayGetValueAtIndex(devices, i)),
                  builtIn(device), force(device), register(device, Self.frame, token) else { continue }
            guard start(device, 0) == 0 else {
                _ = unregister(device, Self.frame)
                continue
            }
            stop = {
                withExtendedLifetime(devices) {
                    _ = unregister(device, TrackpadForce.frame)
                    _ = stopDevice(device)
                }
            }
            return
        }
        return nil
    }

    func arm(_ send: @escaping (Bool) -> Void) {
        Self.press.withLockUnchecked { $0 = Press(monitor: token, send: send) }
    }

    func disarm() {
        Self.press.withLockUnchecked { if $0?.monitor == token { $0 = nil } }
    }

    deinit {
        disarm()
        stop()
    }
}
