import SwiftUI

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
