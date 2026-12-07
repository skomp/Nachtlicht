import Foundation
import ObjectiveC

let h = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
print("CoreBrightness loaded:", h != nil)
guard let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { print("no KeyboardBrightnessClient"); exit(0) }
var n: UInt32 = 0
if let ms = class_copyMethodList(cls, &n) {
    let names = (0..<Int(n)).map { NSStringFromSelector(method_getName(ms[$0])) }.sorted()
    print("methods (\(n)):"); names.forEach { print("  ", $0) }
}
let c = cls.init()
if c.responds(to: NSSelectorFromString("copyKeyboardBacklightIDs")),
   let ids = c.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))?.takeRetainedValue() as? [NSNumber] {
    print("keyboard IDs:", ids)
    typealias GetF = @convention(c) (AnyObject, Selector, UInt64) -> Float
    typealias GetB = @convention(c) (AnyObject, Selector, UInt64) -> Bool
    for id in ids {
        let k = id.uint64Value
        for (sel, kind) in [("brightnessForKeyboard:", "f"), ("isAutoBrightnessEnabledForKeyboard:", "b"), ("isBacklightSuppressedOnKeyboard:", "b"), ("isBacklightSaturatedOnKeyboard:", "b"), ("isKeyboardBuiltIn:", "b"), ("isAmbientFeatureAvailableOnKeyboard:", "b"), ("isBacklightDimmedOnKeyboard:", "b")] {
            let s = NSSelectorFromString(sel)
            guard c.responds(to: s), let imp = c.method(for: s) else { continue }
            if kind == "f" { print("  \(k) \(sel) =", unsafeBitCast(imp, to: GetF.self)(c, s, k)) }
            else { print("  \(k) \(sel) =", unsafeBitCast(imp, to: GetB.self)(c, s, k)) }
        }
    }
}
