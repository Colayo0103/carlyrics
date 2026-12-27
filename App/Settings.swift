import Foundation
import Security

enum Provider: String, CaseIterable, Identifiable {
    case acrCloud = "ACRCloud"
    case audD = "AudD"
    var id: String { rawValue }
}

/// UserDefaults keys shared by the settings form and the session.
enum SettingKey {
    static let provider = "provider"
    static let acrHost = "acrHost"
    static let acrKey = "acrKey"
    static let recheckSeconds = "recheckSeconds"
    static let dailyLimit = "dailyLimit"
    static let builtInMic = "builtInMic"

    static let defaults: [String: Any] = [
        provider: Provider.acrCloud.rawValue,
        recheckSeconds: 120,
        dailyLimit: 90,
        builtInMic: true,
    ]
}

/// Secrets stay in this phone's Keychain and never go into the repository.
enum Secret: String {
    case acrSecret, audDToken

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "carlyrics",
         kSecAttrAccount as String: rawValue]
    }

    func load() -> String {
        var item: CFTypeRef?
        let lookup = query.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    func save(_ value: String) {
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return }
        let attributes = query.merging([
            kSecValueData as String: Data(value.utf8),
            // Recognition must keep working while the phone is locked in the car.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
