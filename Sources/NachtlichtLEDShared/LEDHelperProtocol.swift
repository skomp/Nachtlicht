import Foundation

/// The XPC interface of the MagSafe LED helper (a root launch daemon installed by the Extended pkg).
/// Both the helper and the Extended app compile this file.
@objc public protocol LEDHelperProtocol {
    /// Replies true; used to learn whether the helper is installed and answering.
    func ping(reply: @escaping (Bool) -> Void)
    /// This connection's wish: `true` wants the LED off, `false` hands it back to macOS. Replies true when
    /// the SMC write succeeded or no write was needed.
    func setLEDOff(_ off: Bool, reply: @escaping (Bool) -> Void)
}

public enum LEDHelper {
    /// The helper's Mach service name, launchd label and code-signing identifier.
    public static let machServiceName = "io.github.skomp.nachtlicht.led-helper"
}
