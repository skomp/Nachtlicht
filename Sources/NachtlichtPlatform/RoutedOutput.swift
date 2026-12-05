import CoreGraphics
import Foundation
import NachtlichtCore

public enum Route: Equatable, Sendable {
    case gamma, overlay
}

/// Which renderer drives a display (pure).
public func route(for display: DisplayInfo, choice: RendererChoice) -> Route {
    switch choice {
    case .overlay: return .overlay
    // Forced gamma on a display gamma cannot drive would do nothing there, so use the overlay instead.
    case .gamma: return display.gammaCapable ? .gamma : .overlay
    case .automatic: return display.gammaCapable ? .gamma : .overlay
    }
}

/// Sends each display to gamma or to the overlay. With every display on gamma it only forwards to the
/// gamma output and never creates a window.
@MainActor
public final class RoutedOutput: DisplayOutput {
    private let gamma: DisplayOutput
    private let overlay: OverlayRendering
    private var lastRoutes: [DisplayKey: Route] = [:]
    public var rendererChoices: [DisplayKey: RendererChoice] = [:]

    public init(gamma: DisplayOutput, overlay: OverlayRendering) {
        self.gamma = gamma
        self.overlay = overlay
        syncOverlayDisplays()
    }

    public var displays: [DisplayInfo] { gamma.displays }

    private func routeOf(_ d: DisplayInfo) -> Route {
        route(for: d, choice: rendererChoices[d.key] ?? .automatic)
    }

    public func apply(_ plan: [DisplayKey: ChannelGains]) {
        var gammaPlan = plan
        var routes: [DisplayKey: Route] = [:]
        for d in gamma.displays {
            let r = routeOf(d)
            routes[d.key] = r
            switch r {
            case .overlay:
                gammaPlan[d.key] = .identity  // the overlay does the work; gamma must not also tint
                overlay.show(plan[d.key] ?? .identity, on: d.key)
            case .gamma:
                if lastRoutes[d.key] == .overlay { overlay.hide(d.key) }
            }
        }
        for (key, old) in lastRoutes where old == .overlay && routes[key] == nil { overlay.hide(key) }
        lastRoutes = routes
        gamma.apply(gammaPlan)
    }

    public func restoreAll() {
        gamma.restoreAll()
        overlay.hideAll()
        lastRoutes = [:]
    }

    public func invalidate() {
        gamma.invalidate()
        overlay.invalidate()
    }

    public func reloadDisplays() {
        gamma.reloadDisplays()
        syncOverlayDisplays()
        overlay.invalidate()
    }

    private func syncOverlayDisplays() {
        overlay.setDisplays(Dictionary(gamma.displays.map { ($0.key, $0.id) }, uniquingKeysWith: { a, _ in a }))
    }
}
