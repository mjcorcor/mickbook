import Foundation
import CoreImage

// MARK: - Style parameters

/// Parameters for one look. All colour work happens on sRGB values in 0...1.
struct StyleParams {
    var t = 0.0          // temperature, -1 cool ... +1 warm
    var ti = 0.0         // tint, -1 green ... +1 magenta
    var ex = 0.0         // exposure in stops
    var c = 0.0          // contrast
    var sat: Double? = nil
    var vib = 0.0
    var lift: [Double]? = nil
    var gain: [Double]? = nil
    var o: (Double, Double)? = nil   // oranges: hue shift, saturation multiplier
    var g: (Double, Double)? = nil   // greens
    var b: (Double, Double)? = nil   // blues
    var mono: [Double]? = nil
    var sh: (Double, Double)? = nil  // shadow tone: hue, amount
    var hl: (Double, Double)? = nil  // highlight tone: hue, amount
    var fade = 0.0
    var hi = 0.0
    var st = 0.0         // default structure 0...1
    var vg = 0.0         // default vignette 0...1
    var gr = 0.0         // default grain 0...1
}

private func P(_ f: (inout StyleParams) -> Void) -> StyleParams {
    var p = StyleParams()
    f(&p)
    return p
}

/// A colour cube read from or written to a .cube file. `data` is RGB, red changing fastest.
struct CubeLUT {
    var size: Int
    var data: [Float]
}

struct Look: Identifiable, Equatable {
    let id: String
    let name: String
    let cats: [String]
    let about: String
    let params: StyleParams
    var lut: CubeLUT? = nil
    var fileURL: URL? = nil

    static func == (a: Look, b: Look) -> Bool { a.id == b.id }

    static let none = Look(id: "none", name: "Original", cats: [],
                           about: "No style. Pick one from the Styles panel, or use the arrow keys.",
                           params: StyleParams())

    static let categories = ["All", "Favorites", "My LUTs", "Warm", "Cool", "Vibrant", "Faded", "Bright",
                             "Dark", "Film", "B&W", "Landscape", "Portrait", "Architecture", "Interior"]

