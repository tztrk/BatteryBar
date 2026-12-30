import Foundation
import ServiceManagement

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case total, topApp, iconOnly

    static let defaultsKey = "menuBarStyle"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .total: return "Toplam tüketim"
        case .topApp: return "En çok harcayan uygulama"
        case .iconOnly: return "Yalnızca simge"
        }
    }

    static var current: MenuBarStyle {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(MenuBarStyle.init(rawValue:)) ?? .total
    }
}

enum PanelMode: String, CaseIterable, Identifiable {
    case recent, sinceUnplugged

    static let defaultsKey = "panelMode"
    var id: String { rawValue }
}

enum Preferences {
    static let intervalKey = "refreshSeconds"
    static let defaultInterval = 30
    static let intervals = [10, 30, 60, 120, 300]

    static let limitKey = "appLimit"
    static let defaultLimit = 10
    static let limits = [5, 10, 15, 20]

    static var interval: Int {
        let saved = UserDefaults.standard.integer(forKey: intervalKey)
        return intervals.contains(saved) ? saved : defaultInterval
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("BatteryBar: oturum açılışı ayarı değiştirilemedi: \(error)")
        }
    }
}
