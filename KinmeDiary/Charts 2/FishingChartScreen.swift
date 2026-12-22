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
