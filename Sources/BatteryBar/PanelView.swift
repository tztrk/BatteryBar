import AppKit
import BatteryCore
import SwiftUI

/// Panelin boyutu yalnızca ayarlara bağlıdır; uygulama adı ya da sayısı onu değiştirmez.
private enum Layout {
    static let width: CGFloat = 350
    static let padding: CGFloat = 14
    static let rowHeight: CGFloat = 34
    static let partHeight: CGFloat = 22
    static let maxParts = 12
    static let maxListHeight: CGFloat = 510 // 15 satır; fazlası kaydırılır

    static func listHeight(limit: Int) -> CGFloat {
        min(CGFloat(limit) * rowHeight, maxListHeight)
    }
}

/// Seçili görünümün ekranda göstereceği hazır metinler ve sıralama.
private struct PanelContent {
    var headline = "—"
    var badge = ""
    var status = " "
    var ranking = Ranking([:], alive: [], total: nil, limit: 0)
    var emptyMessage = "Ölçülüyor…"
    var main: (Double) -> String = { _ in "" }
    var detail: (Double) -> String = { _ in "" }

    init(report: PowerReport?, mode: PanelMode, limit: Int) {
        guard let report else { return }
        switch mode {
        case .recent: fillRecent(report, limit)
        case .sinceUnplugged: fillSession(report, limit)
        }
    }

    private mutating func fillRecent(_ report: PowerReport, _ limit: Int) {
        let average = report.average
        ranking = Ranking(average.watts, alive: report.alive, total: average.systemWatts, limit: limit, minimum: 0.001)
        headline = average.systemWatts.map(Format.watts) ?? "— W"
        badge = report.battery?.percent.map { "%\($0)" } ?? ""
        emptyMessage = "Kayda değer güç harcayan uygulama yok."
        main = Format.watts
        detail = { report.batteryPercent($0).map { "saatte " + Format.percent($0) } ?? "" }

        guard let battery = report.battery else {
            status = "Bu Mac'te pil yok"
            return
        }
        if battery.isCharging {
            status = "Şarj oluyor"
        } else if battery.onAC {
            status = "Adaptöre bağlı"
        } else if let minutes = battery.minutesRemaining {
            status = "Yaklaşık \(Format.duration(minutes: minutes)) kaldı"
        } else {
            status = "Pille çalışıyor"
        }
    }

    private mutating func fillSession(_ report: PowerReport, _ limit: Int) {
        guard let session = report.session else {
            headline = "— Wh"
            status = report.battery == nil ? "Bu Mac'te pil yok" : "Şu an adaptöre bağlı"
            emptyMessage = "Şarjdan çıkarınca burada birikmeye başlar."
            return
        }
        ranking = Ranking(session.wattHours, alive: report.alive, total: session.systemWattHours, limit: limit, minimum: 0.0001)
        headline = session.systemWattHours.map(Format.wattHours) ?? "— Wh"
        if let start = session.startPercent, let last = session.lastPercent {
            badge = "%\(start) → %\(last)"
        }
        emptyMessage = "Henüz veri birikmedi."
        if report.battery?.capacityWh != nil {
            main = { report.batteryPercent($0).map(Format.percent) ?? "" }
            detail = Format.wattHours
        } else {
            main = Format.wattHours
        }

        let start = Format.clock(session.startedAt)
        if let end = session.endedAt {
            status = "Son pil kullanımı: \(start) – \(Format.clock(end))"
        } else {
            let minutes = max(0, Int(Date().timeIntervalSince(session.startedAt) / 60))
            let origin = session.startedByUnplugging ? "Şarjdan çıkış" : "BatteryBar açılışı"
            status = "\(origin): \(start) · \(Format.duration(minutes: minutes))"
        }
    }
}

struct PanelView: View {
    @ObservedObject var monitor: PowerMonitor
    @ObservedObject var tabNames: TabNames
    @AppStorage(PanelMode.defaultsKey) private var mode = PanelMode.recent
    @AppStorage(Preferences.intervalKey) private var interval = Preferences.defaultInterval
    @AppStorage(Preferences.limitKey) private var limit = Preferences.defaultLimit

