import AppKit
import CoreGraphics
import Foundation
import NachtlichtCore

/// One online display as the rest of the app sees it.
public struct DisplayInfo: Equatable, Sendable {
    public var key: DisplayKey
    public var id: CGDirectDisplayID
    public var name: String
    public var isBuiltIn: Bool
    /// True when gamma tables can drive this display: capacity > 0 and the base table read succeeded.
    public var gammaCapable: Bool

    public init(key: DisplayKey, id: CGDirectDisplayID, name: String, isBuiltIn: Bool, gammaCapable: Bool) {
        self.key = key
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.gammaCapable = gammaCapable
    }
}

/// Identity helpers for displays: stable keys and names.
@MainActor
public enum DisplayRegistry {
    /// The display's UUID string, stable across reboots and reconnects; nil when macOS gives none.
    public static func stableKey(for id: CGDirectDisplayID) -> DisplayKey? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
            let string = CFUUIDCreateString(nil, uuid) as String?
        else { return nil }
        return string
    }

    /// Deterministic keys: a display whose UUID is unique gets it; a missing or shared UUID gives `id-<ID>`.
    public nonisolated static func assignKeys(_ displays: [(id: CGDirectDisplayID, uuid: String?)])
        -> [CGDirectDisplayID: DisplayKey]
    {
        var counts: [String: Int] = [:]
        for d in displays { if let u = d.uuid { counts[u, default: 0] += 1 } }
        var keys: [CGDirectDisplayID: DisplayKey] = [:]
        for d in displays {
            if let u = d.uuid, counts[u] == 1 { keys[d.id] = u } else { keys[d.id] = "id-\(d.id)" }
        }
        return keys
    }

    /// The key used for the display: its UUID, else `id-<CGDirectDisplayID>`.
    public static func key(for id: CGDirectDisplayID) -> DisplayKey {
        stableKey(for: id) ?? "id-\(id)"
    }

    /// The display that holds the menu bar (the first `NSScreen`), if any.
    public static func menuBarDisplayID() -> CGDirectDisplayID? {
        let number = NSDeviceDescriptionKey("NSScreenNumber")
        return (NSScreen.screens.first?.deviceDescription[number] as? NSNumber)?.uint32Value
    }

    /// `NSScreen.localizedName` of the screen with this display ID, or a generic name.
    public static func name(for id: CGDirectDisplayID) -> String {
        let number = NSDeviceDescriptionKey("NSScreenNumber")
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[number] as? NSNumber)?.uint32Value == id
        }
        return screen?.localizedName ?? "Display \(id)"
    }
}
