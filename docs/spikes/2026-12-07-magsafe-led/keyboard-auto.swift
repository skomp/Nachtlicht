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
func set(_ v: Float) -> Bool { let s = NSSelectorFromString("setBrightness:forKeyboard:"); return unsafeBitCast(c.method(for: s), to: SetF.self)(c, s, v, k) }
let l0 = f("brightnessForKeyboard:"), a0 = b("isAutoBrightnessEnabledForKeyboard:")
print("before: level=\(l0) auto=\(a0)")
_ = sb("suspendIdleDimming:forKeyboard:", true)
print("set 0.6 with auto ON ->", set(0.6))
for t in [0.5, 2.0, 4.0] { Thread.sleep(forTimeInterval: t == 0.5 ? 0.5 : 2.0); print("t~\(t)s level=\(f("brightnessForKeyboard:")) backlight=\(f("backlightLevelForKeyboard:")) auto=\(b("isAutoBrightnessEnabledForKeyboard:"))") }
_ = sb("suspendIdleDimming:forKeyboard:", false); _ = set(l0); _ = sb("enableAutoBrightness:forKeyboard:", a0)
print("restored: level=\(f("brightnessForKeyboard:")) auto=\(b("isAutoBrightnessEnabledForKeyboard:"))")
