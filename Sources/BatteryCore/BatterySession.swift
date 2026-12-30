import Foundation

/// Mac'in şarjdan çıkarılmasından tekrar takılmasına kadar geçen dönem.
public struct BatterySession {
    public let startedAt: Date
    /// `false`: BatteryBar açıldığında Mac zaten pildeydi, öncesi bilinmiyor.
    public let startedByUnplugging: Bool
    public let startPercent: Int?
    public fileprivate(set) var endedAt: Date?
    public fileprivate(set) var lastPercent: Int?
    public fileprivate(set) var wattHours: [ProcessIdentity: Double] = [:]
    /// Ölçülebildiyse bütün Mac'in harcadığı enerji.
    public fileprivate(set) var systemWattHours: Double?
}

public struct BatterySessionTracker {
    /// Süren ya da şarja takıldıysa en son biten dönem.
    public private(set) var session: BatterySession?
    private var sawPower = false

    public init() {}

    public mutating func record(_ delta: EnergyDelta?, battery: BatteryReading?, now: Date) {
        guard let battery else { return }
        if battery.onAC {
            sawPower = true
            if session?.endedAt == nil { session?.endedAt = now }
            return
        }

        // Mac uyurken şarj edilip çıkarılmışsa takılma anını görmeyiz; artan yüzde ele verir.
        let rechargedUnseen = (battery.percent ?? 0) - (session?.lastPercent ?? 100) >= 3
        guard session != nil, session?.endedAt == nil, !rechargedUnseen else {
            session = BatterySession(
                startedAt: now, startedByUnplugging: sawPower || rechargedUnseen,
                startPercent: battery.percent, lastPercent: battery.percent
            )
            return
        }

        if let percent = battery.percent { session?.lastPercent = percent }
        guard let delta else { return }
        var wattHours = session?.wattHours ?? [:]
        for (process, joules) in delta.joules { wattHours[process, default: 0] += joules / 3600 }
        // Uzun dönemlerde binlerce kısa ömürlü süreç birikmesin.
        for (process, value) in wattHours where process != process.closed && !delta.alive.contains(process.key) {
            wattHours[process] = nil
            wattHours[process.closed, default: 0] += value
        }
        session?.wattHours = wattHours
        if let watts = battery.systemWatts {
            let soFar = session?.systemWattHours ?? 0
            session?.systemWattHours = soFar + watts * delta.seconds / 3600
        }
    }
}