    static let builtins: [Look] = [
        Look(id: "ember", name: "Ember", cats: ["Warm", "Vibrant"], about: "Golden-hour warmth with glowing highlights and rich oranges.",
             params: P { $0.t = 0.35; $0.sat = 1.1; $0.c = 0.15; $0.hl = (40, 0.12); $0.sh = (20, 0.05); $0.o = (0, 1.15); $0.g = (-10, 0.95) }),
        Look(id: "harbor", name: "Harbor", cats: ["Cool", "Landscape"], about: "Teal shadows and clean whites for water and sky.",
             params: P { $0.t = -0.2; $0.sh = (195, 0.15); $0.c = 0.1; $0.b = (-5, 1.1); $0.g = (25, 0.85); $0.st = 0.15 }),
        Look(id: "instant", name: "Instant", cats: ["Faded", "Film"], about: "Soft instant-film fade with creamy highlights and cool shadows.",
             params: P { $0.fade = 0.08; $0.hi = 0.06; $0.t = 0.15; $0.sat = 0.85; $0.sh = (200, 0.08); $0.hl = (50, 0.1); $0.c = -0.05 }),
        Look(id: "slide", name: "Slide", cats: ["Film", "Vibrant"], about: "Punchy slide-film colour: deep blues, saturated reds, dense blacks.",
             params: P { $0.c = 0.35; $0.sat = 1.2; $0.o = (-4, 1.15); $0.b = (-8, 1.2); $0.lift = [-0.02, -0.02, 0] }),
        Look(id: "ink", name: "Ink", cats: ["B&W"], about: "High-contrast black and white with bite.",
             params: P { $0.mono = [0.3, 0.6, 0.1]; $0.c = 0.4; $0.st = 0.4 }),
        Look(id: "silver", name: "Silver", cats: ["B&W", "Faded"], about: "Gentle matte black and white with lifted blacks.",
             params: P { $0.mono = [0.25, 0.65, 0.1]; $0.fade = 0.07; $0.c = 0.1; $0.hl = (45, 0.05) }),
        Look(id: "graphite", name: "Graphite", cats: ["B&W", "Dark"], about: "Moody, low-key monochrome with a dark frame.",
             params: P { $0.mono = [0.4, 0.5, 0.1]; $0.c = 0.25; $0.ex = -0.25; $0.vg = 0.45 }),
        Look(id: "selenium", name: "Selenium", cats: ["B&W"], about: "Black and white with cool, purple-toned shadows.",
             params: P { $0.mono = [0.3, 0.59, 0.11]; $0.sh = (260, 0.1); $0.c = 0.2 }),
        Look(id: "tobacco", name: "Tobacco", cats: ["B&W", "Warm"], about: "Warm-toned monochrome, like an old fibre print.",
             params: P { $0.mono = [0.35, 0.55, 0.1]; $0.sh = (30, 0.16); $0.hl = (45, 0.12); $0.fade = 0.03 }),
        Look(id: "ridge", name: "Ridge", cats: ["Landscape", "Cool", "Vibrant"], about: "Crisp mountain air: deep skies, sharp detail, clear greens.",
             params: P { $0.b = (-10, 1.25); $0.g = (10, 1.1); $0.c = 0.2; $0.vib = 0.25; $0.st = 0.35 }),
        Look(id: "meadow", name: "Meadow", cats: ["Landscape", "Bright", "Warm"], about: "Bright and sunny with lush yellow-greens.",
             params: P { $0.g = (-12, 1.2); $0.ex = 0.15; $0.t = 0.1; $0.vib = 0.2 }),
        Look(id: "moss", name: "Moss", cats: ["Dark", "Landscape"], about: "Damp forest greens with soft, dark shadows.",
             params: P { $0.g = (15, 0.8); $0.ex = -0.2; $0.sh = (150, 0.1); $0.fade = 0.04; $0.c = 0.15; $0.vg = 0.3 }),
        Look(id: "coastline", name: "Coastline", cats: ["Bright", "Cool"], about: "Airy beach light with clear blues.",
             params: P { $0.ex = 0.2; $0.t = -0.1; $0.b = (0, 1.15); $0.fade = 0.03; $0.c = -0.05 }),
        Look(id: "cinder", name: "Cinder", cats: ["Dark", "Warm"], about: "Smouldering low-key warmth with heavy shadows.",
             params: P { $0.ex = -0.3; $0.c = 0.3; $0.t = 0.2; $0.sh = (25, 0.1); $0.vg = 0.5 }),
        Look(id: "afterhours", name: "Afterhours", cats: ["Dark", "Cool", "Vibrant"], about: "City-at-night blues with magenta highlights.",
             params: P { $0.t = -0.25; $0.ti = 0.1; $0.sh = (230, 0.15); $0.hl = (320, 0.08); $0.c = 0.25; $0.sat = 1.15 }),
        Look(id: "marquee", name: "Marquee", cats: ["Vibrant", "Portrait"], about: "Cinematic warm skin against teal shadows.",
             params: P { $0.sh = (190, 0.18); $0.hl = (35, 0.1); $0.o = (0, 1.1); $0.b = (-15, 1.1); $0.c = 0.2 }),
        Look(id: "bloom", name: "Bloom", cats: ["Bright", "Portrait", "Faded"], about: "Light, rosy and soft for people and flowers.",
             params: P { $0.ex = 0.2; $0.fade = 0.05; $0.hl = (350, 0.06); $0.sat = 0.9; $0.c = -0.1; $0.o = (2, 1.05) }),
        Look(id: "porcelain", name: "Porcelain", cats: ["Portrait", "Bright", "Cool"], about: "Clean, cool and bright with calm skin tones.",
             params: P { $0.ex = 0.15; $0.t = -0.05; $0.o = (5, 0.85); $0.sat = 0.9; $0.hi = 0.04 }),
        Look(id: "honey", name: "Honey", cats: ["Portrait", "Warm"], about: "Warm, glowing skin and gentle highlights.",
             params: P { $0.t = 0.25; $0.o = (-3, 1.08); $0.hl = (40, 0.1); $0.fade = 0.03 }),
        Look(id: "concrete", name: "Concrete", cats: ["Architecture", "Cool", "Faded"], about: "Muted, structural and cool for buildings.",
             params: P { $0.sat = 0.6; $0.c = 0.2; $0.t = -0.1; $0.fade = 0.03; $0.st = 0.5 }),
        Look(id: "blueprint", name: "Blueprint", cats: ["Architecture", "Cool"], about: "Strong blues and graphic contrast.",
             params: P { $0.b = (0, 1.3); $0.sat = 0.8; $0.sh = (210, 0.12); $0.c = 0.25; $0.st = 0.4 }),
        Look(id: "brick", name: "Brick", cats: ["Architecture", "Warm"], about: "Warm masonry reds with crisp texture.",
             params: P { $0.o = (0, 1.2); $0.t = 0.1; $0.c = 0.2; $0.b = (0, 0.8); $0.st = 0.45 }),
        Look(id: "linen", name: "Linen", cats: ["Interior", "Bright", "Faded"], about: "Bright, soft and neutral for rooms and objects.",
             params: P { $0.ex = 0.25; $0.fade = 0.05; $0.sat = 0.8; $0.t = 0.08; $0.c = -0.1 }),
        Look(id: "lamplight", name: "Lamplight", cats: ["Interior", "Warm"], about: "Cozy tungsten glow for evenings indoors.",
             params: P { $0.t = 0.3; $0.ex = 0.05; $0.hl = (35, 0.08); $0.sh = (20, 0.06); $0.c = 0.1 }),
        Look(id: "gallery", name: "Gallery", cats: ["Interior", "Bright"], about: "Clean white walls and true colour.",
             params: P { $0.ex = 0.2; $0.c = 0.1; $0.sat = 0.9; $0.t = -0.03; $0.hi = 0.05 }),
        Look(id: "expired", name: "Expired", cats: ["Film", "Faded"], about: "Old film stock: green cast, yellow highlights, grain.",
             params: P { $0.fade = 0.1; $0.ti = -0.12; $0.sh = (160, 0.1); $0.hl = (50, 0.12); $0.sat = 0.8; $0.c = 0.05; $0.gr = 0.5 }),
        Look(id: "cross", name: "Cross", cats: ["Film", "Vibrant"], about: "Cross-processed: lifted blues, yellow highlights, high contrast.",
             params: P { $0.lift = [0, 0, 0.06]; $0.gain = [1, 1.02, 0.85]; $0.c = 0.3; $0.sat = 1.15; $0.hl = (60, 0.1) }),
        Look(id: "matinee", name: "Matinee", cats: ["Film", "Warm"], about: "Warm cinema print with a little grain.",
             params: P { $0.fade = 0.05; $0.t = 0.15; $0.c = 0.15; $0.sh = (20, 0.06); $0.gr = 0.3 }),
        Look(id: "daybreak", name: "Daybreak", cats: ["Bright", "Landscape", "Warm"], about: "Peach morning light with cool shade.",
             params: P { $0.ex = 0.15; $0.hl = (30, 0.12); $0.sh = (220, 0.06); $0.vib = 0.2 }),
        Look(id: "overcast", name: "Overcast", cats: ["Faded", "Cool", "Landscape"], about: "Quiet grey-day palette, soft and cool.",
             params: P { $0.sat = 0.75; $0.fade = 0.06; $0.t = -0.12; $0.c = 0.05 }),
        Look(id: "frost", name: "Frost", cats: ["Cool", "Bright"], about: "Icy blue-white winter light.",
             params: P { $0.t = -0.35; $0.sat = 0.8; $0.ex = 0.15; $0.hi = 0.05; $0.b = (5, 1.1) }),
        Look(id: "saffron", name: "Saffron", cats: ["Warm", "Vibrant"], about: "Spice-market oranges and golden greens.",
             params: P { $0.t = 0.2; $0.o = (5, 1.25); $0.g = (-20, 1.1); $0.c = 0.2 }),
        Look(id: "dusk", name: "Dusk", cats: ["Dark", "Cool"], about: "Violet shadows and the last warm light.",
             params: P { $0.ex = -0.15; $0.sh = (250, 0.15); $0.hl = (25, 0.08); $0.c = 0.15; $0.vg = 0.35 }),
        Look(id: "lagoon", name: "Lagoon", cats: ["Vibrant", "Landscape", "Cool"], about: "Tropical turquoise water and bright foliage.",
             params: P { $0.b = (-25, 1.3); $0.g = (25, 1.1); $0.vib = 0.3; $0.c = 0.1 }),
        Look(id: "smoke", name: "Smoke", cats: ["Dark", "Faded"], about: "Desaturated, hazy and low-key.",
             params: P { $0.ex = -0.15; $0.fade = 0.08; $0.sat = 0.6; $0.c = 0.1; $0.vg = 0.3; $0.gr = 0.3 }),
        Look(id: "clean", name: "Clean", cats: ["Bright"], about: "A light all-round polish that suits almost anything.",
             params: P { $0.c = 0.1; $0.vib = 0.15; $0.st = 0.2 }),
        Look(id: "punch", name: "Punch", cats: ["Vibrant"], about: "Bold colour and contrast with strong detail.",
             params: P { $0.c = 0.3; $0.vib = 0.4; $0.st = 0.4 }),
        Look(id: "desert", name: "Desert", cats: ["Warm", "Landscape", "Faded"], about: "Sun-bleached sand tones and dusty skies.",
             params: P { $0.t = 0.25; $0.fade = 0.04; $0.o = (8, 1.1); $0.b = (-10, 0.8); $0.c = 0.1 }),
    ]
}

