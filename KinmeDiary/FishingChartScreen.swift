import SwiftUI
import UIKit
import CoreGraphics

/// 銘柄・表示方式は漁場IDで対応。アプリ内PDFのみを参照する。
struct FishingChartScreen: View {
    let groundID: String
    let groundName: String

    @Environment(\.dismiss) private var dismiss
    @State private var document: ChartPDFDocument?
    @State private var selected: Format = .graphic
    @State private var failedFormats = Set<Format>()
    @State private var errorMessage: String?
    @State private var fitRequest = 0

    private enum Format: Hashable {
        case graphic, handwritten
        var title: String {
            switch self {
            case .graphic: return "グラフィック"
            case .handwritten: return "手書きPDF"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Button { dismiss() } label: {
                    Label("地図に戻る", systemImage: "chevron.left").font(.headline)
                }
                Spacer()
                Text(groundName).font(.title2.bold()).lineLimit(1)
                Spacer()
                Button { fitRequest += 1 } label: {
                    Label("全体表示", systemImage: "arrow.up.left.and.arrow.down.right")
                }.disabled(document == nil)
            }
            .padding()
            HStack(spacing: 4) {
                modeButton(.graphic)
                modeButton(.handwritten)
            }
            .padding(4)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: 380)
            .padding(.bottom, 10)

            Divider()
            if let document {
                LegacyChartRenderer(document: document, fitRequest: fitRequest)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                ContentUnavailableView("海図PDFを開けません",
                                       systemImage: "doc.questionmark",
                                       description: Text(errorMessage))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("海図を開いています")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let errorMessage, document != nil {
                Text(errorMessage).font(.caption).foregroundStyle(.orange)
                    .padding(.horizontal, 8)
            }
            Text("参考海図・原図未照合／航海用不可")
                .font(.caption).foregroundStyle(.orange)
                .frame(maxWidth: .infinity).padding(8)
                .background(Color(uiColor: .secondarySystemBackground))
        }
        .task {
            guard document == nil else { return }
            // 毎回グラフィックを優先。欠損や破損時は手書きで開く。
            if !load(.graphic) { _ = load(.handwritten) }
        }
    }

