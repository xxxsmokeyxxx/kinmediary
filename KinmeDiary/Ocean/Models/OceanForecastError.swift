import Foundation
import Security

enum OceanForecastError: LocalizedError {
    case noKey, invalidKey, keychain(OSStatus)
    case invalidData, http(Int)
    var errorDescription: String? {
        switch self {
        case .noKey: return "海況APIの閲覧用キーを設定してください。"
        case .invalidKey: return "閲覧用キーは64桁の16進数です。"
        case .keychain(let code): return "閲覧用キーを保存・取得できません（\(code)）。"
        case .invalidData: return "漁場ID・マスター版または海況データ形式が一致しません。"
        case .http(let code):
            switch code {
            case 401, 403: return "閲覧用キーを確認してください。"
            case 404: return "この漁場の海況データは未配信です。"
            case 503: return "海況データの準備中です。"
            default: return "海況APIに接続できません（HTTP \(code)）。"
            }
        }
    }
}
