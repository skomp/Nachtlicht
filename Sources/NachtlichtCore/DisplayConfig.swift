import Foundation

/// The display's UUID string (`CGDisplayCreateUUIDFromDisplayID`), stable across reboots and reconnects.
public typealias DisplayKey = String

public enum RendererChoice: String, Codable, Equatable, Sendable {
    case automatic, gamma, overlay
}

public struct DisplaySettings: Codable, Equatable, Sendable {
    /// The last seen localized name, shown for displays that are offline.
    public var name: String
    public var excluded: Bool
    public var renderer: RendererChoice
    public var `override`: ManualOverride?

    public init(
        name: String, excluded: Bool = false, renderer: RendererChoice = .automatic, override: ManualOverride? = nil
    ) {
        self.name = name
        self.excluded = excluded
        self.renderer = renderer
        self.override = `override`
    }
}

public struct AppException: Codable, Equatable, Sendable {
    public var bundleID: String
    public var name: String

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}
