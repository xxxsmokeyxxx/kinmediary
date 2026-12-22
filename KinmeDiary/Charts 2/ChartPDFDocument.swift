import Foundation
import CoreGraphics

/// Core GraphicsのPDF文書。タイル描画が複数スレッドから呼ばれるため
/// 同じCGPDFDocumentへのアクセスはロックで直列化する。
final class ChartPDFDocument {
    struct Page {
        let number: Int
        let size: CGSize
    }

    let sourceURL: URL
    private let document: CGPDFDocument
    private let drawLock = NSLock()
    let pages: [Page]

    init?(url: URL) {
        guard let document = CGPDFDocument(url as CFURL),
              document.isUnlocked, document.numberOfPages > 0 else { return nil }
        var pages: [Page] = []
        for number in 1...document.numberOfPages {
            guard let page = document.page(at: number) else { return nil }
            let box = page.getBoxRect(.cropBox).standardized
            let rotation = (Int(page.rotationAngle) % 360 + 360) % 360
            let rotated = rotation == 90 || rotation == 270
            let width = rotated ? box.height : box.width
            let height = rotated ? box.width : box.height
            guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
            pages.append(Page(number: number, size: CGSize(width: width, height: height)))
        }
        // 同一文書内でページの相対的なサイズを保持しつつ、
        // Canvasの基準寸法を抑えて高倍率のタイル描画にする。
        let longest = pages.map { max($0.size.width, $0.size.height) }.max() ?? 1
        let scale = 1400 / longest
        guard scale.isFinite, scale > 0 else { return nil }
        self.pages = pages.map {
            Page(number: $0.number, size: CGSize(width: $0.size.width * scale,
                                                  height: $0.size.height * scale))
        }
        self.document = document
        self.sourceURL = url
    }

    func draw(pageNumber: Int, in context: CGContext, rect: CGRect) {
        drawLock.lock()
        defer { drawLock.unlock() }
        guard let page = document.page(at: pageNumber) else { return }

        context.saveGState()
        defer { context.restoreGState() }
        // UIKitの左上原点からPDFの左下原点へ。
        // getDrawingTransformでCropBoxの原点・ページ回転を考慮する。
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.clip(to: rect)
        context.translateBy(x: 0, y: rect.height)
        context.scaleBy(x: 1, y: -1)
        let transform = page.getDrawingTransform(.cropBox,
                                                 rect: rect,
                                                 rotate: 0,
                                                 preserveAspectRatio: true)
        context.concatenate(transform)
        context.drawPDFPage(page)
    }
}
