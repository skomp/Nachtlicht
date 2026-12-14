import Foundation

/// The next schedule phase started early from the popover or a shortcut: a fade from the look on screen
/// at the click into the phase's look over the phase's own transition time, then that look until the
/// phase's normal fade has ended. Spec: docs/superpowers/specs/2026-12-13-start-next-phase-design.md;
/// rules: ADR 0002 rule 9.
public struct EarlyStart: Codable, Equatable, Sendable {
    /// The phase started early.
    public var profile: ProfileKind
    /// The phase that was "now" at the click (inside a fade, the phase faded into). For the header only.
    public var fromProfile: ProfileKind
    /// The global look at the click; the fade starts here.
    public var from: DisplayAdjustment
    /// The MagSafe LED value shown at the click; during the fade the LED is off if either side is.
    public var fromMagSafeLEDOff: Bool
    public var startedAt: Date
    /// `min(startedAt + T_profile, expiresAt)`.
    public var fadeEnd: Date
    /// `nextTransitionEnd` of the schedule at the click: there the schedule shows the same phase.
    public var expiresAt: Date

    public init(
        profile: ProfileKind, fromProfile: ProfileKind, from: DisplayAdjustment, fromMagSafeLEDOff: Bool,
        startedAt: Date, fadeEnd: Date, expiresAt: Date
    ) {
        self.profile = profile
        self.fromProfile = fromProfile
        self.from = from
        self.fromMagSafeLEDOff = fromMagSafeLEDOff
        self.startedAt = startedAt
        self.fadeEnd = fadeEnd
        self.expiresAt = expiresAt
    }

    /// Whether it is still in force at `date`; it ends at `expiresAt` exactly.
    public func isActive(at date: Date) -> Bool { date < expiresAt }

    /// Whether `date` is inside the fade.
    public func isFading(at date: Date) -> Bool { date < fadeEnd }

    /// The look at `date`, fading into `look` (the phase's live values, so schedule edits show at once).
    /// A zero-length fade is a step; the fraction is never computed then.
    public func adjustment(at date: Date, to look: DisplayAdjustment) -> DisplayAdjustment {
        guard isFading(at: date) else { return look }
        return interpolate(from, look, date.timeIntervalSince(startedAt) / fadeEnd.timeIntervalSince(startedAt))
    }
}

/// What the popover shows while an early start is in force.
public struct EarlyStartStatus: Equatable, Sendable {
    public var profile: ProfileKind
    public var fromProfile: ProfileKind
    public var fading: Bool
    public var until: Date

    public init(profile: ProfileKind, fromProfile: ProfileKind, fading: Bool, until: Date) {
        self.profile = profile
        self.fromProfile = fromProfile
        self.fading = fading
        self.until = until
    }
}
