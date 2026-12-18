import SwiftUI

private let oceanBlue = Color(red: 0.05, green: 0.31, blue: 0.47)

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
                .font(.headline).foregroundStyle(oceanBlue)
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
                }.buttonStyle(.bordered).tint(oceanBlue)

                if fromCache, let receivedAt = store.checkedAt {
                    Text("最終確認：\(OceanDate.full(receivedAt))")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }

            Text("出典：Copernicus Marine　潮向は流れていく方向")
                .font(.caption2).foregroundStyle(.secondary)
            Text("モデル予測値・約8〜9km格子・航海用不可")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .fullScreenCover(isPresented: $expanded) {
            if let forecast {
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            OceanForecastInfo(forecast: forecast, fromCache: fromCache)
                            OceanForecastTables(forecast: forecast, wide: true)
                            Text("出典：Copernicus Marine ・ポテンシャル温度・航海用不可")
                                .font(.caption).foregroundStyle(.secondary)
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

struct OceanKeyEditor: View {
    let keyExists: Bool
    var completed: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var errorText: String?
    @State private var confirmRemove = false

    var body: some View {
        NavigationStack {
            Form {
                Section("ヘテムル閲覧キー") {
                    SecureField("64桁の閲覧用キーを貼り付け", text: $key)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Macで生成した read_key のみ設定してください。転送キーやCopernicusのパスワードは不要です。")
                        .font(.caption).foregroundStyle(.secondary)
                    if let errorText { Text(errorText).foregroundStyle(.red) }
                }
                if keyExists {
                    Section {
                        Button("閲覧用キーと保存データを削除", role: .destructive) { confirmRemove = true }
                    }
                }
            }
            .navigationTitle("海況APIの設定").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do {
                            try OceanReadKey.save(key)
                            if keyExists { OceanForecastCache.clear() }
                            key = ""
                            completed(false)
                            dismiss()
                        } catch { errorText = error.localizedDescription }
                    }.disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("閲覧用キーと端末保存データを削除しますか？",
                                isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("削除", role: .destructive) {
                    do {
                        try OceanReadKey.remove()
                        OceanForecastCache.clear()
                        completed(true)
                        dismiss()
                    } catch { errorText = error.localizedDescription }
                }
            }
        }
    }
}

enum OceanDate {
    static func dateString(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.timeZone = TimeZone(identifier: "Asia/Tokyo")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
    static func full(_ date: Date) -> String { dateString(date, format: "M/d HH:mm") }
    static func day(_ date: Date) -> String { dateString(date, format: "M/d") }
    static func time(_ date: Date) -> String { dateString(date, format: "HH:mm") }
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
                Text("生成：\(OceanDate.full(forecast.generatedAt)) JST")
                Text("予測期限：\(OceanDate.full(forecast.windowEnd)) JST")
                Text("潮流 \(forecast.availability.currentValues)/\(forecast.availability.expectedValues) 件")
            }.font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct OceanForecastTables: View {
    let forecast: OceanForecast
    var wide = false
    @State private var mode = 1
    @State private var deepTime: Date?

    private var deep: DeepOceanForecast? {
        forecast.forecasts.first { $0.datetime == deepTime }
        ?? forecast.forecasts.first { $0.datetime >= Date() }
        ?? forecast.forecasts.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("水深区分", selection: $mode) {
                Text("表層・3時間").tag(0)
                Text("深層・6時間").tag(1)
            }.pickerStyle(.segmented)

            if mode == 0 {
                if let z = forecast.surfaceDepthM {
                    Text(String(format: "モデル表層 %.2f m・日本時間", z))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("モデル表層・日本時間").font(.caption).foregroundStyle(.secondary)
                }
                tableHeader(first: "時刻")
                ForEach(forecast.surfaceForecasts.sorted { $0.datetime < $1.datetime }) { sample in
                    row(first: OceanDate.full(sample.datetime), layer: sample.layer)
                }
            } else if wide {
                Text("深層\(forecast.forecasts.count)時刻の比較・日本時間").font(.caption).foregroundStyle(.secondary)
                deepMatrix
            } else {
                Picker("予測日時", selection: $deepTime) {
                    ForEach(forecast.forecasts) { item in
                        Text(OceanDate.full(item.datetime)).tag(Optional(item.datetime))
                    }
                }.pickerStyle(.menu)
                if let deep {
                    Text("\(OceanDate.full(deep.datetime)) JST")
                        .font(.subheadline.bold())
                    tableHeader(first: "水深")
                    ForEach(deep.depths.sorted { $0.depthM < $1.depthM }, id: \.depthM) { layer in
                        row(first: "\(layer.depthM)m", layer: layer)
                    }
                }
            }
            Text("「—」はモデルデータなし。水温はポテンシャル温度。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .onAppear { alignTime() }
        .onChange(of: forecast.generatedAt) { _, _ in alignTime() }
    }

    private func alignTime() {
        if forecast.forecasts.contains(where: { $0.datetime == deepTime }) { return }
        deepTime = (forecast.forecasts.first { $0.datetime >= Date() } ?? forecast.forecasts.last)?.datetime
    }

    private func tableHeader(first: String) -> some View {
        HStack(spacing: 4) {
            Text(first).frame(width: 67, alignment: .leading)
            Text("潮向").frame(maxWidth: .infinity, alignment: .center)
            Text("kt").frame(width: 58, alignment: .trailing)
            Text("℃").frame(width: 55, alignment: .trailing)
        }.font(.caption2.bold()).foregroundStyle(.secondary).padding(.horizontal, 4)
    }

    private func row(first: String, layer: OceanLayer) -> some View {
        HStack(spacing: 4) {
            Text(first).font(.subheadline.weight(.medium))
                .minimumScaleFactor(0.75).lineLimit(1)
                .frame(width: 67, alignment: .leading)
            direction(layer)
                .frame(maxWidth: .infinity)
            Text(number(layer.speedKt)).font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(layer.speedKt == nil ? Color.secondary : oceanBlue)
                .frame(width: 58, alignment: .trailing)
            Text(number(layer.temperatureC, decimals: 1))
                .font(.subheadline.monospacedDigit())
                .frame(width: 55, alignment: .trailing)
        }
        .padding(.horizontal, 4).padding(.vertical, 8)
        .background(.background, in: RoundedRectangle(cornerRadius: 7))
    }

    private func number(_ value: Double?, decimals: Int = 2) -> String {
        guard let value else { return "—" }
        return String(format: "%.*f", decimals, value)
    }

    private func direction(_ layer: OceanLayer) -> some View {
        HStack(spacing: 5) {
            if let angle = layer.directionDeg, let name = layer.direction {
                Image(systemName: "arrow.up")
                    .font(.system(size: 20, weight: .semibold))
                    .rotationEffect(.degrees(angle))
                    .foregroundStyle(oceanBlue)
                Text(name).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
            } else {
                Text(layer.speedKt == nil ? "—" : "ほぼ静止").font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }.accessibilityLabel(layer.direction ?? (layer.speedKt == nil ? "データなし" : "ほぼ静止"))
    }

    private var deepMatrix: some View {
        let columns = forecast.forecasts.sorted { $0.datetime < $1.datetime }
        return VStack(spacing: 5) {
            HStack(spacing: 4) {
                Text("水深").font(.caption.bold()).frame(width: 58, alignment: .leading)
                ForEach(columns) { item in
                    Text(OceanDate.full(item.datetime)).font(.caption.bold())
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(Array(stride(from: 100, through: 800, by: 100)), id: \.self) { depth in
                HStack(spacing: 4) {
                    Text("\(depth)m").font(.subheadline.bold())
                        .frame(width: 58, alignment: .leading)
                    ForEach(columns) { item in
                        if let layer = item.depths.first(where: { $0.depthM == depth }) {
                            VStack(spacing: 4) {
                                direction(layer)
                                Text("\(number(layer.speedKt)) kt")
                                    .font(.subheadline.bold().monospacedDigit()).foregroundStyle(oceanBlue)
                                Text("\(number(layer.temperatureC, decimals: 1)) ℃")
                                    .font(.caption.monospacedDigit())
                            }.frame(maxWidth: .infinity)
                        } else {
                            Text("—").frame(maxWidth: .infinity)
                        }
                    }
                }.padding(.vertical, 8)
                    .padding(.horizontal, 5)
                    .background(Color(uiColor: .secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 7))
            }
        }
        .frame(minWidth: CGFloat(62 + columns.count * 110))
    }
}
