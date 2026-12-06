import Foundation

/// Strings VoiceOver speaks for slider and stepper values. Each states its unit in words
/// ("3400 kelvin", "37 percent") rather than a symbol, and none traps on a non-finite input.

private func spokenInt(_ v: Double, limit: Double = 1_000_000) -> Int {
    guard v.isFinite else { return 0 }
    return Int(min(max(v, -limit), limit).rounded())
}

func spokenKelvin(_ kelvin: Double) -> String { "\(spokenInt(kelvin)) kelvin" }

/// `fraction` is 0...1.
func spokenPercent(_ fraction: Double) -> String { "\(spokenInt(fraction * 100)) percent" }

func spokenLux(_ lux: Double) -> String { "\(spokenInt(lux)) lux" }

func spokenMinutes(_ minutes: Int) -> String { minutes == 1 ? "1 minute" : "\(minutes) minutes" }

/// The popover's brightness value: the setting, plus what the safety floor really allows when that differs.
func spokenBrightness(_ setting: Double, effective: Double) -> String {
    let base = spokenPercent(setting)
    return spokenInt(effective * 100) > spokenInt(setting * 100)
        ? "\(base), floor-limited \(spokenPercent(effective))" : base
}

/// The spoken form of `lightReadout`: no arrow or percent sign, and "no reading" for a missing lux.
func spokenLightReadout(lux: Double?, factor: Double) -> String {
    let luxText = lux.flatMap { $0.isFinite ? $0 : nil }.map { spokenLux(min(max($0, 0), 100_000)) } ?? "no reading"
    return "Now: \(luxText), brightness \(spokenPercent(factor))"
}
