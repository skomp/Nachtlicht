import Foundation

public enum PinAction: Equatable, Sendable { case none, set(Double), adopt(Double) }

/// Decides, from observed backlight levels, whether to re-pin the level
/// (undo auto-brightness drift) or adopt it (the user pressed a brightness key).
/// The decision uses the largest single step in the settle window, not the total.
/// Each step is measured from the previous observed level (from `target` only when there is
/// none since the last `retarget`), so the caller must feed every observation (each
/// notification), not a coalesced last level. After `.set` the drifted level stays the
/// previous observation, so seeing it again re-pins instead of adopting it.
public struct BacklightPinner: Sendable {
    public static let tolerance = 0.002, keyThreshold = 0.05
    public static let settleTime: TimeInterval = 0.5

    public private(set) var target: Double

    private struct Window {
        var anchor: Double      // level at the last move beyond tolerance
        var lastMove: Date
        var maxStep: Double
    }
    private var window: Window?
    private var lastLevel: Double?

    public init(target: Double) { self.target = target }

    /// True while a settle window is open: a later observation is needed to decide.
    public var isSettling: Bool { window != nil }

    /// Call after a set made by the app itself (for example a fade). Not needed after `.set`.
    public mutating func retarget(_ level: Double) {
        target = level
        window = nil
        lastLevel = nil
    }

    public mutating func observe(level: Double?, at date: Date) -> PinAction {
        guard let level, level.isFinite else { return .none }
        let previous = lastLevel ?? target
        lastLevel = level
        if abs(level - target) <= Self.tolerance {
            window = nil
            return .none
        }
        guard var w = window else {
            window = Window(anchor: level, lastMove: date, maxStep: abs(level - previous))
            return .none
        }
        let step = abs(level - w.anchor)
        if step > Self.tolerance {
            w.anchor = level
            w.lastMove = date
            w.maxStep = max(w.maxStep, step)
            window = w
            return .none
        }
        guard date.timeIntervalSince(w.lastMove) >= Self.settleTime else { return .none }
        window = nil
        // A level outside the setting's range (e.g. 0 around display sleep) is never adopted.
        if w.maxStep >= Self.keyThreshold, FlickerSettings.levelRange.contains(level) {
            target = level
            return .adopt(level)
        }
        return .set(target)
    }
}

/// Levels for an app-driven fade at ~30 fps; the start value is excluded and the last element is `to` exactly.
public func backlightFade(from: Double, to: Double, duration: TimeInterval = 1.0) -> [Double] {
    guard duration > 0 else { return [to] }
    let steps = max(1, Int((duration * 30).rounded()))
    return (1...steps).map { $0 == steps ? to : from + (to - from) * Double($0) / Double(steps) }
}
