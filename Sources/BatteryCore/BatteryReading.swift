import Foundation

/// IORegistry'deki `AppleSmartBattery` özelliklerinin yorumu.
public struct BatteryReading: Equatable {
    public let percent: Int?
    public let onAC: Bool
    public let isCharging: Bool
    /// Bütün Mac'in çektiği güç. Mac bunu bildirmiyorsa `nil`.
    public let systemWatts: Double?
    /// Tam dolu pilin bugünkü (yıpranmış) kapasitesi.
    public let capacityWh: Double?
    public let minutesRemaining: Int?

    public init(properties: [String: Any]) {
        func number(_ key: String, in dict: [String: Any]) -> Double? {
            // Negatif akım bazen işaretsiz 64 bit olarak gelir; int64Value bunu düzeltir.
            (dict[key] as? NSNumber).map { Double($0.int64Value) }
        }
        func value(_ key: String) -> Double? { number(key, in: properties) }

        onAC = (properties["ExternalConnected"] as? Bool) ?? false
        isCharging = (properties["IsCharging"] as? Bool) ?? false

        let maximum = value("MaxCapacity")
        if let current = value("CurrentCapacity"), let maximum, maximum > 0 {
            percent = min(100, Int((current / maximum * 100).rounded()))
        } else {
            percent = nil
        }

        let volts = value("Voltage").map { $0 / 1000 }
        // Apple Silicon'da MaxCapacity yüzdedir (100); mAh değeri AppleRawMaxCapacity'dedir.
        let milliampHours = value("AppleRawMaxCapacity") ?? maximum.flatMap { $0 > 100 ? $0 : nil }
        if let volts, let milliampHours, volts > 0, milliampHours > 0 {
            capacityWh = milliampHours / 1000 * volts
        } else {
            capacityWh = nil
        }

        let milliamps = [value("InstantAmperage"), value("Amperage")].compactMap { $0 }.first { $0 != 0 }
        let telemetry = properties["PowerTelemetryData"] as? [String: Any] ?? [:]
        if !onAC, let milliamps, milliamps < 0, let volts {
            systemWatts = -milliamps / 1000 * volts
        } else if let load = number("SystemLoad", in: telemetry), load > 0 {
            systemWatts = load / 1000
        } else {
            systemWatts = nil
        }

        // 65535: "henüz hesaplanıyor".
        minutesRemaining = value("TimeRemaining").flatMap { $0 > 0 && $0 < 65535 ? Int($0) : nil }
    }
}
