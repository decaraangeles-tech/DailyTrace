import Foundation
import MapKit
import UIKit

// MARK: - Shared Overzoom Cropping Helper (Prevents Blank Grid When Zooming Past z=18)

private enum TileOverzoomHelper {
    static func cropAndUpscale(
        parentPngData: Data,
        parentZ: Int,
        targetPath: MKTileOverlayPath,
        outputSize: Int = 512
    ) -> Data? {
        guard targetPath.z > parentZ,
              let image = UIImage(data: parentPngData),
              let cg = image.cgImage else {
            return nil
        }

        let delta = targetPath.z - parentZ
        let divisor = 1 << delta
        let subX = targetPath.x & (divisor - 1)
        let subY = targetPath.y & (divisor - 1)

        let srcW = CGFloat(cg.width)
        let srcH = CGFloat(cg.height)
        let tileW = srcW / CGFloat(divisor)
        let tileH = srcH / CGFloat(divisor)

        // CGImage.cropping uses top-left origin matching Slippy XYZ tile Y (top=0, bottom=divisor-1)
        let cropRect = CGRect(
            x: CGFloat(subX) * tileW,
            y: CGFloat(subY) * tileH,
            width: tileW,
            height: tileH
        ).integral

        guard cropRect.width >= 1, cropRect.height >= 1,
              let cropped = cg.cropping(to: cropRect) else {
            return nil
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: outputSize, height: outputSize), format: format)
        let scaled = renderer.image { ctx in
            ctx.cgContext.interpolationQuality = .high
            UIImage(cgImage: cropped).draw(in: CGRect(x: 0, y: 0, width: outputSize, height: outputSize))
        }
        return scaled.pngData()
    }
}

// MARK: - Editorial Base Map Tile Overlay (Exact Android v2.9.0 + Seamless z=19..21 Overzoom)

final class EditorialBaseTileOverlay: MKTileOverlay {
    let isDark: Bool

    private static let nativeMaxZ = 18

