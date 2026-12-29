import Foundation
import IOKit.ps

struct Battery: Equatable {
    let level: Double, charging: Bool
    /// nil on Macs without one.
    static func read() -> Battery? {
        let blob = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        for source in IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef] {
            guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let now = d[kIOPSCurrentCapacityKey] as? Double, let full = d[kIOPSMaxCapacityKey] as? Double, full > 0 else { continue }
            return Battery(level: now / full, charging: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }
}