    private func modeButton(_ format: Format) -> some View {
        let active = selected == format
        let available = resourceURL(for: format) != nil && !failedFormats.contains(format)
        return Button {
            if selected != format || document == nil { _ = load(format) }
        } label: {
            Text(format.title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .foregroundStyle(active ? Color.white : Color.primary)
                .background(active ? Color(red: 0.05, green: 0.16, blue: 0.23) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .opacity(available ? 1 : 0.35)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func resourceURL(for format: Format) -> URL? {
        let modern = format == .graphic ? "chart_\(groundID)" : "handwritten_\(groundID)"
        let legacy = "南\(groundID)" + (format == .graphic ? "_graphic" : "")
        let group = "S" + (groundID.split(separator: "_").first.map(String.init) ?? "")
        let folders: [String?] = ["Charts", "Charts/\(group)", group, "S/\(group)", "S", nil]
        for name in [modern, legacy] {
            for folder in folders {
                if let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: folder) {
                    return url
                }
            }
        }
        return nil
    }

    @MainActor @discardableResult
    private func load(_ format: Format) -> Bool {
        guard let url = resourceURL(for: format),
              let chart = ChartPDFDocument(url: url) else {
            failedFormats.insert(format)
            errorMessage = "\(format.title)のファイルが未登録、または読み込めません。"
            return false
        }
        selected = format
        document = chart
        errorMessage = nil
        return true
    }
}

/// 旧KinmeFieldのCore Graphicsによる海図表示クラスをSwiftUIから利用。
private struct LegacyChartRenderer: UIViewRepresentable {
    let document: ChartPDFDocument
    let fitRequest: Int

    final class Coordinator {
        var documentURL: URL?
        var fitRequest: Int?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ZoomableChartView {
        let view = ZoomableChartView(frame: .zero)
        view.setPDF(document)
        context.coordinator.documentURL = document.sourceURL
        context.coordinator.fitRequest = fitRequest
        return view
    }

    func updateUIView(_ view: ZoomableChartView, context: Context) {
        if context.coordinator.documentURL != document.sourceURL {
            context.coordinator.documentURL = document.sourceURL
            view.setPDF(document)
        }
        if context.coordinator.fitRequest != fitRequest {
            context.coordinator.fitRequest = fitRequest
            view.fitChart()
        }
    }

    static func dismantleUIView(_ view: ZoomableChartView, coordinator: Coordinator) {
        view.stopChart()
    }
}

/// Core GraphicsのPDF文書。タイル描画が複数スレッドから呼ばれるため
/// 同じCGPDFDocumentへのアクセスはロックで直列化する。
private final class ChartPDFDocument {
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

/// 取り消し可否のみを共有する。UIは保持しない。
private final class ChartRenderTicket {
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
private enum ChartBitmapRenderer {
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

/// 通常のUIViewとUIImageViewだけで構成する可視領域タイル。
/// 低解像度プレビューを残しながら、拡大後は必要部分をPDFから再描画する。
private final class ChartPDFPageView: UIView {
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

/// 画像とPDFを共通のUIScrollViewで表示。ピンチ・ドラッグ・ダブルタップに対応。
private final class ZoomableChartView: UIScrollView, UIScrollViewDelegate {
    private let canvas = UIView()
    private var firstPageSize = CGSize.zero
    private var previousViewport = CGSize.zero
    private var needsFit = true
    private var pdfPages: [ChartPDFPageView] = []
    private var tileRefresh: DispatchWorkItem?
    private var marginTicket: ChartRenderTicket?
    private var marginCache: [URL: [CGRect]] = [:]
    private let progress = UIActivityIndicatorView(style: .medium)

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        backgroundColor = .systemGroupedBackground
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = true
        showsHorizontalScrollIndicator = true
        bouncesZoom = true
        addSubview(canvas)
        progress.hidesWhenStopped = true
        progress.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progress)
        NSLayoutConstraint.activate([
            progress.centerXAnchor.constraint(equalTo: frameLayoutGuide.centerXAnchor),
            progress.centerYAnchor.constraint(equalTo: frameLayoutGuide.centerYAnchor)
        ])

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { return nil }

    func fitChart() {
        assert(Thread.isMainThread)
        needsFit = true
        setNeedsLayout()
    }

    func stopChart() {
        assert(Thread.isMainThread)
        resetCanvas()
    }

    private func resetCanvas() {
        marginTicket?.cancel()
        marginTicket = nil
        progress.stopAnimating()
        tileRefresh?.cancel()
        tileRefresh = nil
        for page in pdfPages { page.discardTiles() }
        pdfPages.removeAll()
        minimumZoomScale = 0.0001
        maximumZoomScale = 1000
        setZoomScale(1, animated: false)
        for subview in canvas.subviews { subview.removeFromSuperview() }
        firstPageSize = .zero
        canvas.frame = .zero
        contentSize = .zero
        contentInset = .zero
        contentOffset = .zero
    }

    private func finishCanvas(size: CGSize, firstPage: CGSize) {
        canvas.frame = CGRect(origin: .zero, size: size)
        contentSize = size
        firstPageSize = firstPage
        needsFit = true
        setNeedsLayout()
        scheduleTileRefresh()
    }

    func setImage(_ image: UIImage) {
        assert(Thread.isMainThread)
        resetCanvas()
        let imageView = UIImageView(image: image)
        imageView.frame = CGRect(origin: .zero, size: image.size)
        imageView.contentMode = .scaleAspectFit
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "グラフィック海図"
        canvas.addSubview(imageView)
        finishCanvas(size: image.size, firstPage: image.size)
    }

    func setPDF(_ document: ChartPDFDocument) {
        assert(Thread.isMainThread)
        resetCanvas()
        if let cached = marginCache[document.sourceURL], cached.count == document.pages.count {
            installPDF(document, crops: cached)
            return
        }
        let ticket = ChartRenderTicket()
        marginTicket = ticket
        progress.startAnimating()
        let completion: ([CGRect]) -> Void = { [weak self] crops in
            guard let self = self, self.marginTicket === ticket else { return }
            self.marginTicket = nil
            self.progress.stopAnimating()
            self.marginCache[document.sourceURL] = crops
            self.installPDF(document, crops: crops)
        }
        ChartBitmapRenderer.measureMargins(document: document, ticket: ticket,
                                           completion: completion)
    }

    private func installPDF(_ document: ChartPDFDocument, crops: [CGRect]) {
        assert(Thread.isMainThread)
        let actualCrops = document.pages.enumerated().map { index, page in
            index < crops.count ? crops[index] : CGRect(origin: .zero, size: page.size)
        }
        let width = actualCrops.map { $0.width }.max() ?? 0
        var y: CGFloat = 0
        for (index, page) in document.pages.enumerated() {
            if index > 0 { y += 12 }
            let crop = actualCrops[index]
            let frame = CGRect(x: (width - crop.width) / 2,
                               y: y, width: crop.width, height: crop.height)
            let pageView = ChartPDFPageView(document: document, page: page,
                                            crop: crop, frame: frame)
            canvas.addSubview(pageView)
            pdfPages.append(pageView)
            y += crop.height
        }
        let firstHeight = actualCrops.first?.height ?? 0
        finishCanvas(size: CGSize(width: width, height: y),
                     firstPage: CGSize(width: width, height: firstHeight))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard firstPageSize.width > 0, firstPageSize.height > 0,
              bounds.width > 0, bounds.height > 0 else { return }
        if needsFit || previousViewport != bounds.size {
            needsFit = false
            previousViewport = bounds.size
            // 複数ページPDFは先頭ページ全体にフィットし、下へスクロール。
            let fit = min(bounds.width / firstPageSize.width,
                          bounds.height / firstPageSize.height)
            guard fit.isFinite, fit > 0 else { return }
            maximumZoomScale = max(fit * 12, 2)
            minimumZoomScale = fit
            setZoomScale(fit, animated: false)
            centerCanvas()
            setContentOffset(CGPoint(x: -contentInset.left, y: -contentInset.top), animated: false)
            scheduleTileRefresh()
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerCanvas()
        scheduleTileRefresh()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        scheduleTileRefresh()
    }

    private func scheduleTileRefresh() {
        guard !pdfPages.isEmpty else { return }
        tileRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshVisibleTiles() }
        tileRefresh = work
        // ピンチやドラッグの最中は既存プレビューを表示し、落ち着いてから描画。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }

    private func refreshVisibleTiles() {
        assert(Thread.isMainThread)
        guard !pdfPages.isEmpty, bounds.width > 0, bounds.height > 0 else { return }
        let viewport = canvas.convert(bounds, from: self)
        let scale = zoomScale * (window?.screen.scale ?? UIScreen.main.scale)
        for page in pdfPages {
            let local = page.convert(viewport, from: canvas)
            page.updateTiles(visibleRect: local, pixelScale: scale)
        }
    }

    private func centerCanvas() {
        guard firstPageSize.width > 0 else { return }
        let x = max(0, (bounds.width - contentSize.width) / 2)
        let y = max(0, (bounds.height - contentSize.height) / 2)
        let insets = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != insets { contentInset = insets }
    }

    @objc private func toggleZoom(_ recognizer: UITapGestureRecognizer) {
        guard firstPageSize.width > 0 else { return }
        if zoomScale > minimumZoomScale * 1.05 {
            setZoomScale(minimumZoomScale, animated: true)
        } else {
            let target = min(minimumZoomScale * 3, maximumZoomScale)
            let point = recognizer.location(in: canvas)
            let size = CGSize(width: bounds.width / target, height: bounds.height / target)
            let rect = CGRect(x: point.x - size.width / 2,
                              y: point.y - size.height / 2,
                              width: size.width, height: size.height)
            zoom(to: rect, animated: true)
        }
    }
}