    private static let memoryCache: NSCache<NSString, NSData> = {
        let c = NSCache<NSString, NSData>()
        c.countLimit = 280
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10.0
        cfg.timeoutIntervalForResource = 15.0
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg)
    }()

    static func clearMemoryCache() {
        memoryCache.removeAllObjects()
    }

    private let diskCacheDir: URL

    init(isDark: Bool) {
        self.isDark = isDark
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = isDark ? "editorial_dark_v4" : "editorial_light_v4"
        self.diskCacheDir = caches.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: self.diskCacheDir, withIntermediateDirectories: true)

        super.init(urlTemplate: nil)
        self.canReplaceMapContent = true
        self.minimumZ = 3
        self.maximumZ = 22
        self.tileSize = CGSize(width: 256, height: 256)
    }

    private func baseURL(z: Int, x: Int, y: Int) -> URL {
        let hostIdx = ((x + y) & 0x7FFFFFFF) % 4 + 1
        let urlStr = "https://wprd0\(hostIdx).is.autonavi.com/appmaptile?lang=zh_cn&size=1&scl=2&style=7&x=\(x)&y=\(y)&z=\(z)"
        return URL(string: urlStr)!
    }

    override func url(forTilePath path: MKTileOverlayPath) -> URL {
        let clampedZ = min(path.z, Self.nativeMaxZ)
        let shift = max(0, path.z - clampedZ)
        return baseURL(z: clampedZ, x: path.x >> shift, y: path.y >> shift)
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let cacheKey = "\(isDark ? "d" : "l")_\(path.z)_\(path.x)_\(path.y)" as NSString
        if let cached = Self.memoryCache.object(forKey: cacheKey) {
            result(cached as Data, nil)
            return
        }

        // Overzoom beyond AMap native z=18 by cropping the cached/fetched z=18 parent tile
        if path.z > Self.nativeMaxZ {
            let shift = path.z - Self.nativeMaxZ
            let parentPath = MKTileOverlayPath(
                x: path.x >> shift,
                y: path.y >> shift,
                z: Self.nativeMaxZ,
                contentScaleFactor: path.contentScaleFactor
            )
            loadNativeTile(z: parentPath.z, x: parentPath.x, y: parentPath.y) { parentData, err in
                guard let parentData else {
                    // Fallback to z=17 if z=18 unavailable in rural regions
                    let shift17 = path.z - 17
                    self.loadNativeTile(z: 17, x: path.x >> shift17, y: path.y >> shift17) { data17, err17 in
                        guard let data17 else {
                            result(nil, err ?? err17)
                            return
                        }
                        DispatchQueue.global(qos: .userInitiated).async {
                            if let upscaled = TileOverzoomHelper.cropAndUpscale(parentPngData: data17, parentZ: 17, targetPath: path) {
                                Self.memoryCache.setObject(upscaled as NSData, forKey: cacheKey, cost: upscaled.count)
                                result(upscaled, nil)
                            } else {
                                result(nil, nil)
                            }
                        }
                    }
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    if let upscaled = TileOverzoomHelper.cropAndUpscale(parentPngData: parentData, parentZ: Self.nativeMaxZ, targetPath: path) {
                        Self.memoryCache.setObject(upscaled as NSData, forKey: cacheKey, cost: upscaled.count)
                        result(upscaled, nil)
                    } else {
                        result(nil, nil)
                    }
                }
            }
            return
        }

        loadNativeTile(z: path.z, x: path.x, y: path.y) { data, error in
            if let data {
                result(data, nil)
            } else if path.z == Self.nativeMaxZ {
                // Rural z=18 fallback to overzoomed z=17
                self.loadNativeTile(z: 17, x: path.x >> 1, y: path.y >> 1) { data17, err17 in
                    guard let data17 else {
                        result(nil, error ?? err17)
                        return
                    }
                    DispatchQueue.global(qos: .userInitiated).async {
                        if let upscaled = TileOverzoomHelper.cropAndUpscale(parentPngData: data17, parentZ: 17, targetPath: path) {
                            Self.memoryCache.setObject(upscaled as NSData, forKey: cacheKey, cost: upscaled.count)
                            result(upscaled, nil)
                        } else {
                            result(nil, nil)
                        }
                    }
                }
            } else {
                result(nil, error)
            }
        }
    }

    private func loadNativeTile(z: Int, x: Int, y: Int, completion: @escaping (Data?, Error?) -> Void) {
        let cacheKey = "\(isDark ? "d" : "l")_\(z)_\(x)_\(y)" as NSString
        if let cached = Self.memoryCache.object(forKey: cacheKey) {
            completion(cached as Data, nil)
            return
        }

        let fileURL = diskCacheDir.appendingPathComponent("\(z)_\(x)_\(y).png")
        if let diskData = try? Data(contentsOf: fileURL), !diskData.isEmpty {
            Self.memoryCache.setObject(diskData as NSData, forKey: cacheKey, cost: diskData.count)
            completion(diskData, nil)
            return
        }

        var request = URLRequest(url: baseURL(z: z, x: x, y: y))
        request.setValue("DailyTraceiOS/2.9", forHTTPHeaderField: "User-Agent")

        let dark = self.isDark
        let targetFileURL = fileURL
        Self.session.dataTask(with: request) { data, response, error in
            if let error {
                completion(nil, error)
                return
            }
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let rawData = data,
                  rawData.count > 100 else {
                completion(nil, nil)
                return
            }

            DispatchQueue.global(qos: .userInitiated).async {
                guard let processed = Self.remapEditorialPalette(imageData: rawData, isDark: dark) else {
                    completion(nil, nil)
                    return
                }
                Self.memoryCache.setObject(processed as NSData, forKey: cacheKey, cost: processed.count)
                try? processed.write(to: targetFileURL, options: .atomic)
                completion(processed, nil)
            }
        }.resume()
    }

    /// Exact port of Android v2.9.0 `EditorialTileProvider.remapEditorialPalette`
    static func remapEditorialPalette(imageData: Data, isDark: Bool) -> Data? {
        guard let image = UIImage(data: imageData), let cgImage = image.cgImage else {
            return nil
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        let totalBytes = height * bytesPerRow
        var pixels = [UInt8](repeating: 0, count: totalBytes)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let ctx = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let landR: Double = isDark ? 21.0 : 226.0
        let landG: Double = isDark ? 27.0 : 234.0
        let landB: Double = isDark ? 35.0 : 239.0

        let roadR: Double = isDark ? 40.0 : 255.0
        let roadG: Double = isDark ? 50.0 : 255.0
        let roadB: Double = isDark ? 64.0 : 255.0

        let waterR: Double = isDark ? 21.0 : 122.0
        let waterG: Double = isDark ? 43.0 : 188.0
        let waterB: Double = isDark ? 66.0 : 240.0

        let greenR: Double = isDark ? 28.0 : 181.0
        let greenG: Double = isDark ? 52.0 : 230.0
        let greenB: Double = isDark ? 39.0 : 134.0

        let bldgDR: Double = isDark ? 10.0 : -22.0
        let bldgDG: Double = isDark ? 12.0 : -20.0
        let bldgDB: Double = isDark ? 14.0 : -16.0

        @inline(__always)
        func clampByte(_ v: Double) -> UInt8 {
            if v <= 0.0 { return 0 }
            if v >= 255.0 { return 255 }
            return UInt8(v + 0.5)
        }

        @inline(__always)
        func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
            a + (b - a) * t
        }

        var i = 0
        while i < totalBytes {
            let r = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let b = Int(pixels[i + 2])

            let outR: Double
            let outG: Double
            let outB: Double

            if r >= 249 && g >= 249 && b >= 247 {
                outR = roadR
                outG = roadG
                outB = roadB
            } else if (b - r) >= 18 && b >= 180 {
                let t = min(max(Double(b - r) / 70.0, 0.0), 1.0)
                outR = lerp(landR, waterR, t)
                outG = lerp(landG, waterG, t)
                outB = lerp(landB, waterB, t)
            } else if (g - r) >= 6 && (g - b) >= 12 {
                let t = min(max(Double(g - b) / 65.0, 0.0), 1.0)
                outR = lerp(landR, greenR, t)
                outG = lerp(landG, greenG, t)
                outB = lerp(landB, greenB, t)
            } else if (r - b) >= 22 && (g - b) >= 12 && r >= 195 {
                let t = min(max(Double(r - b) / 42.0, 0.0), 1.0)
                outR = lerp(landR, roadR, t)
                outG = lerp(landG, roadG, t)
                outB = lerp(landB, roadB, t)
            } else if r < 238 && abs(r - g) <= 12 && abs(g - b) <= 16 {
                let avg = Double(r + g + b) / 3.0
                let t = min(max((238.0 - avg) / 60.0, 0.0), 1.0)
                outR = landR + bldgDR * t
                outG = landG + bldgDG * t
                outB = landB + bldgDB * t
            } else if r >= 245 && g >= 243 && b >= 244 {
                outR = lerp(landR, roadR, 0.72)
                outG = lerp(landG, roadG, 0.72)
                outB = lerp(landB, roadB, 0.72)
            } else {
                outR = landR
                outG = landG
                outB = landB
            }

            pixels[i] = clampByte(outR)
            pixels[i + 1] = clampByte(outG)
            pixels[i + 2] = clampByte(outB)
            pixels[i + 3] = 255
            i += 4
        }

        guard let outCg = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCg).pngData()
    }
}

