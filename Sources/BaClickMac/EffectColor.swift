import AppKit
import Foundation
import simd

/// Hex colors stored in settings.json (`#RRGGBB`). Used by trail/particle tints.
enum ColorHex {
    static let white = "#FFFFFF"
    static let defaultTrail = "#00A0FF"
    static let defaultTrailEnd = "#003282"
    static let defaultGlow = "#99E6FF"
    static let defaultGlowEnd = "#4DA6FF"
    static let defaultDisk = "#FFFFFF"
    static let defaultDiskEnd = "#3D64FF"
    static let defaultRing = "#FFFFFF"
    static let defaultRingEnd = "#4CA7FF"
    static let defaultParticle = "#5FC5FF"
    static let defaultParticleEnd = "#3D64FF"

    /// `#RGB` / `#RRGGBB` / `RGB` / `RRGGBB`, case-insensitive. Returns `#RRGGBB`.
    static func normalize(_ hex: String) -> String? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        s = s.uppercased()
        if s.count == 3 {
            let chars = Array(s)
            guard chars.allSatisfy(\.isHexDigit) else { return nil }
            s = String([chars[0], chars[0], chars[1], chars[1], chars[2], chars[2]])
        }
        guard s.count == 6, s.allSatisfy(\.isHexDigit) else { return nil }
        return "#\(s)"
    }

    static func parse(_ hex: String) -> SIMD3<Float> {
        guard let normalized = normalize(hex) else { return SIMD3(1, 1, 1) }
        var s = normalized
        s.removeFirst()
        guard let n = UInt32(s, radix: 16) else { return SIMD3(1, 1, 1) }
        return SIMD3(
            Float((n >> 16) & 0xFF) / 255,
            Float((n >> 8) & 0xFF) / 255,
            Float(n & 0xFF) / 255
        )
    }

    /// 0...255 components, matching `BAEval.color`.
    static func bytes255(_ hex: String) -> SIMD3<Float> {
        parse(hex) * 255
    }

    static func string(_ rgb: SIMD3<Float>) -> String {
        let r = Int((min(max(rgb.x, 0), 1) * 255).rounded())
        let g = Int((min(max(rgb.y, 0), 1) * 255).rounded())
        let b = Int((min(max(rgb.z, 0), 1) * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    static func string(fromNS color: NSColor) -> String {
        guard let rgb = color.usingColorSpace(.sRGB) else { return white }
        return string(SIMD3(Float(rgb.redComponent), Float(rgb.greenComponent), Float(rgb.blueComponent)))
    }

    static func nsColor(_ hex: String) -> NSColor {
        let c = parse(hex)
        return NSColor(srgbRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
    }
}

enum TrailColorMode: String, CaseIterable {
    case original
    case solid
    case gradient
}

enum ParticleColorMode: String, CaseIterable {
    case original
    case single
    case gradient
    case palette
    case randomHue
}

enum EffectColoring {
    /// nil means use the original BA keyframes.
    static func shardTint(
        mode: String,
        colorHex: String,
        palette: [String],
        roll: Float
    ) -> SIMD3<Float>? {
        switch ParticleColorMode(rawValue: mode) {
        case .single:
            return ColorHex.bytes255(colorHex)
        case .gradient:
            return nil
        case .palette:
            let active = palette.filter { !$0.isEmpty }
            guard !active.isEmpty else { return nil }
            let t = min(max(roll, 0), 0.999_999)
            let index = min(Int(t * Float(active.count)), active.count - 1)
            return ColorHex.bytes255(active[index])
        case .randomHue:
            return hsvBytes(h: min(max(roll, 0), 0.999_999), s: 0.72, v: 1)
        case .original, .none:
            return nil
        }
    }

    /// `t` is 0 at the trail head / part birth and 1 at the tail / part end.
    static func trailColor(
        mode: String,
        headHex: String,
        tailHex: String,
        original: SIMD3<Float>,
        t: Float
    ) -> SIMD3<Float> {
        partColor(mode: mode, startHex: headHex, endHex: tailHex, original: original, t: t)
    }

    static func partColor(
        mode: String,
        startHex: String,
        endHex: String,
        original: SIMD3<Float>,
        t: Float
    ) -> SIMD3<Float> {
        switch TrailColorMode(rawValue: mode) {
        case .solid:
            return ColorHex.bytes255(startHex)
        case .gradient:
            let a = ColorHex.bytes255(startHex)
            let b = ColorHex.bytes255(endHex)
            let u = min(max(t, 0), 1)
            return a + (b - a) * u
        case .original, .none:
            return original
        }
    }

    /// Original MXFinalBloom cyan, in 0...1.
    static let originalBloomInner = SIMD3<Float>(0.6, 0.9, 1.0)
    static let bloomMix: Float = 0.45

    static func bloomTints(mode: String, startHex: String, endHex: String) -> (inner: SIMD3<Float>, outer: SIMD3<Float>) {
        switch TrailColorMode(rawValue: mode) {
        case .solid:
            let c = ColorHex.parse(startHex)
            return (c, c)
        case .gradient:
            return (ColorHex.parse(startHex), ColorHex.parse(endHex))
        case .original, .none:
            return (originalBloomInner, originalBloomInner)
        }
    }

    static func hsvBytes(h: Float, s: Float, v: Float) -> SIMD3<Float> {
        let hue = min(max(h, 0), 1) * 6
        let c = v * s
        let x = c * (1 - abs(hue.truncatingRemainder(dividingBy: 2) - 1))
        let m = v - c
        let rgb: SIMD3<Float>
        switch Int(hue) {
        case 0: rgb = SIMD3(c, x, 0)
        case 1: rgb = SIMD3(x, c, 0)
        case 2: rgb = SIMD3(0, c, x)
        case 3: rgb = SIMD3(0, x, c)
        case 4: rgb = SIMD3(x, 0, c)
        default: rgb = SIMD3(c, 0, x)
        }
        return (rgb + SIMD3(repeating: m)) * 255
    }

    /// Steady fade used when particle sparkle is turned off.
    static let shardAlphaSteady: [[Float]] = [
        [0, 1],
        [0.2, 1],
        [1, 0]
    ]

    /// Original sparkle occupies about 0.288...0.853 of a particle's life.
    static let defaultFlickerDuration: Float = 0.565
    /// Original sparkle dips to 0 three times in that window.
    static let defaultFlickerFrequency: Float = 3
    static let flickerIntro: Float = 0.288
    static let flickerDurationMin: Float = 0.1
    static let flickerDurationMax: Float = 1.0
    static let flickerFrequencyMin: Float = 1
    static let flickerFrequencyMax: Float = 12

    static func shardAlpha(progress: Float, flicker: Bool) -> Float {
        shardAlpha(
            progress: progress,
            flicker: flicker,
            duration: defaultFlickerDuration,
            frequency: defaultFlickerFrequency
        )
    }

    static func shardAlpha(
        progress: Float,
        flicker: Bool,
        duration: Float,
        frequency: Float
    ) -> Float {
        if !flicker {
            return BAEval.number(shardAlphaSteady, progress)
        }
        let dur = min(max(duration, flickerDurationMin), flickerDurationMax)
        let start = min(flickerIntro, max(0, 1 - dur))
        let end = min(1, start + dur)
        if progress < start || progress >= end {
            return 1
        }
        let span = max(end - start, 0.0001)
        let local = (progress - start) / span
        let cycles = min(max(frequency, flickerFrequencyMin), flickerFrequencyMax)
        return 0.5 + 0.5 * cos(local * cycles * 2 * Float.pi)
    }
}
