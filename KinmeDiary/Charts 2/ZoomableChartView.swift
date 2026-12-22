import UIKit
import CoreGraphics

/// 画像とPDFを共通のUIScrollViewで表示。ピンチ・ドラッグ・ダブルタップに対応。
final class ZoomableChartView: UIScrollView, UIScrollViewDelegate {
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