    var body: some View {
        let content = PanelContent(report: monitor.report, mode: mode, limit: limit)
        VStack(alignment: .leading, spacing: 12) {
            Picker("Dönem", selection: $mode) {
                Text(verbatim: "Son \(Format.interval(seconds: interval))").tag(PanelMode.recent)
                Text(verbatim: "Şarjdan çıkalı").tag(PanelMode.sinceUnplugged)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HeaderView(content: content)
            Divider()
            AppListView(content: content, tabNames: tabNames)
                .frame(height: Layout.listHeight(limit: limit))
            Divider()
            SummaryView(ranking: content.ranking, format: content.main)
            Divider()
            FooterView(interval: $interval, limit: $limit)
        }
        .padding(Layout.padding)
        .frame(width: Layout.width)
    }
}

private struct HeaderView: View {
    let content: PanelContent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: content.headline)
                    .font(.system(size: 28, weight: .semibold))
                Spacer()
                Text(verbatim: content.badge)
                    .font(.title3)
            }
            .monospacedDigit()
            Text(verbatim: content.status)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}

@MainActor
private struct AppListView: View {
    let content: PanelContent
    @ObservedObject var tabNames: TabNames
    @State private var expandedApp: String?

    var body: some View {
        let items = content.ranking.items
        if items.isEmpty {
            Text(verbatim: content.emptyMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let regularApps = AppNavigator.regularApps()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        let isExpanded = expandedApp == item.id
                        let running = AppNavigator.runningApp(for: item, in: regularApps)
                        AppRow(
                            app: item.app,
                            share: item.amount / items[0].amount,
                            main: content.main(item.amount),
                            detail: content.detail(item.amount),
                            isExpandable: item.parts.count > 1,
                            isExpanded: isExpanded
                        )
                        .frame(height: Layout.rowHeight)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard item.parts.count > 1 else { return }
                            expandedApp = isExpanded ? nil : item.id
                        }
                        .contextMenu { NavigationMenu(app: running) }

                        if isExpanded {
                            PartsView(parts: item.parts, app: running, content: content, tabNames: tabNames)
                        }
                    }
                }
            }
        }
    }
}

/// Bir uygulamanın süreçleri. Liste kaydırılır, panelin boyutu değişmez.
@MainActor
private struct PartsView: View {
    let parts: [Ranking.Part]
    let app: NSRunningApplication?
    let content: PanelContent
    @ObservedObject var tabNames: TabNames

    var body: some View {
        let hidden = parts.dropFirst(Layout.maxParts)
        VStack(spacing: 0) {
            ForEach(parts.prefix(Layout.maxParts)) { part in
                let titles = part.pid.flatMap { tabNames.titles[$0] } ?? []
                row(name(of: part, titles: titles), note: note(for: part, titles: titles), amount: part.amount)
                    .help(Text(verbatim: hint(for: part, titles: titles)))
                    .contextMenu {
                        if let app, let pid = part.pid, part.role.isWebPage {
                            ForEach(Array(titles.prefix(8).enumerated()), id: \.offset) { _, title in
                                Button {
                                    tabNames.goToTab(title, pid: pid, in: app)
                                } label: {
                                    Text(verbatim: "Git: " + AppNavigator.shorten(TaskManagerTable.withoutPrefix(title)))
                                }
                            }
                            if !titles.isEmpty { Divider() }
                        }
                        NavigationMenu(app: app)
                        if let pid = part.pid {
                            Button("PID'yi kopyala") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("\(pid)", forType: .string)
                            }
                        }
                    }
            }
            if !hidden.isEmpty {
                row("Diğer \(hidden.count) süreç", note: "", amount: hidden.reduce(0) { $0 + $1.amount })
            }
            if let app, AppNavigator.isChromium(app), let step = nextStep(for: app) {
                HStack {
                    Button(step) { tabNames.advance(for: app) }
                        .buttonStyle(.link)
                        .font(.caption)
                    Spacer()
                }
                .padding(.leading, 47)
                .frame(height: Layout.partHeight)
            }
        }
        .padding(.bottom, 4)
    }

    private func row(_ name: String, note: String, amount: Double) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: name)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !note.isEmpty {
                Text(verbatim: note)
                    .foregroundStyle(.secondary)
                    .frame(width: 76, alignment: .trailing)
            }
            Text(verbatim: content.main(amount))
                .frame(width: 56, alignment: .trailing)
        }
        .font(.caption)
        .lineLimit(1)
        .monospacedDigit()
        .padding(.leading, 47)
        .frame(height: Layout.partHeight)
        .contentShape(Rectangle())
    }

    private func name(of part: Ranking.Part, titles: [String]) -> String {
        guard let first = titles.first else { return part.role.name }
        if part.role == .extensionProcess { return first }
        guard part.role.isWebPage else { return part.role.name }
        let more = titles.count > 1 ? " +\(titles.count - 1)" : ""
        return TaskManagerTable.withoutPrefix(first) + more
    }

    /// Sekme adı varken PID'yi ipucuna taşı; ada yer kalsın.
    private func note(for part: Ranking.Part, titles: [String]) -> String {
        guard let pid = part.pid else { return "kapandı" }
        let isNamed = !titles.isEmpty && (part.role.isWebPage || part.role == .extensionProcess)
        return isNamed ? "" : "PID \(pid)"
    }

    private func hint(for part: Ranking.Part, titles: [String]) -> String {
        let lines = titles.isEmpty ? [part.role.name] : titles
        return (lines + (part.pid.map { ["PID \($0)"] } ?? [])).joined(separator: "\n")
    }

    /// Sekme adlarının görünmesi için kullanıcının atacağı adım; hazırsa `nil`.
    private func nextStep(for browser: NSRunningApplication) -> String? {
        switch tabNames.status(of: browser) {
        case .off: return "Sekme adlarını göster…"
        case .needsPermission: return "Sekme adları için Erişilebilirlik izni ver…"
        case .windowClosed: return "Sekme adları için Görev Yöneticisi'ni aç"
        case .ready: return nil
        }
    }
}

