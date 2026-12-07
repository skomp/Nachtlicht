/// The only two values Nachtlicht ever writes to the SMC key `ACLC` (spike 2026-12-07-magsafe-led).
public enum LEDValue: UInt8, Equatable, Sendable {
    /// macOS decides (green or amber while charging).
    case system = 0x00
    /// Off; charging continues.
    case off = 0x01
}

/// The helper's pure decision: the LED is off iff some live connection wants it off.
public struct LEDAggregator: Equatable, Sendable {
    /// Delays after a power-source notification at which "off" is written again: macOS resets the LED on
    /// replug, possibly a moment after the notification (unmeasured), so at once, after 1 s and after 5 s.
    public static let reapplyDelays: [Double] = [0, 1, 5]

    private var wants: [Int: Bool] = [:]
    /// The value last written successfully; `.system` at start (nothing written yet).
    public private(set) var written: LEDValue = .system

    public init() {}

    /// What the LED should be now.
    public var wanted: LEDValue { wants.values.contains(true) ? .off : .system }

    /// The value to write after a change, or nil when the LED already has it.
    public var pendingWrite: LEDValue? { wanted == written ? nil : wanted }

    /// Records a connection's wish.
    public mutating func set(_ connection: Int, off: Bool) { wants[connection] = off }

    /// Forgets a connection (invalidated or interrupted: the app quit or crashed).
    public mutating func remove(_ connection: Int) { wants[connection] = nil }

    /// Records a write that succeeded.
    public mutating func didWrite(_ value: LEDValue) { written = value }

    /// Whether a power-source change should write "off" again: only while some connection wants it off.
    public var reappliesAfterPowerChange: Bool { wanted == .off }
}