// MARK: - Colour grading

private func clamp01(_ x: Double) -> Double { x < 0 ? 0 : (x > 1 ? 1 : x) }
private func luma(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

private func rgbToHsv(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
    let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
    var h = 0.0
    if d > 1e-6 {
        if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) }
        else if mx == g { h = (b - r) / d + 2 }
        else { h = (r - g) / d + 4 }
        h *= 60
        if h < 0 { h += 360 }
    }
    return (h, mx > 0 ? d / mx : 0, mx)
}

private func hsvToRgb(_ h0: Double, _ s: Double, _ v: Double) -> (Double, Double, Double) {
    var h = h0.truncatingRemainder(dividingBy: 360)
    if h < 0 { h += 360 }
    let c = v * s
    let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
    let m = v - c
    let rgb: (Double, Double, Double)
    switch h {
    case ..<60: rgb = (c, x, 0)
    case ..<120: rgb = (x, c, 0)
    case ..<180: rgb = (0, c, x)
    case ..<240: rgb = (0, x, c)
    case ..<300: rgb = (x, 0, c)
    default: rgb = (c, 0, x)
    }
    return (rgb.0 + m, rgb.1 + m, rgb.2 + m)
}

private func curve(_ x0: Double, _ k: Double) -> Double {
    let x = clamp01(x0)
    return x < 0.5 ? 0.5 * pow(2 * x, k) : 1 - 0.5 * pow(2 - 2 * x, k)
}

