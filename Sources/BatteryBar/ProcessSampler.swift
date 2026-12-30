import Darwin
import Foundation
import BatteryCore

/// Kullanıcının süreçlerinin çekirdekteki enerji sayaçlarını okur. Root gerektirmez;
/// başka kullanıcılara (root dâhil) ait süreçler okunamaz ve atlanır.
struct ProcessSampler {
    /// Apple Silicon çekirdeği süreç başına enerjiyi gerçekten ölçer. Intel'de bu sayaç
    /// olmadığından CPU süresinden kaba bir tahmin yapılır.
    #if arch(arm64)
    static let isEstimated = false
    #else
    static let isEstimated = true
    private static let estimatedWattsPerCore = 4.0
    #endif

    let secondsPerTick: Double
    private var identities: [ProcessKey: ProcessIdentity] = [:]

    init() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        secondsPerTick = Double(timebase.numer) / Double(timebase.denom) / 1e9
    }

    mutating func read() -> [ProcessReading] {
        var readings: [ProcessReading] = []
        var alive: [ProcessKey: ProcessIdentity] = [:]
        for pid in Self.allPIDs() where pid > 0 {
            guard let usage = Self.usage(of: pid) else { continue }
            let key = ProcessKey(pid: pid, startTicks: usage.ri_proc_start_abstime)
            guard let process = identities[key] ?? Self.identity(of: key) else { continue }
            alive[key] = process
            readings.append(ProcessReading(process: process, joules: joules(usage)))
        }
        identities = alive
        return readings
    }

    private func joules(_ usage: rusage_info_v6) -> Double {
        #if arch(arm64)
        return Double(usage.ri_energy_nj) / 1e9
        #else
        return Double(usage.ri_user_time + usage.ri_system_time) * secondsPerTick * Self.estimatedWattsPerCore
        #endif
    }

    private static func allPIDs() -> [pid_t] {
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride))
        return Array(pids.prefix(max(0, Int(count))))
    }

    private static func usage(of pid: pid_t) -> rusage_info_v6? {
        var info = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
            }
        }
        return result == 0 ? info : nil
    }

    private static func identity(of key: ProcessKey) -> ProcessIdentity? {
        guard let ownPath = path(of: key.pid) else { return nil }
        // Safari sekmeleri gibi XPC süreçleri uygulama paketinin dışında yaşar;
        // onları başlatan "sorumlu" uygulamaya yaz.
        let owner = responsiblePID(for: key.pid)
        let ownerPath = owner == key.pid ? nil : path(of: owner)
        let app = AppIdentity(executablePath: ownerPath ?? ownPath)
        let role = ProcessRole(executablePath: ownPath, app: app, arguments: arguments(of: key.pid))
        return ProcessIdentity(key: key, app: app, role: role)
    }

    private static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0 else { return [] }
        return ProcessArguments.parse(Array(bytes.prefix(size)))
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(cString: buffer)
    }

    private typealias ResponsibilityFunction = @convention(c) (pid_t) -> pid_t

    /// Başlık dosyalarında olmayan sistem fonksiyonu; bulunamazsa eşleme yalnızca yola göre yapılır.
    private static let responsibility: ResponsibilityFunction? = {
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(defaultHandle, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibilityFunction.self)
    }()

    private static func responsiblePID(for pid: pid_t) -> pid_t {
        guard let owner = responsibility?(pid), owner > 0 else { return pid }
        return owner
    }
}
