import Darwin
import Foundation

struct UsageSample: Sendable {
    let pid: pid_t
    let started: UInt64
    let timestamp: UInt64
    let cpu: UInt64
    let bytes: UInt64

    static func read(_ pid: pid_t) -> Self? {
        guard pid > 0 else { return nil }
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V2, $0)
            }
        }
        guard result == 0, info.ri_proc_start_abstime != 0, info.ri_proc_exit_abstime == 0 else { return nil }
        return Self(pid: pid, started: info.ri_proc_start_abstime, timestamp: mach_absolute_time(),
                    cpu: info.ri_user_time &+ info.ri_system_time, bytes: info.ri_phys_footprint)
    }

    // Both counters use Mach absolute ticks. One saturated core is 100%.
    func percentage(since previous: Self?) -> Double? {
        guard let previous, previous.pid == pid, previous.started == started,
              cpu >= previous.cpu, timestamp > previous.timestamp else { return nil }
        return Double(cpu - previous.cpu) * 100 / Double(timestamp - previous.timestamp)
    }
}

struct ProcessUsage: Sendable {
    let sample: UsageSample
    let percentage: Double?

    static func collect(_ targets: [String: pid_t], previous: [String: Self],
                        read: (pid_t) -> UsageSample? = UsageSample.read) -> [String: Self] {
        var result: [String: Self] = [:]
        for (id, pid) in targets {
            guard let sample = read(pid), sample.pid == pid else { continue }
            result[id] = Self(sample: sample, percentage: sample.percentage(since: previous[id]?.sample))
        }
        return result
    }
}