private struct NavigationMenu: View {
    let app: NSRunningApplication?

    var body: some View {
        if let app {
            Button("Uygulamaya git") { AppNavigator.open(app) }
            if AppNavigator.hasTabs(app) {
                Button("Açık sekmeler…") { AppNavigator.showTabs(of: app) }
            }
        }
    }
}

private struct AppRow: View {
    let app: AppIdentity
    /// En çok harcayan uygulamaya göre 0–1 arası oran.
    let share: Double
    let main: String
    let detail: String
    let isExpandable: Bool
    let isExpanded: Bool

    var body: some View {
        let appearance = AppAppearance.of(app)
        HStack(spacing: 5) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .opacity(isExpandable ? 1 : 0)
                .frame(width: 10)
            Image(nsImage: appearance.icon)
                .resizable()
                .frame(width: 24, height: 24)
                .padding(.trailing, 3)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // Uzun ad sığmazsa kısalır; sayı sütunları yerinde kalır.
                    Text(verbatim: appearance.name)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 76, alignment: .trailing)
                    Text(verbatim: main)
                        .frame(width: 56, alignment: .trailing)
                }
                .lineLimit(1)
                .monospacedDigit()
                GeometryReader { proxy in
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(3, proxy.size.width * share))
                }
                .frame(height: 3)
            }
        }
        .help(Text(verbatim: "\(appearance.name)\n\(app.id)"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isExpandable ? .isButton : [])
    }
}

private struct SummaryView: View {
    let ranking: Ranking
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            row("Diğer uygulamalar", ranking.others)
            row("Ekran, GPU ve sistem", ranking.hardware)
                .help("Toplam tüketimden uygulamaların işlemci gücü çıkınca kalan kısım. macOS bunu uygulamalara bölmüyor.")
            if ProcessSampler.isEstimated {
                Text("Intel Mac: uygulama değerleri işlemci süresinden tahmindir.")
                    .font(.caption)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    private func row(_ title: String, _ amount: Double?) -> some View {
        HStack {
            Text(verbatim: title)
            Spacer()
            Text(verbatim: ranking.items.isEmpty ? "—" : amount.map(format) ?? "—")
                .monospacedDigit()
        }
    }
}

private struct FooterView: View {
    @Binding var interval: Int
    @Binding var limit: Int
    @AppStorage(MenuBarStyle.defaultsKey) private var style = MenuBarStyle.total
    @AppStorage(TabNames.defaultsKey) private var showsTabNames = false
    @State private var opensAtLogin = LoginItem.isEnabled

    var body: some View {
        HStack {
            Menu("Ayarlar") {
                Picker("Güncelleme aralığı", selection: $interval) {
                    ForEach(Preferences.intervals, id: \.self) {
                        Text(verbatim: Format.interval(seconds: $0)).tag($0)
                    }
                }
                Picker("Listelenen uygulama sayısı", selection: $limit) {
                    ForEach(Preferences.limits, id: \.self) {
                        Text(verbatim: "\($0)").tag($0)
                    }
                }
                Picker("Menü çubuğunda göster", selection: $style) {
                    ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Tarayıcı sekme adlarını oku", isOn: $showsTabNames)
                Toggle("Oturum açılınca başlat", isOn: Binding(
                    get: { opensAtLogin },
                    set: { enabled in
                        LoginItem.set(enabled)
                        opensAtLogin = LoginItem.isEnabled
                    }
                ))
            }
            .fixedSize()
            Spacer()
            Button("Çık") { NSApp.terminate(nil) }
        }
        .controlSize(.small)
    }
}
