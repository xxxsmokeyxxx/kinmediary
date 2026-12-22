import SwiftUI

struct OceanForecastPanel: View {
    let groundID: String
    let groundName: String
    @ObservedObject var store: OceanSnapshotStore
    @State private var expanded = false
    private var forecast: OceanForecast? { store.byID[groundID] }
    private var fromCache: Bool { store.fromCache }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("海況予測", systemImage: "water.waves")
                .font(.headline).foregroundStyle(KinmeTheme.oceanBlue)
            if store.loading { ProgressView("海況データを取得中") }
            if let message = store.message {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
            if !store.keyExists {
                Text("地図上部の鍵ボタンから閲覧キーを設定してください。")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let forecast {
                OceanForecastInfo(forecast: forecast, fromCache: fromCache)
                OceanForecastTables(forecast: forecast)

                Button {
                    expanded = true
                } label: {
                    Label("海況を拡大表示", systemImage: "arrow.up.left.and.arrow.down.right")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }.buttonStyle(.bordered).tint(KinmeTheme.oceanBlue)

            }


        }
        .fullScreenCover(isPresented: $expanded) {
            if let forecast {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            OceanForecastInfo(forecast: forecast, fromCache: fromCache)
                            OceanForecastTables(forecast: forecast, wide: true)

                        }
                        .frame(maxWidth: 850)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                    }
                    .navigationTitle(groundName)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("閉じる") { expanded = false }
                        }
                    }
                }
            }
        }
    }

}

private struct OceanForecastInfo: View {
    let forecast: OceanForecast
    let fromCache: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if context.date >= forecast.windowEnd {
                        Label("予測期限切れ", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else if fromCache {
                        Label("端末保存データ", systemImage: "externaldrive")
                            .foregroundStyle(.secondary)
                    } else {
                        Label("取得済み", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Spacer()
                    if forecast.status != "complete" {
                        Text("一部欠損").foregroundStyle(.orange)
                    }
                }.font(.caption.bold())
                Text("生成：\(OceanDate.full(forecast.generatedAt))")
                Text("予測期限：\(OceanDate.full(forecast.windowEnd))")
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}
