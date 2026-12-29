import AppKit
import IOKit

/// `nettop` rows look like "Safari.123,4096,512,": bytes in and out since the process started.
func parseNettop(_ text: String) -> [pid_t: UInt64] {
    var result: [pid_t: UInt64] = [:]
    for line in text.split(separator: "\n") {
        let parts = line.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count >= 3, let dot = parts[0].lastIndex(of: "."), let pid = pid_t(parts[0][parts[0].index(after: dot)...]),
              let received = UInt64(parts[1]), let sent = UInt64(parts[2]) else { continue }
        result[pid] = received + sent
    }
    return result
}

/// What's using the Mac. Samples every two seconds, and only while its view is on screen.
final class Resources: ObservableObject {
    enum Pane: String, CaseIterable {
        case cpu = "CPU", memory = "Memory", energy = "Energy", disk = "Disk", network = "Network"
        var symbol: String {
            switch self {
            case .cpu: "cpu"
            case .memory: "memorychip"
            case .energy: "bolt.fill"
            case .disk: "internaldrive"
            case .network: "network"
            }
        }
    }
    struct Row: Identifiable { let id: pid_t, name: String, icon: NSImage?, value: Double }
    struct Snapshot {
        var user = 0.0, system = 0.0 // share of all cores
        var apps = 0.0, wired = 0.0, compressed = 0.0, pressure = 1
        var watts: Double?, thermal = ProcessInfo.ThermalState.nominal
        var read = 0.0, written = 0.0, received = 0.0, sent = 0.0 // bytes per second
        var cpuHistory: [Double] = [], wattHistory: [Double] = [], readHistory: [Double] = [], writeHistory: [Double] = [], inHistory: [Double] = [], outHistory: [Double] = []
        var rows: [Pane: [Row]] = [:]
        var idle: Double { max(0, 1 - user - system) }
    }
    @Published var pane = Pane.cpu
    @Published private(set) var now = Snapshot()
    @Published private(set) var ready = false
    static let total = Double(ProcessInfo.processInfo.physicalMemory)