private func band(_ h: Double, _ center: Double, _ width: Double = 45) -> Double {
    var d = abs(h - center)
    d = min(d, 360 - d)
    return d < width ? 0.5 * (1 + cos(Double.pi * d / width)) : 0
}

private func toneOffset(_ hue: Double) -> (Double, Double, Double) {
    let (r, g, b) = hsvToRgb(hue, 1, 1)
    let l = luma(r, g, b)
    return (r - l, g - l, b - l)
}

func grade(_ p: StyleParams, _ r0: Double, _ g0: Double, _ b0: Double) -> (Double, Double, Double) {
    var r = r0, g = g0, b = b0
    r *= 1 + 0.12 * p.t; b *= 1 - 0.12 * p.t
    g *= 1 - 0.06 * p.ti; r *= 1 + 0.03 * p.ti; b *= 1 + 0.03 * p.ti
    if p.ex != 0 { let m = pow(2, p.ex); r *= m; g *= m; b *= m }
    if p.lift != nil || p.gain != nil {
        let L = p.lift ?? [0, 0, 0], G = p.gain ?? [1, 1, 1]
        r = G[0] * (r + L[0] * (1 - r)); g = G[1] * (g + L[1] * (1 - g)); b = G[2] * (b + L[2] * (1 - b))
    }
    if p.c != 0 { let k = 1 + p.c; r = curve(r, k); g = curve(g, k); b = curve(b, k) }
    r = clamp01(r); g = clamp01(g); b = clamp01(b)
    if p.o != nil || p.g != nil || p.b != nil {
        var (h, s, v) = rgbToHsv(r, g, b)
        for (q, center) in [(p.o, 30.0), (p.g, 110.0), (p.b, 215.0)] {
            guard let q else { continue }
            let w = band(h, center)
            if w > 0 { h += q.0 * w; s = clamp01(s * (1 + (q.1 - 1) * w)) }
        }
        (r, g, b) = hsvToRgb(h, s, v)
    }
    if p.sat != nil || p.vib != 0 {
        let l = luma(r, g, b), s = max(r, g, b) - min(r, g, b)
        let f = (p.sat ?? 1) * (1 + p.vib * (1 - s))
        r = l + (r - l) * f; g = l + (g - l) * f; b = l + (b - l) * f
    }
    if let m = p.mono { let l = r * m[0] + g * m[1] + b * m[2]; r = l; g = l; b = l }
    if p.sh != nil || p.hl != nil {
        let l = clamp01(luma(r, g, b))
        if let sh = p.sh { let c = toneOffset(sh.0), w = (1 - l) * (1 - l) * sh.1 * 1.4; r += c.0 * w; g += c.1 * w; b += c.2 * w }
        if let hl = p.hl { let c = toneOffset(hl.0), w = l * l * hl.1 * 1.4; r += c.0 * w; g += c.1 * w; b += c.2 * w }
    }
    if p.fade != 0 || p.hi != 0 { let s = 1 - p.fade - p.hi; r = p.fade + r * s; g = p.fade + g * s; b = p.fade + b * s }
    return (clamp01(r), clamp01(g), clamp01(b))
}

