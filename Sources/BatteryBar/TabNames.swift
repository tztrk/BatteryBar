import AppKit
import ApplicationServices
import Combine
import BatteryCore

/// Tarayıcı süreçlerinin sekme adları. Yalnızca kullanıcı açarsa ve panel görünürken okunur.
@MainActor
final class TabNames: ObservableObject {
    enum Status {
        case off, needsPermission, windowClosed, ready
    }

    static let defaultsKey = "showTabNames"

    @Published private(set) var titles: [Int32: [String]] = [:]
    /// Görev Yöneticisi penceresi okunabilen tarayıcılar.
    @Published private(set) var readableBrowsers: Set<pid_t> = []

    private var knownPIDs: Set<Int32> = []

    private var isEnabled: Bool { UserDefaults.standard.bool(forKey: Self.defaultsKey) }

    func status(of browser: NSRunningApplication) -> Status {
        if !isEnabled { return .off }
        if !AXIsProcessTrusted() { return .needsPermission }
        return readableBrowsers.contains(browser.processIdentifier) ? .ready : .windowClosed
    }

    func refresh(alive: Set<ProcessKey>) {
        knownPIDs = Set(alive.map(\.pid))
        refresh()
    }

    /// Duruma göre sıradaki adımı atar: aç, izin iste ya da pencereyi aç.
    func advance(for browser: NSRunningApplication) {
        UserDefaults.standard.set(true, forKey: Self.defaultsKey)
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
            objectWillChange.send()
            return
        }
        let reader = TaskManagerReader(browserPID: browser.processIdentifier)
        let known = knownPIDs
        Task {
            let isReady = await Task.detached { () -> Bool in
                if reader.titles(known: known) != nil { return true }
                return reader.openWindow()
            }.value
            guard isReady else {
                showManualSteps(for: browser)
                return
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000) // Pencere açılıp dolsun.
            refresh()
        }
    }

    func goToTab(_ title: String, pid: Int32, in browser: NSRunningApplication) {
        let reader = TaskManagerReader(browserPID: browser.processIdentifier)
        let known = knownPIDs
        Task {
            let succeeded = await Task.detached { reader.activate(title: title, pid: pid, known: known) }.value
            if succeeded {
                AppNavigator.open(browser)
            } else {
                AppNavigator.showTabs(of: browser) // Sekme bu arada kapanmış ya da adı değişmiş olabilir.
            }
        }
    }

    private func refresh() {
        guard isEnabled, AXIsProcessTrusted() else {
            if !titles.isEmpty { titles = [:] }
            if !readableBrowsers.isEmpty { readableBrowsers = [] }
            return
        }
        let browsers = AppNavigator.regularApps().values
            .filter { AppNavigator.isChromium($0) }.map(\.processIdentifier)
        let known = knownPIDs
        Task {
            let results = await Task.detached { () -> [pid_t: [Int32: [String]]] in
                var results: [pid_t: [Int32: [String]]] = [:]
                for pid in browsers { results[pid] = TaskManagerReader(browserPID: pid).titles(known: known) }
                return results
            }.value
            readableBrowsers = Set(results.keys)
            titles = results.values.reduce(into: [:]) { $0.merge($1) { first, _ in first } }
        }
    }

    private func showManualSteps(for browser: NSRunningApplication) {
        let alert = NSAlert()
        alert.messageText = "Görev Yöneticisi açılamadı"
        alert.informativeText = "\(browser.localizedName ?? "Tarayıcı") menü çubuğunda Pencere → Görev Yöneticisi'ni seçip pencereyi açık bırak."
        alert.runModal()
    }
}
