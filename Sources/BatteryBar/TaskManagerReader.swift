import ApplicationServices
import Foundation
import BatteryCore

/// Chromium tabanlı bir tarayıcının Görev Yöneticisi penceresini Erişilebilirlik API'siyle okur.
/// Çağrılar karşı uygulamayı beklediği için ana iş parçacığında kullanılmamalı.
struct TaskManagerReader: Sendable {
    private static let names = ["görev yöneticisi", "task manager"]
    private static let maxVisitedElements = 300

    let browserPID: pid_t

    /// Pencere açık değilse `nil`.
    func titles(known: Set<Int32>) -> [Int32: [String]]? {
        guard let table = findTable() else { return nil }
        return TaskManagerTable.titles(rows: rows(of: table).map(cells), known: known)
    }

    /// Satırı seçip tabloyu "çalıştırır"; satıra çift tıklamakla aynı işi yapar.
    func activate(title: String, pid: Int32, known: Set<Int32>) -> Bool {
        guard let table = findTable() else { return false }
        let elements = rows(of: table)
        let texts = elements.map(cells)
        let pids = TaskManagerTable.pids(rows: texts, known: known)
        guard let index = elements.indices.first(where: { pids[$0] == pid && texts[$0].first == title }) else {
            return false
        }
        return press(elements[index]) && press(table)
    }

    /// Menü çubuğundaki Pencere → Görev Yöneticisi öğesine basar.
    func openWindow() -> Bool {
        guard let menuBar = children(application()).first(where: { role($0) == kAXMenuBarRole }) else { return false }
        for barItem in children(menuBar) {
            for menu in children(barItem) {
                if let item = children(menu).first(where: { isTaskManager(string($0, kAXTitleAttribute)) }) {
                    return press(item)
                }
            }
        }
        return false
    }

    // MARK: Erişilebilirlik ağacı

    private func application() -> AXUIElement {
        let app = AXUIElementCreateApplication(browserPID)
        AXUIElementSetMessagingTimeout(app, 1)
        // Chromium pencere içeriğini, rolü ilk kez sorulduktan sonra dışarı açar.
        _ = role(app)
        return app
    }

    private func findTable() -> AXUIElement? {
        let windows = attribute(application(), kAXWindowsAttribute) as? [AXUIElement] ?? []
        for window in windows where isTaskManager(string(window, kAXTitleAttribute)) {
            var queue = [window]
            var next = 0
            while next < queue.count, next < Self.maxVisitedElements {
                let element = queue[next]
                next += 1
                switch role(element) {
                case kAXTableRole: return element
                case "AXWebArea": continue // Başlığında "Task Manager" geçen sıradan bir sayfa.
                default: queue += children(element)
                }
            }
        }
        return nil
    }

    private func isTaskManager(_ title: String) -> Bool {
        let lowercased = title.lowercased()
        return Self.names.contains { lowercased.contains($0) }
    }

    private func rows(of table: AXUIElement) -> [AXUIElement] {
        children(table).filter { role($0) == kAXRowRole }
    }

    private func cells(_ row: AXUIElement) -> [String] {
        children(row).map { cell in
            let title = string(cell, kAXTitleAttribute)
            return title.isEmpty ? string(cell, kAXDescriptionAttribute) : title
        }
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private func string(_ element: AXUIElement, _ name: String) -> String {
        attribute(element, name) as? String ?? ""
    }

    private func role(_ element: AXUIElement) -> String { string(element, kAXRoleAttribute) }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private func press(_ element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }
}
