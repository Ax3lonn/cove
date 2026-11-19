import Foundation
import Darwin
import Combine

public struct ProcessUsage: Identifiable, Equatable {
    public let id: pid_t
    public var name: String
    public var memoryBytes: UInt64
}

/// CPU, RAM, swap, disk ve en çok bellek kullanan süreçler.
@MainActor
public final class SystemMonitor: ObservableObject {
    @Published public private(set) var cpuFraction: Double = 0          // 0...1
    @Published public private(set) var memoryUsedBytes: UInt64 = 0
    @Published public private(set) var memoryTotalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    @Published public private(set) var swapUsedBytes: UInt64 = 0
    @Published public private(set) var diskFreeBytes: Int64 = 0
    @Published public private(set) var diskTotalBytes: Int64 = 0
    @Published public private(set) var topProcesses: [ProcessUsage] = []

    public var memoryFraction: Double { memoryTotalBytes == 0 ? 0 : Double(memoryUsedBytes) / Double(memoryTotalBytes) }
    public var diskUsedFraction: Double { diskTotalBytes == 0 ? 0 : 1 - Double(diskFreeBytes) / Double(diskTotalBytes) }

    private var timer: Timer?
    private var prevTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var tick = 0

    public init() {}

    public func start(interval: TimeInterval = 2) {
        update()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    public func stop() { timer?.invalidate(); timer = nil }

    private func update() {
        // Yalnız değer gerçekten değişince yayınla (gereksiz arayüz yenilemesi olmasın)
        if let c = readCPU(), abs(c - cpuFraction) >= 0.01 { cpuFraction = c }
        if let m = readMemoryUsed(), m / 50_000_000 != memoryUsedBytes / 50_000_000 { memoryUsedBytes = m }
        if let s = readSwap(), s / 50_000_000 != swapUsedBytes / 50_000_000 { swapUsedBytes = s }
        // Disk ve süreç listesi daha seyrek
        if tick % 15 == 0 { readDisk() }
        if tick % 3 == 0 {
            Task.detached(priority: .utility) {
                let top = SystemMonitor.readTopProcesses(limit: 8)
                await MainActor.run { if self.topProcesses != top { self.topProcesses = top } }
            }
        }
        tick += 1
    }

    private func readCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let now = (user: UInt32(t.0), system: UInt32(t.1), idle: UInt32(t.2), nice: UInt32(t.3))
        defer { prevTicks = now }
        guard let p = prevTicks else { return nil }
        // Sayaçlar UInt32 ve taşabilir: farkı UInt32 modüler aritmetiğiyle al, sonra Double'a çevir.
        let dUser = Double(now.user &- p.user)
        let dSystem = Double(now.system &- p.system)
        let dNice = Double(now.nice &- p.nice)
        let busy = dUser + dSystem + dNice
        let total = busy + Double(now.idle &- p.idle)
        return total == 0 ? nil : busy / total
    }

    /// Activity Monitor'daki "Kullanılan Bellek" ile aynı formül:
    /// uygulama belleği (internal - purgeable) + wired + compressed
    private func readMemoryUsed() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let page = UInt64(vm_kernel_page_size)
        let app = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
        return (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
    }

    private func readSwap() -> UInt64? {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return nil }
        return usage.xsu_used
    }

    private func readDisk() {
        let url = URL(fileURLWithPath: "/")
        if let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            diskFreeBytes = v.volumeAvailableCapacityForImportantUsage ?? diskFreeBytes
            diskTotalBytes = Int64(v.volumeTotalCapacity ?? 0)
        }
    }

    /// Bellek ayak izine (phys_footprint, Activity Monitor'daki "Bellek") göre ilk N süreç.
    /// Aynı uygulamanın yardımcı süreçleri (Chrome Helper vb.) ana uygulama adı altında toplanır.
    nonisolated static func readTopProcesses(limit: Int) -> [ProcessUsage] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) * 2)
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard got > 0 else { return [] }
        var groups: [String: (pid: pid_t, bytes: UInt64)] = [:]
        for pid in pids.prefix(Int(got)) where pid > 0 {
            var ri = rusage_info_v4()
            let r = withUnsafeMutablePointer(to: &ri) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard r == 0 else { continue }
            let name = groupName(for: pid)
            guard !name.isEmpty else { continue }
            let prev = groups[name]
            groups[name] = (prev?.pid ?? pid, (prev?.bytes ?? 0) + ri.ri_phys_footprint)
        }
        return groups.map { ProcessUsage(id: $0.value.pid, name: $0.key, memoryBytes: $0.value.bytes) }
            .sorted { $0.memoryBytes > $1.memoryBytes }
            .prefix(limit).map { $0 }
    }

    /// .app paketinin adı (yardımcı süreçler dahil), yoksa süreç adı.
    nonisolated static func groupName(for pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 {
            let path = String(cString: buf)
            if let r = path.range(of: ".app/") {
                let appPath = String(path[..<r.lowerBound])
                return (appPath as NSString).lastPathComponent
            }
            return (path as NSString).lastPathComponent
        }
        return ""
    }
}

public enum ByteFormat {
    public static func gb(_ bytes: some BinaryInteger, digits: Int = 1) -> String {
        let v = Double(bytes) / 1_073_741_824
        return String(format: "%.\(digits)f GB", v).replacingOccurrences(of: ".", with: ",")
    }
}
