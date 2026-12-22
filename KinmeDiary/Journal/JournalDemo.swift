import SwiftUI

struct JournalDemo: View {
    let vessel: String
    let ground: String?
    @State private var name = ""
    @State private var amount = ""
    @State private var line = 1
    @State private var status = 0
    @State private var records: [String] = []
    var body: some View {
        Form {
            Section("操業情報") {
                LabeledContent("船", value: vessel)
                TextField("漁場名", text: $name)
                Picker("縄", selection: $line) {
                    ForEach(1...3, id: \.self) { Text("\($0)本目").tag($0) }
                }.disabled(status != 0)
            }
            Section("操業記録（デモ）") {
                Button("投縄開始") { status = 1; records.append("\(line)本目 投縄開始") }.disabled(status != 0 || name.isEmpty)
                Button("揚縄開始") { status = 2; records.append("\(line)本目 揚縄開始") }.disabled(status != 1)
                HStack {
                    TextField("漁獲量 kg", text: $amount).keyboardType(.decimalPad)
                    Button("区間漁獲を記録") {
                        records.append("\(line)本目 漁獲 \(amount) kg"); amount = ""
                    }.disabled(status != 2 || (Double(amount) ?? -1) < 0)
                }
                Button("揚縄終了") { records.append("\(line)本目 揚縄終了"); status = 0 }.disabled(status != 2)
            }
            Section("この画面での仮記録") {
                ForEach(Array(records.enumerated()), id: \.offset) { item in Text(item.element) }
                Text("デモではGPS・音声入力・サーバー保存は未接続。画面を離れると記録は消えます。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.onAppear { name = ground ?? "" }
    }
}
