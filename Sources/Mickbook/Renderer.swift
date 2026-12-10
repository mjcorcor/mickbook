import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UniformTypeIdentifiers

struct Adjust: Equatable {
    var strength = 100.0
    var exposure = 0.0
    var structure = 0.0
    var sharpen = 0.0
    var vignette = 0.0
    var grain = 0.0

    /// The defaults a style brings with it.
    static func defaults(for look: Look, keeping a: Adjust = Adjust()) -> Adjust {
        var r = a
        r.structure = (look.params.st * 100).rounded()
        r.vignette = (look.params.vg * 100).rounded()
        r.grain = (look.params.gr * 100).rounded()
        return r
    }
}

final class Renderer {
    static let shared = Renderer()
    let context = CIContext(options: [.cacheIntermediates: false])
    let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// The full pipeline: structure, sharpen, exposure, colour cube (mixed by strength), vignette, grain.
    func apply(_ input: CIImage, look: Look, adj: Adjust) -> CIImage {
        let ext = input.extent
        let longEdge = max(ext.width, ext.height)
        var img = input

        if adj.structure > 0 {
            let f = CIFilter.unsharpMask()
            f.inputImage = img.clampedToExtent()
            f.radius = Float(longEdge * 0.015)
            f.intensity = Float(adj.structure / 100 * 0.8)
            img = (f.outputImage ?? img).cropped(to: ext)
        }
        if adj.sharpen > 0 {
            let f = CIFilter.sharpenLuminance()
            f.inputImage = img.clampedToExtent()
            f.sharpness = Float(adj.sharpen / 100 * 1.5)
            img = (f.outputImage ?? img).cropped(to: ext)
        }
        if adj.exposure != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = img
            f.ev = Float(adj.exposure / 50)
            img = f.outputImage ?? img
        }
        if look.id != "none" && adj.strength > 0 {
            let (n, data) = Cubes.ciData(for: look)
            let cube = CIFilter.colorCubeWithColorSpace()
            cube.inputImage = img
            cube.cubeDimension = Float(n)
            cube.cubeData = data
            cube.colorSpace = sRGB
            if let graded = cube.outputImage {
                if adj.strength >= 100 {
                    img = graded
                } else {
                    let mix = CIFilter.dissolveTransition()
                    mix.inputImage = img
                    mix.targetImage = graded
                    mix.time = Float(adj.strength / 100)
                    img = mix.outputImage ?? graded
                }
            }
        }
        if adj.vignette > 0 {
            let f = CIFilter.vignetteEffect()
            f.inputImage = img
            f.center = CGPoint(x: ext.midX, y: ext.midY)
            f.radius = Float(hypot(ext.width, ext.height) / 2 * 0.55)
            f.intensity = Float(adj.vignette / 100)
            f.falloff = 0.65
            img = f.outputImage ?? img
        }
        if adj.grain > 0, let noise = CIFilter.randomGenerator().outputImage {
            let k = CGFloat(adj.grain / 100 * 0.5)
            let scale = max(1, longEdge / 1600)
            let m = CIFilter.colorMatrix()
            m.inputImage = noise.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            m.rVector = CIVector(x: k, y: 0, z: 0, w: 0)
            m.gVector = CIVector(x: k, y: 0, z: 0, w: 0)
            m.bVector = CIVector(x: k, y: 0, z: 0, w: 0)
            m.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            m.biasVector = CIVector(x: 0.5 - k / 2, y: 0.5 - k / 2, z: 0.5 - k / 2, w: 1)
            if let grain = m.outputImage?.transformed(by: CGAffineTransform(translationX: ext.minX, y: ext.minY)).cropped(to: ext) {
                let blend = CIFilter.overlayBlendMode()
                blend.inputImage = grain
                blend.backgroundImage = img
                img = blend.outputImage ?? img
            }
        }
        return img.cropped(to: ext)
    }

    func cgImage(_ image: CIImage, colorSpace: CGColorSpace? = nil) -> CGImage? {
        context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: colorSpace ?? sRGB)
    }

    /// A small landscape made of gradients, used for style thumbnails before any photo is open.
    static let sample: CIImage = {
        let size: CGFloat = 200
        let sky = CIFilter.linearGradient()
        sky.point0 = CGPoint(x: 0, y: size); sky.color0 = CIColor(red: 0.21, green: 0.35, blue: 0.56)
        sky.point1 = CGPoint(x: 0, y: size * 0.42); sky.color1 = CIColor(red: 0.96, green: 0.68, blue: 0.45)
        let sun = CIFilter.radialGradient()
        sun.center = CGPoint(x: size * 0.66, y: size * 0.46); sun.radius0 = 5; sun.radius1 = 60
        sun.color0 = CIColor(red: 1, green: 0.95, blue: 0.8, alpha: 1); sun.color1 = CIColor(red: 1, green: 0.8, blue: 0.5, alpha: 0)
        let hills = CIFilter.linearGradient()
        hills.point0 = CGPoint(x: 0, y: size * 0.45); hills.color0 = CIColor(red: 0.30, green: 0.38, blue: 0.47)
        hills.point1 = CGPoint(x: 0, y: size * 0.3); hills.color1 = CIColor(red: 0.18, green: 0.27, blue: 0.33)
        let grass = CIFilter.linearGradient()
        grass.point0 = CGPoint(x: 0, y: size * 0.3); grass.color0 = CIColor(red: 0.45, green: 0.58, blue: 0.22)
        grass.point1 = CGPoint(x: 0, y: 0); grass.color1 = CIColor(red: 0.15, green: 0.24, blue: 0.10)
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        let base = sun.outputImage!.composited(over: sky.outputImage!)
        let mid = hills.outputImage!.cropped(to: CGRect(x: 0, y: size * 0.3, width: size, height: size * 0.14)).composited(over: base)
        return grass.outputImage!.cropped(to: CGRect(x: 0, y: 0, width: size, height: size * 0.3)).composited(over: mid).cropped(to: rect)
    }()
}