// MARK: - Quad-Retina Label Tile Overlay (Exact Android v2.9.0 + Seamless z=19..21 Overzoom)

final class QuadRetinaLabelTileOverlay: MKTileOverlay {
    let isDark: Bool

    private static let nativeMaxZ = 18

    private static let memoryCache: NSCache<NSString, NSData> = {
        let c = NSCache<NSString, NSData>()
        c.countLimit = 220
        c.totalCostLimit = 44 * 1024 * 1024
        return c
    }()

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8.0
        cfg.timeoutIntervalForResource = 12.0
        cfg.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: cfg)
    }()

    static func clearMemoryCache() {
        memoryCache.removeAllObjects()
    }

    private let diskCacheDir: URL

    init(isDark: Bool) {
        self.isDark = isDark
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = isDark ? "retina_labels_dark_v4" : "retina_labels_light_v4"
        self.diskCacheDir = caches.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: self.diskCacheDir, withIntermediateDirectories: true)

        super.init(urlTemplate: nil)
        self.canReplaceMapContent = false
        self.minimumZ = 3
        self.maximumZ = 22
        self.tileSize = CGSize(width: 256, height: 256)
    }

    private func labelURL(z: Int, x: Int, y: Int) -> URL {
        let hostIdx = ((x + y) & 0x7FFFFFFF) % 4 + 1
        let urlStr = "https://wprd0\(hostIdx).is.autonavi.com/appmaptile?lang=zh_cn&size=1&scl=1&style=8&ltype=4&x=\(x)&y=\(y)&z=\(z)"
        return URL(string: urlStr)!
    }

    override func loadTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let cacheKey = "lbl_\(isDark ? "d" : "l")_\(path.z)_\(path.x)_\(path.y)" as NSString
        if let cached = Self.memoryCache.object(forKey: cacheKey) {
            result(cached as Data, nil)
            return
        }

        if path.z > Self.nativeMaxZ {
            let shift = path.z - Self.nativeMaxZ
            let parentPath = MKTileOverlayPath(
                x: path.x >> shift,
                y: path.y >> shift,
                z: Self.nativeMaxZ,
                contentScaleFactor: path.contentScaleFactor
            )
            loadNativeLabelTile(at: parentPath) { parentData, _ in
                if let parentData {
                    DispatchQueue.global(qos: .userInitiated).async {
                        if let upscaled = TileOverzoomHelper.cropAndUpscale(parentPngData: parentData, parentZ: Self.nativeMaxZ, targetPath: path) {
                            Self.memoryCache.setObject(upscaled as NSData, forKey: cacheKey, cost: upscaled.count)
                            result(upscaled, nil)
                        } else {
                            result(nil, nil)
                        }
                    }
                    return
                }
                // Fallback to z=17 labels if z=18 label tile is unavailable
                let shift17 = path.z - 17
                let parent17 = MKTileOverlayPath(
                    x: path.x >> shift17,
                    y: path.y >> shift17,
                    z: 17,
                    contentScaleFactor: path.contentScaleFactor
                )
                self.loadNativeLabelTile(at: parent17) { data17, _ in
                    guard let data17 else {
                        result(nil, nil)
                        return
                    }
                    DispatchQueue.global(qos: .userInitiated).async {
                        if let upscaled = TileOverzoomHelper.cropAndUpscale(parentPngData: data17, parentZ: 17, targetPath: path) {
                            Self.memoryCache.setObject(upscaled as NSData, forKey: cacheKey, cost: upscaled.count)
                            result(upscaled, nil)
                        } else {
                            result(nil, nil)
                        }
                    }
                }
            }
            return
        }

        loadNativeLabelTile(at: path, result: result)
    }

    private func loadNativeLabelTile(at path: MKTileOverlayPath, result: @escaping (Data?, Error?) -> Void) {
        let cacheKey = "lbl_\(isDark ? "d" : "l")_\(path.z)_\(path.x)_\(path.y)" as NSString
        if let cached = Self.memoryCache.object(forKey: cacheKey) {
            result(cached as Data, nil)
            return
        }

        let fileURL = diskCacheDir.appendingPathComponent("\(path.z)_\(path.x)_\(path.y).png")
        if let diskData = try? Data(contentsOf: fileURL), !diskData.isEmpty {
            Self.memoryCache.setObject(diskData as NSData, forKey: cacheKey, cost: diskData.count)
            result(diskData, nil)
            return
        }

        let dark = self.isDark
        let targetFileURL = fileURL

        if path.z >= Self.nativeMaxZ {
            fetchImage(z: Self.nativeMaxZ, x: path.x, y: path.y) { img in
                guard let img else {
                    result(nil, nil)
                    return
                }
                DispatchQueue.global(qos: .userInitiated).async {
                    guard let out = Self.polishSingleTile(image: img, isDark: dark) else {
                        result(nil, nil)
                        return
                    }
                    Self.memoryCache.setObject(out as NSData, forKey: cacheKey, cost: out.count)
                    try? out.write(to: targetFileURL, options: .atomic)
                    result(out, nil)
                }
            }
            return
        }

        // Fetch 2x2 sub-tiles at z+1 and stitch into 512x512 Retina label tile
        let childZ = path.z + 1
        let baseX = path.x * 2
        let baseY = path.y * 2
        let group = DispatchGroup()
        let lock = NSLock()
        var subImages: [UIImage?] = [nil, nil, nil, nil]

        let offsets = [(0, 0, 0), (1, 1, 0), (2, 0, 1), (3, 1, 1)]
        for (idx, dx, dy) in offsets {
            group.enter()
            fetchImage(z: childZ, x: baseX + dx, y: baseY + dy) { img in
                lock.lock()
                subImages[idx] = img
                lock.unlock()
                group.leave()
            }
        }

        group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
            guard subImages.contains(where: { $0 != nil }) else {
                result(nil, nil)
                return
            }
            guard let out = Self.stitchAndPolishQuad(subImages: subImages, isDark: dark) else {
                result(nil, nil)
                return
            }
            Self.memoryCache.setObject(out as NSData, forKey: cacheKey, cost: out.count)
            try? out.write(to: targetFileURL, options: .atomic)
            result(out, nil)
        }
    }

    private func fetchImage(z: Int, x: Int, y: Int, completion: @escaping (UIImage?) -> Void) {
        var req = URLRequest(url: labelURL(z: z, x: x, y: y))
        req.setValue("DailyTraceiOS/2.9", forHTTPHeaderField: "User-Agent")
        Self.session.dataTask(with: req) { data, resp, _ in
            guard let http = resp as? HTTPURLResponse,
                  http.statusCode == 200,
                  let data,
                  let img = UIImage(data: data) else {
                completion(nil)
                return
            }
            completion(img)
        }.resume()
    }

    private static func polishSingleTile(image: UIImage, isDark: Bool) -> Data? {
        renderAndPolish(size: 512, isDark: isDark) { ctx in
            if let cg = image.cgImage {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 512, height: 512))
            }
        }
    }

    private static func stitchAndPolishQuad(subImages: [UIImage?], isDark: Bool) -> Data? {
        renderAndPolish(size: 512, isDark: isDark) { ctx in
            let rects: [CGRect] = [
                CGRect(x: 0, y: 256, width: 256, height: 256),
                CGRect(x: 256, y: 256, width: 256, height: 256),
                CGRect(x: 0, y: 0, width: 256, height: 256),
                CGRect(x: 256, y: 0, width: 256, height: 256)
            ]
            for i in 0..<4 {
                if let cg = subImages[i]?.cgImage {
                    ctx.draw(cg, in: rects[i])
                }
            }
        }
    }

    /// Exact port of `QuadRetinaLabelProvider.polishLabelBitmap` + `TraceMapView.createDarkLabelInvertFilter`
    private static func renderAndPolish(
        size: Int,
        isDark: Bool,
        drawBlock: (CGContext) -> Void
    ) -> Data? {
        let bytesPerRow = size * 4
        let totalBytes = size * bytesPerRow
        var pixels = [UInt8](repeating: 0, count: totalBytes)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let premulInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: premulInfo
        ) else {
            return nil
        }

        ctx.interpolationQuality = .high
        drawBlock(ctx)

        @inline(__always)
        func clampByte(_ v: Double) -> UInt8 {
            if v <= 0.0 { return 0 }
            if v >= 255.0 { return 255 }
            return UInt8(v + 0.5)
        }

        var i = 0
        while i < totalBytes {
            let rawA = pixels[i + 3]
            if rawA > 0 {
                let alphaNorm = Double(rawA) / 255.0
                var r = min(255.0, Double(pixels[i]) / alphaNorm)
                var g = min(255.0, Double(pixels[i + 1]) / alphaNorm)
                var b = min(255.0, Double(pixels[i + 2]) / alphaNorm)

                let luma = 0.299 * r + 0.587 * g + 0.114 * b
                r = 0.22 * r + 0.78 * luma
                g = 0.22 * g + 0.78 * luma
                b = 0.22 * b + 0.78 * luma

                if luma < 85.0 {
                    let boost = 0.55 * (85.0 - luma)
                    r = min(255.0, r + 0.85 * boost)
                    g = min(255.0, g + 0.95 * boost)
                    b = min(255.0, b + 1.12 * boost)
                }

                if isDark {
                    r = min(max(242.0 - 0.92 * r, 0.0), 255.0)
                    g = min(max(242.0 - 0.92 * g, 0.0), 255.0)
                    b = min(max(242.0 - 0.92 * b, 0.0), 255.0)
                }

                let newA = min(max(Double(rawA) * 0.9, 0.0), 255.0)
                let newANorm = newA / 255.0
                pixels[i] = clampByte(r * newANorm)
                pixels[i + 1] = clampByte(g * newANorm)
                pixels[i + 2] = clampByte(b * newANorm)
                pixels[i + 3] = clampByte(newA)
            }
            i += 4
        }

        guard let outCg = ctx.makeImage() else { return nil }
        return UIImage(cgImage: outCg).pngData()
    }
}
