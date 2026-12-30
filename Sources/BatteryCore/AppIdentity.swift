import Foundation

public struct AppIdentity: Hashable, Identifiable {
    /// `.app` paketinin yolu; paket yoksa çalıştırılabilir dosyanın yolu.
    public let id: String
    public let isBundle: Bool

    /// Yardımcı süreçler (ör. "Chrome Helper.app") en dıştaki uygulamaya yazılır.
    public init(executablePath: String) {
        var prefix = ""
        for part in executablePath.split(separator: "/") {
            prefix += "/" + part
            if part.hasSuffix(".app") {
                id = prefix
                isBundle = true
                return
            }
        }
        id = executablePath
        isBundle = false
    }

    public var fallbackName: String {
        let last = id.split(separator: "/").last.map(String.init) ?? id
        return isBundle ? String(last.dropLast(4)) : last
    }
}
