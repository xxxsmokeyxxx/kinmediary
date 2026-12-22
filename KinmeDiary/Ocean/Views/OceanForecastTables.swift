import SwiftUI

struct OceanForecastTables: View {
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
                    Text("\(OceanDate.full(deep.datetime))")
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
                .foregroundStyle(layer.speedKt == nil ? Color.secondary : KinmeTheme.oceanBlue)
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
                    .foregroundStyle(KinmeTheme.oceanBlue)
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
                                    .font(.subheadline.bold().monospacedDigit()).foregroundStyle(KinmeTheme.oceanBlue)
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