// MARK: - Loading

struct PhotoItem: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let preview: CIImage      // up to 2048 px, upright
    let square: CIImage       // 200 px centre crop for style thumbnails
    let strip: NSImage        // filmstrip thumbnail
    var lookID = "none"
    var adj = Adjust()

    static func load(_ url: URL) -> PhotoItem? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let preview = CIImage(cgImage: cg)
        let e = preview.extent
        let side = min(e.width, e.height)
        let crop = preview.cropped(to: CGRect(x: e.midX - side / 2, y: e.midY - side / 2, width: side, height: side))
            .transformed(by: CGAffineTransform(translationX: -(e.midX - side / 2), y: -(e.midY - side / 2)))
        let s = 200 / side
        let square = crop.transformed(by: CGAffineTransform(scaleX: s, y: s))
        let stripOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 220,
        ]
        let stripCG = CGImageSourceCreateThumbnailAtIndex(src, 0, stripOpts as CFDictionary) ?? cg
        let strip = NSImage(cgImage: stripCG, size: NSSize(width: stripCG.width, height: stripCG.height))
        return PhotoItem(url: url, name: url.lastPathComponent, preview: preview, square: square, strip: strip)
    }
}

// MARK: - Export

enum ExportFormat: String, CaseIterable, Identifiable {
    case jpeg = "JPEG", heic = "HEIC", png = "PNG", tiff = "TIFF"
    var id: String { rawValue }
    var type: UTType {
        switch self {
        case .jpeg: return .jpeg
        case .heic: return .heic
        case .png: return .png
        case .tiff: return .tiff
        }
    }
    var ext: String {
        switch self {
        case .jpeg: return "jpg"
        case .heic: return "heic"
        case .png: return "png"
        case .tiff: return "tif"
        }
    }
    var lossy: Bool { self == .jpeg || self == .heic }
}

struct ExportJob {
    let photo: PhotoItem
    let look: Look
}

enum Exporter {
    /// Renders one photo at full resolution and writes it, keeping its metadata.
    static func write(_ job: ExportJob, to dest: URL, format: ExportFormat, quality: Double, maxEdge: Int) throws {
        guard let full = CIImage(contentsOf: job.photo.url, options: [.applyOrientationProperty: true]) else {
            throw CubeError.message("Couldn’t read \(job.photo.name).")
        }
        var input = full.transformed(by: CGAffineTransform(translationX: -full.extent.minX, y: -full.extent.minY))
        let long = max(input.extent.width, input.extent.height)
        if maxEdge > 0 && long > CGFloat(maxEdge) {
            let f = CIFilter.lanczosScaleTransform()
            f.inputImage = input
            f.scale = Float(CGFloat(maxEdge) / long)
            f.aspectRatio = 1
            input = f.outputImage ?? input
            input = input.cropped(to: input.extent.integral)
        }
        let r = Renderer.shared
        let out = r.apply(input, look: job.look, adj: job.photo.adj)
        var space = r.sRGB
        if let cs = full.colorSpace, cs.model == .rgb { space = cs }
        guard let cg = r.cgImage(out, colorSpace: space) else { throw CubeError.message("Couldn’t render \(job.photo.name).") }

        var props: [CFString: Any] = [:]
        if let src = CGImageSourceCreateWithURL(job.photo.url as CFURL, nil),
           let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            props = p
        }
        props[kCGImagePropertyOrientation] = 1
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            tiff[kCGImagePropertyTIFFSoftware] = "Mickbook"
            props[kCGImagePropertyTIFFDictionary] = tiff
        }
        for k in [kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth, kCGImagePropertyColorModel, kCGImagePropertyProfileName] {
            props[k] = nil
        }
        if format.lossy { props[kCGImageDestinationLossyCompressionQuality] = quality / 100 }

        guard let d = CGImageDestinationCreateWithURL(dest as CFURL, format.type.identifier as CFString, 1, nil) else {
            throw CubeError.message("This Mac can’t write \(format.rawValue) files.")
        }
        CGImageDestinationAddImage(d, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw CubeError.message("Couldn’t save \(dest.lastPathComponent).") }
    }

    static func fileName(for job: ExportJob, format: ExportFormat) -> String {
        let base = job.photo.url.deletingPathExtension().lastPathComponent
        let suffix = job.look.id == "none" ? "" : "-" + job.look.name.filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }
        return base + suffix + "." + format.ext
    }

    static func uniqueURL(in folder: URL, name: String) -> URL {
        var url = folder.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    /// For the Share button: a JPEG in a temporary folder.
    static func temporaryJPEG(_ job: ExportJob) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Mickbook Share", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(fileName(for: job, format: .jpeg))
        try? FileManager.default.removeItem(at: url)
        try write(job, to: url, format: .jpeg, quality: 92, maxEdge: 0)
        return url
    }
}
