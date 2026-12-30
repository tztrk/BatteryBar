import Foundation

/// Sürecin uygulama içindeki görevi ("GPU", "Uzantı", "Web sayfası"…).
public struct ProcessRole: Hashable {
    public let name: String
    public let isWebPage: Bool

    public static let extensionProcess = ProcessRole("Uzantı")

    init(_ name: String, isWebPage: Bool = false) {
        self.name = name
        self.isWebPage = isWebPage
    }

    public init(executablePath: String, app: AppIdentity, arguments: [String]) {
        func option(_ name: String) -> String? {
            arguments.first { $0.hasPrefix(name + "=") }.map { String($0.dropFirst(name.count + 1)) }
        }
        let file = executablePath.split(separator: "/").last.map(String.init) ?? executablePath

        // Chromium ailesi (Chrome, Edge, Brave, Electron uygulamaları) görevi argümanda yazar.
        switch option("--type") {
        case "renderer":
            self = arguments.contains("--extension-process")
                ? .extensionProcess : ProcessRole("Web sayfası", isWebPage: true)
            return
        case "gpu-process":
            self = ProcessRole("GPU işlemleri")
            return
        case "utility":
            let service = option("--utility-sub-type")?.split(separator: ".").last.map(String.init)
            switch service {
            case "NetworkService": self = ProcessRole("Ağ")
            case "AudioService": self = ProcessRole("Ses")
            case "StorageService": self = ProcessRole("Depolama")
            case "VideoCaptureService": self = ProcessRole("Kamera")
            case let service?: self = ProcessRole(service)
            case nil: self = ProcessRole("Yardımcı süreç")
            }
            return
        default:
            break
        }

        if file.hasPrefix("com.apple.WebKit.WebContent") {
            self = ProcessRole("Web sayfası", isWebPage: true)
        } else if file.hasPrefix("com.apple.WebKit.Networking") {
            self = ProcessRole("Ağ")
        } else if file.hasPrefix("com.apple.WebKit.GPU") {
            self = ProcessRole("GPU işlemleri")
        } else if app.isBundle, executablePath == app.id + "/Contents/MacOS/" + file {
            self = ProcessRole("Ana süreç")
        } else {
            self = ProcessRole(file)
        }
    }
}

public struct ProcessIdentity: Hashable {
    public let key: ProcessKey
    public let app: AppIdentity
    public let role: ProcessRole

    public init(key: ProcessKey, app: AppIdentity, role: ProcessRole) {
        self.key = key
        self.app = app
        self.role = role
    }

    /// Kapanmış süreçlerin ortak kaydı: aynı görevdekiler tek satırda birikir.
    var closed: ProcessIdentity {
        ProcessIdentity(key: ProcessKey(pid: 0, startTicks: 0), app: app, role: role)
    }
}

public enum ProcessArguments {
    /// `KERN_PROCARGS2` düzeni: argc, program yolu, sıfır dolgusu, argümanlar, ortam değişkenleri.
    public static func parse(_ bytes: [UInt8]) -> [String] {
        guard bytes.count > 4 else { return [] }
        let count = Int(bytes[0]) | Int(bytes[1]) << 8 | Int(bytes[2]) << 16 | Int(bytes[3]) << 24
        var index = 4
        while index < bytes.count, bytes[index] != 0 { index += 1 }
        while index < bytes.count, bytes[index] == 0 { index += 1 }

        var arguments: [String] = []
        while arguments.count < count, index < bytes.count {
            let end = bytes[index...].firstIndex(of: 0) ?? bytes.count
            arguments.append(String(decoding: bytes[index..<end], as: UTF8.self))
            index = end + 1
        }
        return arguments
    }
}
