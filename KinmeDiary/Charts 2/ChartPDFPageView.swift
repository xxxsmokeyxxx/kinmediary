import UIKit
import CoreGraphics

/// 通常のUIViewとUIImageViewだけで構成する可視領域タイル。
/// 低解像度プレビューを残しながら、拡大後は必要部分をPDFから再描画する。
final class ChartPDFPageView: UIView {
    private struct TileKey: Hashable {
        let level: Int
        let x: Int
        let y: Int
    }

    private let document: ChartPDFDocument
    private let pageNumber: Int
    private let pageSize: CGSize
    private let cropRect: CGRect
    private let preview = UIImageView()
    private var previewTicket: ChartRenderTicket?
    private var pending: [TileKey: ChartRenderTicket] = [:]
    private var tiles: [TileKey: UIImageView] = [:]
    private var wanted = Set<TileKey>()
    private var failed = Set<TileKey>()
    private let tilePixels: CGFloat = 512

    init(document: ChartPDFDocument, page: ChartPDFDocument.Page, crop: CGRect, frame: CGRect) {
        self.document = document
        self.pageNumber = page.number
        self.pageSize = page.size
        self.cropRect = crop
        super.init(frame: frame)
        assert(Thread.isMainThread)
        isOpaque = true
        backgroundColor = .white
        clipsToBounds = true
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "海図PDF ページ \(page.number)"
        preview.frame = CGRect(origin: .zero, size: frame.size)
        preview.contentMode = .scaleToFill
        addSubview(preview)
    }

    required init?(coder: NSCoder) { return nil }

    private func requestPreview() {
        guard preview.image == nil, previewTicket == nil else { return }
        let ticket = ChartRenderTicket()
        previewTicket = ticket
        let scale = min(1, 1400 / max(cropRect.width, cropRect.height))
        let rect = cropRect
        let completion: (CGImage?) -> Void = { [weak self] image in
            guard let self = self, self.previewTicket === ticket else { return }
            self.previewTicket = nil
            if let image = image { self.preview.image = UIImage(cgImage: image) }
        }
        ChartBitmapRenderer.render(document: document, pageNumber: pageNumber,
                                   pageSize: pageSize, region: rect, scale: scale,
                                   ticket: ticket, completion: completion)
    }

    func updateTiles(visibleRect: CGRect, pixelScale: CGFloat) {
        assert(Thread.isMainThread)
        let pageRect = CGRect(origin: .zero, size: cropRect.size)
        let visible = pageRect.intersection(visibleRect)
        guard !visible.isNull, !visible.isEmpty, pixelScale.isFinite, pixelScale > 0 else {
            discardTiles()
            return
        }
        requestPreview()
        // 1x以下はプレビューだけで十分。拡大時は2の累乗単位で描画する。
        let level = min(6, max(0, Int(ceil(log2(Double(pixelScale))))))
        guard level > 0 else {
            clearHighResolutionTiles()
            return
        }
        let scale = CGFloat(pow(2.0, Double(level)))
        let stride = tilePixels / scale
        // 一画面分の周辺のみ。メモリを無制限に消費しない。
        let padded = pageRect.intersection(visible.insetBy(dx: -stride, dy: -stride))
        let minX = max(0, Int(floor(padded.minX / stride)))
        let minY = max(0, Int(floor(padded.minY / stride)))
        let maxX = max(minX, Int(ceil(padded.maxX / stride)) - 1)
        let maxY = max(minY, Int(ceil(padded.maxY / stride)) - 1)
        var next = Set<TileKey>()
        for y in minY...maxY {
            for x in minX...maxX { next.insert(TileKey(level: level, x: x, y: y)) }
        }

        wanted = next
        failed = failed.intersection(next)
        for key in Array(pending.keys) where !next.contains(key) {
            pending.removeValue(forKey: key)?.cancel()
        }
        for key in Array(tiles.keys) where !next.contains(key) {
            tiles.removeValue(forKey: key)?.removeFromSuperview()
        }
        // 画面中央に近いタイルから描画。
        let ordered = next.sorted { a, b in
            let ax = (CGFloat(a.x) + 0.5) * stride - visible.midX
            let ay = (CGFloat(a.y) + 0.5) * stride - visible.midY
            let bx = (CGFloat(b.x) + 0.5) * stride - visible.midX
            let by = (CGFloat(b.y) + 0.5) * stride - visible.midY
            return ax * ax + ay * ay < bx * bx + by * by
        }
        for key in ordered where tiles[key] == nil && pending[key] == nil && !failed.contains(key) {
            let rect = pageRect.intersection(CGRect(x: CGFloat(key.x) * stride,
                                                    y: CGFloat(key.y) * stride,
                                                    width: stride, height: stride))
            guard !rect.isNull, !rect.isEmpty else { continue }
            // 最終行・列の端数ピクセルを、タイルのフレームでも一致させる。
            let imageFrame = CGRect(x: rect.minX, y: rect.minY,
                                    width: ceil(rect.width * scale) / scale,
                                    height: ceil(rect.height * scale) / scale)
            let ticket = ChartRenderTicket()
            pending[key] = ticket
            let completion: (CGImage?) -> Void = { [weak self] image in
                guard let self = self, self.pending[key] === ticket else { return }
                self.pending.removeValue(forKey: key)
                guard self.wanted.contains(key) else { return }
                guard let image = image else {
                    self.failed.insert(key)
                    return
                }
                let tile = UIImageView(image: UIImage(cgImage: image))
                tile.frame = imageFrame
                tile.contentMode = .scaleToFill
                tile.isUserInteractionEnabled = false
                tile.isAccessibilityElement = false
                self.addSubview(tile)
                self.tiles[key] = tile
            }
            ChartBitmapRenderer.render(document: document, pageNumber: pageNumber,
                                       pageSize: pageSize,
                                       region: rect.offsetBy(dx: cropRect.minX, dy: cropRect.minY),
                                       scale: scale,
                                       ticket: ticket, completion: completion)
        }
    }

    private func clearHighResolutionTiles() {
        for ticket in pending.values { ticket.cancel() }
        pending.removeAll()
        for tile in tiles.values { tile.removeFromSuperview() }
        tiles.removeAll()
        wanted.removeAll()
        failed.removeAll()
    }

    func discardTiles() {
        assert(Thread.isMainThread)
        previewTicket?.cancel()
        previewTicket = nil
        preview.image = nil
        clearHighResolutionTiles()
    }
}
