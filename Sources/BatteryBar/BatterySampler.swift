import Foundation
import IOKit
import BatteryCore

enum BatterySampler {
    /// Pili olmayan Mac'lerde `nil` döner.
    static func read() -> BatteryReading? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = properties?.takeRetainedValue() as? [String: Any],
              (dictionary["BatteryInstalled"] as? Bool) ?? true
        else { return nil }
        return BatteryReading(properties: dictionary)
    }
}