    private let queue = DispatchQueue(label: "resources", qos: .utility)
    // Used only on queue.
    private struct Counters { var cpu = 0.0, energy = 0.0, disk = 0.0, network = 0.0, memory = 0.0 }
    private var last: (date: Date, processes: [pid_t: Counters], ticks: (UInt32, UInt32, UInt32, UInt32), disk: (Double, Double), network: (UInt32, UInt32))?
    private var state = Snapshot()
    private let host = mach_host_self()
    private let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    private let secondsPerTick: Double = { var t = mach_timebase_info(); mach_timebase_info(&t); return Double(t.numer) / Double(t.denom) / 1e9 }()
    /// Groups helpers under their app, so a browser's many processes count as the browser.
    private let responsible = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }

    @MainActor func run() async {
        ready = false
        queue.async { self.last = nil; self.state = Snapshot() }
        while !Task.isCancelled {
            let pane = pane
            let (snapshot, usable) = await withCheckedContinuation { done in queue.async { done.resume(returning: self.sample(pane)) } }
            if usable { now = snapshot; ready = true }
            try? await Task.sleep(for: .seconds(usable ? 2 : 0.6)) // rates need two readings, so the second comes quickly
        }
    }

    private func sample(_ pane: Pane) -> (Snapshot, Bool) {
        let date = Date(), traffic = pane == .network ? networkByProcess() : [:]
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = max(0, Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))))
        var processes: [pid_t: Counters] = [:]
        for pid in pids.prefix(count) {
            var usage = rusage_info_v6()
            let failed = withUnsafeMutablePointer(to: &usage) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) } }
            guard failed == 0 else { continue } // other users' processes can't be read
            processes[pid] = Counters(cpu: Double(usage.ri_user_time + usage.ri_system_time) * secondsPerTick, energy: Double(usage.ri_energy_nj) / 1e9,
                                      disk: Double(usage.ri_diskio_bytesread + usage.ri_diskio_byteswritten), network: Double(traffic[pid] ?? 0), memory: Double(usage.ri_phys_footprint))
        }
        var load = host_cpu_load_info(), vm = vm_statistics64()
        _ = readHost(&load) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, $1) }
        let ticks = load.cpu_ticks, disk = diskTotals(), network = networkTotals()
        defer { last = (date, processes, ticks, disk, network) }

        if readHost(&vm, { host_statistics64(host, HOST_VM_INFO64, $0, $1) }) {
            let page = Double(getpagesize())
            state.apps = Double(vm.internal_page_count - min(vm.internal_page_count, vm.purgeable_count)) * page
            state.wired = Double(vm.wire_count) * page
            state.compressed = Double(vm.compressor_page_count) * page
        }
        var level: Int32 = 1, size = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        state.pressure = Int(level)
        state.thermal = ProcessInfo.processInfo.thermalState
        func registry(_ key: String) -> Int? { IORegistryEntryCreateCFProperty(battery, key as CFString, nil, 0)?.takeRetainedValue() as? Int }
        state.watts = battery == 0 ? nil : registry("Voltage").flatMap { v in registry("Amperage").map { Double(v) * Double($0) / 1e6 } }

        guard let last, case let seconds = date.timeIntervalSince(last.date), seconds > 0.1 else { return (state, false) }
        let user = Double(ticks.0 &- last.ticks.0) + Double(ticks.3 &- last.ticks.3), system = Double(ticks.1 &- last.ticks.1), idle = Double(ticks.2 &- last.ticks.2)
        if user + system + idle > 0 { (state.user, state.system) = (user / (user + system + idle), system / (user + system + idle)) }
        (state.read, state.written) = (max(0, disk.0 - last.disk.0) / seconds, max(0, disk.1 - last.disk.1) / seconds)
        (state.received, state.sent) = (Double(network.0 &- last.network.0) / seconds, Double(network.1 &- last.network.1) / seconds)
        func push(_ path: WritableKeyPath<Snapshot, [Double]>, _ value: Double) { state[keyPath: path] = state[keyPath: path].suffix(29) + [value] }
        push(\.cpuHistory, state.user + state.system)
        push(\.wattHistory, abs(state.watts ?? 0))
        push(\.readHistory, state.read)
        push(\.writeHistory, state.written)
        push(\.inHistory, state.received)
        push(\.outHistory, state.sent)

        var groups: [pid_t: Double] = [:]
        for (pid, new) in processes {
            guard let old = last.processes[pid] else { continue }
            let value: Double = switch pane {
            case .cpu: (new.cpu - old.cpu) / seconds
            case .memory: new.memory
            case .energy: (new.energy - old.energy) / seconds
            case .disk: (new.disk - old.disk) / seconds
            case .network: old.network > 0 ? (new.network - old.network) / seconds : 0
            }
            let owner = responsible?(pid) ?? pid
            if value > 0 { groups[owner > 0 ? owner : pid, default: 0] += value }
        }
        state.rows[pane] = groups.sorted { $0.value > $1.value }.prefix(3).map { pid, value in
            let app = NSRunningApplication(processIdentifier: pid)
            var name = [CChar](repeating: 0, count: 256)
            proc_name(pid, &name, 256)
            return Row(id: pid, name: app?.localizedName ?? String(cString: name), icon: app?.icon, value: value)
        }
        return (state, true)
    }

    private func diskTotals() -> (Double, Double) {
        var iterator: io_iterator_t = 0, read = 0.0, written = 0.0
        IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator)
        defer { IOObjectRelease(iterator) }
        while case let drive = IOIteratorNext(iterator), drive != 0 {
            let numbers = IORegistryEntryCreateCFProperty(drive, "Statistics" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any]
            read += numbers?["Bytes (Read)"] as? Double ?? 0
            written += numbers?["Bytes (Write)"] as? Double ?? 0
            IOObjectRelease(drive)
        }
        return (read, written)
    }

    /// Wi-Fi and Ethernet. These counters are 32-bit and wrap, so callers subtract with &-.
    private func networkTotals() -> (UInt32, UInt32) {
        var list: UnsafeMutablePointer<ifaddrs>?, total: (UInt32, UInt32) = (0, 0)
        guard getifaddrs(&list) == 0 else { return total }
        defer { freeifaddrs(list) }
        for link in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let link = link?.pointee, link.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString: link.ifa_name).hasPrefix("en"), let raw = link.ifa_data else { continue }
            let data = raw.assumingMemoryBound(to: if_data.self).pointee
            total = (total.0 &+ data.ifi_ibytes, total.1 &+ data.ifi_obytes)
        }
        return total
    }

    /// macOS offers per-app traffic only through this tool. One reading takes about 40 ms.
    private func networkByProcess() -> [pid_t: UInt64] {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [:] }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return parseNettop(text)
    }
}

/// Fills a Mach statistics struct.
func readHost<T>(_ value: inout T, _ call: (host_info_t, UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t) -> Bool {
    let words = MemoryLayout<T>.size / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(words)
    return withUnsafeMutablePointer(to: &value) { $0.withMemoryRebound(to: integer_t.self, capacity: words) { call($0, &count) } } == KERN_SUCCESS
}
