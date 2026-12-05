import AppKit
import CoreGraphics
import Foundation
import NachtlichtCore

/// The overlay colours for a set of gains. Alphas are additive and their sum never exceeds `maxTotalAlpha`.
public struct OverlayColors: Equatable, Sendable {
    public struct Tint: Equatable, Sendable {
        public var r: Double
        public var g: Double
        public var b: Double
        public var alpha: Double
    }
    /// Alpha of the black dimming layer.
    public var dimAlpha: Double
    public var tint: Tint
}

/// The most opaque an overlay may become (dim plus tint), so the screen stays readable.
public let overlayMaxTotalAlpha = 0.85

/// Maps gamma-table gains to overlay layers (pure).
///
/// Gains are gamma-table scales, so the visible light is about gain^2.2. The dim layer therefore uses
/// perceived light, `1 - luminance(gains)`, not the linear gain. The tint layer is the colour `(1, g/r, b/r)`
/// at `0.25 * (1 - min(g, b) / r)`: it pulls blue and green down relative to red. Dim wins when the cap
/// binds. Identity gives no overlay; non-finite gains give none either.
public func overlayColors(for gains: ChannelGains) -> OverlayColors {
    let none = OverlayColors(dimAlpha: 0, tint: .init(r: 1, g: 1, b: 1, alpha: 0))
    guard gains.r.isFinite, gains.g.isFinite, gains.b.isFinite else { return none }
    let clamped = ChannelGains(
        r: min(max(gains.r, 0), 1), g: min(max(gains.g, 0), 1), b: min(max(gains.b, 0), 1))
    let dim = min(max(1 - luminance(clamped), 0), overlayMaxTotalAlpha)
    let r = max(clamped.r, 1e-6)
    let tintAlpha = min(max(0.25 * (1 - min(clamped.g, clamped.b) / r), 0), 1)
    let allowed = max(overlayMaxTotalAlpha - dim, 0)
    return OverlayColors(
        dimAlpha: dim,
        tint: .init(
            r: 1, g: min(clamped.g / r, 1), b: min(clamped.b / r, 1), alpha: min(tintAlpha, allowed)))
}

/// What `RoutedOutput` needs from the overlay renderer, so tests can use a fake without windows.
@MainActor
public protocol OverlayRendering: AnyObject {
    /// Tells the renderer which display ID each key has now; repositions or hides existing windows.
    func setDisplays(_ ids: [DisplayKey: CGDirectDisplayID])
    /// Shows the overlay for the gains; identity hides it. Creates the window on first need.
    func show(_ gains: ChannelGains, on key: DisplayKey)
    func hide(_ key: DisplayKey)
    func hideAll()
    /// Forgets the last shown gains so the next `show` always writes.
    func invalidate()
}

/// Borderless click-through windows that dim and tint a display, for displays gamma cannot drive.
/// Windows are created lazily, on the first non-identity `show` for a display.
@MainActor
public final class OverlayOutput: OverlayRendering {
    private final class Entry {
        let window: NSWindow
        let dim: NSView
        let tint: NSView
        var last: ChannelGains?
        init(window: NSWindow, dim: NSView, tint: NSView) {
            self.window = window
            self.dim = dim
            self.tint = tint
        }
    }

    private var ids: [DisplayKey: CGDirectDisplayID] = [:]
    private var entries: [DisplayKey: Entry] = [:]

    public init() {}

    public func setDisplays(_ ids: [DisplayKey: CGDirectDisplayID]) {
        self.ids = ids
        for (key, entry) in entries {
            if let screen = screen(for: key) {
                entry.window.setFrame(screen.frame, display: false)
            } else {
                entry.window.orderOut(nil)
                entry.last = nil
            }
        }
    }

    public func show(_ gains: ChannelGains, on key: DisplayKey) {
        let colors = overlayColors(for: gains)
        if colors.dimAlpha == 0 && colors.tint.alpha == 0 {
            hide(key)
            return
        }
        guard let screen = screen(for: key) else { return }
        let entry = entries[key] ?? makeEntry(for: key, screen: screen)
        if entry.last == gains, entry.window.isVisible { return }
        entry.window.setFrame(screen.frame, display: false)
        entry.dim.layer?.backgroundColor = NSColor(white: 0, alpha: colors.dimAlpha).cgColor
        let t = colors.tint
        entry.tint.layer?.backgroundColor = NSColor(red: t.r, green: t.g, blue: t.b, alpha: t.alpha).cgColor
        entry.window.orderFrontRegardless()
        entry.last = gains
    }

    public func hide(_ key: DisplayKey) {
        guard let entry = entries[key] else { return }
        entry.window.orderOut(nil)
        entry.last = nil
    }

    public func hideAll() {
        for key in entries.keys { hide(key) }
    }

    public func invalidate() {
        for entry in entries.values { entry.last = nil }
    }

    private func screen(for key: DisplayKey) -> NSScreen? {
        guard let id = ids[key] else { return nil }
        let number = NSDeviceDescriptionKey("NSScreenNumber")
        return NSScreen.screens.first { ($0.deviceDescription[number] as? NSNumber)?.uint32Value == id }
    }

    private func makeEntry(for key: DisplayKey, screen: NSScreen) -> Entry {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .screenSaver
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.sharingType = .none
        window.isOpaque = false
        window.hasShadow = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        root.autoresizingMask = [.width, .height]
        func layer(_ v: NSView) -> NSView {
            v.wantsLayer = true
            v.autoresizingMask = [.width, .height]
            root.addSubview(v)
            return v
        }
        let dim = layer(NSView(frame: root.bounds))
        let tint = layer(NSView(frame: root.bounds))
        window.contentView = root
        let entry = Entry(window: window, dim: dim, tint: tint)
        entries[key] = entry
        return entry
    }
}
