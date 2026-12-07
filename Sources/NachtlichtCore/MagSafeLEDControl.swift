/// The MagSafe LED helper as the app sees it. Only the Extended app has one (an XPC client of the root
/// helper the pkg installs on request); the standard app passes nil and shows no MagSafe UI.
/// Declared in Core, like `AmbientLightSource` and `BacklightControl`, so that NachtlichtExtended can
/// implement it without depending on the UI module.
@MainActor public protocol MagSafeLEDControl: AnyObject {
    /// True after the helper answered the last ping. The UI shows MagSafe controls only while true.
    var isAvailable: Bool { get }
    /// Pings the helper; `isAvailable` follows the answer (a failed ping makes it false).
    func refreshAvailability()
    /// Tells the helper what this app wants: `true` LED off, `false` macOS decides.
    func setOff(_ off: Bool)
}
