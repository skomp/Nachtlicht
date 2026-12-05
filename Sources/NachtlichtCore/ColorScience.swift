import Foundation

/// Blackbody colour science: Planck spectrum -> CIE XYZ -> linear sRGB gains.
public enum ColorScience {
    private static func lobe(_ l: Double, _ mu: Double, _ s1: Double, _ s2: Double) -> Double {
        let t = (l - mu) / (l < mu ? s1 : s2)
        return exp(-0.5 * t * t)
    }

    /// CIE 1931 2 degree colour matching functions, Wyman, Sloan & Shirley (2013)
    /// multi-lobe piecewise-Gaussian fit.
    public static func cmf(_ wavelengthNm: Double) -> (x: Double, y: Double, z: Double) {
        let l = wavelengthNm
        let x = 1.056 * lobe(l, 599.8, 37.9, 31.0)
            + 0.362 * lobe(l, 442.0, 16.0, 26.7)
            - 0.065 * lobe(l, 501.1, 20.4, 26.2)
        let y = 0.821 * lobe(l, 568.8, 46.9, 40.5)
            + 0.286 * lobe(l, 530.9, 16.3, 31.1)
        let z = 1.217 * lobe(l, 437.0, 11.8, 36.0)
            + 0.681 * lobe(l, 459.0, 26.0, 13.8)
        return (x, y, z)
    }

    /// Unnormalised XYZ of a blackbody, integrated over 380-780 nm in 5 nm steps.
    public static func planckXYZ(kelvin: Double) -> (x: Double, y: Double, z: Double) {
        let c2 = 1.4388e-2  // m*K
        var sx = 0.0, sy = 0.0, sz = 0.0
        for nm in stride(from: 380.0, through: 780.0, by: 5.0) {
            let m = nm * 1e-9
            let radiance = 1.0 / (pow(m, 5) * (exp(c2 / (m * kelvin)) - 1.0))
            let c = cmf(nm)
            sx += radiance * c.x
            sy += radiance * c.y
            sz += radiance * c.z
        }
        return (sx, sy, sz)
    }

    public static func chromaticity(kelvin: Double) -> (x: Double, y: Double) {
        let p = planckXYZ(kelvin: kelvin)
        let sum = p.x + p.y + p.z
        return (p.x / sum, p.y / sum)
    }

    private static func linearRGB(kelvin: Double) -> (r: Double, g: Double, b: Double) {
        let p = planckXYZ(kelvin: kelvin)
        return (
            3.2406 * p.x - 1.5372 * p.y - 0.4986 * p.z,
            -0.9689 * p.x + 1.8758 * p.y + 0.0415 * p.z,
            0.0557 * p.x - 0.2040 * p.y + 1.0570 * p.z
        )
    }

    /// Per-channel linear gains (each in 0...1, max channel = 1) that shift a
    /// 6500 K white point to the given blackbody temperature. Input is clamped
    /// to 500...6500; below 1000 K is nominal extrapolation that fades green
    /// and blue linearly in mired to zero at 500 K.
    public static func kelvinGains(_ kelvin: Double) -> (r: Double, g: Double, b: Double) {
        let k = min(max(kelvin, 500), 6500)
        if k < 1000 {
            let base = kelvinGains(1000)
            let t = (1 / k - 1 / 500) / (1 / 1000 - 1 / 500)
            return (base.r, base.g * t, base.b * t)
        }
        let c = linearRGB(kelvin: k)
        let w = linearRGB(kelvin: 6500)
        let r = max(c.r / w.r, 0), g = max(c.g / w.g, 0), b = max(c.b / w.b, 0)
        let m = max(r, g, b)
        return (r / m, g / m, b / m)
    }
}
