import Foundation

/// PID'ler yeniden kullanıldığı için süreç, başlangıç zamanıyla birlikte tanımlanır.
public struct ProcessKey: Hashable {
    public let pid: Int32
    public let startTicks: UInt64

    public init(pid: Int32, startTicks: UInt64) {
        self.pid = pid
        self.startTicks = startTicks
    }
}

/// Bir sürecin başlangıcından bu yana harcadığı toplam enerji.
public struct ProcessReading {
    public let process: ProcessIdentity
    public let joules: Double

    public init(process: ProcessIdentity, joules: Double) {
        self.process = process
        self.joules = joules
    }
}

/// İki ölçüm arasında süreçlerin harcadığı enerji.
public struct EnergyDelta {
    public let seconds: Double
    public let joules: [ProcessIdentity: Double]
    /// Ölçüm anında çalışan süreçler.
    public let alive: Set<ProcessKey>
}

/// Birikimli süreç sayaçlarını, ölçümler arası enerjiye çevirir.
public struct EnergyMeter {
    private var previous: (ticks: UInt64, joules: [ProcessKey: Double])?

    public init() {}

    /// Karşılaştıracak ölçüm yoksa ya da aralık çok kısaysa `nil` döner;
    /// kısa aralığın enerjisi kaybolmaz, bir sonraki ölçüme eklenir.
    public mutating func update(
        _ readings: [ProcessReading], nowTicks: UInt64, secondsPerTick: Double
    ) -> EnergyDelta? {
        let current = Dictionary(readings.map { ($0.process.key, $0.joules) }, uniquingKeysWith: { a, _ in a })
        guard let last = previous else {
            previous = (nowTicks, current)
            return nil
        }
        guard nowTicks > last.ticks else { return nil }
        let seconds = Double(nowTicks - last.ticks) * secondsPerTick
        guard seconds >= 0.2 else { return nil }
        previous = (nowTicks, current)

        var joules: [ProcessIdentity: Double] = [:]
        for reading in readings {
            let baseline: Double
            if let old = last.joules[reading.process.key] {
                baseline = old
            } else if reading.process.key.startTicks >= last.ticks {
                baseline = 0 // İki ölçüm arasında başlamış: tüm enerjisi bu aralığa ait.
            } else {
                continue // Eski ama ilk kez okunabilen süreç; geçmişini şimdiye yazma.
            }
            let used = max(0, reading.joules - baseline)
            if used > 0 { joules[reading.process, default: 0] += used }
        }
        return EnergyDelta(seconds: seconds, joules: joules, alive: Set(current.keys))
    }
}