// MARK: - Cubes

enum Cubes {
    static let size = 33
    private static var cache: [String: Data] = [:]
    private static let lock = NSLock()

    /// RGB floats, red fastest, for writing .cube files.
    static func rgb(for look: Look) -> CubeLUT {
        if let lut = look.lut { return lut }
        let n = size
        var out = [Float](repeating: 0, count: n * n * n * 3)
        var i = 0
        for bi in 0..<n {
            for gi in 0..<n {
                for ri in 0..<n {
                    let c = grade(look.params, Double(ri) / Double(n - 1), Double(gi) / Double(n - 1), Double(bi) / Double(n - 1))
                    out[i] = Float(c.0); out[i + 1] = Float(c.1); out[i + 2] = Float(c.2)
                    i += 3
                }
            }
        }
        return CubeLUT(size: n, data: out)
    }

    /// RGBA Float32 data for CIColorCubeWithColorSpace.
    static func ciData(for look: Look) -> (Int, Data) {
        lock.lock()
        if let d = cache[look.id] { lock.unlock(); return (look.lut?.size ?? size, d) }
        lock.unlock()
        let lut = rgb(for: look)
        let count = lut.size * lut.size * lut.size
        var rgba = [Float](repeating: 1, count: count * 4)
        for k in 0..<count {
            rgba[k * 4] = lut.data[k * 3]
            rgba[k * 4 + 1] = lut.data[k * 3 + 1]
            rgba[k * 4 + 2] = lut.data[k * 3 + 2]
        }
        let data = rgba.withUnsafeBufferPointer { Data(buffer: $0) }
        lock.lock(); cache[look.id] = data; lock.unlock()
        return (lut.size, data)
    }

    static func forget(_ id: String) { lock.lock(); cache[id] = nil; lock.unlock() }

    static func parse(_ text: String) throws -> CubeLUT {
        var n = 0
        var lo: [Float] = [0, 0, 0], hi: [Float] = [1, 1, 1]
        var vals: [Float] = []
        vals.reserveCapacity(110_000)
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let t = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let first = t.first else { continue }
            switch first {
            case "LUT_3D_SIZE": n = Int(t.count > 1 ? t[1] : "") ?? 0
            case "LUT_1D_SIZE": throw CubeError.message("1D LUTs aren’t supported.")
            case "DOMAIN_MIN": lo = t.dropFirst().prefix(3).compactMap { Float($0) }
            case "DOMAIN_MAX": hi = t.dropFirst().prefix(3).compactMap { Float($0) }
            default:
                if t.count >= 3, let a = Float(t[0]), let b = Float(t[1]), let c = Float(t[2]) { vals += [a, b, c] }
            }
        }
        guard n >= 2, n <= 129, vals.count >= n * n * n * 3, lo.count == 3, hi.count == 3 else {
            throw CubeError.message("This isn’t a 3D .cube LUT.")
        }
        var out = [Float](repeating: 0, count: n * n * n * 3)
        for i in 0..<out.count {
            let c = i % 3
            let span = hi[c] - lo[c]
            out[i] = (vals[i] - lo[c]) / (span == 0 ? 1 : span)
        }
        return CubeLUT(size: n, data: out)
    }

    static func text(for look: Look) -> String {
        let lut = rgb(for: look)
        var s = "TITLE \"\(look.name.replacingOccurrences(of: "\"", with: ""))\"\n# Made with Mickbook\nLUT_3D_SIZE \(lut.size)\nDOMAIN_MIN 0 0 0\nDOMAIN_MAX 1 1 1\n"
        s.reserveCapacity(lut.data.count * 10)
        var i = 0
        while i < lut.data.count {
            s += String(format: "%.6f %.6f %.6f\n", lut.data[i], lut.data[i + 1], lut.data[i + 2])
            i += 3
        }
        return s
    }
}

enum CubeError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
}
