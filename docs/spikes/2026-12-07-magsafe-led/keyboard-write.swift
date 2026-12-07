import Foundation
dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
let c = (NSClassFromString("KeyboardBrightnessClient") as! NSObject.Type).init()
let ids = c.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))!.takeRetainedValue() as! [NSNumber]
let k = ids[0].uint64Value
typealias GetF = @convention(c) (AnyObject, Selector, UInt64) -> Float
typealias GetB = @convention(c) (AnyObject, Selector, UInt64) -> Bool
typealias SetF = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
typealias SetFade = @convention(c) (AnyObject, Selector, Float, Int32, Bool, UInt64) -> Bool
typealias SetB = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool
func f(_ n: String) -> Float { let s = NSSelectorFromString(n); return unsafeBitCast(c.method(for: s), to: GetF.self)(c, s, k) }
func b(_ n: String) -> Bool { let s = NSSelectorFromString(n); return unsafeBitCast(c.method(for: s), to: GetB.self)(c, s, k) }
func setAuto(_ on: Bool) -> Bool { let s = NSSelectorFromString("enableAutoBrightness:forKeyboard:"); return unsafeBitCast(c.method(for: s), to: SetB.self)(c, s, on, k) }
func set(_ v: Float) -> Bool { let s = NSSelectorFromString("setBrightness:forKeyboard:"); return unsafeBitCast(c.method(for: s), to: SetF.self)(c, s, v, k) }
func fade(_ v: Float, ms: Int32) -> Bool { let s = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:"); return unsafeBitCast(c.method(for: s), to: SetFade.self)(c, s, v, ms, true, k) }

let level0 = f("brightnessForKeyboard:"), auto0 = b("isAutoBrightnessEnabledForKeyboard:")
print("before: brightness=\(level0) backlight=\(f("backlightLevelForKeyboard:")) auto=\(auto0)")
func suspend(_ on: Bool) -> Bool { let s = NSSelectorFromString("suspendIdleDimming:forKeyboard:"); return unsafeBitCast(c.method(for: s), to: SetB.self)(c, s, on, k) }
print("flags: dimmed=\(b("isBacklightDimmedOnKeyboard:")) suppressed=\(b("isBacklightSuppressedOnKeyboard:")) idleSuspended=\(b("isIdleDimmingSuspendedOnKeyboard:"))")
print("suspend idle ->", suspend(true), "flags: dimmed=\(b("isBacklightDimmedOnKeyboard:"))")
print("auto off ->", setAuto(false), "auto now", b("isAutoBrightnessEnabledForKeyboard:"))
print("set 0.6 ->", set(0.6)); Thread.sleep(forTimeInterval: 0.5)
print("after set: brightness=\(f("brightnessForKeyboard:")) backlight=\(f("backlightLevelForKeyboard:"))")
Thread.sleep(forTimeInterval: 1.5)
print("fade to 0.1 over 1000 ->", fade(0.1, ms: 1000)); Thread.sleep(forTimeInterval: 0.3)
print("mid-fade: backlight=\(f("backlightLevelForKeyboard:"))"); Thread.sleep(forTimeInterval: 1.0)
print("after fade: brightness=\(f("brightnessForKeyboard:")) backlight=\(f("backlightLevelForKeyboard:"))")
print("unsuspend ->", suspend(false))
print("restore level ->", set(level0), "auto ->", setAuto(auto0)); Thread.sleep(forTimeInterval: 0.5)
print("restored: brightness=\(f("brightnessForKeyboard:")) auto=\(b("isAutoBrightnessEnabledForKeyboard:"))")
