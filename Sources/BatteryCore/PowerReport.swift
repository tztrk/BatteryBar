import Foundation

/// Arayüzün gösterdiği tek bir güncelleme.
public struct PowerReport {
    public let average: PowerHistory.Average
    public let battery: BatteryReading?
    public let session: BatterySession?
    public let alive: Set<ProcessKey>

    public init(
        average: PowerHistory.Average, battery: BatteryReading?, session: BatterySession?, alive: Set<ProcessKey>
    ) {
        self.average = average
        self.battery = battery
        self.session = session
        self.alive = alive
    }

    /// Enerjinin (Wh) dolu pilin yüzde kaçı olduğu; watt verilirse saatlik yüzde.
    public func batteryPercent(_ amount: Double) -> Double? {
        guard let capacity = battery?.capacityWh, capacity > 0 else { return nil }
        return amount / capacity * 100
    }
}

/// Uygulamaları tüketime göre sıralar. Birim watt ya da watt-saat olabilir.
public struct Ranking {
    public struct Item: Identifiable {
        public let app: AppIdentity
        public let amount: Double
        /// Uygulamayı oluşturan süreçler, çok harcayandan aza.
        public let parts: [Part]
        public var id: String { app.id }
    }

    public struct Part: Identifiable {
        public let role: ProcessRole
        /// `nil`: artık çalışmayan aynı görevdeki süreçlerin toplamı.
        public let pid: Int32?
        public let amount: Double
        public let id: String
    }

    public let items: [Item]
    /// Listeye sığmayan uygulamaların toplamı.
    public let others: Double
    /// Toplamdan uygulamaların CPU enerjisi çıkınca kalan: ekran, GPU, Wi-Fi, sistem süreçleri.
    public let hardware: Double?

    public init(
        _ amounts: [ProcessIdentity: Double], alive: Set<ProcessKey>, total: Double?, limit: Int, minimum: Double = 0
    ) {
        var byApp: [AppIdentity: Double] = [:]
        for (process, amount) in amounts { byApp[process.app, default: 0] += amount }
        let sum = byApp.values.reduce(0, +)
        let top = byApp
            .sorted { ($0.value, $1.key.id) > ($1.value, $0.key.id) }
            .prefix(limit).filter { $0.value > minimum }

        var parts: [AppIdentity: [ProcessIdentity: Double]] = [:]
        let topApps = Set(top.map(\.key))
        for (process, amount) in amounts where topApps.contains(process.app) {
            let row = alive.contains(process.key) ? process : process.closed
            parts[process.app, default: [:]][row, default: 0] += amount
        }
        items = top.map { app, amount in
            Item(app: app, amount: amount, parts: Self.sortedParts(parts[app] ?? [:], minimum: minimum))
        }
        others = max(0, sum - items.reduce(0) { $0 + $1.amount })
        hardware = total.map { max(0, $0 - sum) }
    }

    private static func sortedParts(_ amounts: [ProcessIdentity: Double], minimum: Double) -> [Part] {
        amounts.filter { $0.value > minimum }.map { process, amount in
            let isClosed = process == process.closed
            return Part(
                role: process.role, pid: isClosed ? nil : process.key.pid, amount: amount,
                id: isClosed ? "closed-\(process.role.name)" : "\(process.key.pid)-\(process.key.startTicks)"
            )
        }
        .sorted { ($0.amount, $1.id) > ($1.amount, $0.id) }
    }
}

public enum Format {
    private static let locale = Locale(identifier: "tr_TR")

    private static func decimal(_ value: Double) -> String {
        value > 0 && value < 0.05 ? "<0,1" : String(format: "%.1f", locale: locale, value)
    }

    public static func watts(_ value: Double) -> String { decimal(value) + " W" }
    public static func wattHours(_ value: Double) -> String { decimal(value) + " Wh" }

    public static func percent(_ value: Double) -> String {
        value > 0 && value < 0.05 ? "<%0,1" : "%" + decimal(value)
    }

    public static func duration(minutes: Int) -> String {
        minutes < 60 ? "\(minutes) dk" : "\(minutes / 60) sa \(minutes % 60) dk"
    }

    public static func interval(seconds: Int) -> String {
        seconds < 60 ? "\(seconds) sn" : "\(seconds / 60) dk"
    }

    /// Bugünse "14:05", değilse "29 Ara 14:05".
    public static func clock(_ date: Date, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateFormat = calendar.isDate(date, inSameDayAs: now) ? "HH:mm" : "d MMM HH:mm"
        return formatter.string(from: date)
    }
}
