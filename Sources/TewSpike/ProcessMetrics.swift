import AppKit
import Darwin
import Foundation

struct ProcessSnapshot: Sendable {
    let timestampNs: UInt64
    let cpuTimeNs: UInt64
    let memoryMB: Double
}

enum ProcessMetrics {
    static func capture() -> ProcessSnapshot {
        let nowNs = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        var rusage = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &rusage) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rusagePtr in
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rusagePtr)
            }
        }
        let cpuNs: UInt64 = (rc == 0) ? (rusage.ri_user_time + rusage.ri_system_time) : 0

        var vmInfo = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vmInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        let memMB: Double = (kr == KERN_SUCCESS)
            ? Double(vmInfo.phys_footprint) / (1024.0 * 1024.0)
            : 0.0

        return ProcessSnapshot(timestampNs: nowNs, cpuTimeNs: cpuNs, memoryMB: memMB)
    }

    static func cpuPercent(from start: ProcessSnapshot, to end: ProcessSnapshot) -> Double {
        let wallDelta = end.timestampNs > start.timestampNs ? end.timestampNs - start.timestampNs : 1
        let cpuDelta = end.cpuTimeNs > start.cpuTimeNs ? end.cpuTimeNs - start.cpuTimeNs : 0
        return (Double(cpuDelta) / Double(wallDelta)) * 100.0
    }

    @MainActor
    static func displaySummary() -> String {
        let screens = NSScreen.screens
        let details = screens.map { screen in
            "\(screen.localizedName) (\(Int(screen.frame.width))x\(Int(screen.frame.height)) @\(Int(screen.backingScaleFactor))x)"
        }
        return "\(screens.count) display(s): " + details.joined(separator: ", ")
    }
}
