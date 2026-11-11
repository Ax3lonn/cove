import Darwin
import Foundation

/// Sums CPU usage of every process whose executable lives under a given bundle
/// directory (main app + helpers such as `dynamiclinkmanager`, `PProHeadless`).
/// 100 = one fully busy core. Not thread-safe: use from a single serial queue.
final class ProcessCPUSampler {
    private var previousCPU: [pid_t: UInt64] = [:]   // nanoseconds
    private var previousWall: UInt64 = 0             // nanoseconds (uptime)
    private var pathCache: [pid_t: String] = [:]

    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(max(info.numer, 1)), UInt64(max(info.denom, 1)))
    }()

    /// Returns CPU percent per prefix. The first call only establishes a baseline (0 %).
    func sample(prefixes: [String]) -> [String: Double] {
        var result: [String: Double] = [:]
        for p in prefixes { result[p] = 0 }
        guard !prefixes.isEmpty else {
            previousCPU.removeAll(); pathCache.removeAll(); previousWall = 0
            return result
        }

        let pids = Self.allPIDs()
        let alive = Set(pids)
        pathCache = pathCache.filter { alive.contains($0.key) }

        let wall = DispatchTime.now().uptimeNanoseconds
        var currentCPU: [pid_t: UInt64] = [:]
        var perPrefixDelta: [String: UInt64] = [:]

        for pid in pids where pid > 0 {
            let path: String
            if let cached = pathCache[pid] {
                path = cached
            } else {
                path = Self.path(of: pid) ?? ""
                pathCache[pid] = path
            }
            guard !path.isEmpty, let prefix = prefixes.first(where: { path.hasPrefix($0) }) else { continue }
            guard let cpu = Self.cpuNanoseconds(of: pid) else { continue }
            currentCPU[pid] = cpu
            if let before = previousCPU[pid], cpu >= before {
                perPrefixDelta[prefix, default: 0] += cpu - before
            }
        }

        if previousWall > 0, wall > previousWall {
            let dWall = Double(wall - previousWall)
            for (prefix, delta) in perPrefixDelta {
                result[prefix] = Double(delta) / dWall * 100
            }
        }
        previousCPU = currentCPU
        previousWall = wall
        return result
    }

    private static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var buffer = [pid_t](repeating: 0, count: Int(estimate) + 128)
        let count = buffer.withUnsafeMutableBytes { raw -> Int32 in
            proc_listallpids(raw.baseAddress, Int32(raw.count))
        }
        guard count > 0 else { return [] }
        return Array(buffer.prefix(Int(count)))
    }

    private static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let len = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard len > 0 else { return nil }
        return String(cString: buffer)
    }

    private static func cpuNanoseconds(of pid: pid_t) -> UInt64? {
        var info = rusage_info_v2()
        let status = withUnsafeMutablePointer(to: &info) { ptr -> Int32 in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        guard status == 0 else { return nil }
        // ri_*_time are mach absolute time units (not ns on Apple Silicon).
        let ticks = info.ri_user_time &+ info.ri_system_time
        return ticks / timebase.denom * timebase.numer
            + (ticks % timebase.denom) * timebase.numer / timebase.denom
    }
}
