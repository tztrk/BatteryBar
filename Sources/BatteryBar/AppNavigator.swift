import AppKit
import BatteryCore

/// Listeden uygulamalara ve tarayıcı sekmelerine geçiş.
@MainActor
enum AppNavigator {
    private static let safari = "com.apple.Safari"
    /// AppleScript sözlüğü Chrome ile aynı olan tarayıcılar.
    private static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
    ]

    /// Dock'ta görünen, yani öne getirilebilecek uygulamalar.
    static func regularApps() -> [pid_t: NSRunningApplication] {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        return Dictionary(apps.map { ($0.processIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Listedeki satırın öne getirilebilecek uygulaması; arka plan süreçlerinde `nil`.
    static func runningApp(for item: Ranking.Item, in apps: [pid_t: NSRunningApplication]) -> NSRunningApplication? {
        for part in item.parts {
            if let pid = part.pid, let app = apps[pid] { return app }
        }
        return apps.values.first { $0.bundleURL?.path == item.app.id }
    }

    static func isChromium(_ app: NSRunningApplication) -> Bool {
        app.bundleIdentifier.map { chromium.contains($0) } ?? false
    }

    static func hasTabs(_ app: NSRunningApplication) -> Bool {
        isChromium(app) || app.bundleIdentifier == safari
    }

    static func open(_ app: NSRunningApplication) {
        guard let url = app.bundleURL else {
            app.activate(options: [])
            return
        }
        // activate'ten farkı: hiç penceresi kalmamış uygulama yeni pencere açar.
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func showTabs(of app: NSRunningApplication) {
        guard let bundleID = app.bundleIdentifier else { return }
        let source = """
        tell application id "\(bundleID)"
            set found to {}
            repeat with w in windows
                try
                    set windowID to (id of w) as text
                    set tabNames to name of tabs of w
                    repeat with i from 1 to count of tabNames
                        set end of found to {windowID, i, item i of tabNames}
                    end repeat
                end try
            end repeat
            return found
        end tell
        """
        guard let result = run(source, for: app) else { return }

        let menu = NSMenu()
        var lastWindow: String?
        for index in 0..<result.numberOfItems {
            guard let entry = result.atIndex(index + 1), entry.numberOfItems == 3,
                  let window = entry.atIndex(1)?.stringValue,
                  let tab = entry.atIndex(2)?.int32Value
            else { continue }
            if let lastWindow, lastWindow != window { menu.addItem(.separator()) }
            lastWindow = window
            let title = entry.atIndex(3)?.stringValue ?? ""
            menu.addItem(ActionItem(title: shorten(title.isEmpty ? "Adsız sekme" : title)) {
                select(tab: tab, window: window, bundleID: bundleID, app: app)
            })
        }
        if menu.items.isEmpty {
            menu.addItem(NSMenuItem(title: "Açık sekme yok", action: nil, keyEquivalent: ""))
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private static func select(tab: Int32, window: String, bundleID: String, app: NSRunningApplication) {
        let command = bundleID == safari
            ? "set current tab of w to tab \(tab) of w"
            : "set active tab index of w to \(tab)"
        let source = """
        tell application id "\(bundleID)"
            repeat with w in windows
                if ((id of w) as text) is "\(escape(window))" then
                    \(command)
                    set index of w to 1
                    exit repeat
                end if
            end repeat
            activate
        end tell
        """
        _ = run(source, for: app)
    }

    private static func run(_ source: String, for app: NSRunningApplication) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return result }

        NSLog("BatteryBar: AppleScript hatası: \(error)")
        let alert = NSAlert()
        alert.messageText = "\(app.localizedName ?? "Tarayıcı") sekmelerine ulaşılamadı"
        let notPermitted = (error[NSAppleScript.errorNumber] as? Int) == -1743
        alert.informativeText = notPermitted
            ? "Sistem Ayarları → Gizlilik ve Güvenlik → Otomasyon bölümünde BatteryBar'a izin ver."
            : (error[NSAppleScript.errorMessage] as? String) ?? "Bilinmeyen hata."
        alert.runModal()
        return nil
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    static func shorten(_ title: String) -> String {
        title.count > 60 ? title.prefix(59) + "…" : title
    }
}

/// Seçilince bir kapama (closure) çalıştıran menü öğesi.
private final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(runHandler(_:)), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("Kullanılmıyor")
    }

    @objc private func runHandler(_ sender: Any?) {
        handler()
    }
}
