import Foundation

/// Son birkaç dakikanın ölçümleri; "son 30 saniyenin ortalaması" buradan çıkar.
public struct PowerHistory {
    private struct Entry {
        let delta: EnergyDelta
        let systemWatts: Double?
    }

    public struct Average {
        public let watts: [ProcessIdentity: Double]
        public let systemWatts: Double?
    }

    private let capacity: Double
    private var entries: [Entry] = [] // eskiden yeniye

    /// - Parameter capacity: saklanacak en uzun süre (saniye).
    public init(capacity: Double) {
        self.capacity = capacity
    }

    public mutating func add(_ delta: EnergyDelta, systemWatts: Double?) {
        entries.append(Entry(delta: delta, systemWatts: systemWatts))
        var total = entries.reduce(0) { $0 + $1.delta.seconds }
        while let oldest = entries.first, total - oldest.delta.seconds >= capacity {
            total -= oldest.delta.seconds
            entries.removeFirst()
        }
    }

    /// Son `window` saniyenin ortalaması. O kadar geçmiş yoksa eldeki kadarı kullanılır.
    public func average(over window: Double) -> Average? {
        var covered = 0.0, joules: [ProcessIdentity: Double] = [:]
        var systemJoules = 0.0, systemSeconds = 0.0
        for entry in entries.reversed() where covered < window {
            // Pencerenin sınırına denk gelen ölçümün yalnızca içeride kalan payını al.
            let seconds = min(entry.delta.seconds, window - covered)
            let part = seconds / entry.delta.seconds
            covered += seconds
            for (process, value) in entry.delta.joules { joules[process, default: 0] += value * part }
            if let watts = entry.systemWatts {
                systemJoules += watts * seconds
                systemSeconds += seconds
            }
        }
        guard covered > 0 else { return nil }
        return Average(
            watts: joules.mapValues { $0 / covered },
            systemWatts: systemSeconds > 0 ? systemJoules / systemSeconds : nil
        )
    }
}
