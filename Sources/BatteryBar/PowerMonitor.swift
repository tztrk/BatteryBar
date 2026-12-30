import AppKit
import Combine
import IOKit.ps
import BatteryCore

@MainActor
final class PowerMonitor: NSObject, ObservableObject {
    @Published private(set) var report: PowerReport?

    private var sampler = ProcessSampler()
    private var meter = EnergyMeter()
    private var history = PowerHistory(capacity: Double(Preferences.intervals.max() ?? 300))
    private var tracker = BatterySessionTracker()
    private var battery: BatteryReading?
    private var alive: Set<ProcessKey> = []

    private var interval = Preferences.interval
    private var sampleTimer: Timer?
    private var publishTimer: Timer?

    func start() {
        sample()
        schedule()
        observePowerSource()
        // İlk sonuç için bütün aralığı bekletme.
        perform(#selector(refresh), with: nil, afterDelay: 2)
    }

    /// Panel açılırken: son aralığın ortalamasını hemen göster, sonra aralık boyunca sabit tut.
    func panelWillOpen() {
        refresh()
        schedule()
    }

    func applyPreferences() {
        guard interval != Preferences.interval else { return }
        interval = Preferences.interval
        refresh()
        schedule()
    }

    private func schedule() {
        sampleTimer?.invalidate()
        publishTimer?.invalidate()
        // Ölçüm sessizce toplanır; ekrandaki değerler yalnızca `refresh` ile değişir.
        sampleTimer = repeatingTimer(every: TimeInterval(min(10, interval)), #selector(sample))
        publishTimer = repeatingTimer(every: TimeInterval(interval), #selector(refresh))
    }

    private func repeatingTimer(every seconds: TimeInterval, _ action: Selector) -> Timer {
        let timer = Timer(timeInterval: seconds, target: self, selector: action, userInfo: nil, repeats: true)
        timer.tolerance = seconds / 20
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    @objc private func sample() {
        // Bu saat Mac uyurken durur; uyku süresi gücü yanlışlıkla düşürmez.
        let delta = meter.update(sampler.read(), nowTicks: mach_absolute_time(), secondsPerTick: sampler.secondsPerTick)
        battery = BatterySampler.read()
        if let delta {
            alive = delta.alive
            history.add(delta, systemWatts: battery?.systemWatts)
        }
        tracker.record(delta, battery: battery, now: Date())
    }

    @objc private func refresh() {
        sample()
        guard let average = history.average(over: Double(interval)) else { return }
        report = PowerReport(average: average, battery: battery, session: tracker.session, alive: alive)
    }

    /// Fiş takılınca/çıkınca sıradaki ölçümü beklemeden dönemi başlat ya da bitir.
    private func observePowerSource() {
        NotificationCenter.default.addObserver(self, selector: #selector(sample), name: .powerSourceChanged, object: nil)
        let source = IOPSNotificationCreateRunLoopSource({ _ in
            NotificationCenter.default.post(name: .powerSourceChanged, object: nil)
        }, nil)
        if let source = source?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }
}

private extension Notification.Name {
    static let powerSourceChanged = Notification.Name("BatteryBarPowerSourceChanged")
}

/// Uygulama adları ve simgeleri; diske her ölçümde gitmemek için saklanır.
@MainActor
enum AppAppearance {
    private static var cache: [String: (name: String, icon: NSImage)] = [:]

    static func of(_ app: AppIdentity) -> (name: String, icon: NSImage) {
        if let known = cache[app.id] { return known }
        var name = app.fallbackName
        if app.isBundle {
            name = FileManager.default.displayName(atPath: app.id)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        }
        let result = (name: name, icon: NSWorkspace.shared.icon(forFile: app.id))
        cache[app.id] = result
        return result
    }
}
