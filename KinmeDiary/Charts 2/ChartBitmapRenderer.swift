import Foundation
import CoreGraphics

/// 取り消し可否のみを共有する。UIは保持しない。
final class ChartRenderTicket {
    private let lock = NSLock()
    private var cancelled = false

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
}

/// CAImageProvider / CATiledLayerを使わず、独立したCGContextで描画する。
/// 背景キューではCore Graphicsと値データだけを扱う。
enum ChartBitmapRenderer {
    private static let queue = DispatchQueue(label: "jp.pugo.kinmefield.pdf-bitmap", qos: .userInitiated)

    /// PDFの白い外周を計測し、余白を約半分残した表示用矩形を返す。
    /// 原本のPDF/CropBoxは変更しない。判定ができない場合は全ページ表示。
    static func measureMargins(document: ChartPDFDocument, ticket: ChartRenderTicket,
                               completion: @escaping ([CGRect]) -> Void) {
        queue.async {
            var crops: [CGRect] = []
            for page in document.pages {
                guard !ticket.isCancelled else { return }
                let crop: CGRect = autoreleasepool {
                    Self.measuredCrop(document: document, page: page)
                }
                crops.append(crop)
            }
            guard !ticket.isCancelled else { return }
            let result = crops
            DispatchQueue.main.async {
                guard !ticket.isCancelled else { return }
                completion(result)
            }
        }
    }

    private static func measuredCrop(document: ChartPDFDocument,
                                     page: ChartPDFDocument.Page) -> CGRect {
        let full = CGRect(origin: .zero, size: page.size)
        let scale = 720 / max(page.size.width, page.size.height)
        guard scale.isFinite, scale > 0 else { return full }
        let w = max(1, Int(ceil(page.size.width * scale)))
        let h = max(1, Int(ceil(page.size.height * scale)))
        guard w >= 8, h >= 8, w <= 721, h <= 721,
              let context = CGContext(data: nil, width: w, height: h,
                                       bitsPerComponent: 8, bytesPerRow: w * 4,
                                       space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue |
                                           CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return full }

        // RGBX固定順序。白い外周が黒い未初期化ピクセルにならないよう先に全塗り。
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: CGFloat(w) / page.size.width,
                        y: -CGFloat(h) / page.size.height)
        document.draw(pageNumber: page.number, in: context, rect: full)

        guard let data = context.data else { return full }
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        let rowBytes = context.bytesPerRow
        var left = w, right = -1, top = h, bottom = -1
        // 明るい等深線や文字も保護するため、ほぼ白のピクセルのみ余白と認定。
        for y in 0..<h {
            for x in 0..<w {
                let i = y * rowBytes + x * 4
                if pixels[i] < 250 || pixels[i+1] < 250 || pixels[i+2] < 250 {
                    left = min(left, x)
                    right = max(right, x)
                    top = min(top, y)
                    bottom = max(bottom, y)
                }
            }
        }
        guard right >= left, bottom >= top else { return full }

        // 解像度差や薄い線を考慮し、検出余白を約半分残す。
        // 大きな余白を誤検出しても1辺の20%を超えて切り詰めない。
        func trim(_ blank: Int, extent: Int, logical: CGFloat) -> CGFloat {
            let pixelsToTrim = max(0, CGFloat(blank - 2) / 2)
            return min(logical * 0.20, pixelsToTrim * logical / CGFloat(extent))
        }
        let l = trim(left, extent: w, logical: page.size.width)
        let r = trim(w - 1 - right, extent: w, logical: page.size.width)
        // 上下の白余白が非対称でも文字等を切らないよう、左右と同様に個別計測。
        let t = trim(top, extent: h, logical: page.size.height)
        let b = trim(h - 1 - bottom, extent: h, logical: page.size.height)
        let crop = CGRect(x: l, y: t,
                          width: page.size.width - l - r,
                          height: page.size.height - t - b)
        return crop.width > 0 && crop.height > 0 ? crop : full
    }

    static func render(document: ChartPDFDocument, pageNumber: Int, pageSize: CGSize,
                       region: CGRect, scale: CGFloat, ticket: ChartRenderTicket,
                       completion: @escaping (CGImage?) -> Void) {
        queue.async {
            if ticket.isCancelled { return }
            let result: CGImage? = autoreleasepool {
                let width = max(1, Int(ceil(region.width * scale)))
                let height = max(1, Int(ceil(region.height * scale)))
                guard width <= 2048, height <= 2048,
                      let context = CGContext(data: nil, width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
                else { return nil }

                // Bitmap CGContextの左下原点を、海図ビューの左上原点に合わせる。
                // regionの左上が出力画像の左上になるように変換する。
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
                context.translateBy(x: 0, y: CGFloat(height))
                context.scaleBy(x: scale, y: -scale)
                context.translateBy(x: -region.minX, y: -region.minY)
                document.draw(pageNumber: pageNumber, in: context,
                              rect: CGRect(origin: .zero, size: pageSize))
                return context.makeImage()
            }
            guard !ticket.isCancelled else { return }
            // UIImage/Viewの生成・更新はここでメインキューに戻ってから。
            DispatchQueue.main.async {
                guard !ticket.isCancelled else { return }
                completion(result)
            }
        }
    }
}
