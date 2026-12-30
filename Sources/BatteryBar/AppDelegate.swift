import AppKit
import Combine
import BatteryCore
import SwiftUI

@main
enum BatteryBarMain {
    // NSApplication delegate'i zayıf tutar; burada yaşatılmalı.
    @MainActor private static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor = PowerMonitor()
    private let tabNames = TabNames()
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        statusItem = item

        let content = NSHostingController(rootView: PanelView(monitor: monitor, tabNames: tabNames))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.behavior = .transient

        // receive(on:) sayesinde değer yazıldıktan sonra okunur (@Published willSet'te yayınlar).
        monitor.$report
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.updateMenuBar()
                if self.popover.isShown { self.refreshTabNames() }
            }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.monitor.applyPreferences()
                self.updateMenuBar()
                if self.popover.isShown { self.refreshTabNames() }
            }
            .store(in: &subscriptions)

        updateMenuBar()
        monitor.start()
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            monitor.panelWillOpen()
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            refreshTabNames()
        }
    }

    /// BatteryBar çalışırken yeniden açılırsa paneli göster; simge çentiğin arkasında kalsa da ulaşılabilsin.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { togglePopover() }
        return false
    }

    private func refreshTabNames() {
        if let report = monitor.report { tabNames.refresh(alive: report.alive) }
    }

    private func updateMenuBar() {
        guard let button = statusItem?.button else { return }
        var image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Pil tüketimi")
        var title = ""
        switch MenuBarStyle.current {
        case .iconOnly:
            break
        case .total:
            if let total = monitor.report?.average.systemWatts { title = Self.padded(total) }
        case .topApp:
            if let report = monitor.report,
               let top = Ranking(report.average.watts, alive: report.alive, total: nil, limit: 1).items.first {
                title = Self.padded(top.amount)
                let appearance = AppAppearance.of(top.app)
                // Kopya: paneldeki simgenin boyutunu değiştirme.
                image = appearance.icon.copy() as? NSImage
                image?.size = NSSize(width: 16, height: 16)
                image?.accessibilityDescription = appearance.name
            }
        }
        button.image = image
        button.title = title
    }

    /// Rakam genişliğinde boşluk ekler: "9,8 W" ile "12,4 W" aynı yeri kaplar, öğe ve panel kaymaz.
    private static func padded(_ watts: Double) -> String {
        (watts < 9.95 ? "\u{2007}" : "") + Format.watts(watts)
    }
}
