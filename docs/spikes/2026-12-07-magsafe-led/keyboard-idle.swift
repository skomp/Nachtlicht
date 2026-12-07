// Does a keyboard level set while macOS has the keyboard idle-dimmed come back when you type?
// Spoken cues guide you; run it in a terminal and keep your hands off the keyboard unless told.
import Foundation
dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
let c = (NSClassFromString("KeyboardBrightnessClient") as! NSObject.Type).init()
let ids = c.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))!.takeRetainedValue() as! [NSNumber]
let k = ids[0].uint64Value
typealias GetF = @convention(c) (AnyObject, Selector, UInt64) -> Float
typealias GetB = @convention(c) (AnyObject, Selector, UInt64) -> Bool
typealias SetF = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
typealias SetB = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool
func f(_ n: String) -> Float { let s = NSSelectorFromString(n); return unsafeBitCast(c.method(for: s), to: GetF.self)(c, s, k) }
func b(_ n: String) -> Bool { let s = NSSelectorFromString(n); return unsafeBitCast(c.method(for: s), to: GetB.self)(c, s, k) }
func sb(_ n: String, _ v: Bool) -> Bool { let s = NSSelectorFromString(n); return unsafeBitCast(c.method(for: s), to: SetB.self)(c, s, v, k) }
func set(_ v: Float) { let s = NSSelectorFromString("setBrightness:forKeyboard:"); _ = unsafeBitCast(c.method(for: s), to: SetF.self)(c, s, v, k) }
/// The way Nachtlicht would set a level: lift idle dimming for the set only.
func setHeld(_ v: Float) { _ = sb("suspendIdleDimming:forKeyboard:", true); set(v); Thread.sleep(forTimeInterval: 0.3); _ = sb("suspendIdleDimming:forKeyboard:", false) }
func say(_ t: String) { print(">> \(t)"); let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/say"); p.arguments = [t]; try? p.run(); p.waitUntilExit() }
func level() -> Float { f("brightnessForKeyboard:") }
func maxLevel(seconds: Double) -> Float { var m: Float = 0; let end = Date().addingTimeInterval(seconds); while Date() < end { m = max(m, level()); Thread.sleep(forTimeInterval: 0.2) }; return m }
func waitDimmed(max s: Double) -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if b("isBacklightDimmedOnKeyboard:") { return true }; Thread.sleep(forTimeInterval: 0.2) }; return false }

let auto0 = b("isAutoBrightnessEnabledForKeyboard:")
say("Type for ten seconds now.")
var yours = maxLevel(seconds: 10)
print("your level while typing: \(yours)  auto-brightness: \(auto0)")
if yours < 0.05 { print("(near 0: perhaps my earlier test wrote 0; restoring 0.5 at the end)"); yours = 0.5 }
say("Stop typing and wait.")
print("dimmed again:", waitDimmed(max: 30))
setHeld(0.9)
print("set 0.9 while dimmed; dimmed now:", b("isBacklightDimmedOnKeyboard:"), "level reads", level())
say("Type for ten seconds now.")
let seen = maxLevel(seconds: 10)
print("level while typing after the set: \(seen)  ->", abs(seen - 0.9) < 0.05 ? "KEPT: a set while dimmed is remembered" : "LOST: a set while dimmed does not stick")
setHeld(yours); _ = sb("enableAutoBrightness:forKeyboard:", auto0)
say("Done. Your keyboard level is restored.")
print("restored to \(yours), auto-brightness \(b("isAutoBrightnessEnabledForKeyboard:"))")
