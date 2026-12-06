import CoreGraphics
import Foundation
import NachtlichtCore

/// Built-in display backlight through the private DisplayServices framework.
///
/// Symbols are resolved by name with `dlsym`, so the standard build never links them.
/// Signatures, the notification and its behaviour come from the spike: see
/// docs/spikes/2026-12-06-backlight.md. Only the display with `CGDisplayIsBuiltin` is touched,
/// and its ID is re-resolved on each call because display IDs can change.
@MainActor
public final class DisplayServicesBacklight: BacklightControl {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias CanFn = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias RegisterFn = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer?, CFNotificationCallback) -> Int32
    // The unregister signature is inferred (same display and observer as register), not probed.
    private typealias UnregisterFn = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer?) -> Int32

    /// Carries the handler from the C callback to the main actor.
    ///
    /// `@unchecked Sendable` is safe: the only mutable state, `handler`, is `@MainActor`-isolated,
    /// and the callback (a background thread) only holds a reference and hops to the main queue
    /// before touching it.
    private final class Relay: @unchecked Sendable {
        @MainActor var handler: (@MainActor () -> Void)?
        @MainActor func fire() { handler?() }
    }

    private let getBrightness: GetFn
    private let setBrightness: SetFn
    private let register: RegisterFn?
    private let unregister: UnregisterFn?

    private var relay: Relay?
    /// Display and observer used at registration; unregistering needs the same pair.
    private var registeredDisplay: CGDirectDisplayID = 0
    private var registeredObserver: UnsafeMutableRawPointer?

    public init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let pGet = dlsym(handle, "DisplayServicesGetBrightness"),
              let pSet = dlsym(handle, "DisplayServicesSetBrightness"),
              let pCan = dlsym(handle, "DisplayServicesCanChangeBrightness")
        else { return nil }
        guard let display = Self.builtInDisplay(),
              unsafeBitCast(pCan, to: CanFn.self)(display)
        else { return nil }
        getBrightness = unsafeBitCast(pGet, to: GetFn.self)
        setBrightness = unsafeBitCast(pSet, to: SetFn.self)
        // Optional: without them the caller polls.
        register = dlsym(handle, "DisplayServicesRegisterForBrightnessChangeNotifications")
            .map { unsafeBitCast($0, to: RegisterFn.self) }
        unregister = dlsym(handle, "DisplayServicesUnregisterForBrightnessChangeNotifications")
            .map { unsafeBitCast($0, to: UnregisterFn.self) }
    }

    isolated deinit {
        stopObservingChanges()
    }

    private static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    public func level() -> Double? {
        guard let display = Self.builtInDisplay() else { return nil }
        var value: Float = -1
        guard getBrightness(display, &value) == 0, value.isFinite else { return nil }
        return Double(min(max(value, 0), 1))
    }

    @discardableResult
    public func setLevel(_ value: Double) -> Bool {
        guard value.isFinite, let display = Self.builtInDisplay() else { return false }
        return setBrightness(display, Float(min(max(value, 0), 1))) == 0
    }

    public func startObservingChanges(_ handler: @escaping @MainActor () -> Void) -> Bool {
        if let relay {
            // Already registered: only replace the handler.
            relay.handler = handler
            return true
        }
        guard let register, unregister != nil, let display = Self.builtInDisplay() else { return false }
        let relay = Relay()
        relay.handler = handler
        // Retained for the registration; released in stopObservingChanges once unregistered.
        let observer = Unmanaged.passRetained(relay).toOpaque()
        // Runs on a background thread, up to ~60 times a second under auto-brightness.
        let callback: CFNotificationCallback = { _, observer, _, _, _ in
            guard let observer else { return }
            let relay = Unmanaged<Relay>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { relay.fire() } }
        }
        guard register(display, observer, callback) == 0 else {
            Unmanaged<Relay>.fromOpaque(observer).release()
            return false
        }
        self.relay = relay
        registeredDisplay = display
        registeredObserver = observer
        return true
    }

    public func stopObservingChanges() {
        guard let relay, let observer = registeredObserver else { return }
        relay.handler = nil
        self.relay = nil
        registeredObserver = nil
        // Release the registration's reference only if unregistering succeeded. If it failed the
        // callback may still fire, so the relay is deliberately leaked rather than freed under it.
        if let unregister, unregister(registeredDisplay, observer) == 0 {
            Unmanaged<Relay>.fromOpaque(observer).release()
        }
    }
}
