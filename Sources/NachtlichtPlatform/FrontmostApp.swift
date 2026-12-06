import AppKit
import Foundation
import NachtlichtCore

/// Reports the frontmost app (bundle ID, localized name) on activation and once at init.
/// The initial delivery happens synchronously, inside `init`. Nachtlicht's own activations are ignored. The caller must retain it; deinit removes the observer.
@MainActor
public final class FrontmostAppObserver {
    private var token: (any NSObjectProtocol)?

    public init(handler: @escaping @MainActor (String?, String?) -> Void) {
        let own = Bundle.main.bundleIdentifier
        let center = NSWorkspace.shared.notificationCenter
        token = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            let id = app.bundleIdentifier
            if isOwn(id, own) { return }
            let name = app.localizedName
            MainActor.assumeIsolated { handler(id, name) }
        }
        if let app = NSWorkspace.shared.frontmostApplication, !isOwn(app.bundleIdentifier, own) {
            handler(app.bundleIdentifier, app.localizedName)
        }
    }

    isolated deinit {
        if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
    }
}

private func isOwn(_ id: String?, _ own: String?) -> Bool {
    guard let own else { return false }
    return id == own
}

/// Regular-activation-policy apps with a bundle ID, de-duplicated by bundle ID, sorted by name.
@MainActor
public func runningApps() -> [AppException] {
    var seen = Set<String>()
    let own = Bundle.main.bundleIdentifier
    var result: [AppException] = []
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
        guard let id = app.bundleIdentifier, seen.insert(id).inserted else { continue }
        if isOwn(id, own) { continue }
        result.append(AppException(bundleID: id, name: app.localizedName ?? id))
    }
    return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}
