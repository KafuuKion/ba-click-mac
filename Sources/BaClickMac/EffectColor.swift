import AppKit
import Foundation
import SwiftUI
import simd

/// Hex colors stored in settings.json (`#RRGGBB`). Used by trail/particle tints.
enum ColorHex {
    static let white = "#FFFFFF"
    static let defaultTrail = "#00A0FF"
    static let defaultTrailEnd = "#003282"
    static let defaultParticle = "#5FC5FF"

    static func parse(_ hex: String) -> SIMD3<Float> {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let n = UInt32(s, radix: 16) else {
            return SIMD3(1, 1, 1)
        }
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

    static func string(from color: Color) -> String {
        let ns = NSColor(color)
        guard let rgb = ns.usingColorSpace(.sRGB) else { return white }
        return string(SIMD3(Float(rgb.redComponent), Float(rgb.greenComponent), Float(rgb.blueComponent)))
    }

    static func color(_ hex: String) -> Color {
        let c = parse(hex)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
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

    /// `t` is 0 at the trail head and 1 at the tail.
    static func trailColor(
        mode: String,
        headHex: String,
        tailHex: String,
        original: SIMD3<Float>,
        t: Float
    ) -> SIMD3<Float> {
        switch TrailColorMode(rawValue: mode) {
        case .solid:
            return ColorHex.bytes255(headHex)
        case .gradient:
            let a = ColorHex.bytes255(headHex)
            let b = ColorHex.bytes255(tailHex)
            let u = min(max(t, 0), 1)
            return a + (b - a) * u
        case .original, .none:
            return original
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

    static func shardAlpha(progress: Float, flicker: Bool) -> Float {
        BAEval.number(flicker ? BAEffect.shards.alphaKeys : shardAlphaSteady, progress)
    }
}
