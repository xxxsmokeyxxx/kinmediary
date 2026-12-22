import SwiftUI
import UIKit

/// 旧KinmeFieldのCore Graphicsによる海図表示クラスをSwiftUIから利用。
struct LegacyChartRenderer: UIViewRepresentable {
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
